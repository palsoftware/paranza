// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import AppKit

/// In the top left corner of a phone held sideways, while the pointer moves over it
final class FullScreenButton: CALayer {
    private var hiding: DispatchWorkItem?
    private(set) var shown = false

    override init() {
        super.init()
        bounds = CGRect(x: 0, y: 0, width: 28, height: 28)
        cornerRadius = 8
        backgroundColor = CGColor(gray: 0, alpha: 0.55)
        borderColor = CGColor(gray: 1, alpha: 0.25) // visible on a black page too
        borderWidth = 1
        contentsGravity = .center
        contentsScale = 2
        opacity = 0
        setFullScreen(false)
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("not used") }

    func setFullScreen(_ full: Bool) { contents = Self.image(exit: full)?.layerContents(forContentsScale: contentsScale) }

    /// It covers a corner of the phone, so it goes away when the pointer rests
    func showForAWhile() {
        hiding?.cancel()
        (shown, opacity) = (true, 1)
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hiding = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }

    func hide() {
        hiding?.cancel()
        (shown, opacity) = (false, 0)
    }

    static func image(exit: Bool) -> NSImage? {
        materialIcon(
            exit ? "M5 16h3v3h2v-5H5v2zm3-8H5v2h5V5H8v3zm6 11h2v-3h3v-2h-5v5zm2-11V5h-2v5h5V8h-3z"
                : "M7 14H5v5h5v-2H7v-3zm-2-4h2V7h3V5H5v5zm12 7h-3v2h5v-5h-2v3zM14 5v2h3v3h2V5h-5z",
            size: 22, color: "white")
    }
}
