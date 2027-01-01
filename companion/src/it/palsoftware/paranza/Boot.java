// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

package it.palsoftware.paranza;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** After a restart of the phone, or an update of the app */
public class Boot extends BroadcastReceiver {
    @Override public void onReceive(Context context, Intent intent) {
        Link.start(context);
    }
}
