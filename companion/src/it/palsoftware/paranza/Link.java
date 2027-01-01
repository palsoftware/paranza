// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

package it.palsoftware.paranza;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ServiceInfo;
import android.database.ContentObserver;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.NetworkRequest;
import android.net.nsd.NsdManager;
import android.net.nsd.NsdServiceInfo;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.provider.Settings;
import android.util.Log;
import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.InetAddress;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.KeyStore;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Semaphore;
import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLServerSocket;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * Talks with Paranza over the Wi-Fi, without adb: a line of JSON for each message, inside TLS. The Mac knows the
 * certificate of this phone, and says its secret first. This phone tells its state then, and at every change.
 */
public class Link extends Service {
    static final String TAG = "ParanzaCompanion";
    private static final int HELLO = 5_000, SILENCE = 150_000; // ms. Paranza asks something every minute
    private static final int LONGEST = 4096;
    private static final int PAIR = 2; // the notification. 1 is the one of the service

    /** The Mac on the other side, or null */
    static volatile String connectedTo;
    static volatile Runnable onChange;

    private final Handler handler = new Handler(Looper.getMainLooper());
    private final ExecutorService workers = Executors.newCachedThreadPool();
    private final Semaphore places = new Semaphore(32); // also for who has not said its secret yet
    private static final int EACH = 3; // of these, for each address: or anyone on the Wi-Fi could take all the places
    private final Map<InetAddress, Integer> waiting = new ConcurrentHashMap<>();
    private final Map<String, Mac> macs = new ConcurrentHashMap<>();
    private final ContentObserver observer = new ContentObserver(handler) {
        @Override public void onChange(boolean self) {
            Debugging.changed(Link.this);
            tellState();
        }
    };
    private final ContentObserver developer = new ContentObserver(handler) {
        @Override public void onChange(boolean self) { tellState(); }
    };
    private final ConnectivityManager.NetworkCallback wifi = new ConnectivityManager.NetworkCallback() {
        @Override public void onLost(Network network) {
            Debugging.wifiLost(Link.this);
            if (Link.onChange != null) Link.onChange.run();
        }
        @Override public void onAvailable(Network network) { if (Link.onChange != null) Link.onChange.run(); }
    };
    private SSLServerSocket server;
    private NsdManager.RegistrationListener announcement;
    private boolean started;

    private static final class Mac {
        final Socket socket;
        final String name;
        Mac(Socket socket, String name) { this.socket = socket; this.name = name; }
        synchronized void write(JSONObject message) throws IOException {
            socket.getOutputStream().write((message + "\n").getBytes(StandardCharsets.UTF_8));
        }
    }

    static void start(Context context) {
        if (!Pairing.exists(context)) return;
        try {
            context.startForegroundService(new Intent(context, Link.class));
        } catch (RuntimeException e) { // Android may forbid it: Paranza starts it at the next connection
            Log.w(TAG, "not started", e);
        }
    }

    @Override public IBinder onBind(Intent intent) { return null; }

    @Override public int onStartCommand(Intent intent, int flags, int id) {
        getSystemService(NotificationManager.class).createNotificationChannel(
            new NotificationChannel("link", "Connection with Paranza", NotificationManager.IMPORTANCE_LOW));
        startForeground(1, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE);
        if (started) return START_STICKY;
        if (!Pairing.exists(this)) { // the data of the app were deleted: Paranza pairs it again
            stopSelf();
            return START_NOT_STICKY;
        }
        started = true;
        getContentResolver().registerContentObserver(Settings.Global.getUriFor(Debugging.SETTING), false, observer);
        getContentResolver().registerContentObserver(
            Settings.Global.getUriFor(Settings.Global.DEVELOPMENT_SETTINGS_ENABLED), false, developer);
        getSystemService(ConnectivityManager.class).registerNetworkCallback(
            new NetworkRequest.Builder().addTransportType(NetworkCapabilities.TRANSPORT_WIFI).build(), wifi, handler);
        workers.execute(this::listen);
        return START_STICKY;
    }

    @Override public void onDestroy() {
        getContentResolver().unregisterContentObserver(observer);
        getContentResolver().unregisterContentObserver(developer);
        if (started) getSystemService(ConnectivityManager.class).unregisterNetworkCallback(wifi);
        handler.removeCallbacksAndMessages(null);
        if (announcement != null) getSystemService(NsdManager.class).unregisterService(announcement);
        close(server);
        // TLS says goodbye over the network, which Android forbids on the main thread
        new Thread(() -> { for (Mac mac : macs.values()) close(mac.socket); }).start();
        workers.shutdownNow();
        connectedTo = null;
        super.onDestroy();
    }

    /** Android lets only its own settings pair again: a touch opens them */
    private void askToPair(String mac) {
        NotificationManager notifications = getSystemService(NotificationManager.class);
        notifications.createNotificationChannel(new NotificationChannel("pair", "Pairing", NotificationManager.IMPORTANCE_HIGH));
        notifications.notify(PAIR, new Notification.Builder(this, "pair")
            .setSmallIcon(android.R.drawable.stat_notify_sync_noanim)
            .setContentTitle("Pair again with " + mac)
            .setContentText("Touch here, then open Wireless debugging.")
            .setContentIntent(PendingIntent.getActivity(this, PAIR, new Intent(this, PairActivity.class), PendingIntent.FLAG_IMMUTABLE))
            .setAutoCancel(true)
            .build());
    }

    private Notification notification() {
        String mac = connectedTo;
        return new Notification.Builder(this, "link")
            .setSmallIcon(android.R.drawable.stat_notify_sync_noanim)
            .setContentTitle(mac == null ? "Ready for Paranza" : "Connected to Paranza")
            .setContentText(mac)
            .setContentIntent(PendingIntent.getActivity(this, 0, new Intent(this, MainActivity.class), PendingIntent.FLAG_IMMUTABLE))
            .build();
    }

    private void listen() {
        try {
            KeyStore keys = KeyStore.getInstance(Pairing.KEYS);
            keys.load(null);
            KeyManagerFactory managers = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm());
            managers.init(keys, null);
            SSLContext tls = SSLContext.getInstance("TLS");
            tls.init(managers.getKeyManagers(), null, null);
            SSLServerSocket socket = (SSLServerSocket) tls.getServerSocketFactory().createServerSocket(0);
            socket.setEnabledProtocols(new String[] {"TLSv1.3"});
            server = socket;
            handler.post(this::announce);
            while (true) {
                places.acquire();
                try {
                    Socket client = socket.accept();
                    workers.execute(() -> { try { talk(client); } finally { places.release(); } });
                } catch (IOException | RuntimeException e) {
                    places.release();
                    if (socket.isClosed()) return;
                    Log.w(TAG, "not accepted", e);
                }
            }
        } catch (GeneralSecurityException | IOException e) {
            Log.e(TAG, "cannot listen", e);
            handler.post(this::stopSelf); // Paranza starts it again at the next connection
        } catch (InterruptedException e) { /* the service has ended */ }
    }

    private void announce() {
        if (server.isClosed()) return;
        NsdServiceInfo service = new NsdServiceInfo();
        service.setServiceName(Pairing.id(this)); // a random number: it tells nothing of the phone
        service.setServiceType("_paranza._tcp");
        service.setPort(server.getLocalPort());
        announcement = new NsdManager.RegistrationListener() {
            @Override public void onServiceRegistered(NsdServiceInfo info) { Log.i(TAG, "announced"); }
            @Override public void onRegistrationFailed(NsdServiceInfo info, int error) {
                Log.w(TAG, "not announced: " + error);
                handler.post(() -> { announcement = null; handler.postDelayed(Link.this::announce, 5000); });
            }
            @Override public void onServiceUnregistered(NsdServiceInfo info) {}
            @Override public void onUnregistrationFailed(NsdServiceInfo info, int error) {}
        };
        getSystemService(NsdManager.class).registerService(service, NsdManager.PROTOCOL_DNS_SD, announcement);
    }

    private void talk(Socket socket) {
        InetAddress from = socket.getInetAddress();
        boolean waits = true;
        if (waiting.merge(from, 1, Integer::sum) > EACH) {
            noLongerWaits(from);
            close(socket);
            return;
        }
        String id = null;
        Mac mac = null;
        // The time of each read is not enough: one could send a byte at a time, and keep all the places
        Runnable late = () -> workers.execute(() -> close(socket));
        handler.postDelayed(late, 2 * HELLO);
        try {
            socket.setSoTimeout(HELLO);
            InputStream input = new BufferedInputStream(socket.getInputStream());
            JSONObject hello = new JSONObject(readLine(input));
            id = hello.getString("mac");
            if (!Pairing.accepts(this, id, hello.getString("secret"))) throw new IOException("not paired");
            handler.removeCallbacks(late);
            noLongerWaits(from);
            waits = false;
            socket.setSoTimeout(SILENCE);
            mac = new Mac(socket, hello.optString("name", "Mac"));
            Mac old = macs.put(id, mac);
            if (old != null) close(old.socket);
            showConnection();
            mac.write(state());
            while (true) {
                String ask = new JSONObject(readLine(input)).optString("ask");
                if (ask.equals("debugging")) handler.post(() -> Debugging.turnOn(this));
                else if (ask.equals("pair")) askToPair(mac.name);
                else if (ask.equals("reached")) {
                    Debugging.reached(this);
                    getSystemService(NotificationManager.class).cancel(PAIR);
                }
                else mac.write(state()); // also for what only a newer Paranza knows
            }
        } catch (IOException | JSONException e) {
            Log.i(TAG, "connection ended: " + e.getMessage());
        } finally {
            if (waits) noLongerWaits(from);
            handler.removeCallbacks(late);
            close(socket);
            if (mac != null && macs.remove(id, mac)) showConnection();
        }
    }

    private void noLongerWaits(InetAddress from) { waiting.computeIfPresent(from, (address, n) -> n > 1 ? n - 1 : null); }

    private static String readLine(InputStream input) throws IOException {
        ByteArrayOutputStream line = new ByteArrayOutputStream();
        for (int b; (b = input.read()) != '\n'; line.write(b)) {
            if (b < 0) throw new IOException("closed");
            if (line.size() == LONGEST) throw new IOException("too long");
        }
        return new String(line.toByteArray(), StandardCharsets.UTF_8);
    }

    private JSONObject state() throws JSONException {
        return new JSONObject().put("version", version())
            .put("debugging", Debugging.isOn(this)).put("restarted", Debugging.isOffByItself(this))
            .put("developer", Debugging.isDeveloper(this)).put("proof", Pairing.PROOF);
    }

    private long version() {
        try {
            return getPackageManager().getPackageInfo(getPackageName(), 0).getLongVersionCode();
        } catch (PackageManager.NameNotFoundException e) {
            throw new IllegalStateException(e);
        }
    }

    private void tellState() {
        for (Mac mac : macs.values()) workers.execute(() -> {
            try { mac.write(state()); } catch (IOException | JSONException e) { close(mac.socket); }
        });
    }

    private void showConnection() {
        handler.post(() -> {
            connectedTo = macs.isEmpty() ? null : macs.values().iterator().next().name;
            getSystemService(NotificationManager.class).notify(1, notification());
            if (onChange != null) onChange.run();
        });
    }

    private static void close(java.io.Closeable socket) {
        try { if (socket != null) socket.close(); } catch (IOException e) { /* closed anyway */ }
    }
}
