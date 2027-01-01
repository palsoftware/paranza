// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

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

/// The names are those of scrcpy
enum VideoCodec: String {
    case h264, h265

    /// H.265 at 6 looks like H.264 at 8, with less to send over the Wi-Fi
    var bitRate: Int { self == .h265 ? 6_000_000 : 8_000_000 }

    func unitType(_ firstByte: UInt8) -> UInt8 { self == .h265 ? firstByte >> 1 & 0x3f : firstByte & 0x1f }

    /// The units with the configuration, in the order which macOS wants: (VPS), SPS, PPS
    var configuration: [UInt8] { self == .h265 ? [32, 33, 34] : [7, 8] }

    /// H.265 only with a hardware encoder: one in software could not follow the screen.
    /// media: the list of the codecs, from "dumpsys media.player". Without a clear answer, H.264.
    static func best(media: String) -> VideoCodec {
        let types = media.components(separatedBy: "Media type '").filter { $0.hasPrefix("video/hevc'") }
        let encoders = types.flatMap { $0.components(separatedBy: "Encoder \"").dropFirst() }
        return encoders.contains { $0.contains("hw-accelerated: 1") } ? .h265 : .h264
    }
}

/// Converts the packets sent by Android (Annex B) to sample buffers for macOS (AVCC, HVCC)
struct VideoConverter {
    let codec: VideoCodec
    private var configuration: [UInt8: [UInt8]] = [:] // by unit type
    private var format: CMVideoFormatDescription?

    init(_ codec: VideoCodec) { self.codec = codec }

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
            let type = codec.unitType(unit.first!)
            if codec.configuration.contains(type) {
                guard configuration[type].map({ $0.elementsEqual(unit) }) != true else { continue }
                configuration[type] = Array(unit)
                format = nil
            } else {
                withUnsafeBytes(of: UInt32(unit.count).bigEndian) { avcc.append(contentsOf: $0) }
                avcc.append(contentsOf: unit)
            }
        }
        guard !avcc.isEmpty else { return nil }
        if format == nil { format = makeFormat() }
        guard let format else { return nil }
        return makeSampleBuffer(avcc, format, time())
    }

    private func makeFormat() -> CMVideoFormatDescription? {
        let sets = codec.configuration.compactMap { configuration[$0] }
        guard sets.count == codec.configuration.count else { return nil }
        var format: CMVideoFormatDescription?
        Array(sets.joined()).withUnsafeBufferPointer { bytes in
            var next = bytes.baseAddress!
            let pointers = sets.map { set in
                defer { next += set.count }
                return next
            }
            if codec == .h265 {
                CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                    allocator: nil, parameterSetCount: sets.count, parameterSetPointers: pointers,
                    parameterSetSizes: sets.map(\.count), nalUnitHeaderLength: 4, extensions: nil,
                    formatDescriptionOut: &format)
            } else {
                CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: nil, parameterSetCount: sets.count, parameterSetPointers: pointers,
                    parameterSetSizes: sets.map(\.count), nalUnitHeaderLength: 4, formatDescriptionOut: &format)
            }
        }
        return format
    }
}

/// One frame, or one packet of sound
func makeSampleBuffer(
    _ bytes: [UInt8], _ format: CMFormatDescription, _ time: CMTime, duration: CMTime = .invalid
) -> CMSampleBuffer? {
    var block: CMBlockBuffer?
    guard CMBlockBufferCreateWithMemoryBlock(
        allocator: nil, memoryBlock: nil, blockLength: bytes.count, blockAllocator: nil,
        customBlockSource: nil, offsetToData: 0, dataLength: bytes.count,
        flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == noErr,
        let block,
        CMBlockBufferReplaceDataBytes(
            with: bytes, blockBuffer: block, offsetIntoDestination: 0,
            dataLength: bytes.count) == noErr
    else { return nil }

    var sample: CMSampleBuffer?
    var size = bytes.count
    var timing = CMSampleTimingInfo(duration: duration, presentationTimeStamp: time, decodeTimeStamp: .invalid)
    guard CMSampleBufferCreateReady(
        allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1,
        sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1,
        sampleSizeArray: &size, sampleBufferOut: &sample) == noErr
    else { return nil }

    return sample
}
