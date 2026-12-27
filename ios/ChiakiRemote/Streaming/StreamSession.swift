import Foundation
import Combine
import UIKit
import GameController
import CoreHaptics

@MainActor
final class StreamSessionManager: ObservableObject {
    @Published var isConnected: Bool = false
    @Published var errorMessage: String?

    private var sessionPtr: OpaquePointer?
    // Các callback C chạy trên luồng của libchiaki (không phải main actor) nên hai đối tượng này
    // được đánh dấu nonisolated; chúng tự xử lý an toàn luồng bên trong.
    nonisolated(unsafe) private let videoRenderer: VideoRenderer
    nonisolated(unsafe) private let audioOutput: AudioOutput
    private var rumbleEnabled: Bool = true
    private var lastRumbleTime: TimeInterval = 0

    init(videoRenderer: VideoRenderer, audioOutput: AudioOutput) {
        self.videoRenderer = videoRenderer
        self.audioOutput = audioOutput
    }

    func start(console: SavedConsole, settings: StreamSettings) {
        stop()
        self.rumbleEnabled = settings.rumbleEnabled
        videoRenderer.reset(isHEVC: console.isPS5)  // PS5 dùng H.265, PS4 dùng H.264

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        let videoCallback: ChiakiShimVideoCallback = { buf, size, user in
            guard let buf = buf, let user = user, size > 0 else { return false }
            let manager = Unmanaged<StreamSessionManager>.fromOpaque(user).takeUnretainedValue()
            // Truyền thẳng con trỏ của libchiaki (không tạo Data), kết quả false -> libchiaki xin keyframe mới
            return manager.videoRenderer.decodeFrame(buffer: UnsafeBufferPointer(start: buf, count: size))
        }

        let audioCallback: ChiakiShimAudioCallback = { buf, samplesCount, user in
            guard let buf = buf, let user = user, samplesCount > 0 else { return }
            let manager = Unmanaged<StreamSessionManager>.fromOpaque(user).takeUnretainedValue()
            manager.audioOutput.enqueueSamples(buffer: buf, samplesCount: samplesCount)
        }

        let eventCallback: ChiakiShimEventCallback = { eventType, reasonPtr, user in
            guard let user = user else { return }
            let manager = Unmanaged<StreamSessionManager>.fromOpaque(user).takeUnretainedValue()
            let reason = reasonPtr != nil ? String(cString: reasonPtr!) : ""
            Task { @MainActor in
                if eventType == 0 {          // CHIAKI_SHIM_EVENT_CONNECTED
                    manager.isConnected = true
                } else if eventType == 1 {   // CHIAKI_SHIM_EVENT_QUIT
                    manager.isConnected = false
                    if !reason.isEmpty {
                        manager.errorMessage = "Session has quit: \(reason)"
                    }
                }
            }
        }

        let rumbleCallback: ChiakiShimRumbleCallback = { left, right, user in
            guard let user = user else { return }
            let manager = Unmanaged<StreamSessionManager>.fromOpaque(user).takeUnretainedValue()
            Task { @MainActor in
                manager.handleRumble(left: left, right: right)
            }
        }

        let morningBytes = [UInt8](console.morning)
        guard morningBytes.count >= 16 else {
            self.errorMessage = "Invalid morning key data."
            return
        }

        let ptr = console.host.withCString { hostPtr in
            console.registKey.withCString { keyPtr in
                morningBytes.withUnsafeBufferPointer { morningPtr in
                    chiaki_shim_session_create(
                        hostPtr,
                        keyPtr,
                        morningPtr.baseAddress,
                        console.isPS5,
                        Int32(settings.resolutionWidth),
                        Int32(settings.resolutionHeight),
                        Int32(settings.fps),
                        Int32(settings.bitrate),
                        videoCallback,
                        audioCallback,
                        eventCallback,
                        rumbleCallback,
                        selfPtr
                    )
                }
            }
        }

        if let validPtr = ptr {
            self.sessionPtr = validPtr
            self.audioOutput.start()
            chiaki_shim_session_start(validPtr)
        } else {
            self.errorMessage = "Failed to create Session: \(console.host)"
        }
    }

    private func handleRumble(left: UInt8, right: UInt8) {
        guard rumbleEnabled else { return }
        let intensity = max(Float(left), Float(right)) / 255.0
        guard intensity > 0.05 else { return }

        let now = Date().timeIntervalSince1970
        guard now - lastRumbleTime > 0.08 else { return }
        lastRumbleTime = now

        // Rung động cơ iPhone (Use phone vibration motor for rumble)
        let style: UIImpactFeedbackGenerator.FeedbackStyle = intensity > 0.6 ? .heavy : (intensity > 0.3 ? .medium : .light)
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.impactOccurred(intensity: CGFloat(intensity))
    }

    func updateController(
        buttons: UInt32,
        l2: UInt8,
        r2: UInt8,
        leftX: Int16,
        leftY: Int16,
        rightX: Int16,
        rightY: Int16,
        touchActive: Bool = false,
        touchX: UInt16 = 0,
        touchY: UInt16 = 0
    ) {
        guard let ptr = sessionPtr else { return }
        chiaki_shim_session_set_controller(
            ptr,
            buttons,
            l2,
            r2,
            leftX,
            leftY,
            rightX,
            rightY,
            touchActive,
            touchX,
            touchY
        )
    }

    func stop() {
        if let ptr = sessionPtr {
            chiaki_shim_session_stop(ptr)
            chiaki_shim_session_destroy(ptr)
            sessionPtr = nil
        }
        audioOutput.stop()
        isConnected = false
    }
}
