// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

/// How a phone is for Paranza now. Decided only here: the windows show it, and do not guess it.
enum PhoneState: Equatable {
    case connected
    case connecting // on the network, and Paranza is trying
    case ready // on the network, and the user has to ask for it
    case waking // the companion is turning Wireless debugging on
    case debuggingOff // the companion tells so, and that it was the user
    case unpaired(developerOptions: Bool) // it does not know this Mac anymore
    case asking // for the permission of the user, on its screen
    case blocked(String) // a problem of this Mac
    case away // off, on another network, or without Wireless debugging: without the companion nobody can tell

    /// What Paranza knows about it, each thing from its own source
    struct Facts {
        var online = false // for adb, like the next one
        var unauthorized = false
        var problem: String? // of adb, or of the permissions of macOS
        var known = true // paired once
        var wanted = true // Paranza connects it by itself: see Phones.misses
        var trying = false // the user has just asked for it
        var refused = false
        var announced = false // its Wireless debugging is on the network
        var waking = false // the companion was asked to turn it on
        var companion: CompanionLink.State? // only while connected

        /// Wireless debugging is on, and Android does not tell it to the network: off and on, it does
        var isMute: Bool { companion?.debugging == true && wanted && !online && !announced && !refused }
    }

    static func of(_ facts: Facts) -> PhoneState {
        if facts.online { return .connected }
        if let problem = facts.problem { return .blocked(problem) }
        if facts.unauthorized { return .asking }
        guard facts.known else { return .away }
        if facts.waking { return .waking }
        // Before what the network says: it remembers for some minutes a phone which has turned it off
        if let companion = facts.companion, !companion.debugging {
            return companion.restarted && facts.wanted ? .waking : .debuggingOff
        }
        if facts.refused { return .unpaired(developerOptions: facts.companion?.developer ?? true) }
        if facts.announced { return facts.wanted || facts.trying ? .connecting : .ready }
        return facts.companion != nil && facts.wanted ? .connecting : .away
    }

    /// An attempt now may work: in the other cases, something has to happen first
    var mayConnect: Bool { [.connected, .connecting, .away].contains(self) }

    /// Each attempt runs several adb. After a minute without the phone they are rare: if it comes back, its state changes.
    func isWorthATry(lost: Double, tried: Double) -> Bool {
        self == .away ? lost < 60 || tried > 60 : mayConnect
    }

    var title: String {
        switch self {
        case .connected, .connecting, .away: "Reconnecting…"
        // Not a word about debugging where one click is enough
        case .ready, .debuggingOff: "The phone is not connected"
        case .waking: "Connecting…"
        case .unpaired(true): "Pair this phone again"
        case .unpaired(false): "Touch the notification on the phone"
        case .asking: "The phone is asking for you"
        case .blocked: "Paranza cannot reach the phone"
        }
    }

    /// What the user can do about it
    var detail: String {
        switch self {
        case .unpaired(false): "It opens the settings where to pair again. No notification? In About phone, touch the build number 7 times."
        case .asking: "Unlock the phone, and allow debugging from this Mac."
        case .blocked(let problem): problem
        default: ""
        }
    }
}
