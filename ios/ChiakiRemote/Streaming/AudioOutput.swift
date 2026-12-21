import Foundation
import AVFoundation

final class AudioOutput {
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let format: AVAudioFormat

    init() {
        // Chuẩn PCM 48kHz, Stereo 16-bit signed integer của Chiaki
        self.format = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 48000,
            channels: 2,
            interleaved: true
        )!
        engine.attach(playerNode)
        engine.connect(playerNode, to: engine.mainMixerNode, format: format)
    }

    func start() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            if !engine.isRunning {
                try engine.start()
            }
            if !playerNode.isPlaying {
                playerNode.play()
            }
        } catch {
            print("AudioOutput start error: \(error)")
        }
    }

    func enqueueSamples(buffer: UnsafePointer<Int16>, samplesCount: Int) {
        let frameCount = AVAudioFrameCount(samplesCount)
        guard let pcmBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else { return }
        pcmBuffer.frameLength = frameCount

        if let dst = pcmBuffer.int16ChannelData?[0] {
            let totalInt16Count = samplesCount * 2 // Stereo (Left + Right)
            dst.update(from: buffer, count: totalInt16Count)
        }

        playerNode.scheduleBuffer(pcmBuffer, completionHandler: nil)
    }

    func stop() {
        playerNode.stop()
        engine.stop()
    }
}
