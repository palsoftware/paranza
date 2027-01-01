package it.palsoftware.paranza;

import android.app.Activity;
import android.database.ContentObserver;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.view.Gravity;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;

/** Whether Paranza is there, and Wireless debugging by hand: opening this screen turns it on */
public class MainActivity extends Activity {
    // Android may answer later: it asks about a new network, and turns it off again without a Wi-Fi
    private final ContentObserver observer = new ContentObserver(new Handler(Looper.getMainLooper())) {
        @Override public void onChange(boolean self) { update(); }
    };
    private TextView status;
    private Button button;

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
        button.setOnClickListener(view -> {
            if (Debugging.isOn(this)) Debugging.restart(getApplicationContext());
            else Debugging.turnOn(getApplicationContext());
            update();
        });
        page.addView(status);
        page.addView(button, new LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        setContentView(page);
        getContentResolver().registerContentObserver(Settings.Global.getUriFor(Debugging.SETTING), false, observer);
        Link.onChange = this::update;
        if (!Debugging.isOn(this)) Debugging.turnOn(getApplicationContext());
        update();
    }

    @Override protected void onDestroy() {
        getContentResolver().unregisterContentObserver(observer);
        Link.onChange = null;
        super.onDestroy();
    }

    private void update() {
        boolean on = Debugging.isOn(this), allowed = Debugging.isAllowed(this), busy = Debugging.isBusy();
        String mac = Link.connectedTo;
        button.setEnabled(allowed && !busy);
        button.setText(on ? "Turn Off and On" : "Turn On");
        status.setText(!allowed ? "Install this app from Paranza on your Mac."
            : (mac == null ? "" : "Connected to Paranza on " + mac + ".\n\n")
                + (busy ? "Turning on Wireless debugging…"
                    : on ? "Wireless debugging is on." + (mac == null ? "\nIf Paranza does not find this phone, turn it off and on again." : "")
                    : "Wireless debugging is off.\nConnect to your Wi-Fi, then turn it on."));
    }
}
