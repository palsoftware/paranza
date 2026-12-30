// Adapted from DroidMirroring (https://github.com/matyle/droidMirroring-mac), and changed for Paranza.
// Copyright 2026 matyle and macDros contributors. Licensed under the Apache License, Version 2.0.

import SwiftUI

/// The colors of the home, and of the window to pair a phone
enum Theme {
    private static func color(dark: UInt32, light: UInt32, darkAlpha: Double = 1, lightAlpha: Double = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let rgb = isDark ? dark : light
            return NSColor(
                srgbRed: Double(rgb >> 16 & 0xff) / 255, green: Double(rgb >> 8 & 0xff) / 255, blue: Double(rgb & 0xff) / 255,
                alpha: isDark ? darkAlpha : lightAlpha)
        })
    }

    static let canvas = color(dark: 0x161413, light: 0xF1EEEC)
    static let tile = color(dark: 0x24201E, light: 0xFFFFFF)
    static let raised = color(dark: 0x352F2C, light: 0xF1EDEA)
    static let line = color(dark: 0xFFFFFF, light: 0x000000, darkAlpha: 0.13, lightAlpha: 0.11)
    static let ink = color(dark: 0xFAF8F7, light: 0x1D1816)
    static let ink2 = color(dark: 0xB3AAA5, light: 0x6A605B)
    /// The one of the octopus, darker behind white text
    static let accent = color(dark: 0xFF8A66, light: 0xC2451F)
    static let accentFill = color(dark: 0xC94A24, light: 0xC2451F)
    static let warning = color(dark: 0xF2B968, light: 0x9A5B0B)
}

struct SmallLabel: View {
    let text: String
    var color = Theme.ink2
    init(_ text: String, color: Color = Theme.ink2) { (self.text, self.color) = (text, color) }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            .tracking(0.65)
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

struct Tile<Content: View>: View {
    var dashed = false
    var padding = 18.0
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(shape.fill(Theme.tile))
            .overlay(shape.strokeBorder(Theme.line, style: StrokeStyle(lineWidth: dashed ? 1.2 : 0.5, dash: dashed ? [6, 5] : [])))
    }
}

/// A setting on one line: its name, a thin line, and whether it is on
struct SwitchRow: View {
    let title: String
    let on: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 10) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1).layoutPriority(1)
                Rectangle().fill(Theme.line).frame(minWidth: 18, maxHeight: 1)
                Text(on ? "On" : "Off")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(on ? Theme.accent : Theme.ink2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

struct PillStyle: ButtonStyle {
    var main = false
    var height = 36.0
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: main ? 13 : 12, weight: main ? .bold : .semibold))
            .foregroundStyle(main ? .white : Theme.ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, main ? 18 : 13)
            .frame(height: height)
            .background(Capsule(style: .continuous).fill(main ? Theme.accentFill : Theme.raised))
            .opacity(enabled ? configuration.isPressed ? 0.8 : 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// What is happening, or what went wrong
struct NoticeRow: View {
    let notice: Phones.Notice

    var body: some View {
        HStack(spacing: 12) {
            if notice.level == .working {
                ProgressView().controlSize(.small)
            } else {
                let (icon, color): (String, Color) = switch notice.level {
                case .success: ("checkmark.circle.fill", .green)
                case .warning: ("exclamationmark.triangle.fill", Theme.warning)
                case .error: ("xmark.octagon.fill", .red)
                default: ("info.circle", Theme.ink2)
                }
                Image(systemName: icon).foregroundStyle(color)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(notice.title).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.ink)
                if !notice.detail.isEmpty {
                    Text(notice.detail)
                        .font(.system(size: 11.5)).foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The octopus of Paranza
struct Mascot: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let mascot = MascotLayer()
        mascot.backgroundColor = nil
        view.layer = mascot // set before wantsLayer: the view hosts this layer
        view.wantsLayer = true
        mascot.start()
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}
