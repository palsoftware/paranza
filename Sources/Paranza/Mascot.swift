import AppKit

/// Covers the video while the phone sleeps: an 8-bit octopus dozes, then wakes up and waves
final class MascotLayer: CALayer {
    private static let color = CGColor(red: 1, green: 0.54, blue: 0.4, alpha: 1)
    private static let columns = 22
    private static let rows = 18

    private let sprite = CALayer()

    override init() {
        super.init()
        backgroundColor = .black
        sprite.magnificationFilter = .nearest
        sprite.contents = Self.frames[0]
        addSublayer(sprite)
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSublayers() {
        // Whole pixels only, so that they all have the same size
        let scale = max(1, (bounds.width * 0.5 / CGFloat(Self.columns)).rounded(.down))
        let size = CGSize(width: CGFloat(Self.columns) * scale, height: CGFloat(Self.rows) * scale)
        sprite.frame = CGRect(
            x: ((bounds.width - size.width) / 2).rounded(), y: ((bounds.height - size.height) / 2).rounded(),
            width: size.width, height: size.height)
    }

    func start() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        // Played by the window server, so it costs nothing to the app
        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.values = Self.frames
        animation.calculationMode = .discrete
        animation.duration = Double(Self.frames.count) * 0.25
        animation.repeatCount = .infinity
        sprite.add(animation, forKey: "mascot")
    }

    func stop() { sprite.removeAllAnimations() }

    // MARK: Drawing. "#" is lit, "." is dark, a space leaves what is behind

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

    private static func image(_ parts: [([String], Int, Int)]) -> CGImage {
        let context = CGContext(
            data: nil, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for (lines, left, top) in parts {
            for (y, line) in lines.enumerated() {
                for (x, pixel) in line.enumerated() where pixel != " " {
                    context.setFillColor(pixel == "#" ? color : .black)
                    context.fill(CGRect(x: left + x, y: rows - 1 - top - y, width: 1, height: 1))
                }
            }
        }
        return context.makeImage()!
    }
}
