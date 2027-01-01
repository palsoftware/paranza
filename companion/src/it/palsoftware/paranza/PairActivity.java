// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

package it.palsoftware.paranza;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.os.Build;
import android.os.Bundle;
import android.provider.Settings;

/**
 * Opens the settings where to pair. Not exported: it turns the developer options on, without which they do not open.
 * Before the first pairing it cannot, and opens the page where the user does it.
 */
public class PairActivity extends Activity {
    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        if (Debugging.isAllowed(this)) Settings.Global.putInt(getContentResolver(), Settings.Global.DEVELOPMENT_SETTINGS_ENABLED, 1);
        startActivity(page(this).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK));
        finish();
    }

    static Intent page(Context context) {
        boolean developer = Debugging.isDeveloper(context);
        Bundle line = new Bundle(); // the settings scroll to it, and make it flash
        line.putString(":settings:fragment_args_key", developer ? "toggle_adb_wireless"
            : "xiaomi".equalsIgnoreCase(Build.MANUFACTURER) ? "device_miui_version" : "build_number");
        return new Intent(developer ? Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS : Settings.ACTION_DEVICE_INFO_SETTINGS)
            .putExtras(line).putExtra(":settings:show_fragment_args", line);
    }
}
