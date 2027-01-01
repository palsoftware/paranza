package it.palsoftware.paranza;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.util.Log;

/** After a restart of the phone, or an update of the app */
public class Boot extends BroadcastReceiver {
    @Override public void onReceive(Context context, Intent intent) {
        if (!Pairing.exists(context)) return;
        try {
            context.startForegroundService(new Intent(context, Link.class));
        } catch (RuntimeException e) { // Android may forbid it: Paranza starts it at the next connection
            Log.w(Link.TAG, "not started", e);
        }
    }
}
