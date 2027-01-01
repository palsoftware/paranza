package it.palsoftware.paranza;

import android.app.Activity;
import android.content.Intent;
import android.database.ContentObserver;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.view.Gravity;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.TextView;

/** What is on, and whether Paranza is there. When it went off by itself, opening this screen turns Wireless debugging on. */
public class MainActivity extends Activity {
    private static final int ON = 1, OFF = 2;
    // Android may answer later: it asks about a new network, and turns it off again without a Wi-Fi
    private final ContentObserver observer = new ContentObserver(new Handler(Looper.getMainLooper())) {
        @Override public void onChange(boolean self) { update(); }
    };
    private TextView status;
    private RadioGroup choices;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        int space = (int) (24 * getResources().getDisplayMetrics().density);
        LinearLayout page = new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        page.setGravity(Gravity.CENTER);
        page.setPadding(space, space, space, space);
        choices = new RadioGroup(this);
        for (int id = ON; id <= OFF; id++) {
            RadioButton choice = new RadioButton(this);
            choice.setId(id);
            choice.setText(id == ON ? "On" : "Wireless Debugging Off");
            choice.setTextSize(18);
            choice.setMinHeight(2 * space);
            choice.setOnClickListener(view -> choose(view.getId())); // not the group: it also tells what we show
            choices.addView(choice);
        }
        status = new TextView(this);
        status.setTextSize(20);
        status.setGravity(Gravity.CENTER);
        status.setPadding(0, space, 0, space);
        page.addView(choices, new LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        page.addView(status);
        setContentView(page);
        getContentResolver().registerContentObserver(Settings.Global.getUriFor(Debugging.SETTING), false, observer);
        Link.onChange = this::update;
        if (Debugging.isOffByItself(this)) Debugging.turnOn(getApplicationContext());
        update();
    }

    @Override protected void onDestroy() {
        getContentResolver().unregisterContentObserver(observer);
        Link.onChange = null;
        super.onDestroy();
    }

    private int chosen() { return Debugging.isOn(this) || Debugging.isBusy() ? ON : OFF; }

    private void choose(int id) {
        if (id == chosen()) return;
        if (id == ON) {
            Debugging.turnOn(getApplicationContext());
            // Android lets only the user turn on the Wi-Fi: this panel has its switch
            if (!Debugging.hasWifi(this)) startActivity(new Intent(Settings.Panel.ACTION_WIFI));
        } else {
            Debugging.turnOff(getApplicationContext());
        }
        update();
    }

    private void update() {
        boolean allowed = Debugging.isAllowed(this);
        String mac = Link.connectedTo;
        choices.setVisibility(allowed ? View.VISIBLE : View.GONE);
        choices.check(chosen());
        status.setText(!allowed ? "Connect this phone to Paranza on your Mac."
            : chosen() == OFF ? "Paranza cannot open this phone over the Wi-Fi."
            : Debugging.isBusy() && !Debugging.hasWifi(this) ? "Connect this phone to your Wi-Fi."
            : Debugging.isBusy() ? "Turning on Wireless debugging…"
            : mac == null ? "Ready for Paranza." : "Connected to Paranza on " + mac + ".");
    }
}
