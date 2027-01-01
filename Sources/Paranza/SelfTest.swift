// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import AppKit
import CoreMedia

func selfTest() {
    precondition(PacketHeader([0x80, 0, 0, 0, 0, 0, 4, 0xc4, 0, 0, 0xa, 0x98]) == .session(width: 1220, height: 2712))
    precondition(PacketHeader([0x20, 0, 0, 0, 0, 0, 0, 9, 0, 0, 1, 2]) == .media(size: 258, captured: 0.000_009))
    precondition(PacketHeader([0, 0, 0, 0, 0, 0, 0, 9, 0, 0, 0, 0]) == nil)
    precondition(PacketHeader([0, 0, 0, 0, 0, 0, 0, 9, 0xff, 0, 0, 0]) == nil)
    precondition(PacketHeader([0x80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 9]) == nil)

    let units = VideoConverter.nalUnits([0, 0, 0, 1, 0x67, 1, 0, 0, 0, 1, 0x68, 2, 0, 0, 1, 0x65, 0, 0, 3, 1])
    precondition(units.map(Array.init) == [[0x67, 1], [0x68, 2], [0x65, 0, 0, 3, 1]])
    precondition(VideoConverter.nalUnits([]).isEmpty)
    precondition(VideoConverter.nalUnits([0, 0, 1]).isEmpty)
    var converter = VideoConverter(.h264)
    precondition(converter.sampleBuffer(from: [0, 0, 1, 0x65, 1], showAt: { .zero }) == nil, "no picture before the configuration")

    // The start of a real H.265 stream, then a picture
    var hevc = VideoConverter(.h265)
    let configuration: [[UInt8]] = [
        [64, 1, 12, 1, 255, 255, 1, 96, 0, 0, 3, 0, 176, 0, 0, 3, 0, 0, 3, 0, 123, 172, 9],
        [66, 1, 1, 1, 96, 0, 0, 3, 0, 176, 0, 0, 3, 0, 0, 3, 0, 123, 160, 6, 194, 0, 120, 29, 121, 107, 185, 50, 75, 169, 168, 40, 48, 40, 23, 104, 80, 148],
        [68, 1, 192, 227, 15, 3, 176, 132],
    ]
    precondition(hevc.sampleBuffer(from: configuration.flatMap { [0, 0, 0, 1] + $0 }, showAt: { .zero }) == nil)
    let picture = hevc.sampleBuffer(from: [0, 0, 0, 1, 38, 1, 5], showAt: { .zero })!
    let shape = CMVideoFormatDescriptionGetDimensions(picture.formatDescription!)
    precondition(shape.width == 862 && shape.height == 1920 && CMSampleBufferGetTotalSampleSize(picture) == 7)

    func media(_ type: String, _ hardware: Int) -> String {
        "Media type '\(type)':\n  Encoder \"c2.hevc.encoder\" supports\n      hw-accelerated: \(hardware) ]\n"
    }
    precondition(VideoCodec.best(media: media("video/avc", 1) + media("video/hevc", 0) + media("video/hevc", 1)) == .h265)
    precondition(VideoCodec.best(media: media("video/hevc", 0) + media("video/avc", 1)) == .h264, "only in software")
    precondition(VideoCodec.best(media: "Media type 'video/hevc':\n  Decoder \"a\" supports\n hw-accelerated: 1") == .h264)
    precondition(VideoCodec.best(media: "") == .h264)

    // Frames captured every 16 ms and delivered in a group are shown every 16 ms
    var timeline = Sound.Timeline()
    let packets = [5, 5.021, 5.039, 5.5].map { timeline.time(captured: $0) }
    precondition(zip(packets, [5, 5.02, 5.04, 5.5]).allSatisfy { abs($0 - $1) < 1e-9 }, "sound without clicks, or a jump")

    // The Wi-Fi stops for 1.3 seconds: the sound comes back in time with the picture
    let shared = Pacer()
    var (clock, moves, last, delay) = (0.0, 0, -Double.infinity, Double?.none)
    for i in 0..<500 {
        let captured = Double(i) * Sound.packetDuration
        let sent = 2...3.3 ~= captured ? 3.3 : captured
        clock = max(clock, sent + 0.05)
        _ = shared.showTime(captured: captured, arrived: sent + 0.04, buffer: 0.14) // the picture
        let showAt = shared.playTime(captured: captured, arrived: clock, buffer: 0.14)
        guard let start = Sound.move(planned: delay.map { captured + $0 }, showAt: showAt, now: clock, last: last)
        else { continue }
        (last, delay, moves) = (clock, start - captured, moves + 1)
        clock += 0.043 // what it takes
    }
    precondition(moves <= 4 && abs(delay! - 0.18) <= 0.06, "sound after a pause of the Wi-Fi")

    let pacer = Pacer()
    func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-6 }
    func shown(_ captured: Double, _ arrived: Double) -> Double {
        pacer.showTime(captured: captured, arrived: arrived, buffer: 0.1)
    }
    precondition(close(shown(5, 100), 100.1))
    precondition(close(shown(5.016, 100.05), 100.116))
    precondition(close(shown(5.032, 100.05), 100.132))
    precondition(close(shown(5.048, 100.040), 100.140), "a faster frame")
    precondition(shown(5.049, 100.041) > 100.140, "in order")
    precondition(close(shown(5.2, 100.5), 100.5), "too late: now")
    precondition(close(shown(6, 900), 900.1), "the phone slept")

    testBuffer()

    precondition(Flick.Shortcut.allCases.allSatisfy { FingertipLayer.image($0)?.size.width == 56 }, "icons")
    precondition(FullScreenButton.image(exit: true) != nil && FullScreenButton.image(exit: false) != nil, "full screen icons")

    testKeys()

    var clocks = ClockSync()
    precondition(clocks.offset == nil)
    clocks.add(sent: 10, received: 10.1, remote: 500)
    clocks.add(sent: 11, received: 11.01, remote: 501.005) // the fastest one is the most exact
    clocks.add(sent: 12, received: 12.2, remote: 502.15)
    precondition(close(clocks.offset!, 490) && close(clocks.error!, 0.005))

    // Expected bytes from app/tests/test_control_msg_serialize.c in scrcpy
    func check(_ message: ControlMessage, _ expected: [UInt8]) {
        precondition(message.bytes == expected, "\(message)")
    }
    let size = VideoSize(width: 1080, height: 1920)
    check(.key(.up, code: 66, meta: 0x41), [0, 1, 0, 0, 0, 0x42, 0, 0, 0, 0, 0, 0, 0, 0x41])
    check(.expandNotifications, [5])
    let keyboard = ControlMessage.plugKeyboard(name: "Paranza").bytes
    precondition(keyboard.starts(with: [12, 0, 1, 0, 0, 0, 1, 7] + Array("Paranza".utf8) + [0, 63, 5, 1, 9, 6]) && keyboard.count == 80)
    check(.displayPower(on: true), [10, 1])
    check(.displayPower(on: false), [10, 0])
    check(.text("hi"), [1, 0, 0, 0, 2, 0x68, 0x69])
    check(.touch(.down, VideoPoint(x: 100, y: 200), size), [
        2, 0, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xfe, 0, 0, 0, 0x64, 0, 0, 0, 0xc8,
        4, 0x38, 7, 0x80, 0xff, 0xff, 0, 0, 0, 0, 0, 0, 0, 0,
    ])
    check(.scroll(VideoPoint(x: 260, y: 1026), size, horizontal: 16, vertical: -99), [
        3, 0, 0, 1, 4, 0, 0, 4, 2, 4, 0x38, 7, 0x80, 0x7f, 0xff, 0x80, 0, 0, 0, 0, 0,
    ])
    check(.backOrScreenOn(.up), [4, 1])
    check(.copy(cut: false), [8, 1])
    var incoming: [UInt8] = [1, 0, 0, 0, 0, 0, 0, 0, 9, 2, 0, 1, 0, 1, 7, 0, 0, 0, 0, 3, 0x61, 0xc3, 0xa8, 0, 0, 0, 0, 5, 0x61]
    func receive(_ count: Int) -> [UInt8]? {
        guard incoming.count >= count else { return nil }
        defer { incoming.removeFirst(count) }
        return Array(incoming.prefix(count))
    }
    precondition(nextClipboardNews(receive) == .received(9))
    precondition(nextClipboardNews(receive) == .copied("aè"), "after the lights of the keyboard")
    precondition(nextClipboardNews(receive) == nil, "disconnected in the middle")
    testClipboard()

    let devices = "List of devices attached\na\toffline\nb\tdevice\nc\tdevice"
    precondition(Adb.choose(from: devices, last: "c") { _ in true } == "c")
    precondition(Adb.choose(from: devices, last: "a") { $0 == "c" } == "c", "the same phone, reached in another way")
    precondition(Adb.choose(from: devices, last: "a") { _ in false } == nil, "never another phone")
    testReconnection()

    let list = "a1\tunauthorized usb:1 transport_id:1\nadb-x-y._adb-tls-connect._tcp device model:Some_Phone transport_id:3\n"
    var phones = Device.parse(list)
    let renamed = Device.parse("adb-1-x (3)._adb-tls-connect._tcp device product:p model:Some_Phone")
    precondition(renamed.first?.id == "adb-1-x (3)._adb-tls-connect._tcp" && renamed.first?.state == .online, "a name with a space")
    precondition(WirelessEndpoint(kind: .connect, service: "adb-1-x (3)", host: "", port: 1).phone == "adb-1-x._adb-tls-connect._tcp")
    precondition(phones.map(\.state) == [.unauthorized, .online] && phones.map(\.wireless) == [false, true])
    precondition(phones[1].name == "Some Phone" && phones[1].phoneID == phones[1].id)
    phones[1].complete(with: ".\nx\n16\nnull\nMarket\n.")
    precondition(phones[1].phoneID == "x" && phones[1].version == "16" && phones[1].name == "Market")
    phones[1].complete(with: "error: closed")
    precondition(phones[1].phoneID == "x")
    precondition(Device(id: "a", serial: "0123456789ABCDEF").phoneID == "a" && Device(id: "a", serial: "0123X").phoneID == "0123X")
    precondition(Device.parse("").isEmpty && Device.parse("a\toffline\n").map(\.state) == [.offline])

    precondition(WirelessEndpoint.parse(" 192.168.1.8:37531 ")?.address == "192.168.1.8:37531")
    precondition(["", "192.168.1.8", "192.168.1.8:0", "1.2:3", "127.0.0.1:5", "a.b.c.d:5", "1.2.3.4:+5", "1.2.3.4:65536", "0.1.2.3:5", "224.0.0.1:5", "1.2.3.256:5"]
        .allSatisfy { WirelessEndpoint.parse($0) == nil })
    let endpoint = WirelessEndpoint(kind: .connect, service: "adb-x-y", host: "192.168.1.8", port: 5)
    precondition(endpoint.matches(phones[1]) && !endpoint.matches(phones[0]))
    precondition(WirelessEndpoint.connection(afterPairing: "192.168.1.8", guid: "adb-x-y", in: [endpoint]) == endpoint)
    precondition(WirelessEndpoint.connection(afterPairing: "192.168.1.8", guid: "adb-z", in: [endpoint]) == nil)
    precondition(PhoneFile.name("a 16:11:2026?.mp4") == "a 16-11-2026-.mp4" && PhoneFile.name("..") == ".. 2")
    precondition(PhoneFile.name("Photo.JPG", taken: ["photo.jpg", "photo 2.jpg"]) == "Photo 3.JPG")
    precondition(Array(PhoneFile.name("caffe\u{300}").utf8) == Array("caff\u{e8}".utf8), "one letter, not two")
    let long = PhoneFile.name(String(repeating: "è", count: 200) + ".mp4", taken: ["x"])
    precondition(long.utf8.count <= 255 && long.hasSuffix("è.mp4") && PhoneFile.accepted(long))
    precondition(PhoneFile.quoted("/a/it's $1") == "'/a/it'\\''s $1'")
    let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("Paranza-test-\(UUID().uuidString)")
    let folder = temporary.appendingPathComponent("folder")
    try! FileManager.default.createDirectory(at: folder.appendingPathComponent("1:2"), withIntermediateDirectories: true)
    for name in ["1:2/a:b", "1:2/a-b", "ok"] { try! Data().write(to: folder.appendingPathComponent(name)) }
    let copy = try! PhoneFile.acceptable(folder, copyIn: temporary)
    precondition(try! FileManager.default.subpathsOfDirectory(atPath: copy.path).sorted() == ["1-2", "1-2/a-b", "1-2/a-b 2", "ok"])
    precondition(try! PhoneFile.acceptable(copy, copyIn: temporary) == copy, "nothing to change")
    try! FileManager.default.removeItem(at: temporary)
    let links = Arrival.links(in: """
        Row: 0 _id=7, mime_type=image/png, _display_name=a, _display_name=b.png
        Row: 1 _id=8, mime_type=NULL, _display_name=folder
        Row: 2 _id=9, mime_type=application/octet-stream, _display_name=caff\u{e8}
        """)
    precondition(links == [
        "a, _display_name=b.png": .init(address: "content://media/external/images/media/7", type: "image/png"),
        "caff\u{e8}": .init(address: "content://media/external/file/9", type: "*/*"),
    ])
    func arrival(_ names: String...) -> [String] {
        Arrival.arguments(names.map { .init(name: $0, source: folder, isFolder: $0 == "folder") }, links: links, picture: "")
    }
    precondition(arrival("folder") == ["folder", "Arrived from your Mac", "", "Download/Paranza/folder", "*/*"])
    precondition(arrival("caff\u{e8}").suffix(3) == ["Download/Paranza", "*/*", "content://media/external/file/9"])
    precondition(arrival("folder", "caff\u{e8}") == ["2 files", "folder, caff\u{e8}", "", "Download/Paranza", "*/*"], "never only a part")
    precondition(Arrival.commonType(["image/png", "image/jpeg"]) == "image/*" && Arrival.commonType(["image/png", "video/mp4"]) == "*/*")
    precondition(Phones.done(files: 0, apps: 1) == "The app is installed" && Phones.done(files: 2, apps: 0) == "2 files are on the phone")
    precondition(Phones.done(files: 1, apps: 2) == "The file is on the phone, 2 apps are installed")
    let allowed = "  android.permission.WRITE_SECURE_SETTINGS: granted=true\n."
    precondition(Companion.state("36\n.", app: "aa") == .missing && Companion.state("36\n versionCode=2 minSdk=30\n.", app: "aa") == .missing, "without its permission")
    precondition(Companion.state("36\n versionCode=1 minSdk=30\n" + allowed, app: "aa") == .old)
    precondition(Companion.state("36\n versionCode=\(Companion.version) minSdk=30\n" + allowed, app: "aa") == .ready)
    precondition(Companion.state("29\n.", app: "aa") == nil && Companion.state("", app: "aa") == nil && Companion.state("36", app: "aa") == nil, "too old, or no answer")
    precondition(Companion.state("36\n versionCode=2 minSdk=30\naa  /data/app/base.apk\n.", app: "aa") == .unlinked, "the one of the QR code")
    precondition(Companion.state("36\n versionCode=2 minSdk=30\nab  /data/app/base.apk\n.", app: "aa") == .missing, "not ours")
    let hex = String(repeating: "a1", count: 32), id = "0123456789abcdef"
    let pair = CompanionLink.Pair(phoneID: "p", answer: "Result: Bundle[{certificate=\(hex), id=\(id), secret=\(hex)}]")
    precondition(pair?.id == id && pair?.certificate == hex && pair?.secret == hex)
    precondition(CompanionLink.Pair(phoneID: "p", answer: "Result: Bundle[{certificate=\(hex), id=, secret=\(hex)}]") == nil)
    var received = Data("{}\n[]\nhal".utf8)
    precondition(CompanionLink.lines(&received) == [Data("{}".utf8), Data("[]".utf8)] && received == Data("hal".utf8))
    precondition(Phones.reason(notSent: "x\nadb: failed: No space left on device") == "The phone is full.")
    var facts = PhoneState.Facts()
    facts.refused = true
    precondition(DebugLog.lines(facts, address: nil).filter { $0.hasPrefix("🟢") }.isEmpty, "green for a phone which is not there")
    facts = .init(online: true, announced: true, companion: .init(version: 5, debugging: true, restarted: false, developer: false))
    precondition(!DebugLog.lines(facts, address: "a").contains { $0.hasPrefix("🔴") }, "red while everything works")
    precondition(DebugLog.newestFirst("1\n2\n3\n") == "3\n2\n1")
    precondition(DebugLog.redacted("adb-AB12-x1y2z3._adb at 192.168.1.9:4021, AB12 fe80::1:2 127.0.0.1 /Users/me/a 23:04:35.014", phoneIDs: ["AB12"])
        == "adb-phone1-x1y2z3._adb at x.x.x.x:4021, phone1 x:x 127.0.0.1 ~/a 23:04:35.014")
    precondition(DebugLog.redacted("adb-ZZ9-abc", phoneIDs: []) == "adb-phone-abc", "also a phone which is not ours")
    // A false phone must not bring its own companion
    func companion(_ phoneID: String, _ id: Character, _ key: Character) -> CompanionLink.Pair {
        func hex(_ digit: Character, _ count: Int) -> String { String(repeating: digit, count: count) }
        return .init(phoneID: phoneID, answer: "certificate=\(hex(key, 64)), id=\(hex(id, 16)), secret=\(hex("0", 64))")!
    }
    let mine = [companion("p", "1", "a"), companion("q", "2", "b")]
    func safe(_ new: CompanionLink.Pair, wireless: Bool = true, expected: Bool = false) -> Bool {
        CompanionLink.isSafe(new, among: mine, wireless: wireless, expected: expected)
    }
    precondition(safe(companion("p", "1", "a")) && !safe(companion("p", "1", "c")) && !safe(companion("p", "3", "c"), expected: true))
    precondition(!safe(companion("r", "1", "a"), expected: true), "it would take the place of another phone")
    precondition(!safe(companion("r", "3", "c")) && safe(companion("r", "3", "c"), expected: true) && safe(companion("p", "3", "c"), wireless: false))
    precondition(Phones.guid("Successfully paired to 192.168.1.8:4 [guid=adb-x-y]") == "adb-x-y")
    precondition(Phone.isAwake(log: "0\n1\n0\n") == false && Phone.isAwake(log: "0\n1\n") == true)
    precondition(Phone.isAwake(log: "--------- beginning of events\n") == nil)
    precondition(Phone.isAwake(log: "false\n") == false && Phone.isAwake(log: "false\n0\n1\n") == true)
    precondition(MascotLayer.frames.count == 20)
    precondition(MascotLayer.Pose.allCases.allSatisfy { MascotLayer.poses[$0]?.isEmpty == false }, "each pose has its images")
    check(.clipboard("ab", .pasted), [9, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 2, 0x61, 0x62])
    check(.clipboard("a", .copied, number: 3), [9, 0, 0, 0, 0, 0, 0, 0, 3, 0, 0, 0, 0, 1, 0x61])

    func isPasted(_ text: String) -> Bool {
        if case .clipboard(_, .typed, _) = ControlMessage.typing(text).first { return true }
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

    precondition(quarterTurn(from: 0, to: 1, landscape: true) == 1 && quarterTurn(from: 1, to: 0, landscape: false) == -1)
    precondition(quarterTurn(from: 0, to: 3, landscape: true) == -1 && quarterTurn(from: 3, to: 0, landscape: false) == 1)
    precondition(quarterTurn(from: nil, to: 3, landscape: true) == 1 && quarterTurn(from: 1, to: 1, landscape: false) == -1)
    precondition(Phone.rotation("mRotation=3") == 3 && Phone.rotation("") == nil)

    let phone = NSRect(x: 100, y: 100, width: 300, height: 600)
    for shown in [0, SideBar.wide] {
        let left = sideBarFrame(.left, phone: phone, shown: shown, pointer: NSPoint(x: 100, y: 400))
        let right = sideBarFrame(.right, phone: phone, shown: shown, pointer: NSPoint(x: 100, y: 400))
        let bottom = sideBarFrame(.bottom, phone: phone, shown: shown, pointer: NSPoint(x: 250, y: 50))
        precondition(left.minX == phone.minX - shown && right.maxX == phone.maxX + shown, "shows outside the phone")
        precondition(bottom.minY == phone.minY - shown, "and below it")
    }
    precondition(sideBarFrame(.left, phone: phone, shown: 0, pointer: NSPoint(x: 150, y: 10)).midY == phone.minY + SideBar.length / 2, "follows the pointer on Y, kept on the phone")
    precondition(sideBarFrame(.bottom, phone: phone, shown: 0, pointer: NSPoint(x: 250, y: 50)).midX == 250, "follows the pointer on X")
    func shown(_ edge: SideEdge, _ x: Double, _ y: Double) -> Double { sideBarShown(edge, phone: phone, pointer: NSPoint(x: x, y: y), depth: SideBar.reach) }
    for edge in [SideEdge.left, .right, .bottom] { precondition(shown(edge, 250, 400) == 0, "hidden from the center") }
    precondition(shown(.left, 130, 400) == SideBar.wide / 2 && shown(.bottom, 250, 130) == SideBar.wide / 2, "linear inside")
    for out in [0, 20, SideBar.wide + SideBar.slack] {
        precondition(shown(.left, 100 - out, 400) == SideBar.wide && shown(.right, 400 + out, 400) == SideBar.wide, "stays out")
        precondition(shown(.bottom, 250, 100 - out) == SideBar.wide, "at the bottom too")
    }
    precondition(shown(.left, 100, 20) == 0, "hidden past its end")
    /// How much of the left one is out after the pointer went through these X, from far outside
    func after(_ path: Double...) -> Double {
        let depth = path.reduce(0) { sideBarDepth($0, .left, phone: phone, pointer: NSPoint(x: $1, y: 400)) }
        return sideBarShown(.left, phone: phone, pointer: NSPoint(x: path.last!, y: 400), depth: depth)
    }
    precondition(after(-200, 40, 90) == 0 && after(40, 90, 104) == 0 && after(40, 104, 90) == 0, "hidden from outside")
    precondition(after(40, 105) == 0 && after(40, 110) == 0 && after(40, 110, 130) == 0, "hidden while going in")
    precondition(after(40, 105, 100) == SideBar.wide && after(40, 110, 105) == SideBar.wide / 2, "out on the way back")
    precondition(after(250, 130, 90, 40) == SideBar.wide && after(250, 90, 130, 90) == SideBar.wide, "out from inside")
    precondition(after(250, 90, 30) == 0 && after(250, 90, 30, 90) == 0, "hidden once passed")

    func shortcut(_ dx: Double, _ dy: Double, events: Int, pause: Double = 0.008) -> Flick.Shortcut? {
        var flick = Flick(start: 0)
        for i in 0..<events { flick.add(CGVector(dx: dx, dy: dy), at: Double(i) * 0.008) }
        return flick.shortcut(at: Double(events - 1) * 0.008 + pause, speed: 3000, length: 150)
    }
    precondition(shortcut(-40, 0, events: 12) == .back && shortcut(40, 0, events: 12) == .back, "fast to a side")
    precondition(shortcut(0, -40, events: 12) == .home && shortcut(0, 40, events: 12) == .notifications, "fast up, down")
    precondition(Flick.isThreeFingerSwipeUp(CGVector(dx: 2, dy: -20), length: 100) == nil, "too early")
    precondition(Flick.isThreeFingerSwipeUp(CGVector(dx: 5, dy: -30), length: 100) == true)
    precondition(Flick.isThreeFingerSwipeUp(CGVector(dx: 5, dy: 30), length: 100) == false, "a drag down")
    precondition(Flick.isThreeFingerSwipeUp(CGVector(dx: 25, dy: -20), length: 100) == false, "a diagonal drag")
    precondition(shortcut(-12, 0, events: 30) == nil && shortcut(12, 0, events: 30) == nil, "a normal swipe turns the page")
    precondition(shortcut(0, -12, events: 30) == nil && shortcut(0, 12, events: 30) == nil, "a normal swipe scrolls the list")
    precondition(shortcut(-40, 30, events: 12) == .back && shortcut(30, -40, events: 12) == .home, "the main direction")
    precondition(shortcut(-40, 0, events: 12, pause: 0.2) == nil, "stopped before lifting")
    precondition(shortcut(-60, 0, events: 1) == nil, "a single event")
    precondition(shortcut(-48, 0, events: 3) == nil && shortcut(-60, 0, events: 3) == .back, "fast but short")

    var far = Flick(start: 0)
    func scrolled(_ dx: Double, _ dy: Double, steps: Int) -> Double {
        (0..<steps).reduce(0) { sum, step in
            let delta = CGVector(dx: dx / Double(steps), dy: dy / Double(steps))
            far.add(delta, at: Double(step))
            return sum + far.stretched(delta).dy
        }
    }
    let (near, farther) = (scrolled(0, -100, steps: 50), scrolled(0, -100, steps: 2))
    precondition(near < -100 && farther < 1.3 * near, "the farther, the more it scrolls")
    for way in [1.0, -1.0] {
        precondition(scrolled(0, 15 * way, steps: 5) == 0 && scrolled(0, -15 * way, steps: 3) == 0, "a recoil")
        let back = scrolled(0, 220 * way, steps: 7)
        precondition(abs(near + farther + back * way) < 0.001, "after the recoil, back to the same point")
    }
    far = Flick(start: 0)
    precondition(abs(scrolled(300, 200, steps: 10) - 200) < 0.001, "sideways stays as it is")

    var rest = Flick(start: 0)
    precondition(rest.onlyRested(until: 0.2) && !rest.onlyRested(until: 0.8), "a rest is no tap, a hold is a long press")
    rest.add(CGVector(dx: 0, dy: 12), at: 0.1)
    precondition(!rest.onlyRested(until: 0.2), "a short movement counts")

    var turning = NSRect(x: 648, y: 58, width: 436, height: 969)
    for _ in 0..<10 {
        for video in [NSSize(width: 1920, height: 864), NSSize(width: 864, height: 1920)] {
            turning = windowFrame(for: video, current: turning, in: screen)
            turning.size = video.width > video.height ? NSSize(width: 969, height: 436) : NSSize(width: 436, height: 969) // as macOS does
        }
    }
    precondition(turning.origin == NSPoint(x: 648, y: 58), "turning many times does not move the window")

    testSwipe()

    let panel = NSSize(width: 340, height: 160)
    precondition(panelOrigin(for: panel, beside: moved, in: screen) == NSPoint(x: 322, y: 660), "right")
    precondition(panelOrigin(for: panel, beside: moved.offsetBy(dx: 1200, dy: 0), in: screen) == NSPoint(x: 798, y: 660), "left")
    print("Self-test OK")
}

/// Fingers land and lift in pairs, whatever the gesture
private func testSwipe() {
    let size = VideoSize(width: 1000, height: 2000)
    typealias Touch = (action: ControlMessage.Action, x: Int, y: Int, size: VideoSize, finger: ControlMessage.Finger)
    func touches(_ messages: [ControlMessage]) -> [Touch] {
        messages.map { message in
            guard case let .touch(action, point, size, finger) = message else { preconditionFailure() }
            return (action, point.x, point.y, size, finger)
        }
    }
    /// The first move comes after a rest; then one every 8 ms
    func run(_ x: Int, _ y: Int, rest: Double = 0, _ moves: [(Double, Double)], end: VideoSize? = nil) -> [Touch] {
        var swipe = Swipe(start: VideoPoint(x: x, y: y), size: size, at: 0)
        var sent: [ControlMessage] = [.touch(.down, VideoPoint(x: x, y: y), size, finger: .trackpadA)]
        for (i, move) in moves.enumerated() {
            sent += swipe.move(by: CGVector(dx: move.0, dy: move.1), at: rest + Double(i) * 0.008, scale: 1)
        }
        let all = touches(sent + swipe.lift(in: end ?? size))
        var down: Set<ControlMessage.Finger> = []
        for touch in all {
            switch touch.action {
            case .down: precondition(down.insert(touch.finger).inserted, "already down")
            case .up: precondition(down.remove(touch.finger) != nil, "not down")
            case .move, .cancel: precondition(down.contains(touch.finger), "moved without touching")
            }
        }
        precondition(down.isEmpty, "a finger is still down")
        return all
    }
    func count(_ action: ControlMessage.Action, _ all: [Touch]) -> Int { all.filter { $0.action == action }.count }
    func times(_ n: Int, _ dx: Double, _ dy: Double) -> [(Double, Double)] { Array(repeating: (dx, dy), count: n) }

    precondition(count(.down, run(500, 1000, times(40, -10, 0))) == 1, "a normal swipe turns one page")
    precondition(count(.down, run(500, 1000, times(200, -10, 0))) == 3, "a long one turns more")
    precondition(count(.down, run(500, 1000, times(200, 0, 10))) == 3, "a list scrolls beyond the edge")
    for (dx, dy) in [(-10.0, 0.0), (10, 0), (0, -10), (0, 10)] {
        let carried = run(500, 1000, rest: 0.6, times(200, dx, dy))
        precondition(count(.down, carried) == 1, "never drop an icon at the edge")
        precondition([0, 999].contains(carried.last!.x) || [0, 1999].contains(carried.last!.y), "and reach it")
    }
    let trembling = run(500, 1000, times(70, 0.1, 0) + times(200, -10, 0))
    precondition(count(.down, trembling) == 1, "holding is never perfectly still")
    let drifting = run(100, 1000, times(15, -8, -10) + times(50, 0, -10))
    precondition(count(.move, drifting) == 65 && drifting.last!.y == 350, "a list keeps scrolling along the edge")
    let lifted = run(100, 1000, times(10, -10, 0) + times(60, 0, -10))
    precondition(count(.down, lifted) == 2 && lifted.last!.y < 1000, "after the edge, any movement lands again")

    let turned = VideoSize(width: 2000, height: 1000)
    let last = run(500, 1500, times(10, 0, 5), end: turned).last!
    precondition(last.size == turned && last.y == 999, "lifted on the screen as it is now")
}

private func testKeys() {
    precondition(!SoftKeyboard.isOpen("mInputShown=false") && SoftKeyboard.isOpen("mInputShown=true") && SoftKeyboard.isOpen("unknown"))
    let keys = KeyShortcuts<String>()
    var (log, asked, open) = ("", 0, false)
    var late: ((Bool) -> Void)?
    keys.isKeyboardOpen = {
        asked += 1
        $0(open)
    }
    keys.type = { log += $0 }
    keys.trigger = { log += "<\($0)>" }
    func press(_ text: String, at time: Double, repeated: Bool = false) {
        for character in text.map(String.init) {
            let shortcut = KeyShortcuts<String>.shortcut(for: character)
            keys.press(.init(event: character, shortcut: shortcut, writes: character != "\n", repeated: repeated, time: time))
        }
    }
    press(" ", at: 0)
    press("   ", at: 0.1, repeated: true)
    press("n", at: 5)
    precondition(log == "<home><notifications>", "keyboard closed, once for each press")
    (log, asked, open) = ("", 0, true)
    press("no rn", at: 10)
    precondition(log == "no rn" && asked == 1, "writing")
    open = false
    keys.touched()
    press(" ", at: 10.5)
    press("a\n ", at: 20)
    precondition(log == "no rn<home>a\n<home>", "a touch or Return may close the keyboard")
    log = ""
    keys.isKeyboardOpen = { late = $0 }
    press("rx y", at: 30)
    precondition(log == "", "the next keys wait")
    late!(true)
    precondition(log == "rx y", "in order")

    // Through a real window, as AppKit may keep the keys with Cmd for itself
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 200), styleMask: .titled, backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    let view = PhoneView(frame: window.frame)
    window.contentView = view
    window.makeFirstResponder(view)
    func meta(_ character: String, _ keyCode: UInt16, _ flags: NSEvent.ModifierFlags) -> (code: UInt32, meta: UInt32)? {
        var sent: (UInt32, UInt32)?
        view.send = { if case let .key(.down, code, meta) = $0 { sent = (code, meta) } }
        window.sendEvent(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: keyCode)!)
        return sent
    }
    precondition(meta("a", 0, .command)! == (29, 0x3000), "Cmd+A is Ctrl+A")
    precondition(meta("a", 0, .control)! == (29, 0x3000), "Ctrl+A still works")
    precondition(meta("Z", 6, [.command, .shift])! == (54, 0x3041), "redo")
    precondition(meta("a", 0, []) == nil, "just a letter")
    precondition(meta("\r", 36, .command)! == (66, 0x3000), "Cmd+Return is Ctrl+Enter")
    precondition(meta("", 123, .command)! == (21, 0x12), "to the start of the line")
    precondition(meta("", 123, [.option, .shift])! == (21, 0x3041), "select a word")
}

/// What goes from one clipboard to the other, and what does not
private func testClipboard() {
    func type(_ name: String) -> NSPasteboard.PasteboardType { .init("org.nspasteboard." + name) }
    precondition(SharedClipboard.maySend([.string, .html]) && !SharedClipboard.maySend([.png]))
    precondition(!SharedClipboard.maySend([.string, type("ConcealedType")]) && !SharedClipboard.maySend([.string, type("TransientType")]))
    precondition(!SharedClipboard.maySend([.fileURL, .string]), "a file is not its name")
    precondition(SharedClipboard.maySend("a") && !SharedClipboard.maySend(""), "never empty the phone")
    precondition(!SharedClipboard.maySend(String(repeating: "a", count: ControlMessage.maxPasteLength + 1)))

    var clipboard = SharedClipboard()
    let mac = clipboard.send("mac", .copied)
    precondition(!clipboard.arrived("mac", at: 0), "it comes back before the phone has confirmed it")
    clipboard.received(mac, at: 0)
    precondition(!clipboard.arrived("mac", at: 0.5), "or after")
    precondition(clipboard.arrived("phone", at: 0.6) && clipboard.phoneText == "phone")
    precondition(clipboard.arrived("mac", at: 5), "the same text again, but copied by the user")
    precondition(!clipboard.arrived("", at: 5) && clipboard.phoneText == "mac")

    let (one, two) = (clipboard.send("one", .copied), clipboard.send("two", .copied))
    clipboard.received(two, at: 10) // the first answer was lost
    precondition(one < two && !clipboard.arrived("two", at: 10) && !clipboard.arrived("one", at: 10) && clipboard.phoneText == "two")

    _ = clipboard.send("newer", .copied)
    precondition(!clipboard.arrived("older", at: 20) && clipboard.phoneText == "newer", "they cross: the same one wins on both")
    clipboard.received(3, at: 20)
    clipboard.received(4, at: 20)

    let euro = clipboard.send("€", .typed)
    precondition(!clipboard.arrived("€", at: 30) && clipboard.phoneText == "newer", "a typed character is not a copy")
    precondition(clipboard.arrived("copied meanwhile", at: 30) && clipboard.phoneText == "copied meanwhile")
    clipboard.received(euro, at: 30)
    precondition(!clipboard.crossed)
    let back = clipboard.send(clipboard.phoneText!, .putBack)
    precondition(clipboard.arrived("crossed", at: 31) && clipboard.crossed && clipboard.phoneText == "crossed")
    clipboard.received(back, at: 31)
    precondition(!clipboard.crossed && !clipboard.arrived("copied meanwhile", at: 31))
    _ = clipboard.send("pasted", .pasted)
    precondition(clipboard.arrived("cut just before", at: 40) && clipboard.phoneText == "pasted", "Cmd+C and Cmd+V, very fast")

    var new = SharedClipboard()
    new.found("already there")
    precondition(new.phoneText == "already there")
    new = SharedClipboard()
    _ = new.send("€", .typed)
    new.found("€")
    precondition(new.phoneText == nil, "too late to know what was there")
}

/// Which phone Paranza connects again by itself
private func testReconnection() {
    let a = WirelessEndpoint(kind: .connect, service: "a", host: "192.168.1.2", port: 1)
    let b = WirelessEndpoint(kind: .connect, service: "b", host: "192.168.1.3", port: 2)
    func missing(
        in endpoints: [WirelessEndpoint]? = nil, sheet: Bool = false, known: Set<String> = [a.id, b.id], suspended: Set<String> = [],
        devices: [Device] = []
    ) -> [WirelessEndpoint] {
        Phones.missing(in: endpoints ?? [a, b], sheet: sheet, known: known, suspended: suspended, devices: devices)
    }
    precondition(Set(missing()) == [a, b], "all, or a dead one would keep the others out")
    precondition(missing(known: [b.id]) == [b], "only the paired ones")
    precondition(missing(known: []).isEmpty)
    precondition(missing(sheet: true).isEmpty, "not while the user is adding a phone")
    precondition(missing(suspended: [a.id]) == [b], "not one disconnected by the user")
    precondition(missing(devices: [Device(id: a.address, state: .unauthorized)]) == [b], "not one which refuses this Mac")
    precondition(missing(devices: [Device(id: "usb", state: .online)]).isEmpty, "one phone is enough")
    let again = WirelessEndpoint(kind: .connect, service: "a (2)", host: "192.168.1.2", port: 3)
    precondition(missing(in: [a, again], known: [a.id]) == [again, a], "first the last one which the phone has announced")
    precondition(WirelessEndpoint.connection(afterPairing: "", guid: "a", in: [a, again, b]) == again)
    precondition(WirelessEndpoint.connection(afterPairing: "192.168.1.3", guid: nil, in: [a, b]) == b)
    precondition((0...9).map(Phones.pause) == [1, 2, 4, 8, 16, 32, 60, 60, 60, 60])

    // The answers of adb 37 when the phone has forgotten this Mac, and when its port is closed
    precondition(Phones.isRefusal("failed to connect to 192.168.1.2:43021\n"))
    precondition(!Phones.isRefusal("failed to connect to '192.168.1.2:1': Connection refused\n"), "the phone did not answer")
    precondition(!Phones.isRefusal("connected to 192.168.1.2:43021\n") && !Phones.isRefusal("already connected to 192.168.1.2:43021\n"))
    precondition(Phones.reason("failed to connect to 192.168.1.2:43021\n", pairing: false).contains("Pair it first"))

    // Or Paranza would offer the same update forever. Only inside the app: the build alone has no resources
    if FileManager.default.fileExists(atPath: Companion.file.path) {
        let built = try? String(contentsOf: Companion.file.deletingPathExtension().appendingPathExtension("version"), encoding: .utf8)
        precondition(built == "\(Companion.version)\n", "run companion/build.sh: its app has the version \(built ?? "unknown")")
    }

    // The state of a phone, from what is known about it
    func state(_ change: (inout PhoneState.Facts) -> Void) -> PhoneState {
        var facts = PhoneState.Facts()
        change(&facts)
        return .of(facts)
    }
    let on = CompanionLink.State(version: 5, debugging: true, restarted: false)
    let off = CompanionLink.State(version: 5, debugging: false, restarted: false)
    let restarted = CompanionLink.State(version: 5, debugging: false, restarted: true)
    precondition(state { $0.online = true; $0.refused = true; $0.companion = off; $0.problem = "x" } == .connected, "nothing else matters")
    precondition(state { $0.problem = "x"; $0.announced = true } == .blocked("x"))
    precondition(state { $0.unauthorized = true; $0.known = false } == .asking, "also a phone never seen before")
    precondition(state { _ in } == .away && state { $0.known = false; $0.companion = off } == .away)
    precondition(state { $0.announced = true } == .connecting)
    precondition(state { $0.announced = true; $0.wanted = false } == .ready, "the user disconnected it")
    precondition(state { $0.announced = true; $0.wanted = false; $0.trying = true } == .connecting)
    precondition(state { $0.companion = off; $0.announced = true } == .debuggingOff, "the network still remembers it")
    precondition(state { $0.companion = restarted } == .waking)
    precondition(state { $0.companion = restarted; $0.wanted = false } == .debuggingOff, "nobody is asking the companion")
    precondition(state { $0.companion = off; $0.waking = true } == .waking, "the user has pressed Turn On")
    precondition(state { $0.companion = on } == .connecting)
    precondition(state { $0.refused = true; $0.wanted = false } == .unpaired(developerOptions: true))
    precondition(state { $0.refused = true; $0.companion = off } == .debuggingOff, "first on, or it cannot be paired")
    precondition(state { $0.refused = true; $0.companion = .init(version: 5, debugging: true, restarted: false, developer: false) }
        == .unpaired(developerOptions: false))
    precondition(PhoneState.away.isWorthATry(lost: 5, tried: 1) && !PhoneState.away.isWorthATry(lost: 90, tried: 10))
    precondition(PhoneState.away.isWorthATry(lost: 90, tried: 61) && PhoneState.connected.isWorthATry(lost: 90, tried: 1), "back: at once")
    precondition(!PhoneState.debuggingOff.isWorthATry(lost: 5, tried: 61))
    precondition(Phones.isLost("adb: error: failed to read copy response: EOF") && Phones.isLost("adb: device 'x' not found"))
    precondition(!Phones.isLost("adb: error: failed to copy: No space left on device") && !Phones.isLost("Failure [INSTALL_FAILED_USER_RESTRICTED]"))
    precondition(PhoneState.Facts(companion: on).isMute && !PhoneState.Facts(companion: off).isMute && !PhoneState.Facts().isMute)
    precondition(!PhoneState.Facts(announced: true, companion: on).isMute && !PhoneState.Facts(wanted: false, companion: on).isMute)
    precondition(!PhoneState.Facts(online: true, companion: on).isMute && !PhoneState.Facts(refused: true, companion: on).isMute)
    precondition(WirelessEndpoint.phoneID("adb-S-1-x._adb-tls-connect._tcp") == "S-1" && WirelessEndpoint.phoneID("192.168.1.2") == nil)
    let page = WirelessEndpoint(kind: .pairing, service: "adb-S1-x", host: "192.168.1.2", port: 3)
    let scanned = WirelessEndpoint(kind: .pairing, service: "Paranza-1234ABCD", host: "192.168.1.2", port: 4)
    precondition(WirelessEndpoint.codePages(of: "S1", in: [scanned, page]) == [page])
    precondition(WirelessEndpoint.codePages(of: "S2", in: [scanned, page]).isEmpty, "the code of another phone")
    precondition(WirelessEndpoint.codePages(of: nil, in: [scanned, page]) == [page], "not one which has scanned")
    precondition(WirelessEndpoint.code("12 34-567٣") == "123456")
    let old = try? JSONDecoder().decode(CompanionLink.State.self, from: Data(#"{"version":4,"debugging":true,"restarted":false}"#.utf8))
    precondition(old != nil && old?.developer == nil, "an older companion still talks")

    // Whether to ask the companion for Wireless debugging
    func misses(known: Set<String> = ["adb-S1-x._adb-tls-connect._tcp"], suspended: Set<String> = [], online: [Device] = []) -> Bool {
        Phones.misses("S1", known: known, suspended: suspended, online: online)
    }
    precondition(misses())
    precondition(!misses(known: []) && !misses(known: ["adb-S12-x._adb-tls-connect._tcp"]), "only a paired one")
    precondition(!misses(suspended: ["adb-S1-x._adb-tls-connect._tcp"]), "the user disconnected it")
    precondition(!misses(online: [Device(id: "usb", state: .online, serial: "S1")]), "it is already here")
    precondition(misses(online: [Device(id: "usb", state: .online, serial: "S2")]), "another phone is not this one")
}

/// The buffer follows the Wi-Fi: 60 frames per second, which arrive in groups
private func testBuffer() {
    // Not from the one chosen in the settings of this Mac
    UserDefaults.standard.setVolatileDomain(["videoBuffer": 0.12], forName: UserDefaults.argumentDomain)
    let pacer = Pacer()
    var frame = 0
    func play(seconds: Int, group: Int) {
        for _ in 0..<seconds * 60 {
            let last = frame / group * group + group - 1 // the others wait for it
            _ = pacer.showTime(captured: Double(frame) / 60, arrived: 1000 + Double(last) / 60)
            frame += 1
        }
    }
    play(seconds: 4, group: 20)
    let wide = pacer.held
    precondition(abs(wide - (19.0 / 60 + 0.02)) < 0.001, "wider at once: \(wide)")
    frame += 600 * 60 // a still screen
    play(seconds: 5, group: 1)
    precondition(pacer.held == wide, "not narrower yet")
    play(seconds: 120, group: 1)
    precondition(0.08...0.12 ~= pacer.held, "narrower with a good Wi-Fi: \(pacer.held)")
}
