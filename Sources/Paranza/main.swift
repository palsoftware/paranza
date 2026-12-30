import AppKit
import CoreMedia

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private let view = PhoneView()
    private static let frameName = "Phone"

    private var window: NSWindow!
    private var titleBar: TitleBar!
    private lazy var settings = SettingsWindow()
    private var placed = false // by the user, now or the last time
    private var phone: Phone?
    private var delayMeter: DelayMeter? // only if the Playground is installed
    private var stopping = false
    private var fullScreen = false // or on the way in or out
    private var canLeaveFullScreen = false // macOS ignores the requests on the way
    private var frames = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        view.send = { [self] in phone?.send($0) }
        view.inUseChanged = { [self] in
            phone?.keepAwake($0)
            delayMeter?.active = $0
        }
        view.touched = { [self] in delayMeter?.touched(at: $0) }
        view.toggleFullScreen = { [self] in toggleFullPhone(nil) }
        view.swipeEnded = { [self] in settings.swipeEnded(speed: $0, length: $1, shortcut: $2) }
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = "Connecting…"
        window.contentView = view
        window.makeFirstResponder(view)
        window.delegate = self
        window.isReleasedWhenClosed = false
        // No border, but still the shadow, the corners and the resizing of a normal window. The hidden
        // title bar must not take the touches at the top of the phone, nor move the window.
        window.standardWindowButton(.closeButton)?.superview?.superview?.isHidden = true
        window.isMovable = false
        window.backgroundColor = .black // around the phone in full screen
        window.center()
        placed = window.setFrameUsingName(Self.frameName)
        titleBar = TitleBar(above: window)
        window.makeKeyAndOrderFront(nil)
        titleBar.show()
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
                    phone.keepAwake(view.inUse)
                    window.title = phone.name
                    titleBar.pinned = false
                    titleBar.displayOff = false // the server turns it on again when it ends
                    return !stopping
                }
                if accepted {
                    phone.watchScreen { awake in
                        if self.phone === phone { self.view.asleep = !awake }
                    }
                    let meter = phone.hasPlayground ? DelayMeter(phone) : nil
                    DispatchQueue.main.async {
                        meter?.active = self.view.inUse
                        self.delayMeter = meter
                    }
                    readVideo(from: phone, meter)
                    meter?.stop()
                } else {
                    phone.stop()
                }
                DispatchQueue.main.async { self.disconnected("The connection to the phone was lost.") }
            } catch {
                DispatchQueue.main.async { self.disconnected(error.localizedDescription) }
            }
        }
    }

    private func readVideo(from phone: Phone, _ meter: DelayMeter?) {
        var converter = H264Converter()
        var pacer = Pacer()
        let clock = CMClockGetHostTimeClock()
        while let header = phone.readHeader() {
            switch header {
            case let .session(width, height):
                DispatchQueue.main.async {
                    self.view.videoSize = VideoSize(width: width, height: height)
                    self.fitWindow(NSSize(width: width, height: height))
                }
            case let .media(size, captured):
                guard let packet = phone.read(size) else { return }
                let arrived = CMClockGetTime(clock).seconds
                guard let sample = converter.sampleBuffer(from: packet, showAt: {
                    let time = pacer.showTime(captured: captured, arrived: arrived)
                    meter?.frame(captured: captured, shown: time)
                    return CMTime(seconds: time, preferredTimescale: 1_000_000)
                }) else { continue }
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
        if fullScreen { return leaveFullScreenIfUpright() } // the window is fitted after it
        guard let screen = window.screen ?? NSScreen.main else { return }
        let current = placed && window.screen != nil ? window.frame : nil
        window.contentAspectRatio = video
        window.setFrame(windowFrame(for: video, current: current, in: screen.visibleFrame), display: true)
        placed = true
        window.saveFrame(usingName: Self.frameName)
        window.setFrameAutosaveName(Self.frameName) // from now on, macOS remembers every change
    }

    // MARK: Full screen, only for a phone held sideways

    @objc func toggleFullPhone(_ sender: Any?) {
        if view.landscape || fullScreen { window.toggleFullScreen(sender) }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action != #selector(toggleFullPhone) || view.landscape || fullScreen
    }

    private func leaveFullScreenIfUpright() {
        if !view.landscape, canLeaveFullScreen { window.toggleFullScreen(nil) }
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        fullScreen = true
        window.setFrameAutosaveName("") // remember the frame of before
        window.resizeIncrements = NSSize(width: 1, height: 1) // any shape: it replaces the aspect ratio
        titleBar.hide()
        view.fullScreenButton.setFullScreen(true)
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        DispatchQueue.main.async { [self] in // now it is still on the way
            canLeaveFullScreen = true
            leaveFullScreenIfUpright()
        }
    }

    func windowWillExitFullScreen(_ notification: Notification) { canLeaveFullScreen = false }

    func windowDidExitFullScreen(_ notification: Notification) {
        fullScreen = false
        view.fullScreenButton.setFullScreen(false)
        if let video = view.videoSize { fitWindow(NSSize(width: video.width, height: video.height)) }
        if titleBar.pinned { titleBar.show() }
    }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        windowDidExitFullScreen(Notification(name: NSWindow.didExitFullScreenNotification))
    }

    private func disconnected(_ message: String) {
        guard !stopping else { return }
        phone?.stop()
        phone = nil
        view.asleep = false
        window.title = "Paranza"
        titleBar.pinned = true
        titleBar.displayOff = nil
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

    @objc func toggleDisplay(_ sender: Any?) {
        guard let off = titleBar.displayOff else { return }
        phone?.send(.displayPower(on: off))
        titleBar.displayOff = !off
    }

    @objc func showSettings(_ sender: Any?) { settings.show(beside: window) }

    func windowWillClose(_ notification: Notification) {
        for child in window.childWindows ?? [] { // the title bar and the fingertip
            window.removeChildWindow(child)
            child.orderOut(nil)
        }
        settings.close() // the app quits with its last window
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
appItem.submenu!.addItem(withTitle: "Settings…", action: #selector(AppDelegate.showSettings), keyEquivalent: ",")
let fullItem = appItem.submenu!.addItem(withTitle: "Toggle Full Screen", action: #selector(AppDelegate.toggleFullPhone), keyEquivalent: "f")
fullItem.keyEquivalentModifierMask = [.command, .control]
appItem.submenu!.addItem(.separator())
appItem.submenu!.addItem(withTitle: "Quit Paranza", action: #selector(NSApplication.terminate), keyEquivalent: "q")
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
