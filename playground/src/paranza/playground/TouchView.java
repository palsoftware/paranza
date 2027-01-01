// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

package paranza.playground;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.view.MotionEvent;
import android.view.View;
import java.util.ArrayList;

/** Draws a grid and the path of every finger; the last gesture stays visible */
final class TouchView extends View {
    private static final int[] COLORS = {0xffff8a65, 0xff4dd0e1, 0xffaed581, 0xffba68c8};

    private static final class Dot {
        final float x;
        final float y;
        final int finger;

        Dot(float x, float y, int finger) {
            this.x = x;
            this.y = y;
            this.finger = finger;
        }
    }

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final ArrayList<Dot> dots = new ArrayList<>();
    private int fingers;

    TouchView(Context context) {
        super(context);
    }

    @Override
    public boolean onTouchEvent(MotionEvent event) {
        if (event.getActionMasked() == MotionEvent.ACTION_DOWN) {
            dots.clear();
            fingers = 0;
        }
        fingers = Math.max(fingers, event.getPointerCount());
        for (int i = 0; i < event.getPointerCount(); i++) {
            dots.add(new Dot(event.getX(i), event.getY(i), event.getPointerId(i)));
        }
        invalidate();
        return true;
    }

    @Override
    protected void onDraw(Canvas canvas) {
        float density = getResources().getDisplayMetrics().density;
        paint.setStrokeWidth(density);
        paint.setColor(Color.DKGRAY);
        for (int i = 0; i <= 10; i++) {
            float x = getWidth() * i / 10f;
            float y = getHeight() * i / 10f;
            canvas.drawLine(x, 0, x, getHeight(), paint);
            canvas.drawLine(0, y, getWidth(), y, paint);
        }
        for (Dot dot : dots) {
            paint.setColor(COLORS[dot.finger % COLORS.length]);
            canvas.drawCircle(dot.x, dot.y, 4 * density, paint);
        }
        paint.setColor(Color.WHITE);
        paint.setTextSize(16 * density);
        String label = dots.isEmpty() ? "Touch anywhere" : "Fingers: " + fingers + "   Points: " + dots.size();
        canvas.drawText(label, 12 * density, 28 * density, paint);
    }
}
