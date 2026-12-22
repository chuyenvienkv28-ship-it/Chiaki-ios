import Foundation
import AVFoundation

/// Phát PCM 16-bit stereo 48 kHz do libchiaki giải mã (Opus -> int16 xen kẽ).
///
/// AVAudioEngine KHÔNG cho nối AVAudioPlayerNode vào mainMixerNode bằng định dạng Int16 xen kẽ
/// (ném NSException "setFormat ... error -10868" = kAudioUnitErr_FormatNotSupported và app văng).
/// Vì vậy engine chạy bằng Float32 không xen kẽ (định dạng chuẩn của mixer) và ta tự đổi Int16 -> Float32.
final class AudioOutput {
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let format: AVAudioFormat      // Float32, không xen kẽ, 48 kHz, 2 kênh
    private let lock = NSLock()
    private var isConfigured = false

    init() {
        // Chỉ tạo định dạng ở đây. Việc attach/connect để lúc start(), vì StreamView.init
        // có thể được SwiftUI gọi lại nhiều lần khi tính body và không nên đụng tới engine.
        self.format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 48000,
            channels: 2,
            interleaved: false
        )!
    }

    private func configureIfNeeded() {
        lock.lock()
        defer { lock.unlock() }
        guard !isConfigured else { return }
        engine.attach(playerNode)
        engine.connect(playerNode, to: engine.mainMixerNode, format: format)
        isConfigured = true
    }

    private var configured: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isConfigured
    }

    func start() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            configureIfNeeded()
            if !engine.isRunning {
                engine.prepare()
                try engine.start()
            }
            if !playerNode.isPlaying {
                playerNode.play()
            }
        } catch {
            print("AudioOutput start error: \(error)")
        }
    }

    /// `samplesCount` là số mẫu MỖI KÊNH; `buffer` chứa 2 * samplesCount giá trị Int16 xen kẽ (L, R, L, R...).
    func enqueueSamples(buffer: UnsafePointer<Int16>, samplesCount: Int) {
        guard samplesCount > 0, configured, engine.isRunning else { return }

        let frameCount = AVAudioFrameCount(samplesCount)
        guard let pcmBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let channels = pcmBuffer.floatChannelData else { return }
        pcmBuffer.frameLength = frameCount

        let left = channels[0]
        let right = channels[1]
        let scale: Float = 1.0 / 32768.0
        for i in 0..<samplesCount {
            left[i] = Float(buffer[2 * i]) * scale
            right[i] = Float(buffer[2 * i + 1]) * scale
        }

        playerNode.scheduleBuffer(pcmBuffer, completionHandler: nil)
    }

    func stop() {
        guard configured else { return }
        playerNode.stop()
        engine.stop()
    }
}
