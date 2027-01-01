// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

package it.palsoftware.paranza;

/** The octopus of Paranza, the same as Sources/Paranza/Mascot.swift. MascotView shows it. */
final class Mascot {
    static final int COLUMNS = 24, ROWS = 20, COLOR = 0xFFFF9D79;

    /** Each one repeats, except MEETING: once, then READY */
    enum Pose {
        POINTING(2),  // not yet connected to Paranza: it points at the text, which says what to do
        SLEEPING(4),  // Wireless debugging is off
        FAINTED(6),   // no Wi-Fi
        CARRYING(2),  // turning on Wireless debugging
        SEARCHING(8), // ready, but no Mac is connected
        MEETING(31),  // a Mac has just connected: its octopus comes from the left edge. See meeting.
        READY(2);     // connected to a Mac

        final int steps;
        Pose(int steps) { this.steps = steps; }
    }

    // "#" is lit, "." is dark, "o" and "-" are the parcel, "=" and "~" the lens, a space leaves what is behind
    private static final String[] HEAD = {
        "    ######    ",
        "  ##########  ",
        " ############ ",
        " ############ ",
        " ############ ",
        " ############ ",
        " ############ ",
        " ############ ",
        "  ##########  ",
    };
    private static final String[][] LEGS = {
        {"##############", "## ## ## ## ##", "#  ## ## ##  #"},
        {"##############", "## ## ## ## ##", " # ## ## ## # "},
    };
    private static final String[] CLOSED_EYES = {"...  ..."};
    private static final String[] OPEN_EYES = {"..    ..", "..    ..", "..    .."};
    private static final String[] CROSSED_EYES = {". .  . .", " .    . ", ". .  . ."};
    private static final String[][] RIGHT_ARM = {{"  ##", "  ##", " ## ", "##  "}, {"    ", "  ##", "####", "##  "}};
    private static final String[][] LEFT_ARM = {{"##  ", "##  ", " ## ", "  ##"}, {"    ", "##  ", "####", "  ##"}};
    private static final String[] LOWERED_ARM = {"##  ", "####", "  ##", "  ##", "  ##"};
    private static final String[] REACHING_ARM = {"##    ", "####  ", "  ####"};
    private static final String[] OTHER_REACHING_ARM = {"    ##", "  ####", "####  "};
    private static final String[] HEART = {"## ##", "#####", " ### ", "  #  "};
    private static final String[] SMALL_HEART = {"# #", "###", " # "};
    private static final String[] PARCEL = {"oooo--oooo", "oooo--oooo", "oooo--oooo", "oooooooooo"};
    /** Over an eye, which looks bigger through it */
    private static final String[] LENS_ON_EYE = {
        "  ===   ", " =~~~=  ", "=~...~= ", "=~...~= ", "=~...~= ", " =~~~=  ", "  ===oo ", "      oo", "     ###",
    };
    private static final String[] LENS_AWAY = {
        "    ===  ", "   =~~~= ", "  =~~~~~=", "  =~~~~~=", "  =~~~~~=", "   =~~~= ", "  oo===  ", " oo      ", "###      ",
    };
    private static final String[] HAND = {"##"};
    private static final String[] SMALL_Z = {"###", " # ", "###"};
    private static final String[] BIG_Z = {"####", "  # ", " #  ", "####"};

    /** The parts of MEETING: the octopus of this phone, the one of the Mac, and the heart */
    static final int MINE = 0, OTHER = 1, LOVE = 2, PARTS = 3;

    private static boolean together(float step) { return step >= 10 && step < 20; }

    /** 2 x COLUMNS x ROWS colors. Each part is where they hold hands: MascotView moves it by across and up. */
    static int[] meeting(int part, int step) {
        int[] to = new int[2 * COLUMNS * ROWS];
        int legs = together(step) ? 0 : step % 2, beat = step / 2 % 2;
        if (part == LOVE) {
            if (together(step) && step > 10) draw(to, beat == 0 ? HEART : SMALL_HEART, 21 + beat, 1);
            return to;
        }
        int left = part == MINE ? 29 : 5;
        draw(to, HEAD, left, 5); draw(to, LEGS[legs], left, 14); draw(to, OPEN_EYES, left + (part == MINE ? 2 : 4), 8);
        if (part == MINE) draw(to, together(step) ? REACHING_ARM : LEFT_ARM[beat], left - (together(step) ? 5 : 3), together(step) ? 8 : 7);
        else draw(to, together(step) ? OTHER_REACHING_ARM : RIGHT_ARM[beat], left + 13, together(step) ? 8 : 7);
        return to;
    }

    /** In columns. The other comes, this one goes to hold its hand, then both go back. */
    static float across(int part, float step) {
        if (part == LOVE) return 0;
        float back = 2 * Math.max(0, step - 20);
        return part == OTHER ? 2 * Math.min(0, step - 10) - back : 2 * Math.min(6, Math.max(0, step - 4)) - 12 - Math.min(12, back);
    }

    /** In rows. This one jumps for the surprise, and both while they hold hands. */
    static float up(int part, float step) {
        if (part == LOVE) return 0;
        if (together(step)) return (1 - (float) Math.cos((step - 10) * Math.PI / 2.5)) / 2;
        return part == MINE && step > 1 && step < 3 ? 3 * (step - 1) * (3 - step) : 0;
    }

    /** COLUMNS x ROWS colors, as Bitmap.createBitmap wants them */
    static int[] pixels(Pose pose, int step) {
        int[] to = new int[COLUMNS * ROWS];
        int odd = step % 2;
        switch (pose) {
            case POINTING:
                draw(to, HEAD, 5, 5); draw(to, LEGS[0], 5, 14); draw(to, OPEN_EYES, 8, 9);
                draw(to, LOWERED_ARM, 18, 9 + odd * 2);
                break;
            case SLEEPING: {
                int breath = step / 2; // the head sinks into the legs
                draw(to, HEAD, 5, 5 + breath); draw(to, LEGS[0], 5, 14); draw(to, CLOSED_EYES, 8, 10 + breath);
                if (step > 0) draw(to, SMALL_Z, 19, 5);
                if (step > 1) draw(to, BIG_Z, 20, 0);
                break;
            }
            case FAINTED: {
                int breath = step / 3;
                draw(to, LEGS[0], 5, 15); draw(to, HEAD, 5, 6 + breath); draw(to, CROSSED_EYES, 8, 10 + breath);
                break;
            }
            case CARRYING:
                draw(to, PARCEL, 7, 1 + odd); draw(to, HEAD, 5, 5 + odd); draw(to, LEGS[odd], 5, 14);
                draw(to, OPEN_EYES, 8, 8 + odd);
                draw(to, RIGHT_ARM[0], 18, 5 + odd); draw(to, LEFT_ARM[0], 2, 5 + odd);
                break;
            case SEARCHING:
                draw(to, HEAD, 1, 5);
                if (step < 4) {
                    draw(to, LEGS[odd], 1, 14); draw(to, OPEN_EYES, 4, 8); draw(to, LENS_ON_EYE, 8, 6);
                } else {
                    draw(to, LEGS[0], 1, 14); draw(to, OPEN_EYES, 5, 8 - odd); draw(to, HAND, 14, 13);
                    draw(to, LENS_AWAY, 15, 5 - odd);
                }
                break;
            case MEETING: // and after it
            case READY:
                draw(to, HEAD, 5, 5); draw(to, LEGS[0], 5, 14); draw(to, OPEN_EYES, 8, 8);
                draw(to, RIGHT_ARM[odd], 18, 7); draw(to, LEFT_ARM[odd], 2, 7);
                break;
        }
        return to;
    }

    private static void draw(int[] to, String[] lines, int left, int top) {
        int columns = to.length / ROWS;
        for (int y = 0; y < lines.length; y++) {
            for (int x = 0; x < lines[y].length(); x++) {
                char pixel = lines[y].charAt(x);
                int column = left + x; // maybe beyond the edge
                if (pixel != ' ' && column >= 0 && column < columns) to[(top + y) * columns + column] = color(pixel);
            }
        }
    }

    /** In sRGB, as they look on the Mac: the numbers in Mascot.swift are in another color space */
    private static int color(char pixel) {
        switch (pixel) {
            case '#': return COLOR;
            case 'o': return 0xFFE1B079;
            case '-': return 0xFFF5E4C0;
            case '=': return 0xFF9EAABB;
            case '~': return 0xFFD5EFFF;
            default: return 0xFF000000;
        }
    }
}
