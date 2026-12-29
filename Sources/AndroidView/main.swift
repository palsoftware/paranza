import AppKit
import CoreMedia

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let view = PhoneView()
    private var window: NSWindow!
    private var phone: Phone?
    private var stopping = false
    private var frames = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        view.send = { [self] in phone?.send($0) }
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Connecting…"
        window.contentView = view
        window.makeFirstResponder(view)
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        connect()
        if CommandLine.arguments.contains("--stats") { startStats() }
    }

    private func connect() {
        let serverFile = Bundle.main.resourceURL!.appendingPathComponent("scrcpy-server")
        Thread.detachNewThread { [self] in
            do {
                let phone = try Phone(serverFile: serverFile)
                let accepted = DispatchQueue.main.sync {
                    self.phone = phone
                    window.title = phone.name
                    return !stopping
                }
                if accepted { readVideo(from: phone) } else { phone.stop() }
                DispatchQueue.main.async { self.disconnected("The connection to the phone was lost.") }
            } catch {
                DispatchQueue.main.async { self.disconnected(error.localizedDescription) }
            }
        }
    }

    private func readVideo(from phone: Phone) {
        var converter = H264Converter()
        while let header = phone.readHeader() {
            switch header {
            case let .session(width, height):
                DispatchQueue.main.async {
                    self.view.videoSize = VideoSize(width: width, height: height)
                    self.fitWindow(NSSize(width: width, height: height))
                }
            case let .media(size):
                guard let packet = phone.read(size) else { return }
                guard let sample = converter.sampleBuffer(from: packet) else { continue }
                DispatchQueue.main.async { self.show(sample) }
            }
        }
    }

    private func show(_ sample: CMSampleBuffer) {
        let renderer = view.videoLayer.sampleBufferRenderer
        if renderer.status == .failed || renderer.requiresFlushToResumeDecoding { renderer.flush() }
        renderer.enqueue(sample)
        frames += 1
    }

    private func fitWindow(_ video: NSSize) {
        let claude = claudeWindowFrame()
        let claudeScreen = claude.flatMap { claude in
            NSScreen.screens.first { $0.frame.contains(NSPoint(x: claude.midX, y: claude.midY)) }
        }
        guard let screen = claudeScreen ?? window.screen ?? NSScreen.main else { return }
        let available = window.contentRect(forFrameRect: screen.visibleFrame).size
        let scale = min(available.width * 0.9 / video.width, available.height * 0.9 / video.height, 1)
        window.contentAspectRatio = video
        window.setContentSize(NSSize(width: video.width * scale, height: video.height * scale))
        if let claude {
            window.setFrameOrigin(origin(for: window.frame.size, beside: claude, in: screen.visibleFrame))
        } else {
            window.center()
        }
    }

    private func disconnected(_ message: String) {
        guard !stopping else { return }
        phone?.stop()
        phone = nil
        window.title = "AndroidView"
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "Try Again")
        alert.addButton(withTitle: "Quit")
        if alert.runModal() == .alertFirstButtonReturn {
            window.title = "Connecting…"
            connect()
        } else {
            NSApp.terminate(nil)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        stopping = true
        phone?.stop()
    }

    /// Print the frame rate every second, to compare with "scrcpy --print-fps"
    private func startStats() {
        var last = 0
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [self] _ in
            let renderer = view.videoLayer.sampleBufferRenderer
            let fps = frames - last
            last = frames
            renderer.loadVideoPerformanceMetrics { metrics in
                print("\(fps) fps, failed: \(renderer.status == .failed), dropped: \(metrics?.numberOfDroppedFrames ?? -1)"
                    + "/\(metrics?.totalNumberOfFrames ?? -1), corrupted: \(metrics?.numberOfCorruptedFrames ?? -1)")
                fflush(stdout)
            }
        }
    }
}

if CommandLine.arguments.contains("--self-test") {
    selfTest()
    exit(0)
}

let menu = NSMenu()
let appItem = menu.addItem(withTitle: "", action: nil, keyEquivalent: "")
appItem.submenu = NSMenu()
appItem.submenu!.addItem(withTitle: "Quit AndroidView", action: #selector(NSApplication.terminate), keyEquivalent: "q")
let editItem = menu.addItem(withTitle: "", action: nil, keyEquivalent: "")
editItem.submenu = NSMenu(title: "Edit")
editItem.submenu!.addItem(withTitle: "Paste to Phone", action: #selector(PhoneView.paste), keyEquivalent: "v")
// Holding a letter must repeat it, not open the accents popup
UserDefaults.standard.register(defaults: ["ApplePressAndHoldEnabled": false])

let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApp.mainMenu = menu
NSApp.setActivationPolicy(.regular)
NSApp.run()
