package org.surfacelineage.timezone;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** Schedules the time zone lookup after every boot. */
public class BootReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (Intent.ACTION_BOOT_COMPLETED.equals(intent.getAction())) {
            TimeZoneJobService.schedule(context);
        }
    }
}
