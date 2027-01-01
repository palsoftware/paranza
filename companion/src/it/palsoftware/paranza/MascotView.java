// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

package it.palsoftware.paranza;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Rect;
import android.util.DisplayMetrics;
import android.view.View;

/** The octopus, as wide as the screen so that another can come from its edge. It moves only while somebody can see it. */
final class MascotView extends View {
    private static final int COLUMNS = 2 * Mascot.COLUMNS; // of the whole width
    private static final int STEP = 250, MEETING_STEP = 125, LATE = 25; // ms
    private final Paint paint = new Paint(); // without a filter: the pixels stay sharp
    private final Rect target = new Rect();
    private final Runnable next = this::next;
    private Mascot.Pose pose = Mascot.Pose.READY;
    private int step;
    private final Bitmap[] parts = new Bitmap[Mascot.PARTS]; // of the meeting, at this step
    private long drawnAt; // ms
    private float met; // ms since the meeting began

    MascotView(Context context) {
        super(context);
        paint.setFilterBitmap(false);
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO); // the text below says the same
    }

    /** MEETING goes on until its end, if what follows is READY. It is not for later: nobody saw it, nobody sees it. */
    void show(Mascot.Pose pose) {
        boolean seen = getWindowVisibility() == VISIBLE;
        if (pose == Mascot.Pose.MEETING && !(seen && ValueAnimator.areAnimatorsEnabled())) pose = Mascot.Pose.READY;
        if (pose == this.pose || pose == Mascot.Pose.READY && this.pose == Mascot.Pose.MEETING) return;
        this.pose = pose;
        step = 0;
        met = drawnAt = 0;
        parts[0] = null;
        invalidate();
        play(seen);
    }

    private void play(boolean on) {
        removeCallbacks(next);
        if (on && pose != Mascot.Pose.MEETING && ValueAnimator.areAnimatorsEnabled()) postDelayed(next, STEP);
    }

    private void next() {
        step = (step + 1) % pose.steps;
        invalidate();
        play(true);
    }

    @Override public void onVisibilityAggregated(boolean visible) {
        super.onVisibilityAggregated(visible);
        play(visible);
    }

    private int pixel() {
        DisplayMetrics screen = getResources().getDisplayMetrics();
        return (Math.min(screen.widthPixels, screen.heightPixels) + COLUMNS - 1) / COLUMNS;
    }

    @Override protected void onMeasure(int width, int height) {
        setMeasuredDimension(MeasureSpec.getSize(width), Mascot.ROWS * pixel());
    }

    @Override protected void onDraw(Canvas canvas) {
        if (pose == Mascot.Pose.MEETING) {
            meet(canvas);
            return;
        }
        draw(canvas, Bitmap.createBitmap(
            Mascot.pixels(pose, step), Mascot.COLUMNS, Mascot.ROWS, Bitmap.Config.ARGB_8888), 0, 0);
    }

    /**
     * At every frame of the screen, and not at every step: the phone is busy, because Paranza starts to show its
     * screen at the same time. After a late frame it goes on from where it was, without a leap.
     */
    private void meet(Canvas canvas) {
        long now = getDrawingTime();
        if (drawnAt != 0) met += Math.min(now - drawnAt, LATE);
        drawnAt = now;
        float at = met / MEETING_STEP;
        if (at >= pose.steps) {
            pose = Mascot.Pose.READY;
            step = 0;
            play(true);
            onDraw(canvas);
            return;
        }
        boolean changed = parts[0] == null || step != (int) at;
        step = (int) at;
        for (int part = 0; part < parts.length; part++) {
            if (changed) parts[part] = Bitmap.createBitmap(
                Mascot.meeting(part, step), COLUMNS, Mascot.ROWS, Bitmap.Config.ARGB_8888);
            draw(canvas, parts[part], Mascot.across(part, at), Mascot.up(part, at));
        }
        postInvalidateOnAnimation();
    }

    private void draw(Canvas canvas, Bitmap image, float across, float up) {
        int pixel = pixel(), width = image.getWidth() * pixel;
        int left = (getWidth() - width) / 2 + Math.round(across * pixel), top = -Math.round(up * pixel);
        target.set(left, top, left + width, top + getHeight());
        canvas.drawBitmap(image, null, target, paint);
    }
}
