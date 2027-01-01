// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import Foundation
import Sparkle

/// The new versions of Paranza, from its releases on GitHub. Only in an app signed for a release, which is the one that
/// make_app.sh gives an address for the updates: one built by somebody else must not be replaced with ours.
@MainActor enum Updates {
    static let controller = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") == nil
        ? nil : SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
}
