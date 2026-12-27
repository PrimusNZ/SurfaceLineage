package org.surfacelineage.wallpaper;

import android.app.WallpaperManager;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.res.Resources;
import android.provider.Settings;
import android.util.Log;

import java.io.InputStream;

/**
 * Puts the "starting" boot screen on the lock screen the first time a new installation starts. A tablet
 * that has finished setup, such as one that gets this app in an update, keeps its lock screen.
 */
public class FirstStartReceiver extends BroadcastReceiver {
    private static final String TAG = "SurfaceLineageWallpaper";
    // Added by android/patches/packages/apps/Backgrounds
    private static final String BACKGROUNDS = "org.lineageos.backgrounds";
    private static final String PICTURE = "surfacelineage_starting";

    @Override
    public void onReceive(Context context, Intent intent) {
        if (!Intent.ACTION_BOOT_COMPLETED.equals(intent.getAction())) return;
        if (Settings.Global.getInt(context.getContentResolver(),
                Settings.Global.DEVICE_PROVISIONED, 0) != 0) return;
        WallpaperManager wallpapers = context.getSystemService(WallpaperManager.class);
        // Negative when the lock screen shows the home screen's wallpaper
        if (wallpapers.getWallpaperId(WallpaperManager.FLAG_LOCK) >= 0) return;

        PendingResult result = goAsync();
        new Thread(() -> {
            try {
                Resources res =
                        context.getPackageManager().getResourcesForApplication(BACKGROUNDS);
                int id = res.getIdentifier(PICTURE, "drawable", BACKGROUNDS);
                try (InputStream picture = res.openRawResource(id)) {
                    wallpapers.setStream(picture, null, true, WallpaperManager.FLAG_LOCK);
                }
            } catch (Exception e) {
                Log.e(TAG, "Couldn't set the lock screen wallpaper", e);
            } finally {
                result.finish();
            }
        }).start();
    }
}
