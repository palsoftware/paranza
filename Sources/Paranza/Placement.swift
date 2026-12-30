import Foundation

/// Where to put the window for a video of this size. The first time, large and centered;
/// then where the user left it, keeping its center and its scale when the phone rotates.
func windowFrame(for video: NSSize, current: NSRect?, in screen: NSRect) -> NSRect {
    let fit = min(screen.width / video.width, screen.height / video.height)
    var scale = min(fit * 0.9, 1)
    var center = NSPoint(x: screen.midX, y: screen.midY)
    if let current {
        // The long side stays the same
        scale = min(max(current.width, current.height) / max(video.width, video.height), fit)
        center = NSPoint(x: current.midX, y: current.midY)
    }
    let size = NSSize(width: (video.width * scale).rounded(), height: (video.height * scale).rounded())
    // Same shape: leave it exactly there, even if it is partly out of the screen
    if let current, abs(size.width - current.width) <= 1, abs(size.height - current.height) <= 1 { return current }
    return NSRect(
        x: min(max(center.x - size.width / 2, screen.minX), screen.maxX - size.width).rounded(),
        y: min(max(center.y - size.height / 2, screen.minY), screen.maxY - size.height).rounded(),
        width: size.width, height: size.height)
}
