import CoreMedia
import Foundation
import VideoToolbox

/// Decodes the desktop stream's H.264 pictures with the system's decoder (desktop.md DESK-5). It is set up from the first keyframe's
/// parameter sets, as the web client configures its decoder once.
final class DesktopDecoder: @unchecked Sendable {
    /// A decoded picture and the timestamp of the frame it came from; called on the main queue.
    private let onPicture: @MainActor (CVPixelBuffer, UInt64) -> Void
    private let onError: @MainActor (String) -> Void
    private var session: VTDecompressionSession?
    private var format: CMVideoFormatDescription?

    init(onPicture: @escaping @MainActor (CVPixelBuffer, UInt64) -> Void, onError: @escaping @MainActor (String) -> Void) {
        self.onPicture = onPicture
        self.onError = onError
    }

    deinit { invalidate() }

    func invalidate() {
        if let session { VTDecompressionSessionInvalidate(session) }
        session = nil
        format = nil
    }

    func decode(_ frame: DesktopFrame) throws {
        let picture = try H264Picture(annexB: frame.picture)
        if session == nil { try configure(from: picture) }
        guard let format, let session else { throw DesktopError("Desktop decoder is not configured") }
        let data = picture.lengthPrefixed
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: data.count, blockAllocator: nil, customBlockSource: nil,
                                                 offsetToData: 0, dataLength: data.count, flags: 0, blockBufferOut: &block) == noErr, let block,
              data.withUnsafeBytes({ CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: data.count) }) == noErr
        else { throw DesktopError("Desktop frame could not be prepared for decoding") }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMTime(value: Int64(frame.timestamp), timescale: 1_000_000), decodeTimeStamp: .invalid)
        var size = data.count
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 1,
                                        sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample) == noErr, let sample
        else { throw DesktopError("Desktop frame could not be prepared for decoding") }
        let status = VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [._EnableAsynchronousDecompression], infoFlagsOut: nil) { [onPicture, onError] status, _, image, time, _ in
            let stamp = UInt64(max(0, time.value))
            Task { @MainActor in
                guard status == noErr, let image else { return onError("Desktop frame did not decode (status \(status))") }
                onPicture(image, stamp)
            }
        }
        guard status == noErr else { throw DesktopError("Desktop decoder refused a frame (status \(status))") }
    }

    private func configure(from picture: H264Picture) throws {
        let (sps, pps) = try picture.parameterSets()
        var description: CMVideoFormatDescription?
        let made: OSStatus = sps.withUnsafeBytes { spsBytes in
            pps.withUnsafeBytes { ppsBytes in
                let pointers = [spsBytes.bindMemory(to: UInt8.self).baseAddress!, ppsBytes.bindMemory(to: UInt8.self).baseAddress!]
                return CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: nil, parameterSetCount: 2, parameterSetPointers: pointers,
                                                                          parameterSetSizes: [sps.count, pps.count], nalUnitHeaderLength: 4, formatDescriptionOut: &description)
            }
        }
        guard made == noErr, let description else { throw DesktopError("Desktop stream has an unreadable H.264 configuration") }
        // IOSurface-backed BGRA pictures go straight onto a layer.
        let attributes: [CFString: Any] = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA, kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]]
        var created: VTDecompressionSession?
        let status = VTDecompressionSessionCreate(allocator: nil, formatDescription: description, decoderSpecification: nil, imageBufferAttributes: attributes as CFDictionary,
                                                  outputCallback: nil, decompressionSessionOut: &created)
        guard status == noErr, let created else { throw DesktopError("Desktop decoder could not start (status \(status))") }
        VTSessionSetProperty(created, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        session = created
        format = description
    }
}
