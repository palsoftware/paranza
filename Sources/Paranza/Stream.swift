import CoreMedia
import Foundation

/// The 12-byte header preceding each packet (see app/src/demuxer.c in scrcpy 5.2)
enum PacketHeader: Equatable {
    /// New video size (first packet, then on every rotation)
    case session(width: Int, height: Int)
    case media(size: Int)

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
            self = .media(size: size)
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
    mutating func sampleBuffer(from packet: [UInt8]) -> CMSampleBuffer? {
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
        return makeSampleBuffer(avcc, format)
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

    private func makeSampleBuffer(_ avcc: [UInt8], _ format: CMVideoFormatDescription) -> CMSampleBuffer? {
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
        guard CMSampleBufferCreateReady(
            allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1,
            sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 1,
            sampleSizeArray: &size, sampleBufferOut: &sample) == noErr, let sample
        else { return nil }

        // Mirroring: show each frame as soon as it is decoded, ignoring timestamps
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true)!
        let first = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
        CFDictionarySetValue(
            first, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
            Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        return sample
    }
}

func selfTest() {
    precondition(PacketHeader([0x80, 0, 0, 0, 0, 0, 4, 0xc4, 0, 0, 0xa, 0x98]) == .session(width: 1220, height: 2712))
    precondition(PacketHeader([0x20, 0, 0, 0, 0, 0, 0, 9, 0, 0, 1, 2]) == .media(size: 258))
    precondition(PacketHeader([0, 0, 0, 0, 0, 0, 0, 9, 0, 0, 0, 0]) == nil)
    precondition(PacketHeader([0, 0, 0, 0, 0, 0, 0, 9, 0xff, 0, 0, 0]) == nil)
    precondition(PacketHeader([0x80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 9]) == nil)

    let units = H264Converter.nalUnits([0, 0, 0, 1, 0x67, 1, 0, 0, 0, 1, 0x68, 2, 0, 0, 1, 0x65, 0, 0, 3, 1])
    precondition(units.map(Array.init) == [[0x67, 1], [0x68, 2], [0x65, 0, 0, 3, 1]])
    precondition(H264Converter.nalUnits([]).isEmpty)
    precondition(H264Converter.nalUnits([0, 0, 1]).isEmpty)
    var converter = H264Converter()
    precondition(converter.sampleBuffer(from: [0, 0, 1, 0x65, 1]) == nil, "no picture before the configuration")

    // Expected bytes from app/tests/test_control_msg_serialize.c in scrcpy
    func check(_ message: ControlMessage, _ expected: [UInt8]) {
        precondition(message.bytes == expected, "\(message)")
    }
    let size = VideoSize(width: 1080, height: 1920)
    check(.key(.up, code: 66, meta: 0x41), [0, 1, 0, 0, 0, 0x42, 0, 0, 0, 0, 0, 0, 0, 0x41])
    check(.text("hi"), [1, 0, 0, 0, 2, 0x68, 0x69])
    check(.touch(.down, VideoPoint(x: 100, y: 200), size), [
        2, 0, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xfe, 0, 0, 0, 0x64, 0, 0, 0, 0xc8,
        4, 0x38, 7, 0x80, 0xff, 0xff, 0, 0, 0, 0, 0, 0, 0, 0,
    ])
    check(.scroll(VideoPoint(x: 260, y: 1026), size, horizontal: 16, vertical: -99), [
        3, 0, 0, 1, 4, 0, 0, 4, 2, 4, 0x38, 7, 0x80, 0x7f, 0xff, 0x80, 0, 0, 0, 0, 0,
    ])
    check(.backOrScreenOn(.up), [4, 1])

    precondition(Phone.isAwake(log: "0\n1\n0\n") == false && Phone.isAwake(log: "0\n1\n") == true)
    precondition(Phone.isAwake(log: "--------- beginning of events\n") == nil)
    precondition(Phone.isAwake(log: "false\n") == false && Phone.isAwake(log: "false\n0\n1\n") == true)
    precondition(MascotLayer.frames.count == 20)
    check(.paste("ab"), [9, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 2, 0x61, 0x62])

    func isPasted(_ text: String) -> Bool {
        if case .paste = ControlMessage.typing(text).first { return true }
        return false
    }
    precondition(!isPasted("Café, naïve, señor!") && !isPasted("e\u{300}"))
    precondition(isPasted("€") && isPasted("👍") && isPasted("ç") && isPasted(String(repeating: "a", count: 301)))

    let screen = NSRect(x: 0, y: 0, width: 1728, height: 1079)
    let (portrait, landscape) = (NSSize(width: 1220, height: 2712), NSSize(width: 2712, height: 1220))
    let first = windowFrame(for: portrait, current: nil, in: screen)
    precondition(first.height == 971 && abs(first.midX - screen.midX) <= 1, "first time: large and centered")
    let moved = NSRect(x: -50, y: 20, width: 360, height: 800)
    precondition(windowFrame(for: portrait, current: moved, in: screen) == moved, "stays where it was left")
    let turned = windowFrame(for: landscape, current: first, in: screen)
    precondition(turned.width == 971 && turned.height == 437 && abs(turned.midY - first.midY) <= 1, "rotation")
    precondition(windowFrame(for: portrait, current: turned, in: screen).size == first.size, "and back")
    precondition(screen.contains(windowFrame(for: landscape, current: moved, in: screen)), "never turned out of the screen")
    print("Self-test OK")
}
