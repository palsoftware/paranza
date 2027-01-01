// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

package paranza.playground;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.net.LocalServerSocket;
import android.net.LocalSocket;
import android.os.Process;
import android.view.MotionEvent;
import android.view.View;
import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.PrintStream;
import java.util.ArrayList;
import java.util.Locale;

/**
 * Shows how long a touch on the Mac takes to reach the phone, and to be seen back on the Mac.
 * Paranza connects to a local socket and speaks in lines; every time is in nanoseconds on the
 * clock of the phone, which Paranza learns with the pings:
 *   Paranza: "ping ID", "clock ERROR", "down TIME" (touch made), "seen TOUCH TIME" (on the Mac)
 *   phone:   "pong ID TIME", "drawn TOUCH TIME" (the touch is in the next frame)
 */
final class DelayView extends View {
    private static final String SOCKET = "paranza-playground";
    private static final int SHELL_UID = 2000;
    private static final int KEPT = 10;
    private static final long MS = 1_000_000;

    private static final class Touch {
        int id;
        long received;
        long down;
        long seen;
    }

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final ArrayList<Touch> touches = new ArrayList<>(); // the last ones, only for the main thread
    private volatile PrintStream mac;
    private boolean listening;
    private long pendingDown;
    private long clockError;
    private int lastId;
    private float x;
    private float y;

    DelayView(Context context) {
        super(context);
    }

    /** Called when the page is shown; then it listens until the app is closed */
    void listen() {
        if (listening) return;
        listening = true;
        Thread thread = new Thread(() -> {
            try (LocalServerSocket server = new LocalServerSocket(SOCKET)) {
                while (true) {
                    try (LocalSocket socket = server.accept()) {
                        int uid = socket.getPeerCredentials().getUid();
                        if (uid == SHELL_UID || uid == Process.ROOT_UID) talk(socket); // only adb
                    } catch (IOException e) {
                        MainActivity.log("delay disconnected");
                    }
                    mac = null;
                    postInvalidate();
                }
            } catch (IOException e) {
                MainActivity.log("delay cannot listen: " + e.getMessage());
            }
        });
        thread.setDaemon(true);
        thread.start();
    }

    private void talk(LocalSocket socket) throws IOException {
        BufferedReader in = new BufferedReader(new InputStreamReader(socket.getInputStream()));
        PrintStream out = new PrintStream(socket.getOutputStream(), true);
        mac = out;
        postInvalidate();
        String line;
        while ((line = in.readLine()) != null) {
            String[] words = line.split(" ");
            if (words[0].equals("ping")) out.println("pong " + words[1] + " " + System.nanoTime());
            else post(() -> handle(words));
        }
    }

    private void handle(String[] words) {
        switch (words[0]) {
            case "clock":
                clockError = Long.parseLong(words[1]);
                break;
            case "down":
                pendingDown = Long.parseLong(words[1]);
                if (!touches.isEmpty()) match(touches.get(touches.size() - 1));
                break;
            case "seen":
                int id = Integer.parseInt(words[1]);
                for (Touch touch : touches) {
                    if (touch.id != id) continue;
                    touch.seen = Long.parseLong(words[2]);
                    MainActivity.log("delay phone " + ms(touch.received - touch.down) + " seen " + ms(touch.seen - touch.down)
                            + (touch.down == 0 ? " unknown" : ""));
                }
                break;
            default:
                break;
        }
        invalidate();
    }

    /** The touch and its time travel apart, and any of them may be the first to arrive */
    private void match(Touch touch) {
        long delay = touch.received - pendingDown;
        if (delay > -20 * MS && delay < 2000 * MS && pendingDown > touch.down) touch.down = pendingDown;
    }

    @Override
    public boolean onTouchEvent(MotionEvent event) {
        x = event.getX();
        y = event.getY();
        if (event.getActionMasked() == MotionEvent.ACTION_DOWN) {
            Touch touch = new Touch();
            touch.id = ++lastId;
            touch.received = System.nanoTime();
            match(touch);
            touches.add(touch);
            if (touches.size() > KEPT) touches.remove(0);
            getViewTreeObserver().registerFrameCommitCallback(() -> {
                long drawn = System.nanoTime();
                PrintStream out = mac;
                if (out != null) out.println("drawn " + touch.id + " " + drawn);
            });
        }
        invalidate();
        return true;
    }

    @Override
    protected void onDraw(Canvas canvas) {
        float density = getResources().getDisplayMetrics().density;
        if (!touches.isEmpty()) {
            paint.setColor(0xff4dd0e1);
            canvas.drawCircle(x, y, 28 * density, paint);
        }
        long phone = 0, seen = 0, worst = 0;
        int count = 0;
        for (Touch touch : touches) {
            if (touch.down == 0 || touch.seen == 0) continue;
            count++;
            phone += touch.received - touch.down;
            seen += touch.seen - touch.down;
            worst = Math.max(worst, touch.seen - touch.down);
        }
        Touch last = touches.isEmpty() ? null : touches.get(touches.size() - 1);
        boolean timed = last != null && last.down != 0;
        float line = 40 * density;
        line = text(canvas, line, 16, Color.LTGRAY, "Your touch reaches the phone in");
        line = text(canvas, line, 56, Color.WHITE, timed ? ms(last.received - last.down) + " ms" : "\u2013");
        line = text(canvas, line, 16, Color.LTGRAY, "You see it on the Mac after");
        line = text(canvas, line, 56, Color.WHITE, timed && last.seen != 0 ? ms(last.seen - last.down) + " ms" : "\u2013");
        if (count > 0) {
            line = text(canvas, line, 16, Color.LTGRAY, String.format(Locale.ROOT,
                    "Last %d: %d and %d ms on average, %d at worst", count, ms(phone / count), ms(seen / count), ms(worst)));
        }
        if (mac == null) {
            text(canvas, line, 16, Color.GRAY, "Waiting for Paranza on the Mac");
        } else {
            text(canvas, line, 16, Color.GRAY, "Touch from the Mac. Exact within " + (ms(clockError) + 1) + " ms");
        }
    }

    private float text(Canvas canvas, float line, int size, int color, String text) {
        float density = getResources().getDisplayMetrics().density;
        paint.setColor(color);
        paint.setTextSize(size * density);
        canvas.drawText(text, 16 * density, line + size * density / 2, paint);
        return line + size * density + (size > 20 ? 16 : 24) * density;
    }

    private static long ms(long nanoseconds) {
        return Math.max(0, Math.round(nanoseconds / (double) MS));
    }
}
