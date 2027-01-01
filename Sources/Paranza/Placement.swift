// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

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
    // Halves go to the even number, or the window would creep a point at every turn
    return NSRect(
        x: min(max(center.x - size.width / 2, screen.minX), screen.maxX - size.width).rounded(.toNearestOrEven),
        y: min(max(center.y - size.height / 2, screen.minY), screen.maxY - size.height).rounded(.toNearestOrEven),
        width: size.width, height: size.height)
}

/// Tops aligned, on the side of the phone with more room, never out of the screen
func panelOrigin(for size: NSSize, beside phone: NSRect, in screen: NSRect) -> NSPoint {
    let right = screen.maxX - phone.maxX >= phone.minX - screen.minX
    let x = right ? phone.maxX + 12 : phone.minX - 12 - size.width
    return NSPoint(
        x: min(max(x, screen.minX), screen.maxX - size.width),
        y: min(max(phone.maxY - size.height, screen.minY), screen.maxY - size.height))
}
