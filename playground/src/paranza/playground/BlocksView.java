// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

package paranza.playground;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;

/** Numbered blocks that move like the icons of the Home screen: hold one, drag it, the others make room */
final class BlocksView extends View {
    private static final int COLUMNS = 4;
    private static final int ROWS = 5;
    private static final int COUNT = COLUMNS * ROWS;

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Runnable lift = this::lift;
    /** The block in each cell */
    private int[] order = new int[COUNT];
    private int[] orderBeforeLift;
    /** Where each block is drawn: it slides towards its cell */
    private final float[] drawnX = new float[COUNT];
    private final float[] drawnY = new float[COUNT];

    private int held = -1;
    private float downX;
    private float downY;
    private float fingerX;
    private float fingerY;
    /** From the finger to the center of the held block */
    private float gripX;
    private float gripY;

    BlocksView(Context context) {
        super(context);
        for (int i = 0; i < COUNT; i++) order[i] = i;
        paint.setTextAlign(Paint.Align.CENTER);
    }

    @Override
    public boolean onTouchEvent(MotionEvent event) {
        fingerX = event.getX();
        fingerY = event.getY();
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                downX = fingerX;
                downY = fingerY;
                postDelayed(lift, ViewConfiguration.getLongPressTimeout());
                break;
            case MotionEvent.ACTION_MOVE:
                if (held >= 0) {
                    moveHeld();
                } else if (Math.hypot(fingerX - downX, fingerY - downY)
                        > ViewConfiguration.get(getContext()).getScaledTouchSlop()) {
                    removeCallbacks(lift); // a swipe, not a hold
                }
                break;
            case MotionEvent.ACTION_UP:
                removeCallbacks(lift);
                if (held >= 0) MainActivity.log("block drop " + (held + 1) + " at " + (cellOf(held) + 1));
                held = -1;
                break;
            case MotionEvent.ACTION_CANCEL:
                removeCallbacks(lift);
                if (held >= 0) {
                    order = orderBeforeLift;
                    MainActivity.log("block cancel " + (held + 1) + " back to " + (cellOf(held) + 1));
                }
                held = -1;
                break;
            default:
                break;
        }
        invalidate();
        return true;
    }

    private void lift() {
        int cell = cellAt(downX, downY);
        held = order[cell];
        orderBeforeLift = order.clone();
        gripX = centerX(cell) - downX;
        gripY = centerY(cell) - downY;
        performHapticFeedback(HapticFeedbackConstants.LONG_PRESS);
        MainActivity.log("block lift " + (held + 1) + " from " + (cell + 1));
        invalidate();
    }

    private void moveHeld() {
        int from = cellOf(held);
        int to = cellAt(fingerX + gripX, fingerY + gripY);
        if (from == to) return;
        int step = from < to ? 1 : -1;
        for (int cell = from; cell != to; cell += step) order[cell] = order[cell + step];
        order[to] = held;
        MainActivity.log("block move " + (held + 1) + " to " + (to + 1));
    }

    private int cellOf(int block) {
        int cell = 0;
        while (order[cell] != block) cell++;
        return cell;
    }

    private int cellAt(float x, float y) {
        int column = Math.max(0, Math.min(COLUMNS - 1, (int) (x * COLUMNS / getWidth())));
        int row = Math.max(0, Math.min(ROWS - 1, (int) (y * ROWS / getHeight())));
        return row * COLUMNS + column;
    }

    private float centerX(int cell) {
        return (cell % COLUMNS + 0.5f) * getWidth() / COLUMNS;
    }

    private float centerY(int cell) {
        return (cell / COLUMNS + 0.5f) * getHeight() / ROWS;
    }

    @Override
    protected void onSizeChanged(int width, int height, int oldWidth, int oldHeight) {
        for (int cell = 0; cell < COUNT; cell++) {
            drawnX[order[cell]] = centerX(cell);
            drawnY[order[cell]] = centerY(cell);
        }
    }

    @Override
    protected void onDraw(Canvas canvas) {
        float size = Math.min((float) getWidth() / COLUMNS, (float) getHeight() / ROWS) * 0.7f;
        boolean sliding = false;
        for (int cell = 0; cell < COUNT; cell++) {
            int block = order[cell];
            if (block == held) continue;
            float dx = centerX(cell) - drawnX[block];
            float dy = centerY(cell) - drawnY[block];
            boolean arrived = Math.hypot(dx, dy) < 1;
            drawnX[block] += arrived ? dx : dx * 0.25f;
            drawnY[block] += arrived ? dy : dy * 0.25f;
            sliding |= !arrived;
            drawBlock(canvas, block, size);
        }
        if (held >= 0) { // last, so that it stays above the others
            drawnX[held] = fingerX + gripX;
            drawnY[held] = fingerY + gripY;
            drawBlock(canvas, held, size * 1.15f);
        }
        if (sliding) postInvalidateOnAnimation();
    }

    private void drawBlock(Canvas canvas, int block, float size) {
        float x = drawnX[block];
        float y = drawnY[block];
        paint.setColor(Color.HSVToColor(new float[] {block * 360f / COUNT, 0.45f, block == held ? 1 : 0.85f}));
        canvas.drawRoundRect(x - size / 2, y - size / 2, x + size / 2, y + size / 2, size / 4, size / 4, paint);
        paint.setColor(Color.BLACK);
        paint.setTextSize(size * 0.4f);
        canvas.drawText(String.valueOf(block + 1), x, y - (paint.ascent() + paint.descent()) / 2, paint);
    }
}
