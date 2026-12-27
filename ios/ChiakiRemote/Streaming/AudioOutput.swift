import Foundation
import AVFoundation

/// Phát PCM 16-bit stereo 48 kHz do libchiaki giải mã (Opus -> int16 xen kẽ).
///
/// - AVAudioEngine không cho nối AVAudioPlayerNode vào mainMixerNode bằng Int16 xen kẽ
///   (NSException -10868). Engine chạy Float32 không xen kẽ và ta tự đổi Int16 -> Float32.
/// - Độ trễ: AVAudioPlayerNode xếp hàng mọi buffer được đưa vào mà không giới hạn, nên nếu PS gửi dồn
///   một loạt âm thanh lúc bắt đầu hoặc đồng hồ hai bên lệch nhau thì hàng đợi phình ra và tiếng trễ
///   hơn hình vài giây. Ta theo dõi số mẫu đang chờ phát và bỏ bớt khi vượt ngưỡng để độ trễ luôn nhỏ.
final class AudioOutput {
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let format: AVAudioFormat      // Float32, không xen kẽ, 48 kHz, 2 kênh
    private let sampleRate: Double = 48000

    private let lock = NSLock()
    private var isConfigured = false
    private var queuedFrames = 0           // số mẫu (mỗi kênh) đang chờ phát
    private var dropping = false           // đang bỏ bớt âm thanh vì hàng đợi quá dài
    private var generation = 0             // đổi mỗi lần reset để bỏ qua callback cũ
    private var configObserver: NSObjectProtocol?

    // Ngưỡng độ trễ cho phép: vượt 150 ms thì bỏ bớt cho tới khi còn 50 ms.
    private var highWater: Int { Int(sampleRate * 0.150) }
    private var lowWater: Int { Int(sampleRate * 0.050) }

    init() {
        self.format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 48000,
            channels: 2,
            interleaved: false
        )!
    }

    deinit {
        if let o = configObserver { NotificationCenter.default.removeObserver(o) }
    }

    private func configureIfNeeded() {
        lock.lock()
        defer { lock.unlock() }
        guard !isConfigured else { return }
        engine.attach(playerNode)
        engine.connect(playerNode, to: engine.mainMixerNode, format: format)
        isConfigured = true

        // Đổi tai nghe/Bluetooth hoặc bị ngắt âm thanh -> engine dừng; tự khởi động lại
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            self?.restartAfterConfigurationChange()
        }
    }

    private var configured: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isConfigured
    }

    private func resetQueue() {
        lock.lock()
        generation += 1
        queuedFrames = 0
        dropping = false
        lock.unlock()
    }

    func start() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            // Bộ đệm phần cứng nhỏ để giảm trễ (hệ thống có thể làm tròn lên)
            try? session.setPreferredSampleRate(sampleRate)
            try? session.setPreferredIOBufferDuration(0.005)
            try session.setActive(true)
            configureIfNeeded()
            resetQueue()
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

    private func restartAfterConfigurationChange() {
        resetQueue()
        do {
            if !engine.isRunning {
                try engine.start()
            }
            playerNode.play()
        } catch {
            print("AudioOutput restart error: \(error)")
        }
    }

    /// `samplesCount` là số mẫu MỖI KÊNH; `buffer` chứa 2 * samplesCount giá trị Int16 xen kẽ (L, R, L, R...).
    func enqueueSamples(buffer: UnsafePointer<Int16>, samplesCount: Int) {
        guard samplesCount > 0, engine.isRunning, playerNode.isPlaying else { return }

        lock.lock()
        guard isConfigured else { lock.unlock(); return }
        if dropping {
            if queuedFrames <= lowWater {
                dropping = false
            } else {
                lock.unlock()
                return                      // bỏ bớt để kéo độ trễ về mức thấp
            }
        } else if queuedFrames >= highWater {
            dropping = true
            lock.unlock()
            return
        }
        queuedFrames += samplesCount
        let gen = generation
        lock.unlock()

        let frameCount = AVAudioFrameCount(samplesCount)
        guard let pcmBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let channels = pcmBuffer.floatChannelData else {
            lock.lock()
            if generation == gen { queuedFrames = max(0, queuedFrames - samplesCount) }
            lock.unlock()
            return
        }
        pcmBuffer.frameLength = frameCount

        let left = channels[0]
        let right = channels[1]
        let scale: Float = 1.0 / 32768.0
        for i in 0..<samplesCount {
            left[i] = Float(buffer[2 * i]) * scale
            right[i] = Float(buffer[2 * i + 1]) * scale
        }

        // Tính là "đã xong" khi thực sự phát xong, để số mẫu chờ phản ánh đúng độ trễ
        playerNode.scheduleBuffer(pcmBuffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            guard let self = self else { return }
            self.lock.lock()
            if self.generation == gen {
                self.queuedFrames = max(0, self.queuedFrames - samplesCount)
            }
            self.lock.unlock()
        }
    }

    func stop() {
        guard configured else { return }
        resetQueue()
        playerNode.stop()
        engine.stop()
    }
}
