// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import AVFoundation
import AppKit
import VideoToolbox

/// How the phone turned, in quarters: 1 is counterclockwise, -1 clockwise. Android counts its
/// rotations counterclockwise too. Without a clear answer, it is held sideways as most people do.
/// shortcut: from one side straight to the other the video keeps its size, so nobody tells: the next
/// turn may go the wrong way. Follow the rotation with a log if it matters.
func quarterTurn(from old: Int?, to new: Int?, landscape: Bool) -> Double {
    if let old, let new, (new - old) % 2 != 0 { return (new - old + 4) % 4 == 1 ? 1 : -1 }
    return landscape ? 1 : -1
}

/// The phone while it turns, as in a hand: its last picture turns with it and fades into the new
/// one, which ends upright. The window of the phone cannot turn, so this one takes its place.
final class TurnWindow: NSWindow {
    private static let duration = 0.55, fade = 0.25

    private let video = AVSampleBufferDisplayLayer()
    private let picture = CALayer()
    private let start = CACurrentMediaTime()
    private var fading = false
    private var finish: (() -> Void)?

    /// Nil without a picture to turn
    init?(_ view: PhoneView, from old: NSRect, to new: NSRect, quarters: Double, finish: @escaping () -> Void) {
        var image: CGImage?
        guard let last = view.videoLayer.sampleBufferRenderer.displayedPixelBuffer(),
            VTCreateCGImageFromCVPixelBuffer(last, options: nil, imageOut: &image) == noErr, let image
        else { return nil }
        self.finish = finish
        // Room for the corners on the way, and for the shadow
        let margin = max(hypot(old.width, old.height), hypot(new.width, new.height)) / 2 + 80
        let area = NSRect(
            x: min(old.midX, new.midX), y: min(old.midY, new.midY),
            width: abs(old.midX - new.midX), height: abs(old.midY - new.midY)).insetBy(dx: -margin, dy: -margin)
        super.init(contentRect: area, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true

        let body = CALayer()
        body.bounds = CGRect(origin: .zero, size: new.size)
        body.position = CGPoint(x: new.midX - area.minX, y: new.midY - area.minY)
        body.cornerRadius = 10 // as the windows of macOS
        body.masksToBounds = true
        body.backgroundColor = .black
        video.frame = body.bounds
        video.controlTimebase = view.videoLayer.controlTimebase
        picture.bounds = CGRect(x: 0, y: 0, width: new.height, height: new.width)
        picture.position = CGPoint(x: new.width / 2, y: new.height / 2)
        picture.transform = CATransform3DMakeRotation(quarters * .pi / 2, 0, 0, 1)
        picture.contents = image
        body.addSublayer(video)
        body.addSublayer(picture)

        // On a layer which does not turn, so it always falls down; not on the first one, where AppKit
        // removes it. The values are those of macOS, measured, for a window in use or not
        let shadow = CALayer()
        let key = view.window?.isKeyWindow == true
        shadow.shadowOpacity = key ? 0.7 : 0.46
        shadow.shadowRadius = key ? 20 : 11
        shadow.shadowOffset = CGSize(width: 0, height: key ? -18 : -7)
        shadow.addSublayer(body)
        let content = NSView()
        content.layer = CALayer() // set before wantsLayer: the view hosts this layer
        content.wantsLayer = true
        content.layer?.addSublayer(shadow)
        contentView = content

        // Slow, fast, slow: as a wrist
        let turn = CAAnimationGroup()
        turn.animations = [
            Self.animation("transform.rotation.z", from: -quarters * .pi / 2),
            Self.animation("transform.scale", from: max(old.width, old.height) / max(new.width, new.height)),
            Self.animation("position", from: CGPoint(x: old.midX - area.minX, y: old.midY - area.minY)),
        ]
        turn.duration = Self.duration
        turn.timingFunction = CAMediaTimingFunction(controlPoints: 0.45, 0, 0.2, 1)
        turn.fillMode = .backwards
        body.add(turn, forKey: "turn")
        end(at: start + 2) // even if no picture ever comes
    }

    private static func animation(_ keyPath: String, from value: Any) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: keyPath)
        animation.fromValue = value
        return animation
    }

    /// The first new frame starts the fade, when it is time to show it
    func enqueue(_ sample: CMSampleBuffer) {
        video.sampleBufferRenderer.enqueue(sample)
        guard !fading else { return }
        fading = true
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.toValue = 0
        fade.duration = Self.fade
        // Both are on the clock of the Mac. Not before the turn is visible
        fade.beginTime = max(sample.presentationTimeStamp.seconds, start + 0.12)
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        picture.add(fade, forKey: "fade")
        end(at: max(fade.beginTime + fade.duration, start + Self.duration))
    }

    private func end(at time: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + time - CACurrentMediaTime()) { [weak self] in self?.end() }
    }

    /// Give its place back to the window of the phone
    func end() {
        guard let finish else { return }
        self.finish = nil
        finish()
        // Not in the same instant, or neither of the two may be visible
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { self.orderOut(nil) }
    }
}
