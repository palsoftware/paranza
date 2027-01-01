import CoreGraphics
import Foundation

struct PhoneError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// Starts the original scrcpy server on the phone, reads its video stream and sends it messages
final class Phone {
    // The client and the server must have exactly the same version
    private static let serverVersion = "5.2"
    private static let serverPath = "/data/local/tmp/scrcpy-server.jar"

    let name: String
    let codec: VideoCodec
    let pacer = Pacer()
    private var firstHeader: PacketHeader? // already read, to know that the video starts
    let serial: String
    private let socket: Int32
    private let serverFile: URL
    private let controlSocket: Int32
    // Never block the main thread on the network
    private let sender = DispatchQueue(label: "control")
    private let server: Process
    private var screenLog: Process? // keeps its output open
    private let alive = Pipe() // closed by macOS even if the app crashes
    private let beats = DispatchQueue(label: "beats")
    private var beat: DispatchSourceTimer?
    private let echo = Pipe()
    private var echoTimer: DispatchSourceTimer? // like beat, only on the queue "beats"
    private var missedEchoes = 0
    private(set) var softKeyboard: SoftKeyboard?
    private var screenOn = false // only once Android has told so

    /// Blocking, must not be called from the main thread
    /// last: how adb called the phone; phoneID: its own serial, to find it again if adb calls it otherwise
    static func connect(serverFile: URL, last: String, phoneID: String) throws -> Phone {
        try Adb.start()
        let serial = try Adb.findDevice(last: last, phoneID: phoneID)
        let media = (try? Adb.run("-s", serial, "shell", "dumpsys", "media.player")) ?? ""
        // The encoder may be there and not work
        if VideoCodec.best(media: media) == .h265, let phone = try? Phone(serial, .h265, serverFile) { return phone }
        return try Phone(serial, .h264, serverFile)
    }

    private init(_ serial: String, _ codec: VideoCodec, _ serverFile: URL) throws {
        self.serial = serial
        self.codec = codec
        self.serverFile = serverFile
        try Adb.run("-s", serial, "push", serverFile.path, Self.serverPath)

        let id = String(format: "%08x", UInt32.random(in: 0...0x7fff_ffff))
        let output = try Adb.run("-s", serial, "forward", "tcp:0", "localabstract:scrcpy_\(id)")
        guard let port = UInt16(output) else { throw PhoneError("Invalid adb port: \(output)") }
        defer { _ = try? Adb.run("-s", serial, "forward", "--remove", "tcp:\(port)") }

        let server = try Adb.launch(
            "-s", serial, "shell", "CLASSPATH=\(Self.serverPath)", "app_process", "/",
            "com.genymobile.scrcpy.Server", Self.serverVersion, "scid=\(id)", "log_level=info",
            "tunnel_forward=true", "audio=false", // see openSound
            "power_on=false", // waking the phone is up to the user
            // No max_fps: on a 120 Hz screen a limit of 60 drops frames unevenly, and the animations stutter.
            // At 120 fps the encoder of the phone takes 60-90 ms more when the whole screen moves, which
            // the buffer hides; the full size would be worse. This one is about a window on a Mac
            "max_size=1920", "video_codec=\(codec)", "video_bit_rate=\(codec.bitRate)")
        self.server = server
        var opened: [Int32] = []
        var ready = false
        defer {
            if !ready {
                opened.forEach { Darwin.close($0) }
                server.terminate()
            }
        }
        socket = try Self.connectToServer(port: port, server: server)
        opened.append(socket)
        guard let control = Self.connect(port: port) else { throw PhoneError("The phone does not accept input.") }
        controlSocket = control
        opened.append(control)
        var on: Int32 = 1
        setsockopt(control, IPPROTO_TCP, TCP_NODELAY, &on, socklen_t(MemoryLayout<Int32>.size))
        // Report write errors instead of killing the app
        setsockopt(control, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(alive.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)

        // Fixed-size field, padded with zeros
        guard let model = Self.read(socket, 64), let answer = Self.read(socket, 4) else {
            throw PhoneError("The phone closed the connection.")
        }
        // The first header comes once the encoder has started
        guard answer == Array(codec.rawValue.utf8),
            let header = Self.read(socket, PacketHeader.length).flatMap(PacketHeader.init)
        else { throw PhoneError("The phone cannot stream its screen.") }
        firstHeader = header
        Self.setTimeout(socket, seconds: 0) // from now on, a still screen sends nothing
        let deviceName = try? Adb.run("-s", serial, "shell", "settings", "get", "global", "device_name")
        if let deviceName, !deviceName.isEmpty, deviceName != "null" {
            name = deviceName
        } else {
            name = String(decoding: model.prefix { $0 != 0 }, as: UTF8.self)
        }
        ready = true
    }

    func readHeader() -> PacketHeader? {
        if let header = firstHeader {
            firstHeader = nil
            return header
        }
        return Self.read(socket, PacketHeader.length).flatMap(PacketHeader.init)
    }

    func read(_ count: Int) -> [UInt8]? { Self.read(socket, count) }

    /// Blocking. The sound has a server of its own, to start and stop it without touching the picture.
    /// The phone plays its sound again as soon as the socket is closed.
    func openSound() -> Int32? { openServer("video=false", "control=false", "audio_codec=opus") }

    /// Blocking. It ends as soon as its socket is closed
    private func openServer(_ options: String...) -> Int32? {
        let id = String(format: "%08x", UInt32.random(in: 0...0x7fff_ffff))
        let path = "/data/local/tmp/paranza-\(id).jar" // each server deletes its file
        guard (try? Adb.run("-s", serial, "push", serverFile.path, path)) != nil,
            let server = try? Adb.launch(
                "-s", serial, "shell", "CLASSPATH=\(path) app_process / com.genymobile.scrcpy.Server \(Self.serverVersion)",
                "scid=\(id)", "log_level=info", "tunnel_forward=true", options.joined(separator: " "),
                "power_on=false", "send_dummy_byte=false", "send_device_meta=false")
        else { return nil }
        let end = Date() + 10
        while server.isRunning, Date() < end {
            if let fd = open(localSocket: "scrcpy_\(id)") { return fd }
            usleep(100_000)
        }
        server.terminate()
        return nil
    }

    func send(_ message: ControlMessage) {
        let bytes = message.bytes
        sender.async { [self] in
            var offset = 0
            while offset < bytes.count {
                let n = bytes.withUnsafeBytes { Darwin.send(controlSocket, $0.baseAddress! + offset, bytes.count - offset, 0) }
                if n < 0, errno == EINTR { continue }
                guard n > 0 else { return } // the video reader reports the disconnection
                offset += n
            }
        }
    }

    deinit {
        Darwin.close(socket)
        Darwin.close(controlSocket)
    }

    /// Every text copied on the phone, as soon as it is, and which of ours it has received
    func watchClipboard(_ onNews: @escaping (ClipboardNews) -> Void) {
        Thread.detachNewThread { [self] in
            while let news = nextClipboardNews({ Self.read(controlSocket, $0) }) {
                DispatchQueue.main.async { onNews(news) }
            }
        }
    }

    /// Blocking. What is in the clipboard now, if it is a text and the phone is unlocked: the main
    /// server only tells the changes, so ask another one
    func clipboard() -> String? {
        guard let fd = openServer("video=false", "audio=false", "clipboard_autosync=false") else { return nil }
        defer { Darwin.close(fd) }
        Self.setTimeout(fd, seconds: 3)
        let question = ControlMessage.readClipboard.bytes
        guard Darwin.send(fd, question, question.count, 0) == question.count,
            case let .copied(text) = nextClipboardNews({ Self.read(fd, $0) })
        else { return nil }
        return text
    }

    /// When the phone leaves the Wi-Fi, nobody tells: the picture just stays still. So ask a shell to
    /// repeat a byte every second: after 3 without an answer tell the user, after 6 give up.
    /// onSilence: on the main thread, true when it starts and false if the phone answers again
    func watchConnection(onSilence: @escaping (Bool) -> Void) {
        _ = fcntl(echo.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        let answers = Pipe()
        answers.fileHandleForReading.readabilityHandler = { [weak self] handle in
            if handle.availableData.isEmpty { handle.readabilityHandler = nil }
            self?.beats.async {
                guard let self else { return }
                if self.missedEchoes >= 3 { DispatchQueue.main.async { onSilence(false) } }
                self.missedEchoes = 0
            }
        }
        guard (try? Adb.launch("-s", serial, "shell", "cat", input: echo, output: answers)) != nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: beats)
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            if missedEchoes == 6 {
                echoTimer?.cancel()
                _ = try? Adb.run("disconnect", serial) // adb still believes in it
                shutdown(socket, SHUT_RDWR) // the video reader reports the disconnection
            } else if (try? echo.fileHandleForWriting.write(contentsOf: [10])) != nil {
                missedEchoes += 1
                if missedEchoes == 3 { DispatchQueue.main.async { onSilence(true) } }
            } // else the shell has ended: the connection too, or there is nothing left to ask
        }
        timer.resume()
        beats.async { self.echoTimer = timer }
    }

    func watchKeyboard() { softKeyboard = try? SoftKeyboard(serial: serial) }

    /// Unblocks the reader; the server stops by itself once disconnected
    func stop() {
        softKeyboard = nil
        shutdown(socket, SHUT_RDWR)
        shutdown(controlSocket, SHUT_RDWR)
        server.terminate()
        keepAwake(false)
        beats.async { [self] in
            echoTimer?.cancel()
            try? echo.fileHandleForWriting.close()
            try? alive.fileHandleForWriting.close() // ends the screen log on the phone too
        }
    }

    /// The Wi-Fi of the phone dozes after a few idle milliseconds, then the first touch waits up to
    /// 150 ms. One byte every 20 ms keeps it awake: only while the user may touch, to spare the battery.
    /// The screen would go off too, after 10 seconds on the lock screen: Android does not know that
    /// somebody is looking.
    func keepAwake(_ on: Bool) {
        beats.async { [self] in
            guard on != (beat != nil) else { return }
            beat?.cancel()
            beat = nil
            guard on else { return }
            let timer = DispatchSource.makeTimerSource(queue: beats)
            timer.schedule(deadline: .now(), repeating: .milliseconds(20))
            var count = 0
            timer.setEventHandler { [weak self, alive] in
                try? alive.fileHandleForWriting.write(contentsOf: [10])
                count += 1
                if count % 150 == 0 { self?.keepScreenOn() } // every 3 seconds
            }
            timer.resume()
            beat = timer
        }
    }

    /// An empty key restarts the countdown of Android, and does nothing else. Only on a screen
    /// already on: waking the phone is up to the user.
    private func keepScreenOn() {
        // Nobody at the Mac: let the phone sleep as usual
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        if screenOn, idle < 300 { ControlMessage.emptyKey.forEach(send) }
    }

    /// Follow the screen going on and off, from Android's event log: the server does not tell
    func watchScreen(_ onChange: @escaping (_ awake: Bool) -> Void) {
        let pipe = Pipe()
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            // If the log ends, never leave the mascot over a screen which may be on
            let awake = data.isEmpty ? true : Self.isAwake(log: String(decoding: data, as: UTF8.self))
            guard let awake else { return }
            self?.beats.async { self?.screenOn = awake && !data.isEmpty }
            DispatchQueue.main.async { onChange(awake) }
        }
        // The past events come first, and the last one is the current state. After a long sleep
        // there may be none left, so ask for the state too.
        // adb does not notice a crash of the app, but its input ends: then "cat" returns. When the
        // connection drops, adb also sends a hangup, which must not stop what comes after.
        screenLog = try? Adb.launch(
            "-s", serial, "shell",
            """
            trap '' HUP
            dumpsys deviceidle get screen; logcat -b events -v raw -s screen_toggled & log=$!
            \(Self.hideKeyboard)
            cat >/dev/null; kill $log
            \(Self.restoreKeyboard)
            """,
            input: alive, output: pipe)
    }

    /// Android may show its keyboard even with a physical one: turn this option off, only while
    /// connected. The file remembers that it was on, even if the phone restarts: then the end of the
    /// next connection restores it. It names its shell, as one of a lost connection may end late.
    private static let hideKeyboard = """
        file=/data/local/tmp/paranza-show-ime; option="secure show_ime_with_hard_keyboard"
        if [ -w /dev/uhid ] && { [ -e $file ] || [ "$(settings get $option)" = 1 ]; }; then
            echo $$ >$file && settings put $option 0
        fi
        """
    private static let restoreKeyboard = """
        [ "$(cat $file 2>/dev/null)" = $$ ] && settings put $option 1 && rm $file
        """

    /// The user has a real keyboard, so the one of Android can stay away. Some phones do not allow
    /// it, and the server would end: then nothing changes.
    /// Gboard remembers forever, by name, the keyboards for which its button has opened the one on
    /// the screen: with a new name each time, it stays away again from the next connection.
    func plugKeyboard() {
        guard (try? Adb.run("-s", serial, "shell", "test", "-w", "/dev/uhid")) != nil else { return }
        send(.plugKeyboard(name: String(format: "Paranza %04x", UInt16.random(in: 0...0xffff))))
    }

    /// How Android turned its picture, from 0 to 3 quarters. Blocking: about 100 ms over Wi-Fi
    func rotation() -> Int? {
        let command = "dumpsys window displays | awk '/mDisplayId=0/{f=1} f&&/mRotation=[0-3] /{print $1; exit}'"
        return (try? Adb.run("-s", serial, "shell", command)).flatMap(Self.rotation)
    }

    static func rotation(_ line: String) -> Int? {
        line.hasPrefix("mRotation=") ? Int(line.dropFirst(10)) : nil
    }

    /// The test app of this project
    var hasPlayground: Bool { (try? Adb.run("-s", serial, "shell", "pm", "path", "paranza.playground")) != nil }

    /// Connect to a local socket of the phone, asking the adb server directly: nil if nobody listens
    func open(localSocket name: String) -> Int32? {
        try? Adb.request("host:transport:\(serial)", "localabstract:\(name)")
    }

    static func isAwake(log: String) -> Bool? {
        let states = ["1": true, "true": true, "0": false, "false": false]
        return log.split(whereSeparator: \.isNewline).compactMap { states[String($0)] }.last
    }

    fileprivate static func connect(port: UInt16) -> Int32? {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
        if connected { return fd }
        Darwin.close(fd)
        return nil
    }

    private static func connectToServer(port: UInt16, server: Process) throws -> Int32 {
        // adb accepts the connection even if the server is not listening yet: only
        // the "dummy byte" sent by the server proves that it is connected
        let end = Date() + 10
        while server.isRunning, Date() < end {
            if let fd = connect(port: port) {
                setTimeout(fd, seconds: 10) // the connection may freeze right now
                if read(fd, 1) != nil { return fd }
                Darwin.close(fd)
            }
            usleep(100_000)
        }
        throw PhoneError("The scrcpy server did not start on the phone.")
    }

    private static func setTimeout(_ fd: Int32, seconds: Int) {
        var time = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &time, socklen_t(MemoryLayout<timeval>.size))
    }

    static func read(_ fd: Int32, _ count: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: count)
        var offset = 0
        while offset < count {
            let n = bytes.withUnsafeMutableBytes { recv(fd, $0.baseAddress! + offset, count - offset, 0) }
            if n < 0, errno == EINTR { continue }
            guard n > 0 else { return nil }
            offset += n
        }
        return bytes
    }
}

enum Adb {
    /// The one inside the app. Without it, Homebrew on Apple silicon and on Intel, then Android Studio.
    /// Searched every time: the user may install it and try again.
    private static var executable: URL? {
        let usual = [Bundle.main.bundlePath + "/Contents/Resources/adb", "/opt/homebrew/bin/adb", "/usr/local/bin/adb", NSHomeDirectory() + "/Library/Android/sdk/platform-tools/adb"]
        let paths = ProcessInfo.processInfo.environment["ADB"].map { [$0] } ?? usual
        return paths.first(where: FileManager.default.isExecutableFile).map { URL(fileURLWithPath: $0) }
    }

    static func start() throws {
        // No pipe here: the adb daemon would keep it open forever
        try launch("start-server").waitUntilExit()
    }

    /// Ask the adb server directly, and keep the connection open to read what follows
    static func request(_ services: String...) throws -> Int32 {
        let port = ProcessInfo.processInfo.environment["ANDROID_ADB_SERVER_PORT"].flatMap(UInt16.init) ?? 5037
        guard let fd = Phone.connect(port: port) else { throw PhoneError("adb does not answer.") }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        for service in services {
            let request = Array((String(format: "%04x", service.utf8.count) + service).utf8)
            guard Darwin.send(fd, request, request.count, 0) == request.count,
                Phone.read(fd, 4) == Array("OKAY".utf8)
            else {
                Darwin.close(fd)
                throw PhoneError("adb refused: \(service)")
            }
        }
        return fd
    }

    /// last: the one to prefer and, over Wi-Fi, to call by name: adb alone may not look for it again
    static func findDevice(last: String, phoneID: String) throws -> String {
        for attempt in 0..<10 {
            if attempt > 0 { sleep(1) }
            let device = choose(from: try run("devices"), last: last) {
                (try? run("-s", $0, "shell", "getprop", "ro.serialno")) == phoneID
            }
            if let device { return device }
            if last.contains(":") || last.contains("._adb") {
                _ = try? run("disconnect", last) // it may be there, but offline
                _ = try? run("connect", last)
            }
        }
        throw PhoneError("The phone does not answer. Unlock it, and check that Wireless debugging is on, on the same Wi-Fi network as this Mac.")
    }

    /// isSame: whether it is the same phone, reached in another way. Never another phone.
    static func choose(from list: String, last: String, isSame: (String) -> Bool) -> String? {
        let lines = list.split(separator: "\n").filter { $0.hasSuffix("\tdevice") }
        let ready = lines.map { String($0.prefix { $0 != "\t" }) }
        return ready.first { $0 == last } ?? ready.first(where: isSame)
    }

    @discardableResult
    static func run(_ arguments: String...) throws -> String {
        let (done, text) = try ask(arguments)
        guard done else { throw PhoneError("adb: \(text)") }
        return text
    }

    /// input: for what must stay out of the list of the processes. timeout: nil to wait forever.
    static func ask(_ arguments: [String], input: String? = nil, timeout: Double? = 20) throws -> (done: Bool, text: String) {
        let pipe = Pipe()
        let process = try makeProcess(arguments)
        process.standardOutput = pipe
        process.standardError = pipe
        let secret = Pipe()
        if input != nil { process.standardInput = secret }
        try process.run()
        if let input {
            _ = fcntl(secret.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            try? secret.fileHandleForWriting.write(contentsOf: Data((input + "\n").utf8))
            try? secret.fileHandleForWriting.close()
        }
        // On a frozen connection it would never end
        if let timeout {
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if process.isRunning { process.terminate() } }
        }
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        process.waitUntilExit()
        return (process.terminationStatus == 0, output)
    }

    @discardableResult
    static func launch(
        _ arguments: String..., input: Any = FileHandle.nullDevice, output: Any = FileHandle.standardError
    ) throws -> Process {
        let process = try makeProcess(arguments)
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.standardError
        try process.run()
        return process
    }

    private static func makeProcess(_ arguments: [String]) throws -> Process {
        guard let executable else {
            throw PhoneError("adb not found. Install it with: brew install --cask android-platform-tools")
        }
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        return process
    }
}
