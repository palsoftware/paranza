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
    private let serial: String
    private let socket: Int32
    private let controlSocket: Int32
    // Never block the main thread on the network
    private let sender = DispatchQueue(label: "control")
    private let server: Process
    private var screenLog: Process? // keeps its output open
    private let alive = Pipe() // closed by macOS even if the app crashes

    /// Blocking, must not be called from the main thread
    init(serverFile: URL) throws {
        try Adb.start()
        let serial = try Adb.findDevice()
        self.serial = serial
        try Adb.run("-s", serial, "push", serverFile.path, Self.serverPath)

        let id = String(format: "%08x", UInt32.random(in: 0...0x7fff_ffff))
        let output = try Adb.run("-s", serial, "forward", "tcp:0", "localabstract:scrcpy_\(id)")
        guard let port = UInt16(output) else { throw PhoneError("Invalid adb port: \(output)") }
        defer { _ = try? Adb.run("-s", serial, "forward", "--remove", "tcp:\(port)") }

        server = try Adb.launch(
            "-s", serial, "shell", "CLASSPATH=\(Self.serverPath)", "app_process", "/",
            "com.genymobile.scrcpy.Server", Self.serverVersion, "scid=\(id)", "log_level=info",
            "tunnel_forward=true", "audio=false", "clipboard_autosync=false",
            "power_on=false") // waking the phone is up to the user
        do {
            socket = try Self.connectToServer(port: port, server: server)
        } catch {
            server.terminate()
            throw error
        }
        guard let control = Self.connect(port: port) else {
            Darwin.close(socket)
            server.terminate()
            throw PhoneError("The phone does not accept input.")
        }
        controlSocket = control
        var on: Int32 = 1
        setsockopt(control, IPPROTO_TCP, TCP_NODELAY, &on, socklen_t(MemoryLayout<Int32>.size))
        // Report write errors instead of killing the app
        setsockopt(control, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))

        // Fixed-size field, padded with zeros
        guard let model = Self.read(socket, 64), let codec = Self.read(socket, 4) else {
            Darwin.close(socket)
            Darwin.close(control)
            server.terminate()
            throw PhoneError("The phone closed the connection.")
        }
        guard codec == Array("h264".utf8) else {
            Darwin.close(socket)
            Darwin.close(control)
            server.terminate()
            throw PhoneError("The phone cannot stream its screen.")
        }
        let deviceName = try? Adb.run("-s", serial, "shell", "settings", "get", "global", "device_name")
        if let deviceName, !deviceName.isEmpty, deviceName != "null" {
            name = deviceName
        } else {
            name = String(decoding: model.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    func readHeader() -> PacketHeader? {
        Self.read(socket, PacketHeader.length).flatMap(PacketHeader.init)
    }

    func read(_ count: Int) -> [UInt8]? { Self.read(socket, count) }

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

    /// Unblocks the reader; the server stops by itself once disconnected
    func stop() {
        shutdown(socket, SHUT_RDWR)
        shutdown(controlSocket, SHUT_RDWR)
        server.terminate()
        try? alive.fileHandleForWriting.close() // ends the screen log on the phone too
    }

    /// Follow the screen going on and off, from Android's event log: the server does not tell
    func watchScreen(_ onChange: @escaping (_ awake: Bool) -> Void) {
        let pipe = Pipe()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            // If the log ends, never leave the mascot over a screen which may be on
            let awake = data.isEmpty ? true : Self.isAwake(log: String(decoding: data, as: UTF8.self))
            if let awake { DispatchQueue.main.async { onChange(awake) } }
        }
        // The past events come first, and the last one is the current state. After a long sleep
        // there may be none left, so ask for the state too.
        // adb does not notice a crash of the app, but its input ends: then "cat" returns
        screenLog = try? Adb.launch(
            "-s", serial, "shell", "dumpsys deviceidle get screen; logcat -b events -v raw -s screen_toggled & cat; kill $!",
            input: alive, output: pipe)
    }

    static func isAwake(log: String) -> Bool? {
        let states = ["1": true, "true": true, "0": false, "false": false]
        return log.split(whereSeparator: \.isNewline).compactMap { states[String($0)] }.last
    }

    private static func connect(port: UInt16) -> Int32? {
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
        for _ in 0..<100 where server.isRunning {
            if let fd = connect(port: port) {
                if read(fd, 1) != nil { return fd }
                Darwin.close(fd)
            }
            usleep(100_000)
        }
        throw PhoneError("The scrcpy server did not start on the phone.")
    }

    private static func read(_ fd: Int32, _ count: Int) -> [UInt8]? {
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
    private static let executable = URL(
        fileURLWithPath: ProcessInfo.processInfo.environment["ADB"] ?? "/opt/homebrew/bin/adb")

    static func start() throws {
        guard FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw PhoneError("adb not found. Install it with: brew install --cask android-platform-tools")
        }
        // No pipe here: the adb daemon would keep it open forever
        try launch("start-server").waitUntilExit()
    }

    /// shortcut: takes the first phone, add a picker to support several phones
    static func findDevice() throws -> String {
        for attempt in 0..<10 {
            if attempt > 0 { sleep(1) }
            for line in try run("devices").split(separator: "\n") {
                let fields = line.split(separator: "\t")
                if fields.count == 2, fields[1] == "device" { return String(fields[0]) }
            }
        }
        throw PhoneError("No phone found. Unlock it, turn on Wireless debugging, and check that it is on the same Wi-Fi network as this Mac.")
    }

    @discardableResult
    static func run(_ arguments: String...) throws -> String {
        let pipe = Pipe()
        let process = makeProcess(arguments)
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw PhoneError("adb: \(output)") }
        return output
    }

    @discardableResult
    static func launch(
        _ arguments: String..., input: Any = FileHandle.nullDevice, output: Any = FileHandle.standardError
    ) throws -> Process {
        let process = makeProcess(arguments)
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.standardError
        try process.run()
        return process
    }

    private static func makeProcess(_ arguments: [String]) -> Process {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        return process
    }
}
