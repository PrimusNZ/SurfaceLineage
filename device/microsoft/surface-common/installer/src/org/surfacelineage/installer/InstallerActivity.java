package org.surfacelineage.installer;

import android.app.Activity;
import android.graphics.Color;
import android.graphics.Typeface;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import android.os.SystemProperties;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.ScrollView;
import android.widget.TextView;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileReader;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Install SurfaceLineage: welcome, choose drive, erase warning (hold to confirm), progress, done.
 * The disk work is done by installer.sh (run as root by init); this app requests it through the
 * surfacelineage.installer.request property and reads its results from /data/surfacelineage-installer.
 */
public class InstallerActivity extends Activity {
    private static final String DIR = "/data/surfacelineage-installer";
    private static final String REQUEST = "surfacelineage.installer.request";
    private static final long HOLD_MS = 3000;

    private final Handler handler = new Handler(Looper.getMainLooper());
    private LinearLayout root;
    private boolean installing;

    private static class Drive {
        String name, model, os;
        long bytes;
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        ScrollView scroll = new ScrollView(this);
        root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        int pad = dp(32);
        root.setPadding(pad, pad, pad, pad);
        scroll.addView(root);
        setContentView(scroll);
        if (!"1".equals(SystemProperties.get("surfacelineage.installer.live"))) {
            showMessage("SurfaceLineage is already installed",
                    "The installer only runs from the SurfaceLineage USB stick.", false);
            return;
        }
        if (installRunning()) {
            // An install is already running (e.g. the app was closed): show its progress
            showProgress(getSharedPreferences("installer", MODE_PRIVATE).getString("run", ""));
            return;
        }
        showWelcome();
    }

    private static boolean installRunning() {
        return "1".equals(SystemProperties.get("surfacelineage.installer.running"));
    }

    @Override
    public void onBackPressed() {
        if (!installing) super.onBackPressed();
    }

    private int dp(int v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }

    private void clear(String title) {
        root.removeAllViews();
        TextView t = new TextView(this);
        t.setText(title);
        t.setTextSize(28);
        t.setTypeface(Typeface.DEFAULT_BOLD);
        t.setPadding(0, 0, 0, dp(16));
        root.addView(t);
    }

    private TextView text(String s) {
        TextView t = new TextView(this);
        t.setText(s);
        t.setTextSize(18);
        t.setPadding(0, dp(8), 0, dp(8));
        root.addView(t);
        return t;
    }

    private Button button(String label, View.OnClickListener l) {
        Button b = new Button(this);
        b.setText(label);
        b.setTextSize(18);
        b.setOnClickListener(l);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(24);
        lp.gravity = Gravity.END;
        root.addView(b, lp);
        return b;
    }

    private void showWelcome() {
        clear("Install SurfaceLineage");
        text("This copies SurfaceLineage from the USB stick to this device's internal drive, "
                + "so it starts without the stick.");
        text("The whole drive you choose is erased, and SurfaceLineage uses all of it.");
        button("Next", v -> findDrives());
    }

    private void findDrives() {
        clear("Choose a drive");
        text("Looking for drives…");
        File list = new File(DIR, "drives.txt");
        long before = list.lastModified();
        String stamp = SystemProperties.get("surfacelineage.installer.listed");
        SystemProperties.set(REQUEST, "list");
        long start = System.currentTimeMillis();
        handler.post(new Runnable() {
            @Override
            public void run() {
                boolean ready = !stamp.equals(SystemProperties.get("surfacelineage.installer.listed"))
                        && list.lastModified() >= before;
                if (ready) {
                    showDrives(readDrives(list));
                } else if (System.currentTimeMillis() - start > 30000) {
                    showMessage("Couldn't list the drives", "The installer didn't answer. Restart and try again.", true);
                } else {
                    handler.postDelayed(this, 500);
                }
            }
        });
    }

    private List<Drive> readDrives(File f) {
        List<Drive> drives = new ArrayList<>();
        try (BufferedReader r = new BufferedReader(new FileReader(f))) {
            String line;
            while ((line = r.readLine()) != null) {
                String[] p = line.split("\\|", -1);
                if (p.length < 4) continue;
                Drive d = new Drive();
                d.name = p[0];
                d.bytes = Long.parseLong(p[1]);
                d.model = p[2];
                d.os = p[3];
                drives.add(d);
            }
        } catch (Exception e) {
            // empty list
        }
        return drives;
    }

    private static String size(long bytes) {
        return String.format("%.0f GB", bytes / 1e9);
    }

    private void showDrives(List<Drive> drives) {
        clear("Choose a drive");
        if (drives.isEmpty()) {
            text("No internal drive was found that SurfaceLineage can be installed to. "
                    + "The USB stick itself is never offered.");
            button("Close", v -> finish());
            return;
        }
        text("SurfaceLineage will be installed to the drive you choose.");
        RadioGroup group = new RadioGroup(this);
        for (int i = 0; i < drives.size(); i++) {
            Drive d = drives.get(i);
            RadioButton rb = new RadioButton(this);
            rb.setId(View.generateViewId());
            rb.setTag(d);
            rb.setTextSize(18);
            rb.setPadding(dp(8), dp(12), 0, dp(12));
            rb.setText(d.model + " — " + size(d.bytes)
                    + (d.os.isEmpty() ? "" : "\nContains: " + d.os));
            group.addView(rb);
            if (i == 0) rb.setChecked(true);
        }
        root.addView(group);
        button("Next", v -> {
            RadioButton rb = group.findViewById(group.getCheckedRadioButtonId());
            if (rb != null) showWarning((Drive) rb.getTag());
        });
    }

    private void showWarning(Drive d) {
        clear("Erase " + d.model + "?");
        String what = d.os.isEmpty() ? "any existing operating system" : d.os;
        TextView w = text("Everything on " + d.model + " (" + size(d.bytes) + ") will be erased, "
                + "including " + what + " and all files. This can't be undone.");
        w.setTextColor(Color.rgb(0xff, 0x80, 0x80));
        text("Keep the charger connected while it installs.");
        Button hold = button("Hold to erase and install", null);
        final Runnable go = () -> startInstall(d);
        hold.setOnTouchListener((v, e) -> {
            if (e.getAction() == MotionEvent.ACTION_DOWN) {
                hold.setText("Keep holding…");
                handler.postDelayed(go, HOLD_MS);
            } else if (e.getAction() == MotionEvent.ACTION_UP
                    || e.getAction() == MotionEvent.ACTION_CANCEL) {
                handler.removeCallbacks(go);
                if (!installing) hold.setText("Hold to erase and install");
            }
            return true;
        });
        Button back = new Button(this);
        back.setText("Back");
        back.setOnClickListener(v -> findDrives());
        root.addView(back);
    }

    private void startInstall(Drive d) {
        String run = "";
        if (!installRunning()) {
            // Each install gets an ID; only progress and results carrying it are shown
            run = Long.toString(System.currentTimeMillis());
            getSharedPreferences("installer", MODE_PRIVATE).edit().putString("run", run).commit();
            SystemProperties.set(REQUEST, "install:" + d.name + ":" + run);
        }
        showProgress(run);
    }

    private void showProgress(String run) {
        installing = true;
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        clear("Installing");
        TextView msg = text("Starting…");
        ProgressBar bar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        bar.setMax(100);
        root.addView(bar, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(24)));
        TextView eta = text("");
        long start = System.currentTimeMillis();
        handler.post(new Runnable() {
            @Override
            public void run() {
                Map<String, String> s = readStatus();
                if (!run.isEmpty() && !run.equals(s.get("id"))) {
                    s.clear();   // left over from an earlier attempt
                }
                String state = s.getOrDefault("state", "");
                if (!installRunning() && state.isEmpty()
                        && System.currentTimeMillis() - start > 15000) {
                    installing = false;
                    showMessage("Installation didn't start", "The installer didn't answer. Restart and try again.", true);
                    return;
                }
                int pct = parse(s.get("percent"));
                bar.setProgress(pct);
                msg.setText(s.getOrDefault("message", "Starting…"));
                if (pct > 5 && pct < 100) {
                    long elapsed = System.currentTimeMillis() - start;
                    long left = elapsed * (100 - pct) / pct / 60000;
                    eta.setText(left < 1 ? "Less than a minute left" : "About " + left + " min left");
                }
                if ("done".equals(state)) {
                    installing = false;
                    showDone();
                } else if ("error".equals(state)) {
                    installing = false;
                    showMessage("Installation failed", s.getOrDefault("message", "Unknown error")
                            + "\n\nThe log is in " + DIR + "/install.log.", true);
                } else {
                    handler.postDelayed(this, 1000);
                }
            }
        });
    }

    private static int parse(String s) {
        try {
            return Integer.parseInt(s);
        } catch (Exception e) {
            return 0;
        }
    }

    private Map<String, String> readStatus() {
        Map<String, String> m = new HashMap<>();
        try (BufferedReader r = new BufferedReader(new FileReader(new File(DIR, "status.txt")))) {
            String line;
            while ((line = r.readLine()) != null) {
                int i = line.indexOf('=');
                if (i > 0) m.put(line.substring(0, i), line.substring(i + 1));
            }
        } catch (Exception e) {
            // not written yet
        }
        return m;
    }

    private void showDone() {
        clear("SurfaceLineage is installed");
        text("Remove the USB stick, then restart. The device will start SurfaceLineage from its internal drive.");
        button("Restart", v -> getSystemService(PowerManager.class).reboot(null));
    }

    private void showMessage(String title, String body, boolean back) {
        clear(title);
        text(body);
        if (back) {
            button("Back", v -> showWelcome());
        } else {
            button("Close", v -> finish());
        }
    }
}
