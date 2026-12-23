package org.surfacelineage.timezone;

import android.app.AlarmManager;
import android.app.job.JobInfo;
import android.app.job.JobParameters;
import android.app.job.JobScheduler;
import android.app.job.JobService;
import android.content.ComponentName;
import android.content.Context;
import android.content.SharedPreferences;
import android.provider.Settings;
import android.util.Log;

import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.TimeZone;
import java.util.regex.Pattern;

import javax.net.ssl.HttpsURLConnection;

/**
 * Sets the time zone from the public IP address.
 *
 * Wi-Fi-only Surface tablets have no phone network and no location source, so Android's automatic
 * time zone has nothing to work from. This job runs once the first working network connection
 * after boot is up, then about every 6 hours while connected. It asks one of these no-key services
 * over HTTPS, in order, which only return the IANA time zone ID for the caller's IP address:
 *   https://ipapi.co/timezone   (ipapi.co)
 *   https://ipinfo.io/timezone  (ipinfo.io, used if the first fails)
 * Nothing is sent except the request itself (no identifiers or cookies). The answer is wrong while
 * a VPN is in use: it gives the VPN server's zone.
 *
 * It only acts while "automatic time zone" (Settings.Global.AUTO_TIME_ZONE) is on, and stops for
 * good once the zone has been changed by hand (the zone differs from the last one it applied).
 */
public class TimeZoneJobService extends JobService {
    private static final String TAG = "SurfaceLineageTimeZone";
    private static final int JOB_ON_CONNECT = 1;
    private static final int JOB_PERIODIC = 2;
    private static final long PERIOD_MS = 6 * 60 * 60 * 1000L;
    private static final String[] SERVICES = {
        "https://ipapi.co/timezone",
        "https://ipinfo.io/timezone",
    };
    private static final Pattern ZONE_ID =
            Pattern.compile("^[A-Za-z]+(/[A-Za-z0-9_+\\-]+){1,2}$");
    private static final String PREFS = "timezone";
    private static final String KEY_LAST_APPLIED = "last_applied";
    private static final String KEY_MANUAL = "manual_override";

    static void schedule(Context context) {
        JobScheduler js = context.getSystemService(JobScheduler.class);
        ComponentName c = new ComponentName(context, TimeZoneJobService.class);
        js.schedule(new JobInfo.Builder(JOB_ON_CONNECT, c)
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .build());
        js.schedule(new JobInfo.Builder(JOB_PERIODIC, c)
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPeriodic(PERIOD_MS)
                .build());
    }

    @Override
    public boolean onStartJob(JobParameters params) {
        new Thread(() -> {
            try {
                update();
            } catch (Exception e) {
                Log.w(TAG, "lookup failed: " + e);
            }
            jobFinished(params, false);
        }, TAG).start();
        return true;
    }

    @Override
    public boolean onStopJob(JobParameters params) {
        return false;
    }

    private void update() {
        if (Settings.Global.getInt(getContentResolver(), Settings.Global.AUTO_TIME_ZONE, 1) == 0) {
            Log.i(TAG, "automatic time zone is off; not looking up");
            return;
        }
        SharedPreferences prefs = getSharedPreferences(PREFS, MODE_PRIVATE);
        String current = TimeZone.getDefault().getID();
        String lastApplied = prefs.getString(KEY_LAST_APPLIED, null);
        if (prefs.getBoolean(KEY_MANUAL, false)
                || (lastApplied != null && !lastApplied.equals(current))) {
            prefs.edit().putBoolean(KEY_MANUAL, true).apply();
            Log.i(TAG, "time zone was set by hand (" + current + "); not changing it");
            return;
        }
        String zone = lookUp();
        if (zone == null) return;
        if (!zone.equals(current)) {
            getSystemService(AlarmManager.class).setTimeZone(zone);
            Log.i(TAG, "time zone set to " + zone + " (was " + current + ")");
        }
        prefs.edit().putString(KEY_LAST_APPLIED, zone).apply();
    }

    private static String lookUp() {
        for (String service : SERVICES) {
            try {
                String zone = fetch(service);
                if (zone != null && ZONE_ID.matcher(zone).matches()
                        && Arrays.asList(TimeZone.getAvailableIDs()).contains(zone)) {
                    return zone;
                }
                Log.w(TAG, service + ": unusable answer");
            } catch (Exception e) {
                Log.w(TAG, service + ": " + e);
            }
        }
        return null;
    }

    private static String fetch(String service) throws Exception {
        HttpsURLConnection conn = (HttpsURLConnection) new URL(service).openConnection();
        try {
            conn.setConnectTimeout(10000);
            conn.setReadTimeout(10000);
            conn.setInstanceFollowRedirects(false);
            conn.setUseCaches(false);
            conn.setRequestProperty("User-Agent", "SurfaceLineage-TimeZone");
            if (conn.getResponseCode() != HttpURLConnection.HTTP_OK) return null;
            try (InputStream in = conn.getInputStream()) {
                byte[] buf = new byte[64];
                int n = 0;
                for (int r; n < buf.length && (r = in.read(buf, n, buf.length - n)) > 0; ) n += r;
                return new String(buf, 0, n, StandardCharsets.US_ASCII).trim();
            }
        } finally {
            conn.disconnect();
        }
    }
}
