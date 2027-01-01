// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import AppKit

/// An 8-bit octopus. It covers the video while the phone sleeps: it dozes, then wakes up and waves.
/// With a pose, it tells what is happening: in a notice, or that Paranza is looking for the phone.
final class MascotLayer: CALayer {
    enum Pose: CaseIterable { case ready, carrying, pointing, cheering, fainted, searching }

    private static let color = CGColor(red: 1, green: 0.54, blue: 0.4, alpha: 1)
    private static let colors: [Character: CGColor] = [
        "#": color, "o": CGColor(red: 0.85, green: 0.63, blue: 0.4, alpha: 1), "-": CGColor(red: 0.95, green: 0.87, blue: 0.7, alpha: 1),
        "=": CGColor(red: 0.55, green: 0.6, blue: 0.68, alpha: 1), "~": CGColor(red: 0.8, green: 0.92, blue: 1, alpha: 1),
    ]
    private static let columns = 22
    private static let rows = 18

    private let sprite = CALayer()
    var pose: Pose? {
        didSet {
            guard pose != oldValue else { return }
            sprite.contents = images[0]
            setNeedsLayout()
            if sprite.animation(forKey: "mascot") != nil { start() }
        }
    }
    private var images: [CGImage] { pose.flatMap { Self.poses[$0] } ?? Self.frames }

    override init() {
        super.init()
        backgroundColor = .black
        sprite.magnificationFilter = .nearest
        sprite.contents = Self.frames[0]
        addSublayer(sprite)
    }

    convenience init(pose: Pose) {
        self.init()
        self.pose = pose
        sprite.contents = images[0]
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSublayers() {
        // Whole pixels only, so that they all have the same size
        let (columns, rows) = (CGFloat(images[0].width), CGFloat(images[0].height))
        let scale = max(1, (bounds.width * (pose == nil || pose == .searching ? 0.5 : 1) / columns).rounded(.down))
        let size = CGSize(width: columns * scale, height: rows * scale)
        sprite.frame = CGRect(
            x: ((bounds.width - size.width) / 2).rounded(), y: ((bounds.height - size.height) / 2).rounded(),
            width: size.width, height: size.height)
    }

    func start() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        // Played by the window server, so it costs nothing to the app
        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.values = images
        animation.calculationMode = .discrete
        animation.duration = Double(images.count) * 0.25
        animation.repeatCount = pose == .cheering ? 1 : .infinity
        sprite.add(animation, forKey: "mascot")
    }

    func stop() { sprite.removeAllAnimations() }

    // MARK: Drawing. "#" is lit, "." is dark, "o" and "-" are the parcel, "=" and "~" the lens, a space leaves what is behind

    private typealias Part = (lines: [String], left: Int, top: Int)

    private static let head = [
        "    ######    ",
        "  ##########  ",
        " ############ ",
        " ############ ",
        " ############ ",
        " ############ ",
        " ############ ",
        " ############ ",
        "  ##########  ",
    ]
    private static let legs = [
        ["##############", "## ## ## ## ##", "#  ## ## ##  #"],
        ["##############", "## ## ## ## ##", " # ## ## ## # "],
    ]
    private static let closedEyes = ["...  ..."]
    private static let openEyes = ["..    ..", "..    ..", "..    .."]
    private static let raisedArms = [["  ##", "  ##", " ## ", "##  "], ["    ", "  ##", "####", "##  "]]
    private static let crossedEyes = [". .  . .", " .    . ", ". .  . ."]
    private static let loweredArm = ["##  ", "####", "  ##", "  ##", "  ##"]
    private static let parcel = ["oooo--oooo", "oooo--oooo", "oooo--oooo", "oooooooooo"]
    /// Over an eye, which looks bigger through it
    private static let lensOnEye = [
        "  ===   ", " =~~~=  ", "=~...~= ", "=~...~= ", "=~...~= ", " =~~~=  ", "  ===oo ", "      oo", "     ###",
    ]
    private static let lensAway = [
        "    ===  ", "   =~~~= ", "  =~~~~~=", "  =~~~~~=", "  =~~~~~=", "   =~~~= ", "  oo===  ", " oo      ", "###      ",
    ]
    private static let smallZ = ["###", " # ", "###"]
    private static let bigZ = ["####", "  # ", " #  ", "####"]

    static let frames: [CGImage] = {
        func sleeping(_ step: Int) -> CGImage {
            let breath = step / 2 % 2 // the head sinks into the legs
            var parts = [(head, 3, 5 + breath), (legs[0], 3, 14), (closedEyes, 6, 10 + breath)]
            if step % 4 > 0 { parts.append((smallZ, 17, 5)) }
            if step % 4 > 1 { parts.append((bigZ, 18, 0)) }
            return image(parts)
        }
        func waving(_ step: Int) -> CGImage {
            let jump = step % 4 == 1 ? 2 : 0
            return image([
                (head, 3, 5 - jump), (legs[step % 2], 3, 14 - jump), (openEyes, 6, 8 - jump),
                (raisedArms[step % 2], 16, 7 - jump),
            ])
        }
        return (0..<12).map(sleeping) + (0..<8).map(waving)
    }()

    /// The first image of each is also the one which stays still
    static let poses = Dictionary(uniqueKeysWithValues: Pose.allCases.map { pose in
        (pose, (0..<(pose == .cheering || pose == .searching ? 8 : pose == .fainted ? 6 : 2)).map { image(parts(of: pose, step: $0), columns: 24, rows: 20) })
    })

    private static func parts(of pose: Pose, step: Int) -> [Part] {
        let (odd, top) = (step % 2, pose == .carrying ? 5 : 7)
        let arm = raisedArms[pose == .carrying ? 0 : odd]
        let otherArm = arm.map { String($0.reversed()) }
        switch pose {
        case .ready:
            return [(head, 5, 5), (legs[0], 5, 14), (openEyes, 8, 8), (arm, 18, top), (otherArm, 2, top)]
        case .carrying:
            return [
                (parcel, 7, 1 + odd), (head, 5, 5 + odd), (legs[odd], 5, 14), (openEyes, 8, 8 + odd),
                (arm, 18, top + odd), (otherArm, 2, top + odd),
            ]
        case .pointing:
            return [(head, 5, 5), (legs[0], 5, 14), (openEyes, 8, 9), (loweredArm, 18, 9 + odd * 2)]
        case .cheering:
            let jump = step % 4 == 1 ? 3 : 0
            return [(head, 5, 5 - jump), (legs[odd], 5, 14 - jump), (openEyes, 8, 8 - jump), (arm, 18, top - jump)]
        case .fainted:
            let breath = step / 3
            return [(legs[0], 5, 15), (head, 5, 6 + breath), (crossedEyes, 8, 10 + breath)]
        case .searching:
            if step < 4 { return [(head, 1, 5), (legs[odd], 1, 14), (openEyes, 4, 8), (lensOnEye, 8, 6)] }
            return [(head, 1, 5), (legs[0], 1, 14), (openEyes, 5, 8 - odd), (["##"], 14, 13), (lensAway, 15, 5 - odd)]
        }
    }

    private static func image(_ parts: [Part], columns: Int = columns, rows: Int = rows) -> CGImage {
        let context = CGContext(
            data: nil, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for (lines, left, top) in parts {
            for (y, line) in lines.enumerated() {
                for (x, pixel) in line.enumerated() where pixel != " " {
                    context.setFillColor(colors[pixel] ?? .black)
                    context.fill(CGRect(x: left + x, y: rows - 1 - top - y, width: 1, height: 1))
                }
            }
        }
        return context.makeImage()!
    }
}
