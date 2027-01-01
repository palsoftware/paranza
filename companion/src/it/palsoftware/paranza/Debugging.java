// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

package it.palsoftware.paranza;

import android.Manifest;
import android.content.Context;
import android.content.pm.PackageManager;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import android.os.SystemClock;
import android.provider.Settings;
import android.util.Log;

/** Wireless debugging. Only on the main thread, apart from what reads. */
final class Debugging {
    static final String SETTING = "adb_wifi_enabled"; // hidden in Settings.Global
    private static final int PAUSE = 3000, TIMES = 5;
    private static final Handler handler = new Handler(Looper.getMainLooper());
    private static volatile boolean busy;
    private static PowerManager.WakeLock awake; // or with the screen off the pauses last a minute and more
    private static final Blame blame = new Blame();

    private Debugging() {}

    static boolean isBusy() { return busy; }

    static boolean isAllowed(Context context) {
        return context.checkSelfPermission(Manifest.permission.WRITE_SECURE_SETTINGS) == PackageManager.PERMISSION_GRANTED;
    }

    static boolean isOn(Context context) {
        boolean on = Settings.Global.getInt(context.getContentResolver(), SETTING, 0) == 1;
        if (on) remember(context);
        return on;
    }

    static boolean isDeveloper(Context context) {
        return Settings.Global.getInt(context.getContentResolver(), Settings.Global.DEVELOPMENT_SETTINGS_ENABLED, 0) == 1;
    }

    private static void remember(Context context) {
        Pairing.store(context).edit().putInt("seenOn", boot(context)).apply();
    }

    /** Off because the phone restarted or lost its Wi-Fi, and not because the user turned it off */
    static boolean isOffByItself(Context context) {
        return Blame.offByItself(isOn(context), Pairing.store(context).getInt("seenOn", -1), boot(context));
    }

    private static void forget(Context context) { Pairing.store(context).edit().remove("seenOn").apply(); }

    /** The setting has changed */
    static void changed(Context context) {
        if (blame.changed(isOn(context), SystemClock.elapsedRealtime())) forget(context);
    }

    static void wifiLost(Context context) {
        if (blame.wifiLost(SystemClock.elapsedRealtime())) forget(context);
    }

    static boolean hasWifi(Context context) {
        ConnectivityManager networks = context.getSystemService(ConnectivityManager.class);
        for (Network network : networks.getAllNetworks()) {
            NetworkCapabilities its = networks.getNetworkCapabilities(network);
            if (its != null && its.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) return true;
        }
        return false;
    }

    private static int boot(Context context) {
        return Settings.Global.getInt(context.getContentResolver(), Settings.Global.BOOT_COUNT, 0);
    }

    /**
     * On and, if Paranza does not come, off and on. The first time after the phone starts, Android turns it on
     * before its mDNS service is ready: it works, but nobody on the network is told. The second time it is there.
     */
    static void turnOn(Context context) {
        if (busy || !isAllowed(context)) return;
        busy = true;
        if (awake == null) {
            awake = context.getSystemService(PowerManager.class).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "paranza:debugging");
            awake.setReferenceCounted(false);
        }
        awake.acquire(150_000); // ms, more than all the attempts
        blame.button(true);
        forget(context); // if there is no Wi-Fi now, Paranza asks again when there is
        turnOn(context.getApplicationContext(), 60, false);
    }

    /** Without a Wi-Fi Android turns it off at once, and on a new network it asks the user first */
    private static void turnOn(Context context, int seconds, boolean written) {
        boolean wifi = hasWifi(context);
        if (wifi && !written) {
            write(context, true);
            handler.postDelayed(() -> turnOn(context, seconds, true), PAUSE);
        } else if (wifi && isOn(context)) {
            insist(context, TIMES);
        } else if (seconds > 0) {
            handler.postDelayed(() -> turnOn(context, seconds - 1, wifi), 1000);
        } else {
            end();
        }
    }

    /** Paranza is here through adb: no need to try again */
    static void reached(Context context) {
        handler.post(() -> {
            if (!busy || !isOn(context)) return;
            handler.removeCallbacksAndMessages(null);
            end();
        });
    }

    /** Until the user turns it on again, or the phone restarts */
    static void turnOff(Context context) {
        if (!isAllowed(context)) return;
        handler.removeCallbacksAndMessages(null); // it may be about to turn it on
        end();
        blame.button(false);
        remember(context); // then Paranza leaves it off
        write(context, false);
    }

    /** Off and on, until Paranza comes: see reached. Without a Mac which looks for this phone, only once. */
    private static void insist(Context context, int times) {
        handler.postDelayed(() -> {
            if (times == 0 || times < TIMES && Link.connectedTo == null) {
                end();
                return;
            }
            write(context, false);
            handler.postDelayed(() -> {
                write(context, true);
                insist(context, times - 1);
            }, PAUSE);
        }, 3 * PAUSE);
    }

    private static void end() {
        busy = false;
        if (awake != null) awake.release();
        if (Link.onChange != null) Link.onChange.run();
    }

    private static void write(Context context, boolean on) {
        Settings.Global.putInt(context.getContentResolver(), SETTING, on ? 1 : 0);
        Log.i(Link.TAG, "wireless debugging written " + on);
    }
}
