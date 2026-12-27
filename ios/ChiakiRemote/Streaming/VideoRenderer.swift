import Foundation
import AVFoundation
import VideoToolbox
import SwiftUI

final class VideoRenderer: ObservableObject {
    let displayLayer = AVSampleBufferDisplayLayer()

    // Trạng thái giải mã: reset() chạy trên main, decodeFrame() chạy trên luồng của libchiaki -> dùng khóa.
    private let lock = NSLock()
    private var formatDescription: CMVideoFormatDescription?
    private var isHEVC = false
    private var lastParamSets: [Data] = []   // VPS/SPS/PPS gần nhất, chỉ tạo lại format khi chúng đổi

    /// Gọi trước mỗi phiên: chọn codec và bỏ format cũ.
    func reset(isHEVC: Bool) {
        lock.lock()
        self.isHEVC = isHEVC
        formatDescription = nil
        lastParamSets = []
        lock.unlock()
    }

    init() {
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = UIColor.black.cgColor
    }

    /// Nhận một frame H.264/H.265 dạng Annex B (start code). Trả về false nếu chưa giải mã được
    /// (vd. chưa có tham số SPS/PPS) để libchiaki yêu cầu keyframe mới thay vì để hình đứng.
    /// Đọc thẳng từ bộ đệm của libchiaki, không sao chép sang Data/Array (giảm cấp phát mỗi frame).
    @discardableResult
    func decodeFrame(buffer: UnsafeBufferPointer<UInt8>) -> Bool {
        guard let base = buffer.baseAddress, buffer.count > 4 else { return false }
        let total = buffer.count

        lock.lock()
        let hevc = isHEVC
        lock.unlock()

        var paramSets: [UInt8: Data] = [:]      // theo NAL type
        var slices: [(start: Int, length: Int)] = []
        slices.reserveCapacity(4)
        var isKeyFrame = false

        var cur = findStartCode(base, total, 0)
        while let sc = cur {
            let nstart = sc.pos + sc.len
            let next = findStartCode(base, total, nstart)
            let nend = next?.pos ?? total
            cur = next
            guard nend > nstart else { continue }

            // Codec biết trước (PS5 = H.265, PS4 = H.264): không đoán theo byte đầu của NAL.
            let header = base[nstart]
            if hevc {
                let t = (header >> 1) & 0x3F
                switch t {
                case 32, 33, 34:
                    paramSets[t] = Data(bytes: base + nstart, count: nend - nstart)
                case 0...31:
                    if (16...21).contains(t) { isKeyFrame = true }
                    slices.append((nstart, nend - nstart))
                default:
                    break                         // AUD, SEI, ... bỏ qua
                }
            } else {
                let t = header & 0x1F
                switch t {
                case 7, 8:
                    paramSets[t] = Data(bytes: base + nstart, count: nend - nstart)
                case 1...5:
                    if t == 5 { isKeyFrame = true }
                    slices.append((nstart, nend - nstart))
                default:
                    break
                }
            }
        }

        // Chỉ tạo lại format khi tham số thật sự đổi (tạo lại liên tục làm bộ giải mã khởi động lại và khựng hình)
        var newSets: [Data]? = nil
        if hevc {
            if let v = paramSets[32], let sp = paramSets[33], let pp = paramSets[34] { newSets = [v, sp, pp] }
        } else if let sp = paramSets[7], let pp = paramSets[8] {
            newSets = [sp, pp]
        }
        if let sets = newSets {
            lock.lock()
            if sets != lastParamSets || formatDescription == nil {
                if let desc = makeFormatDescription(paramSets: sets, hevc: hevc) {
                    formatDescription = desc
                    lastParamSets = sets
                }
            }
            lock.unlock()
        }

        lock.lock()
        let formatDesc = formatDescription
        lock.unlock()

        guard !slices.isEmpty else { return true }          // frame chỉ chứa tham số
        guard let fmt = formatDesc else { return false }
        return enqueue(base: base, slices: slices, formatDescription: fmt, isKeyFrame: isKeyFrame)
    }

    /// Tìm start code 00 00 01 (hoặc 00 00 00 01). Bỏ qua 3 byte một lần khi byte thứ 3 > 1 để quét nhanh.
    @inline(__always)
    private func findStartCode(_ p: UnsafePointer<UInt8>, _ total: Int, _ from: Int) -> (pos: Int, len: Int)? {
        var i = from
        while i + 2 < total {
            let b2 = p[i + 2]
            if b2 > 1 { i += 3; continue }
            if p[i] == 0 && p[i + 1] == 0 && b2 == 1 {
                if i > from && p[i - 1] == 0 { return (i - 1, 4) }
                return (i, 3)
            }
            i += 1
        }
        return nil
    }

    private func makeFormatDescription(paramSets: [Data], hevc: Bool) -> CMVideoFormatDescription? {
        let copies = paramSets.map { d -> UnsafeMutablePointer<UInt8> in
            let p = UnsafeMutablePointer<UInt8>.allocate(capacity: max(1, d.count))
            d.copyBytes(to: p, count: d.count)
            return p
        }
        defer { copies.forEach { $0.deallocate() } }
        let pointers: [UnsafePointer<UInt8>] = copies.map { UnsafePointer($0) }
        let sizes: [Int] = paramSets.map { $0.count }

        var desc: CMFormatDescription?
        let status: OSStatus
        if hevc {
            status = CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                allocator: kCFAllocatorDefault,
                parameterSetCount: pointers.count,
                parameterSetPointers: pointers,
                parameterSetSizes: sizes,
                nalUnitHeaderLength: 4,
                extensions: nil,
                formatDescriptionOut: &desc
            )
        } else {
            status = CMVideoFormatDescriptionCreateFromH264ParameterSets(
                allocator: kCFAllocatorDefault,
                parameterSetCount: pointers.count,
                parameterSetPointers: pointers,
                parameterSetSizes: sizes,
                nalUnitHeaderLength: 4,
                formatDescriptionOut: &desc
            )
        }
        return status == noErr ? desc : nil
    }

    private func enqueue(base: UnsafePointer<UInt8>,
                         slices: [(start: Int, length: Int)],
                         formatDescription: CMVideoFormatDescription,
                         isKeyFrame: Bool) -> Bool {
        // Ghép AVCC (độ dài 4 byte + NAL) thẳng vào một vùng nhớ rồi giao cho CMBlockBuffer: chỉ sao chép một lần.
        let total = slices.reduce(0) { $0 + 4 + $1.length }
        guard let mem = malloc(total) else { return false }
        let dst = mem.assumingMemoryBound(to: UInt8.self)
        var offset = 0
        for sl in slices {
            let len = UInt32(sl.length).bigEndian
            withUnsafeBytes(of: len) { raw in
                memcpy(dst + offset, raw.baseAddress!, 4)
            }
            offset += 4
            memcpy(dst + offset, base + sl.start, sl.length)
            offset += sl.length
        }

        var blockBuffer: CMBlockBuffer?
        let bbStatus = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: mem,
            blockLength: total,
            blockAllocator: kCFAllocatorMalloc,     // CMBlockBuffer sẽ free() vùng nhớ này
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: total,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard bbStatus == kCMBlockBufferNoErr, let buffer = blockBuffer else {
            free(mem)
            return false
        }

        var sampleBuffer: CMSampleBuffer?
        var sampleSize = total
        let sbStatus = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: buffer,
            formatDescription: formatDescription,
            sampleCount: 1,
            sampleTimingEntryCount: 0,
            sampleTimingArray: nil,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &sampleSize,
            sampleBufferOut: &sampleBuffer
        )
        guard sbStatus == noErr, let sb = sampleBuffer else { return false }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true) {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            // Hiển thị ngay, không chờ đồng hồ (độ trễ thấp)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
            // Đánh dấu frame P để bộ giải mã biết chỉ keyframe mới là điểm bắt đầu hợp lệ
            if !isKeyFrame {
                CFDictionarySetValue(
                    dict,
                    Unmanaged.passUnretained(kCMSampleAttachmentKey_NotSync).toOpaque(),
                    Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
                )
            }
        }

        // Đưa thẳng vào layer từ luồng giải mã (AVSampleBufferDisplayLayer cho phép gọi ngoài main).
        // Trước đây dùng DispatchQueue.main.async nên mỗi frame phải chờ luồng giao diện -> khựng khi đang thao tác.
        if displayLayer.status == .failed {
            displayLayer.flush()
        }
        displayLayer.enqueue(sb)
        return true
    }
}

struct VideoLayerView: UIViewRepresentable {
    let layer: AVSampleBufferDisplayLayer

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.videoLayer = layer
        view.layer.addSublayer(layer)
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        layer.frame = uiView.bounds
    }

    final class PlayerContainerView: UIView {
        weak var videoLayer: AVSampleBufferDisplayLayer?
        override func layoutSubviews() {
            super.layoutSubviews()
            videoLayer?.frame = bounds
        }
    }
}
