#if os(macOS)
import AVFoundation
import CoreMedia
import MirrorCore

/// Turns scrcpy's Annex-B H.264 into CMSampleBuffers for AVSampleBufferDisplayLayer.
/// The display layer decodes through VideoToolbox (hardware where available), so we don't manage a
/// VTDecompressionSession ourselves in v1. If you later need raw CVPixelBuffers (filters, recording
/// with frames, OCR), swap this for a VTDecompressionSession using the same format description.
public final class H264SampleBufferFactory {
    private var formatDescription: CMVideoFormatDescription?

    public init() {}

    /// Call with the payload of each config packet (and with key frames that carry SPS/PPS in-band).
    /// Returns true when the format description changed (new SPS/PPS, e.g. after rotation).
    @discardableResult
    public func updateParameterSets(from annexB: [UInt8]) -> Bool {
        guard let (sps, pps) = AnnexB.parameterSets(in: annexB) else { return false }
        var newDesc: CMVideoFormatDescription?
        let status: OSStatus = sps.withUnsafeBufferPointer { spsPtr in
            pps.withUnsafeBufferPointer { ppsPtr in
                let pointers: [UnsafePointer<UInt8>] = [spsPtr.baseAddress!, ppsPtr.baseAddress!]
                let sizes: [Int] = [sps.count, pps.count]
                return CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: kCFAllocatorDefault,
                    parameterSetCount: 2,
                    parameterSetPointers: pointers,
                    parameterSetSizes: sizes,
                    nalUnitHeaderLength: 4,
                    formatDescriptionOut: &newDesc)
            }
        }
        guard status == noErr, let newDesc else { return false }
        formatDescription = newDesc
        return true
    }

    public func makeSampleBuffer(frame annexB: [UInt8], ptsMicros: UInt64) -> CMSampleBuffer? {
        guard let formatDescription else { return nil }
        let avcc = AnnexB.toAVCC(annexB)
        guard !avcc.isEmpty else { return nil }

        var blockBuffer: CMBlockBuffer?
        var status = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: avcc.count,
            blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
            offsetToData: 0, dataLength: avcc.count, flags: 0, blockBufferOut: &blockBuffer)
        guard status == kCMBlockBufferNoErr, let blockBuffer else { return nil }
        status = avcc.withUnsafeBytes {
            CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: blockBuffer,
                                          offsetIntoDestination: 0, dataLength: avcc.count)
        }
        guard status == kCMBlockBufferNoErr else { return nil }

        var timing = CMSampleTimingInfo(
            duration: .invalid,
            presentationTimeStamp: CMTime(value: CMTimeValue(ptsMicros), timescale: 1_000_000),
            decodeTimeStamp: .invalid)
        var sampleSize = avcc.count
        var sampleBuffer: CMSampleBuffer?
        status = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault, dataBuffer: blockBuffer,
            formatDescription: formatDescription,
            sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
            sampleSizeEntryCount: 1, sampleSizeArray: &sampleSize,
            sampleBufferOut: &sampleBuffer)
        guard status == noErr, let sampleBuffer else { return nil }

        // Live mirroring: show each frame as soon as it is decoded instead of honouring timestamps.
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dict,
                                 Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return sampleBuffer
    }
}
#endif
