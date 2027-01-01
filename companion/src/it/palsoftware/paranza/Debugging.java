package it.palsoftware.paranza;

import android.Manifest;
import android.content.Context;
import android.content.pm.PackageManager;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.util.Log;

/** Wireless debugging. Only on the main thread, apart from what reads. */
final class Debugging {
    static final String SETTING = "adb_wifi_enabled"; // hidden in Settings.Global
    private static final int PAUSE = 3000;
    private static final Handler handler = new Handler(Looper.getMainLooper());
    private static volatile boolean busy;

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

    private static void remember(Context context) {
        Pairing.store(context).edit().putInt("seenOn", boot(context)).apply();
    }

    /** Off because the phone restarted, and not because the user turned it off */
    static boolean isOffSinceBoot(Context context) {
        return !isOn(context) && Pairing.store(context).getInt("seenOn", -1) != boot(context);
    }

    private static int boot(Context context) {
        return Settings.Global.getInt(context.getContentResolver(), Settings.Global.BOOT_COUNT, 0);
    }

    /**
     * On, off and on. The first time after the phone starts, Android turns it on before its mDNS service is
     * ready: it works, but nobody on the network is told. The second time the service is there.
     */
    static void turnOn(Context context) {
        if (busy || !isAllowed(context)) return;
        busy = true;
        write(context, true);
        handler.postDelayed(() -> restartOnceOn(context.getApplicationContext(), 60), PAUSE);
    }

    /** On a new network Android asks the user first */
    private static void restartOnceOn(Context context, int seconds) {
        if (isOn(context)) {
            busy = false;
            restart(context);
        } else if (seconds > 0) {
            handler.postDelayed(() -> restartOnceOn(context, seconds - 1), 1000);
        } else {
            busy = false;
            if (Link.onChange != null) Link.onChange.run();
        }
    }

    /** Until the user turns it on again, or the phone restarts */
    static void turnOff(Context context) {
        if (!isAllowed(context)) return;
        handler.removeCallbacksAndMessages(null); // it may be about to turn it on
        busy = false;
        remember(context); // then Paranza leaves it off
        write(context, false);
    }

    private static void restart(Context context) {
        if (busy || !isAllowed(context)) return;
        busy = true;
        write(context, false);
        handler.postDelayed(() -> {
            busy = false;
            write(context, true);
        }, PAUSE);
    }

    private static void write(Context context, boolean on) {
        Settings.Global.putInt(context.getContentResolver(), SETTING, on ? 1 : 0);
        Log.i(Link.TAG, "wireless debugging written " + on);
    }
}
