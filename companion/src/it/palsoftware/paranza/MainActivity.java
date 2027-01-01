// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

package it.palsoftware.paranza;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.content.res.ColorStateList;
import android.database.ContentObserver;
import android.graphics.Color;
import android.graphics.Insets;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.StateListDrawable;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.NetworkRequest;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.view.Gravity;
import android.view.View;
import android.view.WindowInsets;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.TextView;
import java.util.Locale;

/** How to pair the first time, then what is on, and whether Paranza is there. When it went off by itself, opening this screen turns Wireless debugging on. */
public class MainActivity extends Activity {
    private static final int ON = 1, OFF = 2;
    private static final int HERE = -1, NO_WIFI = 0, DEVELOPER = 1, DEBUGGING = 2, PAIRING = 3, DONE = 4;
    private static final int[][] CHECKED = {{android.R.attr.state_checked}, {}};
    // Android may answer later: it asks about a new network, and turns it off again without a Wi-Fi
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final ContentObserver observer = new ContentObserver(handler) {
        @Override public void onChange(boolean self) { update(); }
    };
    private final Runnable changed = this::update;
    // Link tells it too, but runs only after the first pairing
    private final ConnectivityManager.NetworkCallback wifi = new ConnectivityManager.NetworkCallback() {
        @Override public void onAvailable(Network network) { update(); }
        @Override public void onLost(Network network) { update(); }
    };
    private MascotView mascot;
    private TextView status;
    private RadioGroup choices;
    private Button forget;
    private Button open; // in the place of the choices, until the first pairing
    private int left = HERE; // the step for which the user is in the settings
    private int awaited, done; // times
    // Android tells the changes to who is behind only after 10 seconds. It stops after 10 minutes: the user has given up.
    private final Runnable watch = this::watch;
    private boolean apart; // no Mac since this screen is open: the next one is a meeting

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        float dp = getResources().getDisplayMetrics().density;
        int space = (int) (24 * dp);
        mascot = new MascotView(this);
        status = new TextView(this);
        status.setTextSize(20);
        status.setTextColor(Color.WHITE);
        status.setGravity(Gravity.CENTER_HORIZONTAL);
        status.setMinLines(2); // the octopus stays where it is when the text changes
        status.setPadding(space, 32 * space / 24, space, 0);
        status.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        LinearLayout middle = new LinearLayout(this);
        middle.setOrientation(LinearLayout.VERTICAL);
        middle.setGravity(Gravity.CENTER);
        middle.addView(mascot);
        middle.addView(status, new LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));

        choices = new RadioGroup(this);
        choices.setOrientation(LinearLayout.HORIZONTAL);
        GradientDrawable border = new GradientDrawable();
        border.setStroke(Math.max(1, (int) dp), 0xFF4A4A4A);
        choices.setBackground(border);
        for (int id = ON; id <= OFF; id++) {
            RadioButton choice = new RadioButton(this);
            choice.setId(id);
            choice.setText(id == ON ? "On" : "Wireless Debugging Off");
            choice.setTextSize(15);
            choice.setTextColor(new ColorStateList(CHECKED, new int[] {Color.BLACK, 0xFFC8C8C8}));
            choice.setButtonDrawable(null);
            StateListDrawable background = new StateListDrawable();
            background.addState(CHECKED[0], new ColorDrawable(Mascot.COLOR));
            choice.setBackground(background);
            choice.setGravity(Gravity.CENTER);
            choice.setMinHeight(2 * space);
            choice.setOnClickListener(view -> choose(view.getId())); // not the group: it also tells what we show
            choices.addView(choice, new RadioGroup.LayoutParams(0, RadioGroup.LayoutParams.MATCH_PARENT, id == ON ? 1 : 2.4f));
        }

        open = new Button(this);
        open.setTextSize(15);
        open.setTextColor(Color.BLACK);
        open.setAllCaps(false);
        open.setBackground(new ColorDrawable(Mascot.COLOR));
        open.setMinHeight(2 * space);
        open.setOnClickListener(view -> {
            left = step();
            awaited = done = 0;
            handler.removeCallbacks(watch);
            handler.post(watch);
            // In this same task, or Android would not let this screen come back by itself
            startActivity(left == NO_WIFI ? new Intent(Settings.Panel.ACTION_WIFI) : PairActivity.page(this));
        });

        forget = new Button(this, null, android.R.attr.borderlessButtonStyle);
        forget.setText("Forget My Macs");
        forget.setTextColor(0xFFC8C8C8);
        forget.setAllCaps(false);
        forget.setOnClickListener(view -> askToForget());

        LinearLayout page = new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        page.setBackgroundColor(Color.BLACK);
        page.addView(middle, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1));
        LinearLayout.LayoutParams below = new LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        below.setMargins(space, 0, space, space);
        page.addView(choices, below);
        page.addView(open, below);
        page.addView(forget);
        page.setOnApplyWindowInsetsListener((view, insets) -> {
            Insets bars = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
            view.setPadding(bars.left, bars.top, bars.right, bars.bottom);
            return WindowInsets.CONSUMED;
        });
        setContentView(page);
        getContentResolver().registerContentObserver(Settings.Global.getUriFor(Debugging.SETTING), false, observer);
        getContentResolver().registerContentObserver(
            Settings.Global.getUriFor(Settings.Global.DEVELOPMENT_SETTINGS_ENABLED), false, observer);
        getSystemService(ConnectivityManager.class).registerNetworkCallback(
            new NetworkRequest.Builder().addTransportType(NetworkCapabilities.TRANSPORT_WIFI).build(), wifi, handler);
        Link.onChange = changed;
        if (Debugging.isOffByItself(this)) Debugging.turnOn(getApplicationContext());
    }

    /** HyperOS does not start it after an update, and may stop it: who opens the app wants it */
    @Override protected void onStart() {
        super.onStart();
        Link.start(this);
        update(); // the user may come back from the settings
    }

    @Override protected void onResume() {
        super.onResume();
        left = HERE;
        handler.removeCallbacks(watch);
    }

    @Override protected void onDestroy() {
        getContentResolver().unregisterContentObserver(observer);
        getSystemService(ConnectivityManager.class).unregisterNetworkCallback(wifi);
        handler.removeCallbacks(watch);
        if (Link.onChange == changed) Link.onChange = null; // a new screen may be there before the old one goes
        super.onDestroy();
    }

    /** What the user wants: when it went off by itself, it comes back by itself */
    private int chosen() {
        return Debugging.isOn(this) || Debugging.isBusy() || Debugging.isOffByItself(this) ? ON : OFF;
    }

    private void choose(int id) {
        if (id == ON ? Debugging.isOn(this) || Debugging.isBusy() : id == chosen()) return;
        if (id == ON) {
            Debugging.turnOn(getApplicationContext());
            // Android lets only the user turn on the Wi-Fi: this panel has its switch
            if (!Debugging.hasWifi(this)) startActivity(new Intent(Settings.Panel.ACTION_WIFI));
        } else {
            Debugging.turnOff(getApplicationContext());
        }
        update();
    }

    /** For a Mac which is lost or sold */
    private void askToForget() {
        new AlertDialog.Builder(this)
            .setTitle("Forget your Macs?")
            .setMessage("They can no longer turn on Wireless debugging, which goes off now.\n\n"
                + "For a Mac which you have lost or sold, also remove it in Developer options › Wireless debugging › Paired devices.")
            .setPositiveButton("Forget", (dialog, which) -> {
                Pairing.forget(this);
                Debugging.turnOff(getApplicationContext());
                stopService(new Intent(this, Link.class));
                update();
            })
            .setNegativeButton("Cancel", null)
            .show();
    }

    private int step() {
        if (Debugging.isAllowed(this)) return DONE;
        if (!Debugging.hasWifi(this)) return NO_WIFI;
        if (!Debugging.isDeveloper(this)) return DEVELOPER;
        return Debugging.isOn(this) ? PAIRING : DEBUGGING;
    }

    /** When the step is done, this screen comes back by itself */
    private void watch() {
        // Not at once: on a new network Android turns Wireless debugging on, off, and asks. The user also sees what happened.
        done = step() > left ? done + 1 : 0;
        if (done == 3) startActivity(new Intent(this, MainActivity.class));
        else if (++awaited < 1200) handler.postDelayed(watch, 500);
    }

    private void update() {
        String mac = Link.connectedTo;
        if (mac == null) apart = true;
        boolean allowed = Debugging.isAllowed(this);
        choices.setVisibility(allowed ? View.VISIBLE : View.GONE);
        open.setVisibility(allowed ? View.GONE : View.VISIBLE);
        forget.setVisibility(allowed && Pairing.exists(this) ? View.VISIBLE : View.GONE);
        choices.check(chosen());
        if (!allowed) guide();
        else if (chosen() == OFF) show(Mascot.Pose.SLEEPING, "Paranza cannot open this phone over the Wi-Fi.");
        else if (!Debugging.hasWifi(this)) show(Mascot.Pose.FAINTED, "Connect this phone to your Wi-Fi.");
        else if (Debugging.isBusy()) show(Mascot.Pose.CARRYING, "Turning on Wireless debugging…");
        else if (mac == null) show(Mascot.Pose.SEARCHING, "Ready for Paranza.");
        else {
            show(apart ? Mascot.Pose.MEETING : Mascot.Pose.READY, "Connected to Paranza on " + mac + ".");
            apart = false;
        }
    }

    /** Until Paranza gives the permission. Android lets only the user do these steps. */
    private void guide() {
        int step = step();
        if (step == NO_WIFI) {
            open.setText("Open Wi-Fi");
            show(Mascot.Pose.FAINTED, "Connect this phone to the same Wi-Fi as your Mac.");
        } else if (step == DEVELOPER) {
            open.setText("Open About Phone");
            show(Mascot.Pose.POINTING, "Step 1 of 3\n" + whereToTouch());
        } else if (step == DEBUGGING) {
            open.setText("Open Developer Options");
            show(Mascot.Pose.POINTING, "Step 2 of 3\nTurn on Wireless debugging, and always allow it on this network.");
        } else {
            open.setText("Open Developer Options");
            show(Mascot.Pose.POINTING, "Step 3 of 3\nOn your Mac, open Paranza and add a phone. "
                + "Here, touch Wireless debugging, then “Pair device with QR code”.");
        }
    }

    /** The line which turns on the developer options is not in the same place on every phone */
    private static String whereToTouch() {
        switch (Build.MANUFACTURER.toLowerCase(Locale.ROOT)) {
            case "xiaomi": return "Touch “OS version” 7 times.";
            case "samsung": return "Touch “Software information”, then “Build number” 7 times.";
            default: return "Touch “Build number” 7 times, near the end of the page.";
        }
    }

    private void show(Mascot.Pose pose, String text) {
        mascot.show(pose);
        if (!text.contentEquals(status.getText())) status.setText(text);
    }
}
