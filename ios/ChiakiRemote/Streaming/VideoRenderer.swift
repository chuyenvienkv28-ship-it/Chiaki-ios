import Foundation
import AVFoundation
import VideoToolbox
import SwiftUI

final class VideoRenderer: ObservableObject {
    let displayLayer = AVSampleBufferDisplayLayer()
    private var formatDescription: CMVideoFormatDescription?
    private var isHEVC = false

    /// Gọi trước mỗi phiên: chọn codec và bỏ format cũ.
    func reset(isHEVC: Bool) {
        self.isHEVC = isHEVC
        formatDescription = nil
    }

    init() {
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = UIColor.black.cgColor
    }

    func decodeFrame(data: Data) {
        var offset = 0
        let bytes = [UInt8](data)
        let total = bytes.count

        var vps: [UInt8]?
        var sps: [UInt8]?
        var pps: [UInt8]?
        var sliceUnits: [[UInt8]] = []

        // Tách các NAL unit theo Start Code 0x000001 hoặc 0x00000001
        while offset < total {
            guard let start = findStartCode(in: bytes, from: offset) else { break }
            let naluStart = start.end
            let nextStart = findStartCode(in: bytes, from: naluStart)?.start ?? total
            let nalu = Array(bytes[naluStart..<nextStart])
            offset = nextStart

            guard !nalu.isEmpty else { continue }

            // Codec đã biết từ trước (PS5 = H.265, PS4 = H.264). Không đoán theo byte đầu:
            // NAL type của H.265 (vd. IDR_N_LP = 20 -> byte 0x28) trùng giá trị 5 bit thấp của H.264 (8 = PPS).
            if isHEVC {
                let nalType = (nalu[0] >> 1) & 0x3F
                switch nalType {
                case 32: vps = nalu; continue
                case 33: sps = nalu; continue
                case 34: pps = nalu; continue
                case 0...31: break          // slice (VCL)
                default: continue           // AUD, SEI, ... bỏ qua
                }
            } else {
                let nalType = nalu[0] & 0x1F
                switch nalType {
                case 7: sps = nalu; continue
                case 8: pps = nalu; continue
                case 1...5: break           // slice (VCL)
                default: continue           // AUD, SEI, ... bỏ qua
                }
            }

            sliceUnits.append(nalu)
        }

        if let vps = vps, let sps = sps, let pps = pps {
            createHEVCFormatDescription(vps: vps, sps: sps, pps: pps)
        } else if let sps = sps, let pps = pps {
            createH264FormatDescription(sps: sps, pps: pps)
        }

        guard let formatDesc = formatDescription, !sliceUnits.isEmpty else { return }
        enqueueSampleBuffer(nalUnits: sliceUnits, formatDescription: formatDesc)
    }

    private func findStartCode(in bytes: [UInt8], from index: Int) -> (start: Int, end: Int)? {
        var i = index
        while i + 3 < bytes.count {
            if bytes[i] == 0 && bytes[i + 1] == 0 {
                if bytes[i + 2] == 1 {
                    return (i, i + 3)
                } else if i + 4 <= bytes.count && bytes[i + 2] == 0 && bytes[i + 3] == 1 {
                    return (i, i + 4)
                }
            }
            i += 1
        }
        return nil
    }

    private func createH264FormatDescription(sps: [UInt8], pps: [UInt8]) {
        sps.withUnsafeBufferPointer { spsPtr in
            pps.withUnsafeBufferPointer { ppsPtr in
                guard let spsBase = spsPtr.baseAddress, let ppsBase = ppsPtr.baseAddress else { return }
                let pointers: [UnsafePointer<UInt8>] = [spsBase, ppsBase]
                let sizes: [Int] = [sps.count, pps.count]
                var desc: CMFormatDescription?
                let status = pointers.withUnsafeBufferPointer { ptrBuf in
                    sizes.withUnsafeBufferPointer { sizeBuf in
                        CMVideoFormatDescriptionCreateFromH264ParameterSets(
                            allocator: kCFAllocatorDefault,
                            parameterSetCount: 2,
                            parameterSetPointers: ptrBuf.baseAddress!,
                            parameterSetSizes: sizeBuf.baseAddress!,
                            nalUnitHeaderLength: 4,
                            formatDescriptionOut: &desc
                        )
                    }
                }
                if status == noErr {
                    self.formatDescription = desc
                }
            }
        }
    }

    private func createHEVCFormatDescription(vps: [UInt8], sps: [UInt8], pps: [UInt8]) {
        vps.withUnsafeBufferPointer { vpsPtr in
            sps.withUnsafeBufferPointer { spsPtr in
                pps.withUnsafeBufferPointer { ppsPtr in
                    guard let vpsBase = vpsPtr.baseAddress,
                          let spsBase = spsPtr.baseAddress,
                          let ppsBase = ppsPtr.baseAddress else { return }
                    let pointers: [UnsafePointer<UInt8>] = [vpsBase, spsBase, ppsBase]
                    let sizes: [Int] = [vps.count, sps.count, pps.count]
                    var desc: CMFormatDescription?
                    let status = pointers.withUnsafeBufferPointer { ptrBuf in
                        sizes.withUnsafeBufferPointer { sizeBuf in
                            CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                                allocator: kCFAllocatorDefault,
                                parameterSetCount: 3,
                                parameterSetPointers: ptrBuf.baseAddress!,
                                parameterSetSizes: sizeBuf.baseAddress!,
                                nalUnitHeaderLength: 4,
                                extensions: nil,
                                formatDescriptionOut: &desc
                            )
                        }
                    }
                    if status == noErr {
                        self.formatDescription = desc
                    }
                }
            }
        }
    }

    private func enqueueSampleBuffer(nalUnits: [[UInt8]], formatDescription: CMVideoFormatDescription) {
        var avccData = Data()
        for unit in nalUnits {
            var length = UInt32(unit.count).bigEndian
            avccData.append(UnsafeBufferPointer(start: &length, count: 1))
            avccData.append(contentsOf: unit)
        }

        let dataLength = avccData.count
        var blockBuffer: CMBlockBuffer?
        let status = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: dataLength,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: dataLength,
            flags: kCMBlockBufferAssureMemoryNowFlag,
            blockBufferOut: &blockBuffer
        )

        guard status == kCMBlockBufferNoErr, let buffer = blockBuffer else { return }

        avccData.withUnsafeBytes { rawPtr in
            if let base = rawPtr.baseAddress {
                CMBlockBufferReplaceDataBytes(
                    with: base,
                    blockBuffer: buffer,
                    offsetIntoDestination: 0,
                    dataLength: dataLength
                )
            }
        }

        var sampleBuffer: CMSampleBuffer?
        var sampleSize = dataLength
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

        guard sbStatus == noErr, let sb = sampleBuffer else { return }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true) {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
        }

        DispatchQueue.main.async {
            if self.displayLayer.status == .failed {
                self.displayLayer.flush()
            }
            self.displayLayer.enqueue(sb)
        }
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
