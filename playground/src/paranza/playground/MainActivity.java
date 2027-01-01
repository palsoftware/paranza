// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

package paranza.playground;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Color;
import android.os.Build;
import android.os.Bundle;
import android.text.Editable;
import android.text.TextWatcher;
import android.util.Log;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.widget.AbsListView;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ListView;
import android.widget.TextView;
import android.window.OnBackInvokedCallback;
import android.window.OnBackInvokedDispatcher;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

/**
 * A neutral place to try Paranza: it shows the input it receives, and logs it for the tests.
 * Choose the page with the buttons, or with "am start ... --es page touch|list|text|blocks|motion|delay|back".
 */
public final class MainActivity extends Activity {
    static final String TAG = "ParanzaPlayground";
    private static final String[] PAGES = {"touch", "list", "text", "blocks", "motion", "delay", "back"};

    private static final int MOTION = 4;
    private static final int DELAY = 5;
    private static final int BACK = 6;

    private final View[] pages = new View[PAGES.length];
    private LinearLayout tabs;
    private TextView backLabel;
    private int shown;
    private int pageBeforeBack;
    private int backs;
    /** Registered only while the back page is open; an OnBackInvokedCallback, which needs Android 13 */
    private Object backCallback;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        FrameLayout content = new FrameLayout(this);
        pages[0] = new TouchView(this);
        pages[1] = createList();
        pages[2] = createText();
        pages[3] = new BlocksView(this);
        pages[MOTION] = new MotionView(this);
        pages[DELAY] = new DelayView(this);
        pages[BACK] = createBack();
        for (View page : pages) content.addView(page);

        tabs = new LinearLayout(this);
        for (String page : PAGES) {
            Button button = new Button(this);
            button.setText(page);
            button.setTextSize(12);
            button.setPadding(0, 0, 0, 0);
            button.setOnClickListener(v -> {
                log("click " + page);
                show(page);
            });
            tabs.addView(button, new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1));
        }

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(Color.BLACK);
        root.addView(content, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1));
        root.addView(tabs);
        root.setFitsSystemWindows(true);
        setContentView(root);
        show(getIntent().getStringExtra("page"));
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        show(intent.getStringExtra("page"));
    }

    private void show(String name) {
        int page = 0;
        for (int i = 0; i < PAGES.length; i++) if (PAGES[i].equals(name)) page = i;
        if (page == BACK && shown != BACK) {
            pageBeforeBack = shown;
            backs = 0;
            backLabel.setText("Backs received: 0");
        }
        shown = page;
        for (int i = 0; i < PAGES.length; i++) pages[i].setVisibility(i == shown ? View.VISIBLE : View.GONE);
        tabs.setVisibility(shown == BACK ? View.GONE : View.VISIBLE);
        catchBack(shown == BACK);
        if (shown == 1) ((ListView) pages[1]).setSelection(100); // room to scroll both ways
        if (shown == 2) pages[2].requestFocus();
        if (shown == DELAY) ((DelayView) pages[DELAY]).listen();
        if (shown == MOTION) ((MotionView) pages[MOTION]).restart();
        log("page " + PAGES[shown]);
    }

    /** From Android 13 an app gets Back only through a callback; older versions call onBackPressed */
    private void catchBack(boolean on) {
        if (Build.VERSION.SDK_INT < 33 || on == (backCallback != null)) return;
        OnBackInvokedDispatcher dispatcher = getOnBackInvokedDispatcher();
        if (on) {
            OnBackInvokedCallback callback = this::countBack;
            dispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT, callback);
            backCallback = callback;
        } else {
            dispatcher.unregisterOnBackInvokedCallback((OnBackInvokedCallback) backCallback);
            backCallback = null;
        }
    }

    @Override
    public void onBackPressed() {
        if (shown == BACK) countBack();
        else super.onBackPressed();
    }

    private void countBack() {
        backs++;
        String time = new SimpleDateFormat("HH:mm:ss.SSS", Locale.ROOT).format(new Date());
        backLabel.setText("Backs received: " + backs + "\nLast at " + time);
        log("back " + backs);
    }

    private View createBack() {
        Button close = new Button(this);
        close.setText("\u2715");
        close.setContentDescription("Leave the back page");
        close.setOnClickListener(v -> {
            log("click close");
            show(PAGES[pageBeforeBack]);
        });
        backLabel = new TextView(this);
        backLabel.setTextSize(28);
        backLabel.setTextColor(Color.WHITE);
        backLabel.setGravity(Gravity.CENTER);

        LinearLayout page = new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        LinearLayout.LayoutParams corner = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        corner.gravity = Gravity.END;
        page.addView(close, corner);
        page.addView(backLabel, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1));
        return page;
    }

    private View createList() {
        String[] rows = new String[300];
        for (int i = 0; i < rows.length; i++) rows[i] = "Row " + i;
        ListView list = new ListView(this);
        list.setAdapter(new ArrayAdapter<>(this, android.R.layout.simple_list_item_1, rows));
        list.setOnItemClickListener((parent, view, position, id) -> log("click row " + position));
        list.setOnScrollListener(new AbsListView.OnScrollListener() {
            @Override
            public void onScrollStateChanged(AbsListView view, int state) {
                log("scroll " + (state == SCROLL_STATE_IDLE ? "idle" : state == SCROLL_STATE_FLING ? "fling" : "finger"));
            }

            @Override
            public void onScroll(AbsListView view, int first, int visible, int total) {
                View row = view.getChildAt(0);
                // All the rows have the same height, so this is the position in pixels
                if (row != null) log("list " + (first * (row.getHeight() + list.getDividerHeight()) - row.getTop()));
            }
        });
        return list;
    }

    private View createText() {
        EditText text = new EditText(this);
        text.setHint("Type or paste here");
        text.setGravity(Gravity.TOP);
        text.addTextChangedListener(new TextWatcher() {
            @Override
            public void beforeTextChanged(CharSequence s, int start, int count, int after) {}

            @Override
            public void onTextChanged(CharSequence s, int start, int before, int count) {}

            @Override
            public void afterTextChanged(Editable s) {
                log("text " + s.toString().replace("\\", "\\\\").replace("\n", "\\n"));
            }
        });
        return text;
    }

    /** Every touch of the app, in screen coordinates, before any view can take it */
    @Override
    public boolean dispatchTouchEvent(MotionEvent event) {
        int action = event.getActionMasked();
        if (action == MotionEvent.ACTION_MOVE || action == MotionEvent.ACTION_CANCEL) {
            for (int i = 0; i < event.getPointerCount(); i++) logTouch(event, i);
        } else {
            logTouch(event, event.getActionIndex());
        }
        return super.dispatchTouchEvent(event);
    }

    private static void logTouch(MotionEvent event, int index) {
        log("touch " + MotionEvent.actionToString(event.getActionMasked()).replace("ACTION_", "")
                + " " + event.getPointerId(index)
                + " " + Math.round(event.getRawX(index)) + " " + Math.round(event.getRawY(index)));
    }

    @Override
    public boolean dispatchGenericMotionEvent(MotionEvent event) {
        if (event.getActionMasked() == MotionEvent.ACTION_SCROLL) {
            log("wheel " + event.getAxisValue(MotionEvent.AXIS_HSCROLL) + " " + event.getAxisValue(MotionEvent.AXIS_VSCROLL));
        }
        return super.dispatchGenericMotionEvent(event);
    }

    @Override
    public boolean dispatchKeyEvent(KeyEvent event) {
        log("key " + (event.getAction() == KeyEvent.ACTION_DOWN ? "DOWN " : "UP ")
                + KeyEvent.keyCodeToString(event.getKeyCode()).replace("KEYCODE_", ""));
        return super.dispatchKeyEvent(event);
    }

    static void log(String message) {
        Log.i(TAG, message);
    }
}
