package it.palsoftware.paranza;

import android.app.Activity;
import android.content.Intent;
import android.content.res.ColorStateList;
import android.database.ContentObserver;
import android.graphics.Color;
import android.graphics.Insets;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.StateListDrawable;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.view.Gravity;
import android.view.View;
import android.view.WindowInsets;
import android.widget.LinearLayout;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.TextView;

/** What is on, and whether Paranza is there. When it went off by itself, opening this screen turns Wireless debugging on. */
public class MainActivity extends Activity {
    private static final int ON = 1, OFF = 2;
    private static final int[][] CHECKED = {{android.R.attr.state_checked}, {}};
    // Android may answer later: it asks about a new network, and turns it off again without a Wi-Fi
    private final ContentObserver observer = new ContentObserver(new Handler(Looper.getMainLooper())) {
        @Override public void onChange(boolean self) { update(); }
    };
    private final Runnable changed = this::update;
    private MascotView mascot;
    private TextView status;
    private RadioGroup choices;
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

        LinearLayout page = new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        page.setBackgroundColor(Color.BLACK);
        page.addView(middle, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1));
        LinearLayout.LayoutParams below = new LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        below.setMargins(space, 0, space, space);
        page.addView(choices, below);
        page.setOnApplyWindowInsetsListener((view, insets) -> {
            Insets bars = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
            view.setPadding(bars.left, bars.top, bars.right, bars.bottom);
            return WindowInsets.CONSUMED;
        });
        setContentView(page);
        getContentResolver().registerContentObserver(Settings.Global.getUriFor(Debugging.SETTING), false, observer);
        Link.onChange = changed;
        if (Debugging.isOffByItself(this)) Debugging.turnOn(getApplicationContext());
        update();
    }

    /** HyperOS does not start it after an update, and may stop it: who opens the app wants it */
    @Override protected void onStart() {
        super.onStart();
        Link.start(this);
    }

    @Override protected void onDestroy() {
        getContentResolver().unregisterContentObserver(observer);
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

    private void update() {
        String mac = Link.connectedTo;
        if (mac == null) apart = true;
        boolean allowed = Debugging.isAllowed(this);
        choices.setVisibility(allowed ? View.VISIBLE : View.INVISIBLE);
        choices.check(chosen());
        if (!allowed) show(Mascot.Pose.POINTING, "Connect this phone to Paranza on your Mac.");
        else if (chosen() == OFF) show(Mascot.Pose.SLEEPING, "Paranza cannot open this phone over the Wi-Fi.");
        else if (!Debugging.hasWifi(this)) show(Mascot.Pose.FAINTED, "Connect this phone to your Wi-Fi.");
        else if (Debugging.isBusy()) show(Mascot.Pose.CARRYING, "Turning on Wireless debugging…");
        else if (mac == null) show(Mascot.Pose.SEARCHING, "Ready for Paranza.");
        else {
            show(apart ? Mascot.Pose.MEETING : Mascot.Pose.READY, "Connected to Paranza on " + mac + ".");
            apart = false;
        }
    }

    private void show(Mascot.Pose pose, String text) {
        mascot.show(pose);
        if (!text.contentEquals(status.getText())) status.setText(text);
    }
}
