// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.ClipData;
import android.content.Context;
import android.content.ContextWrapper;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.Icon;
import android.net.Uri;
import android.os.Looper;
import android.provider.DocumentsContract;
import android.provider.Settings;
import java.lang.reflect.Field;
import java.util.ArrayList;

/**
 * Tells on the phone that files have arrived. It is not an app: adb runs it as its own shell, and it
 * ends at once. The buttons belong to Android from then on, and work without the Mac.
 * Arguments: title, text, picture or "", folder to show, type of the files, then their links if any.
 * Or only a text, for the app which adb has just installed.
 */
public class Notify {
    private static final String SHELL = "com.android.shell";

    public static void main(String[] args) throws Exception {
        Looper.prepareMainLooper();
        Class<?> thread = Class.forName("android.app.ActivityThread");
        Context system = (Context) thread.getMethod("getSystemContext").invoke(thread.getMethod("systemMain").invoke(null));
        Context shell = new ContextWrapper(system.createPackageContext(SHELL, 0)) {
            @Override public String getOpPackageName() { return SHELL; }
        };
        NotificationManager manager = shell.getSystemService(NotificationManager.class);
        Field context = NotificationManager.class.getDeclaredField("mContext");
        context.setAccessible(true);
        context.set(manager, shell); // or Android refuses: it would call itself "android"
        manager.createNotificationChannel(
            new NotificationChannel("paranza", "Files from the Mac", NotificationManager.IMPORTANCE_HIGH));

        int id = (int) System.currentTimeMillis(); // never over the one of other files
        Notification.Builder builder = new Notification.Builder(shell, "paranza")
            .setSmallIcon(android.R.drawable.stat_sys_download_done).setAutoCancel(true);
        if (args.length == 1) app(shell, builder, id, args[0]);
        else files(shell, builder, id, args);
        manager.notify("paranza", id, builder.build());
        System.exit(0); // the threads of Android would keep it alive
    }

    private static void app(Context shell, Notification.Builder builder, int id, String text) throws Exception {
        PackageManager apps = shell.getPackageManager();
        PackageInfo last = null;
        for (PackageInfo app : apps.getInstalledPackages(0)) {
            if (last != null && app.lastUpdateTime <= last.lastUpdateTime) continue;
            // Not one which the store is updating meanwhile
            if (SHELL.equals(apps.getInstallSourceInfo(app.packageName).getInitiatingPackageName())) last = app;
        }
        Intent start = apps.getLaunchIntentForPackage(last.packageName);
        builder.setContentTitle(last.applicationInfo.loadLabel(apps)).setContentText(text)
            .setLargeIcon(picture(last.applicationInfo.loadIcon(apps)));
        if (start == null) { // a keyboard, for example: show its page in the settings
            builder.setContentIntent(pending(shell, id, new Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", last.packageName, null))));
        } else {
            PendingIntent open = pending(shell, id, start);
            builder.setContentIntent(open).addAction(button("Open", open));
        }
    }

    private static Bitmap picture(Drawable icon) {
        Bitmap bitmap = Bitmap.createBitmap(192, 192, Bitmap.Config.ARGB_8888);
        icon.setBounds(0, 0, 192, 192);
        icon.draw(new Canvas(bitmap));
        return bitmap;
    }

    private static void files(Context shell, Notification.Builder builder, int id, String[] args) {
        ArrayList<Uri> files = new ArrayList<>();
        for (int i = 5; i < args.length; i++) files.add(Uri.parse(args[i]));
        PendingIntent folder = pending(shell, id, new Intent(Intent.ACTION_VIEW).setDataAndType(
            DocumentsContract.buildDocumentUri("com.android.externalstorage.documents", "primary:" + args[3]),
            DocumentsContract.Document.MIME_TYPE_DIR));
        builder.setContentTitle(args[0]).setContentText(args[1])
            .setStyle(new Notification.BigTextStyle().bigText(args[1]))
            .setContentIntent(folder);
        if (files.size() == 1) {
            PendingIntent open = pending(shell, id, new Intent(Intent.ACTION_VIEW).setDataAndType(files.get(0), args[4]));
            builder.setContentIntent(open).addAction(button("Open", open));
        }
        if (!files.isEmpty()) builder.addAction(button("Share", pending(shell, id, share(files, args[4]))));
        builder.addAction(button("Show in folder", folder));
        Bitmap picture = args[2].isEmpty() ? null : BitmapFactory.decodeFile(args[2]);
        if (picture != null) {
            builder.setLargeIcon(picture)
                .setStyle(new Notification.BigPictureStyle().bigPicture(picture).bigLargeIcon((Bitmap) null));
        }
    }

    private static Intent share(ArrayList<Uri> files, String type) {
        Intent send = new Intent(files.size() == 1 ? Intent.ACTION_SEND : Intent.ACTION_SEND_MULTIPLE).setType(type);
        if (files.size() == 1) send.putExtra(Intent.EXTRA_STREAM, files.get(0));
        else send.putParcelableArrayListExtra(Intent.EXTRA_STREAM, files);
        // The permission to read goes with the clip, not with the extra
        ClipData clip = ClipData.newRawUri(null, files.get(0));
        for (Uri file : files.subList(1, files.size())) clip.addItem(new ClipData.Item(file));
        send.setClipData(clip);
        return Intent.createChooser(send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), null);
    }

    private static Notification.Action button(String title, PendingIntent intent) {
        return new Notification.Action.Builder((Icon) null, title, intent).build();
    }

    private static PendingIntent pending(Context shell, int id, Intent intent) {
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_GRANT_READ_URI_PERMISSION);
        return PendingIntent.getActivity(shell, id, intent, PendingIntent.FLAG_IMMUTABLE);
    }
}
