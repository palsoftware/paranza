// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

package it.palsoftware.paranza;

/** Run by build.sh, before it builds the app */
public class BlameTest {
    public static void main(String[] args) {
        check(Blame.offByItself(false, 7, 8), "a restart");
        check(!Blame.offByItself(false, 8, 8), "the user turned it off");
        check(!Blame.offByItself(true, 8, 8), "it is on");
        check(Blame.offByItself(false, -1, 8), "forgotten, because of the Wi-Fi");

        Blame blame = new Blame();
        check(!blame.changed(false, 60_000), "off in the settings of Android, with the Wi-Fi on");
        check(!blame.wifiLost(90_000), "the Wi-Fi lost much later");

        blame = new Blame();
        check(!blame.wifiLost(60_000), "still on");
        check(blame.changed(false, 63_000), "off just after the Wi-Fi");

        blame = new Blame();
        check(!blame.changed(false, 60_000), "off, nobody knows why yet");
        check(blame.wifiLost(63_000), "off just before the Wi-Fi");

        blame = new Blame();
        blame.button(false);
        check(!blame.changed(false, 60_000), "off with the button");
        check(!blame.wifiLost(63_000), "the button, even if the Wi-Fi goes too");
        check(!blame.changed(true, 90_000), "on again in the settings of Android");
        check(!blame.wifiLost(120_000), "still on");
        check(blame.changed(false, 122_000), "the button does not count anymore");

        blame.button(false);
        blame.button(true);
        blame.wifiLost(200_000);
        check(blame.changed(false, 201_000), "on again with the button");
        System.out.println("Companion test OK");
    }

    private static void check(boolean right, String what) {
        if (!right) throw new AssertionError(what);
    }
}
