// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

package paranza.playground;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.MotionEvent;
import android.view.View;
import java.util.Random;

/**
 * The worst case for the video: a detailed picture which fills the page, scrolls and zooms like an
 * app which opens. It stops after a while; touch it to start again.
 */
final class MotionView extends View {
    private static final int SIZE = 1024;
    private static final long DURATION = 20_000;

    private final Bitmap picture = createPicture();
    private final Paint paint = new Paint(Paint.FILTER_BITMAP_FLAG);
    private long start;
    private int frames;

    MotionView(Context context) {
        super(context);
    }

    void restart() {
        start = SystemClock.uptimeMillis();
        frames = 0;
        setKeepScreenOn(true);
        invalidate();
    }

    @Override
    public boolean onTouchEvent(MotionEvent event) {
        if (event.getActionMasked() == MotionEvent.ACTION_DOWN) restart();
        return true;
    }

    @Override
    protected void onDraw(Canvas canvas) {
        long time = Math.min(SystemClock.uptimeMillis() - start, DURATION);
        // Every second: 0.4 s of zoom, as in a transition, over a scroll which never stops
        float zoom = 1 + 0.6f * Math.max(0, 1 - time % 1000 / 400f);
        float scroll = time * 2.5f % SIZE; // pixels
        canvas.save();
        canvas.scale(zoom, zoom, getWidth() / 2f, getHeight() / 2f);
        for (float y = -scroll; y < getHeight(); y += SIZE) {
            for (int x = 0; x < getWidth(); x += SIZE) canvas.drawBitmap(picture, x, y, paint);
        }
        canvas.restore();
        frames++;
        if (time < DURATION) postInvalidateOnAnimation();
        else {
            setKeepScreenOn(false);
            MainActivity.log("motion " + frames * 1000L / DURATION + " fps");
        }
    }

    /** Colors, edges and some grain, like icons over a photo; always the same */
    private static Bitmap createPicture() {
        Bitmap bitmap = Bitmap.createBitmap(SIZE, SIZE, Bitmap.Config.ARGB_8888);
        Random random = new Random(1);
        int[] pixels = new int[SIZE * SIZE];
        for (int i = 0; i < pixels.length; i++) {
            int x = i % SIZE;
            int y = i / SIZE;
            int grain = random.nextInt(24);
            pixels[i] = Color.rgb(
                    (int) (100 + 90 * Math.sin(x * Math.PI * 2 / SIZE)) + grain,
                    (int) (100 + 90 * Math.sin(y * Math.PI * 4 / SIZE)) + grain,
                    (int) (100 + 90 * Math.cos((x + y) * Math.PI * 2 / SIZE)) + grain);
        }
        bitmap.setPixels(pixels, 0, SIZE, 0, 0, SIZE, SIZE);
        Canvas canvas = new Canvas(bitmap);
        Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        paint.setTextSize(36);
        for (int i = 0; i < 36; i++) {
            int x = i % 6 * 170 + 20;
            int y = i / 6 * 170 + 20;
            paint.setColor(Color.HSVToColor(new float[] {random.nextInt(360), 0.8f, 0.9f}));
            canvas.drawRoundRect(x, y, x + 110, y + 110, 28, 28, paint);
            paint.setColor(Color.WHITE);
            canvas.drawText("App " + i, x + 4, y + 146, paint);
        }
        return bitmap;
    }
}
