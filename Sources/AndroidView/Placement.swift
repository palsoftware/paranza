import AppKit

/// The frontmost window of the Claude app, in Cocoa coordinates
func claudeWindowFrame() -> NSRect? {
    let pids = NSRunningApplication.runningApplications(withBundleIdentifier: "com.anthropic.claudefordesktop")
        .map { Int($0.processIdentifier) }
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
    guard let list = windows as? [[String: Any]], let primary = NSScreen.screens.first else { return nil }
    for window in list { // front to back
        guard let pid = window[kCGWindowOwnerPID as String] as? Int, pids.contains(pid),
              window[kCGWindowLayer as String] as? Int == 0, // not the menu bar icon
              let bounds = window[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds), rect.width > 300, rect.height > 300
        else { continue }
        // The origin is at the top of the primary screen instead of the bottom
        return NSRect(x: rect.minX, y: primary.frame.height - rect.maxY, width: rect.width, height: rect.height)
    }
    return nil
}

/// Tops aligned, on the right if there is room, otherwise on the side with more room
/// (overlapping the other window if needed, but never leaving the screen)
func origin(for size: NSSize, beside other: NSRect, in screen: NSRect) -> NSPoint {
    let gap = 8.0
    let (left, right) = (other.minX - screen.minX, screen.maxX - other.maxX)
    let x = right >= size.width + gap || right >= left ? other.maxX + gap : other.minX - gap - size.width
    return NSPoint(
        x: max(min(x, screen.maxX - size.width), screen.minX),
        y: max(min(other.maxY, screen.maxY) - size.height, screen.minY))
}
