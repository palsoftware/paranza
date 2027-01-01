// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import SwiftUI

/// Opens beside the phone, to try a value on it while changing it
final class SettingsWindow: NSPanel {
    private let panes = SettingsPanes()

    init() {
        super.init(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = .fullScreenAuxiliary // beside the phone in full screen too
        toolbarStyle = .preference
        contentViewController = panes
        panes.fitWindow()
    }

    func show(beside phone: NSWindow) {
        if !isVisible, let screen = phone.screen?.visibleFrame {
            setFrameOrigin(panelOrigin(for: frame.size, beside: phone.frame, in: screen))
        }
        makeKeyAndOrderFront(nil)
    }

    func swipeEnded(speed: Double, length: Double, shortcut: Flick.Shortcut?) {
        LastSwipe.shared.swipe = (speed, length, shortcut)
    }
}

/// The panes, chosen in the toolbar. The window opens on the last one.
private final class SettingsPanes: NSTabViewController {
    private static let lastKey = "settingsPane"

    override func viewDidLoad() {
        super.viewDidLoad()
        tabStyle = .toolbar
        transitionOptions = [] // the window changes height, its content must not fade meanwhile
        add("General", "gearshape", GeneralPane())
        add("Gestures", "hand.draw", GesturesPane())
        add("Video", "play.rectangle", VideoPane())
        add("Advanced", "gearshape.2", AdvancedPane())
        let last = UserDefaults.standard.integer(forKey: Self.lastKey)
        if tabViewItems.indices.contains(last) { selectedTabViewItemIndex = last }
    }

    private func add(_ title: String, _ icon: String, _ pane: some View) {
        let content = NSHostingController(rootView: pane
            .formStyle(.grouped).scrollDisabled(true).fixedSize(horizontal: false, vertical: true)
            .frame(width: 440).tint(Theme.accent))
        content.title = title
        let item = NSTabViewItem(viewController: content)
        item.label = title
        item.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
        addTabViewItem(item)
    }

    override func tabView(_ tabView: NSTabView, didSelect item: NSTabViewItem?) {
        super.tabView(tabView, didSelect: item)
        guard view.window != nil else { return } // still adding the panes
        UserDefaults.standard.set(selectedTabViewItemIndex, forKey: Self.lastKey)
        fitWindow()
    }

    /// The height of the pane. The toolbar stays where it is.
    func fitWindow() {
        guard let window = view.window, let pane = tabViewItems[selectedTabViewItemIndex].viewController?.view else { return }
        window.title = tabViewItems[selectedTabViewItemIndex].label
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: pane.fittingSize))
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        window.setFrame(frame, display: true, animate: window.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
}

/// A switch whose change is made by the app delegate, which has more to do than saving it
private func toggle(_ value: Bool, _ action: Selector) -> Binding<Bool> {
    Binding(get: { value }, set: { _ in NSApp.sendAction(action, to: nil, from: nil) })
}

private struct GeneralPane: View {
    @AppStorage(Phones.opensAloneKey) private var opensAlone = true
    @AppStorage(Phones.reconnectsKey) private var reconnects = true
    @AppStorage("captureAudio") private var audio = AudioCapture.enabled
    @AppStorage("keyShortcuts") private var keys = KeyShortcuts<NSEvent>.enabled
    @AppStorage(ClipboardSync.enabledKey) private var clipboard = true
    @AppStorage(Companion.offerKey) private var companion = true
    @ObservedObject private var phones = Phones.shared
    @ObservedObject private var link = CompanionLink.shared
    @State private var clipboardBlocked = ClipboardSync.blocked
    @State private var updates = Updates.controller?.updater.automaticallyChecksForUpdates ?? false

    var body: some View {
        Form {
            Section {
                Toggle("Open the phone as soon as it is found", isOn: $opensAlone)
                Toggle("Connect again to the phones already paired", isOn: $reconnects)
                    .onChange(of: reconnects) { Phones.shared.schedule() }
            }
            Section {
                Toggle("Offer to install Paranza Companion", isOn: $companion)
                LabeledContent {
                    Button("Install") { NSApp.sendAction(#selector(AppDelegate.installCompanion), to: nil, from: nil) }
                        .disabled(phones.current == nil)
                        .accessibilityLabel("Install Paranza Companion")
                } label: {
                    Text("Paranza Companion")
                    Text(link.states.isEmpty ? "Not connected" : "Connected")
                }
            }
            Section {
                Toggle(isOn: toggle(audio, #selector(AppDelegate.toggleAudioCapture))) {
                    Text("Play the sound of the phone on this Mac")
                    Text("When this is off, the sound stays on the phone.")
                }
                Toggle(isOn: $clipboard) {
                    Text("Share the clipboard with the phone")
                    // Both take two lines: the window does not change height by itself
                    if clipboardBlocked {
                        Text("macOS does not let Paranza read what you copy on the Mac. Choose Allow in [Paste from Other Apps](\(ClipboardSync.privacySettings)).")
                    } else {
                        Text("Over Wi-Fi, it needs Paranza Companion to recognize your phone. Without it, or when this is off, the Mac sends its text only with Cmd+V.")
                    }
                }
                Toggle(isOn: toggle(keys, #selector(AppDelegate.toggleKeyShortcuts))) {
                    Text("Keyboard shortcuts")
                    Text("Space for home, Backspace for back, N for the notifications and R for the recent apps, while you are not writing on the phone.")
                }
            }
            if let updater = Updates.controller?.updater {
                Toggle("Look for new versions of Paranza", isOn: $updates)
                    .onChange(of: updates) { updater.automaticallyChecksForUpdates = updates }
            }
        }
        // Back from System Settings
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            clipboardBlocked = ClipboardSync.blocked
        }
    }
}

private final class LastSwipe: ObservableObject {
    static let shared = LastSwipe()
    @Published var swipe: (speed: Double, length: Double, shortcut: Flick.Shortcut?)?
}

private struct GesturesPane: View {
    @ObservedObject private var last = LastSwipe.shared
    @AppStorage("backSwipeSpeed") private var speed = Flick.shortcutSpeed
    @AppStorage("swipeLength") private var length = Flick.shortcutLength

    var body: some View {
        Form {
            Section {
                ValueSlider(title: "Speed", low: "Gentle", high: "Fast", range: Flick.shortcutSpeeds, value: $speed)
                ValueSlider(title: "Length", low: "Short", high: "Long", range: Flick.shortcutLengths, value: $length)
                LabeledContent("Your last swipe") { Text(description).monospacedDigit() }
            } header: {
                Text("Swipes that count as shortcuts")
            } footer: {
                Text("Two fingers: sideways to go back, up to go home, down for the notifications. Three fingers up show the recent apps, at any speed.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var description: String {
        guard let swipe = last.swipe else { return "Try one on the phone" }
        let result = switch swipe.shortcut {
        case .back: "Back"
        case .home: "Home"
        case .notifications: "Notifications"
        case .recents: "Recent apps"
        case nil: "Not a shortcut"
        }
        return "\(result) · speed \(Int(swipe.speed)), length \(Int(swipe.length))"
    }
}

private struct VideoPane: View {
    @AppStorage("automaticBuffer") private var automatic = Pacer.automatic
    @AppStorage("videoBuffer") private var buffer = Pacer.buffer

    var body: some View {
        Form {
            Section {
                Toggle("Follow the Wi-Fi", isOn: $automatic)
                ValueSlider(
                    title: "Buffer", low: "Less delay", high: "Smoother",
                    range: (Pacer.buffers.lowerBound * 1000)...(Pacer.buffers.upperBound * 1000), step: 10, unit: " ms",
                    value: Binding(get: { buffer * 1000 }, set: { buffer = $0 / 1000 }))
                    .disabled(automatic)
            } footer: {
                Text("Video and sound wait a little before they play, to keep the motion even when the Wi-Fi is not.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct AdvancedPane: View {
    @AppStorage("debugPointer") private var pointer = TouchMarkerLayer.enabled

    var body: some View {
        Form {
            Toggle(isOn: $pointer) {
                Text("Show where the phone is really touched")
                Text("An orange ring, for debugging. A long swipe lifts and lands again at the edges.")
            }
        }
    }
}

/// A slider with its value, and what its two ends mean
private struct ValueSlider: View {
    let title: String, low: String, high: String
    let range: ClosedRange<Double>
    var step = 1.0
    var unit = ""
    @Binding var value: Double

    var body: some View {
        VStack(spacing: 4) {
            LabeledContent(title) { Text("\(Int(value.rounded()))\(unit)").monospacedDigit() }.accessibilityHidden(true)
            HStack {
                // Not the labels of the slider: in a form those become buttons, with a pale tint
                Text(low).font(.callout).foregroundStyle(.secondary).accessibilityHidden(true)
                // Rounded here: with its own step, the slider would draw a mark for each value
                Slider(value: Binding(get: { value }, set: { value = ($0 / step).rounded() * step }), in: range) { Text(title) }
                    .labelsHidden()
                    .accessibilityValue("\(Int(value.rounded()))\(unit)")
                Text(high).font(.callout).foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
    }
}
