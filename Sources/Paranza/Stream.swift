import CoreMedia
import Foundation

/// The 12-byte header preceding each packet (see app/src/demuxer.c in scrcpy 5.2)
enum PacketHeader: Equatable {
    /// New video size (first packet, then on every rotation)
    case session(width: Int, height: Int)
    /// captured: seconds, on the clock of the phone
    case media(size: Int, captured: Double)

    static let length = 12
    private static let maxPacketSize = 64 * 1024 * 1024

    init?(_ bytes: [UInt8]) {
        guard bytes.count == Self.length else { return nil }
        func int(at i: Int) -> Int { bytes[i..<i + 4].reduce(0) { $0 << 8 | Int($1) } }
        if bytes[0] & 0x80 != 0 {
            let (width, height) = (int(at: 4), int(at: 8))
            guard 1...16384 ~= width, 1...16384 ~= height else { return nil }
            self = .session(width: width, height: height)
        } else {
            let size = int(at: 8)
            guard 1...Self.maxPacketSize ~= size else { return nil }
            // The first three bits are flags
            let microseconds = (int(at: 0) & 0x1fff_ffff) << 32 | int(at: 4)
            self = .media(size: size, captured: Double(microseconds) / 1_000_000)
        }
    }
}

/// Converts the H.264 packets sent by Android (Annex B) to sample buffers for macOS (AVCC)
struct H264Converter {
    private var sps: [UInt8] = []
    private var pps: [UInt8] = []
    private var format: CMVideoFormatDescription?

    /// Split on 00 00 01 start codes, also dropping the zeros before them
    static func nalUnits(_ data: [UInt8]) -> [ArraySlice<UInt8>] {
        var units: [ArraySlice<UInt8>] = []
        var start: Int?
        func close(at end: Int) {
            guard let start else { return }
            var end = end
            while end > start, data[end - 1] == 0 { end -= 1 }
            if end > start { units.append(data[start..<end]) }
        }
        var i = 0
        while i + 2 < data.count {
            if data[i + 2] > 1 {
                i += 3
            } else if data[i] == 0, data[i + 1] == 0, data[i + 2] == 1 {
                close(at: i)
                i += 3
                start = i
            } else {
                i += 1
            }
        }
        close(at: data.count)
        return units
    }

    /// Returns nil for packets without any picture (the codec configuration)
    mutating func sampleBuffer(from packet: [UInt8], showAt time: () -> CMTime) -> CMSampleBuffer? {
        var avcc: [UInt8] = []
        avcc.reserveCapacity(packet.count + 16)
        for unit in Self.nalUnits(packet) {
            switch unit.first! & 0x1f {
            case 7: update(\.sps, unit)
            case 8: update(\.pps, unit)
            default:
                withUnsafeBytes(of: UInt32(unit.count).bigEndian) { avcc.append(contentsOf: $0) }
                avcc.append(contentsOf: unit)
            }
        }
        guard !avcc.isEmpty else { return nil }
        if format == nil { format = makeFormat() }
        guard let format else { return nil }
        return makeSampleBuffer(avcc, format, time())
    }

    private mutating func update(_ set: WritableKeyPath<Self, [UInt8]>, _ unit: ArraySlice<UInt8>) {
        guard !self[keyPath: set].elementsEqual(unit) else { return }
        self[keyPath: set] = Array(unit)
        format = nil
    }

    private func makeFormat() -> CMVideoFormatDescription? {
        guard !sps.isEmpty, !pps.isEmpty else { return nil }
        var format: CMVideoFormatDescription?
        sps.withUnsafeBufferPointer { sps in
            pps.withUnsafeBufferPointer { pps in
                _ = CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: nil, parameterSetCount: 2,
                    parameterSetPointers: [sps.baseAddress!, pps.baseAddress!],
                    parameterSetSizes: [sps.count, pps.count],
                    nalUnitHeaderLength: 4, formatDescriptionOut: &format)
            }
        }
        return format
    }

    private func makeSampleBuffer(_ avcc: [UInt8], _ format: CMVideoFormatDescription, _ time: CMTime) -> CMSampleBuffer? {
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: avcc.count, blockAllocator: nil,
            customBlockSource: nil, offsetToData: 0, dataLength: avcc.count,
            flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == noErr,
            let block,
            CMBlockBufferReplaceDataBytes(
                with: avcc, blockBuffer: block, offsetIntoDestination: 0,
                dataLength: avcc.count) == noErr
        else { return nil }

        var sample: CMSampleBuffer?
        var size = avcc.count
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: time, decodeTimeStamp: .invalid)
        guard CMSampleBufferCreateReady(
            allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1,
            sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1,
            sampleSizeArray: &size, sampleBufferOut: &sample) == noErr
        else { return nil }

        return sample
    }
}
