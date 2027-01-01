// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

package it.palsoftware.paranza;

/** Who turned Wireless debugging off: the user, or Android by itself? Without Android here, so build.sh tests it on the Mac. */
final class Blame {
    private static final int CLOSE = 10_000; // ms
    private boolean byButton; // turned off in this app
    private long offAt, lostAt; // ms since the phone started

    void button(boolean on) { byButton = !on; }

    /** The setting has changed. Like wifiLost, it tells whether it went off because of the Wi-Fi. */
    boolean changed(boolean on, long now) {
        if (on) {
            byButton = false; // also from the settings of Android
            return false;
        }
        offAt = now;
        return wifi();
    }

    boolean wifiLost(long now) {
        lostAt = now;
        return wifi();
    }

    /** Android turns it off some seconds before or after it tells that the Wi-Fi is lost */
    private boolean wifi() { return !byButton && Math.abs(offAt - lostAt) < CLOSE; }

    /** seenOn: the last start of the phone in which it was on, or -1 to forget it; boot: this one */
    static boolean offByItself(boolean on, int seenOn, int boot) { return !on && seenOn != boot; }
}
