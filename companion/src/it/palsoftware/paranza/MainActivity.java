package it.palsoftware.paranza;

import android.Manifest;
import android.app.Activity;
import android.content.pm.PackageManager;
import android.database.ContentObserver;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.util.Log;
import android.view.Gravity;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;

/**
 * Turns Wireless debugging on again, so that Paranza finds the phone after a restart. A screen and not
 * a tile of the Quick Settings: just after a restart, Android may kill the process of a tile before the tap.
 */
public class MainActivity extends Activity {
    private static final String WIRELESS = "adb_wifi_enabled"; // hidden in Settings.Global
    private static final int PAUSE = 3000;

    private final Handler handler = new Handler(Looper.getMainLooper());
    // Android may answer later: it asks about a new network, and turns it off again without a Wi-Fi
    private final ContentObserver observer = new ContentObserver(handler) {
        @Override public void onChange(boolean self) { update(); }
    };
    private TextView status;
    private Button button;
    private boolean fresh; // turned on by us, and maybe not announced on the network
    private boolean restarting;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        int space = (int) (24 * getResources().getDisplayMetrics().density);
        LinearLayout page = new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        page.setGravity(Gravity.CENTER);
        page.setPadding(space, space, space, space);
        status = new TextView(this);
        status.setTextSize(20);
        status.setGravity(Gravity.CENTER);
        status.setPadding(0, 0, 0, space);
        button = new Button(this);
        button.setOnClickListener(view -> { if (isOn()) restart(); else turnOn(); });
        page.addView(status);
        page.addView(button, new LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        setContentView(page);
        getContentResolver().registerContentObserver(Settings.Global.getUriFor(WIRELESS), false, observer);
        if (allowed() && !isOn()) turnOn();
        update();
    }

    @Override protected void onDestroy() {
        getContentResolver().unregisterContentObserver(observer); // a restart already begun goes on
        super.onDestroy();
    }

    private void turnOn() {
        fresh = true;
        write(true);
    }

    /**
     * The first time after the phone starts, Android turns it on before its mDNS service is ready: it
     * works, but nobody on the network is told. The second time the service is there.
     */
    private void restart() {
        fresh = false;
        restarting = true;
        write(false);
        handler.postDelayed(() -> {
            restarting = false;
            write(true);
            update();
        }, PAUSE);
    }

    private void write(boolean on) {
        Settings.Global.putInt(getContentResolver(), WIRELESS, on ? 1 : 0);
        Log.i("ParanzaCompanion", "written " + on);
    }

    private void update() {
        boolean on = isOn();
        if (fresh && on && !restarting) {
            restarting = true;
            handler.postDelayed(this::restart, PAUSE);
        }
        button.setEnabled(allowed() && !restarting);
        button.setText(on ? "Turn Off and On" : "Turn On");
        status.setText(!allowed() ? "Install this app from Paranza on your Mac."
            : restarting ? "Turning on Wireless debugging…"
            : on ? "Wireless debugging is on.\nIf Paranza does not find this phone, turn it off and on again."
            : "Wireless debugging is off.\nConnect to your Wi-Fi, then turn it on.");
        Log.i("ParanzaCompanion", "on " + on + ", restarting " + restarting);
    }

    private boolean allowed() {
        return checkSelfPermission(Manifest.permission.WRITE_SECURE_SETTINGS) == PackageManager.PERMISSION_GRANTED;
    }

    private boolean isOn() { return Settings.Global.getInt(getContentResolver(), WIRELESS, 0) == 1; }
}
