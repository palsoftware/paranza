package it.palsoftware.paranza;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;
import android.provider.Settings;

/** Opens the settings where to pair again. Not exported: it turns the developer options on, without which they do not open. */
public class PairActivity extends Activity {
    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        boolean allowed = Debugging.isAllowed(this);
        if (allowed) Settings.Global.putInt(getContentResolver(), Settings.Global.DEVELOPMENT_SETTINGS_ENABLED, 1);
        Bundle line = new Bundle(); // the settings scroll to it
        line.putString(":settings:fragment_args_key", "toggle_adb_wireless");
        startActivity(new Intent(allowed ? Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS : Settings.ACTION_DEVICE_INFO_SETTINGS)
            .putExtras(line).putExtra(":settings:show_fragment_args", line)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK));
        finish();
    }
}
