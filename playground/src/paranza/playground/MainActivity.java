package paranza.playground;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Color;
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

/**
 * A neutral place to try Paranza: it shows the input it receives, and logs it for the tests.
 * Choose the page with the buttons, or with "am start ... --es page touch|list|text".
 */
public final class MainActivity extends Activity {
    static final String TAG = "ParanzaPlayground";
    private static final String[] PAGES = {"touch", "list", "text"};

    private final View[] pages = new View[PAGES.length];

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        FrameLayout content = new FrameLayout(this);
        pages[0] = new TouchView(this);
        pages[1] = createList();
        pages[2] = createText();
        for (View page : pages) content.addView(page);

        LinearLayout tabs = new LinearLayout(this);
        for (String page : PAGES) {
            Button button = new Button(this);
            button.setText(page);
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
        int shown = 0;
        for (int i = 0; i < PAGES.length; i++) if (PAGES[i].equals(name)) shown = i;
        for (int i = 0; i < PAGES.length; i++) pages[i].setVisibility(i == shown ? View.VISIBLE : View.GONE);
        if (shown == 1) ((ListView) pages[1]).setSelection(100); // room to scroll both ways
        if (shown == 2) pages[2].requestFocus();
        log("page " + PAGES[shown]);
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
