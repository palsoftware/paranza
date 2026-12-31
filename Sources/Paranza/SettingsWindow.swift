import AppKit

/// Opens beside the phone, to try a value on it while changing it
final class SettingsWindow: NSPanel {
    private let debugPointer = NSButton(
        checkboxWithTitle: "Show where the phone is really touched", target: nil, action: nil)
    private let automaticBuffer = NSButton(checkboxWithTitle: "Follow the Wi-Fi", target: nil, action: nil)
    private let buffer = SliderRow(
        "Video and sound buffer", "Less delay", "Smoother", (Pacer.buffers.lowerBound * 1000)...(Pacer.buffers.upperBound * 1000),
        step: 10, unit: " ms", value: Pacer.buffer * 1000) { Pacer.buffer = $0 / 1000 }
    private let lastSwipe = NSTextField(labelWithString: "Swipe on the phone to see your speed.")

    init() {
        super.init(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        title = "Settings"
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = .fullScreenAuxiliary // beside the phone in full screen too

        let heading = Self.heading("Fast swipes")
        let gestures = Self.small(
            "Two fingers: sideways to go back, up to go home, down for the notifications. (Three fingers up show the recent apps, at any speed.)")
        gestures.lineBreakMode = .byWordWrapping
        gestures.maximumNumberOfLines = 0
        gestures.preferredMaxLayoutWidth = 300
        let speed = SliderRow(
            "Speed needed for the fast swipes", "Gentle swipe", "Fast swipe", Flick.shortcutSpeeds,
            value: Flick.shortcutSpeed) { Flick.shortcutSpeed = $0 }
        let length = SliderRow(
            "Length needed for the swipes", "Short swipe", "Long swipe", Flick.shortcutLengths,
            value: Flick.shortcutLength) { Flick.shortcutLength = $0 }
        lastSwipe.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        lastSwipe.textColor = .secondaryLabelColor

        let bufferHeading = Self.heading("Hold video and sound, for even motion")
        automaticBuffer.target = self
        automaticBuffer.action = #selector(automaticBufferChanged)
        automaticBuffer.state = Pacer.automatic ? .on : .off
        buffer.isEnabled = !Pacer.automatic

        let debugHeading = Self.heading("Debug")
        debugPointer.target = self
        debugPointer.action = #selector(debugPointerChanged)
        debugPointer.state = TouchMarkerLayer.enabled ? .on : .off

        let stack = NSStackView(views: [
            heading, gestures, speed, length, lastSwipe, bufferHeading, automaticBuffer, buffer,
            debugHeading, debugPointer,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.setCustomSpacing(24, after: lastSwipe)
        stack.setCustomSpacing(24, after: buffer)
        contentView = stack
        for view in [speed, length, buffer, lastSwipe] { view.widthAnchor.constraint(equalToConstant: 300).isActive = true }
        setContentSize(stack.fittingSize)
    }

    func show(beside phone: NSWindow) {
        if !isVisible, let screen = phone.screen?.visibleFrame {
            setFrameOrigin(panelOrigin(for: frame.size, beside: phone.frame, in: screen))
        }
        makeKeyAndOrderFront(nil)
    }

    func swipeEnded(speed: Double, length: Double, shortcut: Flick.Shortcut?) {
        let result = switch shortcut {
        case .back: "back"
        case .home: "home"
        case .notifications: "notifications"
        case .recents: "recent apps"
        case nil: "normal"
        }
        lastSwipe.stringValue = "Last: speed \(Int(speed)), length \(Int(length)), \(result)"
        lastSwipe.textColor = shortcut != nil ? .controlAccentColor : .secondaryLabelColor
    }

    @objc private func automaticBufferChanged() {
        Pacer.automatic = automaticBuffer.state == .on
        buffer.isEnabled = !Pacer.automatic
    }

    @objc private func debugPointerChanged() { TouchMarkerLayer.enabled = debugPointer.state == .on }

    private static func heading(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        return label
    }

    fileprivate static func small(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .secondaryLabelColor
        return label
    }
}

/// A slider, and under it what its two ends mean, with its value in the middle
private final class SliderRow: NSStackView {
    private let slider: NSSlider
    private let label = NSTextField(labelWithString: "")
    private let step: Double
    private let unit: String
    private let changed: (Double) -> Void

    init(
        _ name: String, _ low: String, _ high: String, _ range: ClosedRange<Double>, step: Double = 1, unit: String = "",
        value: Double, changed: @escaping (Double) -> Void
    ) {
        slider = NSSlider(value: value, minValue: range.lowerBound, maxValue: range.upperBound, target: nil, action: nil)
        (self.step, self.unit, self.changed) = (step, unit, changed)
        super.init(frame: .zero)
        slider.target = self
        slider.action = #selector(moved)
        slider.setAccessibilityLabel(name)
        label.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        let ends = NSStackView()
        ends.setViews([SettingsWindow.small(low)], in: .leading)
        ends.setViews([label], in: .center)
        ends.setViews([SettingsWindow.small(high)], in: .trailing)
        orientation = .vertical
        spacing = 4
        for view in [slider, ends] {
            addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        }
        showValue()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    var isEnabled: Bool {
        get { slider.isEnabled }
        set {
            slider.isEnabled = newValue
            label.textColor = newValue ? .labelColor : .disabledControlTextColor
        }
    }

    private var value: Double { (slider.doubleValue / step).rounded() * step }
    private func showValue() { label.stringValue = "\(Int(value))\(unit)" }

    @objc private func moved() {
        changed(value)
        showValue()
    }
}
