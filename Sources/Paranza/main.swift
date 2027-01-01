// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import AppKit
import Combine
import CoreMedia

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private let view = PhoneView()
    private static let frameName = "Phone"

    private var window: DropWindow!
    private var titleBar: TitleBar!
    private var sideBars: [SideBar] = [] // Back on the left, Recents on the right, Home at the bottom
    private lazy var settings = SettingsWindow()
    private var placed = false // by the user, now or the last time
    private lazy var home = HomeWindow()
    private lazy var help = HelpWindow()
    private lazy var debug = DebugWindow()
    private var statistics: Timer?
    private lazy var dropNotice = DropNotice()
    private var dropped: AnyCancellable?
    private var target: Device? // the phone chosen in the home
    private var session = 0 // changes when a phone is opened or closed: what was going on for the one before must stop
    private var phone: Phone?
    private var audio: AudioCapture?
    private let clipboard = ClipboardSync()
    private var lastSerial: String? // once connected: then look for this phone until it is back
    private var (lostAt, triedAt) = (Date.distantPast, Date.distantPast)
    private var delayMeter: DelayMeter? // only if the Playground is installed
    private var offered: Set<String> = [] // the phones asked about the companion: not again each time the Wi-Fi drops
    private var stopping = false
    private var fullScreen = false // or on the way in or out
    private var canLeaveFullScreen = false // macOS ignores the requests on the way
    private var frames = 0
    private var turn: TurnWindow? // only while the phone turns

    func applicationDidFinishLaunching(_ notification: Notification) {
        view.send = { [self] in phone?.send(clipboard.outgoing($0)) }
        view.inUseChanged = { [self] in
            phone?.keepAwake($0)
            delayMeter?.active = $0
        }
        view.keys.isKeyboardOpen = { [self] answer in
            if let keyboard = phone?.softKeyboard { keyboard.ask(answer) } else { answer(true) }
        }
        view.touched = { [self] in delayMeter?.touched(at: $0) }
        view.toggleFullScreen = { [self] in toggleFullPhone(nil) }
        view.swipeEnded = { [self] in settings.swipeEnded(speed: $0, length: $1, shortcut: $2) }
        window = DropWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.receiver = { Phones.shared.online.first { $0.phoneID == Phones.shared.opened } }
        window.acceptFiles()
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
        sideBars = [
            SideBar(above: window, edge: .left, icon: FingertipLayer.image(.back, color: "white"), label: "Back") { [self] in
                [ControlMessage.backOrScreenOn(.down), .backOrScreenOn(.up)].forEach(view.send)
            },
            SideBar(above: window, edge: .right, icon: FingertipLayer.image(.recents, color: "white"), label: "Recent Apps") { [self] in
                ControlMessage.recents.forEach(view.send)
            },
            SideBar(above: window, edge: .bottom, icon: FingertipLayer.image(.home, color: "white"), label: "Home") { [self] in
                ControlMessage.home.forEach(view.send)
            },
        ]
        Phones.shared.open = { [self] in open($0) }
        Phones.shared.start()
        CompanionLink.shared.start()
        _ = MainActor.assumeIsolated { Updates.controller } // starts to look for updates
        dropped = Phones.shared.objectWillChange.merge(with: CompanionLink.shared.objectWillChange)
            .receive(on: DispatchQueue.main).sink { [self] _ in
                dropNotice.update(over: window)
                MainActor.assumeIsolated {
                    _ = showState()
                    DebugLog.shared.noteStates()
                }
            }
        NSApp.activate()
        // Often the phone is already there: then the home would only flash
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [self] in if target == nil { showPhones(nil) } }
        if CommandLine.arguments.contains("--stats") { startStats() }
    }

    // MARK: The home, and the phone chosen there

    @objc func showPhones(_ sender: Any?) {
        home.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    @objc func openSupportPage(_ sender: Any?) { Support.openPage() }

    @MainActor @objc func checkForUpdates(_ sender: Any?) { Updates.controller?.checkForUpdates(sender) }

    @objc func showHelp(_ sender: Any?) { help.makeKeyAndOrderFront(nil) }

    @objc func showDebug(_ sender: Any?) {
        startStats()
        debug.makeKeyAndOrderFront(nil)
    }

    @MainActor @objc func addPhone(_ sender: Any?) {
        showPhones(nil)
        Phones.shared.pairing = true
    }

    /// The phone in front, or the one chosen in the home
    @MainActor private var receiver: Device? {
        window.isKeyWindow ? Phones.shared.online.first { $0.phoneID == Phones.shared.opened } : Phones.shared.current
    }

    @MainActor @objc func sendFiles(_ sender: Any?) {
        guard let device = receiver else { return }
        let panel = NSOpenPanel()
        panel.message = "Choose what to send to \(device.name)"
        panel.prompt = "Send"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        if panel.runModal() == .OK { Phones.shared.send(panel.urls, to: device) }
    }

    @MainActor @objc func installCompanion(_ sender: Any?) {
        if let device = receiver { Phones.shared.send([Companion.file], to: device) }
    }

    @objc func sendShortcut(_ item: NSMenuItem) {
        if let shortcut = item.representedObject as? Flick.Shortcut { view.trigger(shortcut) }
    }

    @objc func closePhoneWindow(_ sender: Any?) { window.close() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows, target == nil { showPhones(nil) }
        return true
    }

    @MainActor private func open(_ device: Device) {
        if target?.phoneID != device.phoneID {
            leavePhone()
            target = device
            Phones.shared.opened = device.phoneID
            Phones.shared.mayOpenAlone = false
            Phones.shared.notice = nil
            UserDefaults.standard.set(device.phoneID, forKey: "lastPhone")
            view.asleep = false
            view.searching = false
            window.title = "Connecting…"
            connect()
        }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        if titleBar.pinned { titleBar.show() }
        Phones.shared.pairing = false
        home.orderOut(nil)
    }

    @MainActor private func leavePhone() {
        session += 1
        if let sheet = window.attachedSheet { window.endSheet(sheet) }
        phone?.stop()
        phone = nil
        clipboard.stop()
        (target, lastSerial, delayMeter) = (nil, nil, nil)
        captureAudio()
        Phones.shared.opened = nil
        view.show(nil, of: "")
        turn?.end()
        titleBar.displayOff = nil
        titleBar.pinned = true
        sideBars.forEach { $0.hide() }
        view.videoSize = nil
        view.videoLayer.sampleBufferRenderer.flush(removingDisplayedImage: true)
    }

    private func connect() {
        guard let target else { return }
        triedAt = .now
        let session = session
        let last = lastSerial ?? target.id
        let serverFile = Bundle.main.resourceURL!.appendingPathComponent("scrcpy-server")
        Thread.detachNewThread { [self] in
            do {
                let phone = try Phone.connect(serverFile: serverFile, last: last, phoneID: target.phoneID)
                let accepted = DispatchQueue.main.sync {
                    guard session == self.session, !stopping else { return false }
                    self.phone = phone
                    lastSerial = phone.serial
                    MainActor.assumeIsolated { DebugLog.shared.add("Video from \(phone.serial), \(phone.codec)") }
                    view.searching = false
                    view.show(nil, of: target.phoneID)
                    phone.keepAwake(view.inUse)
                    window.title = target.name
                    phone.watchKeyboard()
                    clipboard.start(phone)
                    MainActor.assumeIsolated { recognize(phone, target) }
                    titleBar.pinned = false
                    sideBars.forEach { $0.show() }
                    titleBar.displayOff = false // the server turns it on again when it ends
                    return true
                }
                if accepted {
                    var asleep = false, silent = false // only on the main thread
                    phone.watchScreen { awake in
                        asleep = !awake
                        if self.phone === phone, !silent { self.view.asleep = asleep }
                    }
                    phone.watchConnection { now in
                        silent = now
                        guard self.phone === phone else { return }
                        self.view.searching = silent
                        self.view.asleep = silent || asleep // a still picture would look like the phone
                        self.window.title = silent ? "Reconnecting…" : target.name
                    }
                    phone.watchClipboard { self.clipboard.incoming($0, from: phone) }
                    DispatchQueue.global().async { phone.plugKeyboard() }
                    let meter = phone.hasPlayground ? DelayMeter(phone) : nil
                    DispatchQueue.main.async {
                        guard self.phone === phone else { return }
                        meter?.active = self.view.inUse
                        self.delayMeter = meter
                        self.captureAudio()
                    }
                    DispatchQueue.global().async { // the picture must not wait for the answer
                        guard let state = Companion.state(serial: phone.serial) else { return }
                        DispatchQueue.main.async {
                            guard self.phone === phone else { return }
                            if state == .ready {
                                CompanionLink.shared.pair(target.phoneID, serial: phone.serial)
                            } else if state == .unlinked {
                                Phones.shared.linkCompanion(target)
                            } else if Companion.offers {
                                self.offerCompanion(state, target, name: target.name)
                            }
                        }
                    }
                    readVideo(from: phone, meter)
                    meter?.stop()
                } else {
                    phone.stop()
                }
                DispatchQueue.main.async { self.disconnected("The connection to the phone was lost.", session) }
            } catch {
                DispatchQueue.main.async { self.disconnected(error.localizedDescription, session) }
            }
        }
    }

    /// The companion may come later than the phone, or never
    @MainActor private func recognize(_ phone: Phone, _ device: Device) {
        Task {
            while self.phone === phone, !clipboard.trusted {
                let real = await CompanionLink.shared.isReal(device.phoneID, serial: phone.serial)
                guard self.phone === phone else { return }
                if real == true {
                    DebugLog.shared.add("🟢 The Companion confirms that this is the real phone")
                    clipboard.trusted = true
                } else if real == false {
                    DebugLog.shared.add("🔴 This is not the real phone")
                    Phones.shared.disconnect(device)
                    RunLoop.main.perform {
                        let alert = NSAlert()
                        alert.alertStyle = .critical
                        alert.messageText = "This may not be your \(device.name)"
                        alert.informativeText = "Something else on this Wi-Fi may be answering in its place, so Paranza has disconnected it. "
                            + "Connect it again only on a Wi-Fi you trust, or with the cable."
                        alert.runModal()
                    }
                    return
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    @MainActor private func offerCompanion(_ state: Companion.State, _ device: Device, name: String) {
        guard window.attachedSheet == nil, offered.insert(device.phoneID).inserted else { return }
        Companion.offer(state, over: window, phone: name) { Phones.shared.send([Companion.file], to: device) }
    }

    private func captureAudio() {
        audio?.stop()
        audio = AudioCapture.enabled ? phone.map(AudioCapture.init) : nil
    }

    private func readVideo(from phone: Phone, _ meter: DelayMeter?) {
        var converter = VideoConverter(phone.codec)
        let clock = CMClockGetHostTimeClock()
        var rotation: Int?
        while let header = phone.readHeader() {
            switch header {
            case let .session(width, height):
                // The encoder takes longer to start again than the phone to answer
                let old = rotation
                rotation = phone.rotation()
                let quarters = quarterTurn(from: old, to: rotation, landscape: width > height)
                DispatchQueue.main.async {
                    guard self.phone === phone else { return }
                    let wasLandscape = self.view.videoSize == nil ? nil : self.view.landscape
                    self.view.videoSize = VideoSize(width: width, height: height)
                    let turned = wasLandscape.map { $0 != self.view.landscape } ?? false
                    self.fitWindow(NSSize(width: width, height: height), quarters: turned ? quarters : nil)
                }
            case let .media(size, captured):
                guard let packet = phone.read(size) else { return }
                let arrived = CMClockGetTime(clock).seconds
                guard let sample = converter.sampleBuffer(from: packet, showAt: {
                    let time = phone.pacer.showTime(captured: captured, arrived: arrived)
                    meter?.frame(captured: captured, shown: time)
                    return CMTime(seconds: time, preferredTimescale: 1_000_000)
                }) else { continue }
                DispatchQueue.main.async { if self.phone === phone { self.show(sample) } }
            }
        }
    }

    private func show(_ sample: CMSampleBuffer) {
        let renderer = view.videoLayer.sampleBufferRenderer
        if renderer.status == .failed || renderer.requiresFlushToResumeDecoding { renderer.flush() }
        renderer.enqueue(sample)
        turn?.enqueue(sample)
        frames += 1
    }

    /// quarters: how the phone turned, to show it
    private func fitWindow(_ video: NSSize, quarters: Double? = nil) {
        if fullScreen { return leaveFullScreenIfUpright() } // the window is fitted after it
        guard let screen = window.screen ?? NSScreen.main else { return }
        let current = placed && window.screen != nil ? window.frame : nil
        let target = windowFrame(for: video, current: current, in: screen.visibleFrame)
        if let quarters { showTurn(to: target, quarters: quarters) }
        window.contentAspectRatio = video
        window.setFrame(target, display: true)
        placed = true
        window.saveFrame(usingName: Self.frameName)
        window.setFrameAutosaveName(Self.frameName) // from now on, macOS remembers every change
    }

    private func showTurn(to target: NSRect, quarters: Double) {
        turn?.end()
        guard window.isVisible, !window.isMiniaturized, !view.asleep,
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        else { return }
        turn = TurnWindow(view, from: window.frame, to: target, quarters: quarters) { [self] in
            turn = nil
            window.alphaValue = 1
            showBars()
        }
        guard let turn else { return }
        turn.order(.above, relativeTo: window.windowNumber) // but below the fingertip
        CATransaction.flush() // it must be there before the phone hides
        window.alphaValue = 0
        titleBar.hide()
        sideBars.forEach { $0.hide() }
    }

    private func showBars() {
        if titleBar.pinned { titleBar.show() } else { sideBars.forEach { $0.show() } }
    }

    // MARK: Full screen, only for a phone held sideways

    @objc func toggleFullPhone(_ sender: Any?) {
        if view.landscape || fullScreen { window.toggleFullScreen(sender) }
    }

    @MainActor func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(toggleKeyShortcuts): item.state = KeyShortcuts<NSEvent>.enabled ? .on : .off
        case #selector(toggleAudioCapture): item.state = AudioCapture.enabled ? .on : .off
        case #selector(toggleDisplay):
            item.title = titleBar.displayOff == true ? "Turn On Phone Screen" : "Turn Off Phone Screen"
            return titleBar.displayOff != nil
        case #selector(toggleFullPhone):
            item.title = fullScreen ? "Exit Full Screen" : "Enter Full Screen"
            return view.landscape || fullScreen
        case #selector(sendShortcut): return phone != nil
        case #selector(checkForUpdates):
            item.isHidden = Updates.controller == nil
            return Updates.controller?.updater.canCheckForUpdates == true
        case #selector(sendFiles), #selector(installCompanion): return receiver != nil
        default: break
        }
        return true
    }

    private func leaveFullScreenIfUpright() {
        if !view.landscape, canLeaveFullScreen { window.toggleFullScreen(nil) }
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        fullScreen = true
        window.setFrameAutosaveName("") // remember the frame of before
        window.resizeIncrements = NSSize(width: 1, height: 1) // any shape: it replaces the aspect ratio
        turn?.end() // before hiding the bars, which it shows again
        titleBar.hide()
        sideBars.forEach { $0.hide() }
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
        showBars()
    }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        windowDidExitFullScreen(Notification(name: NSWindow.didExitFullScreenNotification))
    }

    @MainActor private func disconnected(_ message: String, _ ended: Int) {
        guard !stopping, ended == session else { return }
        let lost = phone != nil
        if lost { lostAt = .now }
        if lost || lastSerial == nil { DebugLog.shared.add(message) }
        if lost, let target { CompanionLink.shared.renew(target.phoneID) }
        phone?.stop()
        phone = nil
        clipboard.stop()
        captureAudio()
        view.asleep = lastSerial != nil // the mascot waits with the user, over an old picture
        view.searching = true
        titleBar.pinned = true
        sideBars.forEach { $0.hide() }
        titleBar.displayOff = nil
        guard lastSerial != nil else { // never connected
            window.close()
            Phones.shared.notice = .init(.error, "The phone did not open", message)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            guard ended == self.session else { return }
            if let state = self.showState(), !state.isWorthATry(lost: -self.lostAt.timeIntervalSinceNow, tried: -self.triedAt.timeIntervalSinceNow) {
                self.disconnected(message, ended)
            } else {
                self.connect()
            }
        }
        showState()
    }

    /// While the phone which was in the window is not there
    @MainActor @discardableResult private func showState() -> PhoneState? {
        guard let target, lastSerial != nil, phone == nil else { return nil }
        let state = Phones.shared.state(target.phoneID)
        view.show(state, of: target.phoneID)
        window.title = state.title
        return state
    }

    @objc func toggleDisplay(_ sender: Any?) {
        guard let off = titleBar.displayOff else { return }
        phone?.send(.displayPower(on: off))
        titleBar.displayOff = !off
    }

    @objc func toggleKeyShortcuts(_ sender: Any?) {
        KeyShortcuts<NSEvent>.enabled.toggle()
        view.keys.touched() // from the next key, even just after a letter
        titleBar.showKeyShortcuts(KeyShortcuts<NSEvent>.enabled)
        titleBar.showForAWhile()
    }

    @objc func toggleAudioCapture(_ sender: Any?) {
        AudioCapture.enabled.toggle()
        captureAudio()
        titleBar.showAudioCapture(AudioCapture.enabled)
        titleBar.showForAWhile()
    }

    @objc func showSettings(_ sender: Any?) { settings.show(beside: window.isVisible ? window : home) }

    func windowWillMiniaturize(_ notification: Notification) { titleBar.hide() } // from the menu too

    func windowWillClose(_ notification: Notification) {
        let worked = phone != nil && view.videoSize != nil && !view.searching // closed by the user, not by a lost connection
        leavePhone()
        (fullScreen, canLeaveFullScreen) = (false, false) // it may be closed from the home
        view.fullScreenButton.setFullScreen(false)
        for child in window.childWindows ?? [] { // the title bar and the fingertip
            window.removeChildWindow(child)
            child.orderOut(nil)
        }
        settings.close()
        showPhones(nil) // the app quits with its last window
        if worked { DispatchQueue.main.async { [self] in Support.askOnce(over: home) } }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard Phones.shared.isSending else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Paranza is still sending files to the phone"
        alert.informativeText = "If you quit now, some of them may not arrive."
        alert.addButton(withTitle: "Keep Sending")
        alert.addButton(withTitle: "Quit")
        if alert.runModal() == .alertSecondButtonReturn { return .terminateNow }
        if !window.isVisible { showPhones(nil) }
        return .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopping = true
        audio?.stop()
        phone?.stop()
    }

    /// Print the frame rate and the buffer every second, to compare with "scrcpy --print-fps"
    private func startStats() {
        guard statistics == nil else { return }
        var last = frames
        statistics = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [self] _ in
            let renderer = view.videoLayer.sampleBufferRenderer
            let fps = frames - last
            last = frames
            let pacer = phone?.pacer.stats
            renderer.loadVideoPerformanceMetrics { metrics in
                let text = "\(fps) fps, failed: \(renderer.status == .failed), dropped: \(metrics?.numberOfDroppedFrames ?? -1)"
                    + "/\(metrics?.totalNumberOfFrames ?? -1), corrupted: \(metrics?.numberOfCorruptedFrames ?? -1), "
                    + "buffer: \(Int((pacer?.buffer ?? 0) * 1000)) ms, late: \(pacer?.late ?? 0)"
                DispatchQueue.main.async { DebugLog.shared.video = self.phone == nil ? "no phone in the window" : text }
                guard CommandLine.arguments.contains("--stats") else { return }
                print(text)
                fflush(stdout)
            }
        }
    }
}

if CommandLine.arguments.contains("--self-test") {
    selfTest()
    exit(0)
}

// Holding a letter must repeat it, not open the accents popup
// And the View menu has its own Enter Full Screen, for a phone held sideways
UserDefaults.standard.register(defaults: ["ApplePressAndHoldEnabled": false, "NSFullScreenMenuItemEverywhere": false])

NSWindow.allowsAutomaticWindowTabbing = false // or macOS adds the commands of the tabs to the menus

let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApp.mainMenu = MainMenu.make()
NSApp.setActivationPolicy(.regular)
NSApp.run()
