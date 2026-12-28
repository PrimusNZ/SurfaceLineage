package org.surfacelineage.installer;

import android.app.Activity;
import android.content.res.ColorStateList;
import android.graphics.Color;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import android.os.SystemProperties;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.FrameLayout;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.content.Context;
import android.content.Intent;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.TextView;

import com.google.android.setupdesign.GlifLayout;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileReader;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Install SurfaceLineage: welcome, choose drive, erase warning (hold to confirm), progress, done.
 * Uses the same GlifLayout template as the LineageOS setup wizard.
 *
 * The disk work is done by installer.sh (run as root by init); this app requests it through the
 * surfacelineage.installer.request property and reads its results from /data/surfacelineage-installer.
 *
 * Preview mode (start with --ez preview true) walks every screen with sample data and a simulated
 * install, for checking the look on any device. It never sends a request to the installer.
 */
public class InstallerActivity extends Activity {
    private static final String DIR = "/data/surfacelineage-installer";
    private static final String REQUEST = "surfacelineage.installer.request";
    private static final int HOLD_SECONDS = 5;

    private final Handler handler = new Handler(Looper.getMainLooper());
    private GlifLayout glif;
    private LinearLayout content;
    private boolean installing;
    private boolean preview;

    private static class Drive {
        String name, model, os;
        long bytes;
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        preview = getIntent().getBooleanExtra("preview", false);
        setContentView(R.layout.installer);
        fullScreen();
        glif = findViewById(R.id.glif);
        content = findViewById(R.id.content);
        // No back arrow at the top left; "Exit Installer" at the bottom left replaces it
        com.google.android.setupdesign.template.FloatingBackButtonMixin fb =
                glif.getMixin(com.google.android.setupdesign.template.FloatingBackButtonMixin.class);
        if (fb != null) fb.setVisibility(View.GONE);
        View fbc = glif.findViewById(
                com.google.android.setupdesign.R.id.sud_layout_floating_back_button_container);
        if (fbc != null) fbc.setVisibility(View.GONE);
        // The locked installing screen (InstallingActivity) only ever shows the progress
        if (this instanceof InstallingActivity) {
            showProgress(getIntent().getStringExtra("run"));
            return;
        }
        // Back from the locked installing screen with the result
        String result = getIntent().getStringExtra("result");
        if ("done".equals(result)) {
            showDone();
            return;
        } else if ("error".equals(result)) {
            showFailed(getIntent().getStringExtra("message"));
            return;
        } else if ("nostart".equals(result)) {
            showMessage("Installation didn't start",
                    "The installer didn't answer. Restart and try again.", true);
            return;
        }
        if (preview) {
            String pg = getIntent().getStringExtra("page");
            Drive sample = sampleDrives().get(0);
            if ("progress".equals(pg)) {
                lockedProgress("preview");   // simulated; nothing is sent to the installer
            } else if ("failed".equals(pg)) {   // what a failed install looks like (sample error)
                showFailed("Couldn't copy the system to the drive.");
            } else if ("done".equals(pg)) {
                showDone();
            } else if ("drives".equals(pg)) {
                findDrives();
            } else if ("session".equals(pg)) {
                showSession(sample);
            } else if ("countdown".equals(pg)) {
                showWarning(sample);        // ring frozen at 3 seconds left, for screenshots only
                if (countdown != null) {
                    countdown.setVisibility(View.VISIBLE);
                    countdown.set(0.4f, 3);
                }
            } else {
                showWelcome();
            }
            return;
        }
        if (!"1".equals(SystemProperties.get("surfacelineage.installer.live"))) {
            showMessage("SurfaceLineage is already installed",
                    "This device is already running SurfaceLineage.", false);
            exit.setVisibility(View.GONE);   // "Close" already does this
            return;
        }
        if (installRunning()) {
            lockedProgress(getSharedPreferences("installer", MODE_PRIVATE).getString("run", ""));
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

    // ---- page helpers --------------------------------------------------------------------------

    // Footer buttons: rounded (pill) like the LineageOS setup wizard; filled Next, outlined Back
    private LinearLayout buttons;
    private Button next, back;

    private Button pill(boolean filled) {
        Button b = new Button(this);
        b.setAllCaps(false);
        b.setTextSize(16);
        b.setMinWidth(dp(120));
        b.setPadding(dp(28), 0, dp(28), 0);
        android.graphics.drawable.GradientDrawable bg = new android.graphics.drawable.GradientDrawable();
        bg.setCornerRadius(dp(28));
        if (filled) {
            bg.setColor(accent());
            b.setTextColor(Color.rgb(0x10, 0x20, 0x20));
        } else {
            bg.setColor(Color.TRANSPARENT);
            bg.setStroke(dp(1), accent());
            b.setTextColor(accent());
        }
        b.setBackground(bg);
        b.setStateListAnimator(null);
        return b;
    }

    private void page(String title, String description) {
        handler.removeCallbacksAndMessages(null);
        glif.setHeaderText(title);
        glif.setIcon(getDrawable(R.drawable.ic_install));
        View icon = glif.findViewById(com.google.android.setupdesign.R.id.sud_layout_icon);
        if (icon != null) icon.setVisibility(View.VISIBLE);
        glif.setPadding(glif.getPaddingLeft(), 0, glif.getPaddingRight(), glif.getPaddingBottom());
        glif.setDescriptionText(description);
        if (sweep != null) { sweep.cancel(); sweep = null; }
        glif.setProgressBarShown(false);
        content.removeAllViews();
        for (View o : overlays) root().removeView(o);
        overlays.clear();
        if (headerExtra != null) {
            ((android.view.ViewGroup) headerExtra.getParent()).removeView(headerExtra);
            headerExtra = null;
        }
        if (buttons == null) {
            buttons = new LinearLayout(this);
            buttons.setOrientation(LinearLayout.HORIZONTAL);
            buttons.setGravity(Gravity.END | Gravity.CENTER_VERTICAL);
            back = pill(false);
            next = pill(true);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT, dp(56));
            lp.setMarginStart(dp(16));
            buttons.addView(back, lp);
            buttons.addView(next, new LinearLayout.LayoutParams(lp));
        }
        next.setVisibility(View.GONE);
        back.setVisibility(View.GONE);
        if (exit == null) {
            exit = pill(false);
            exit.setText("Exit Installer");
            // Only closes the app and returns to Android; never restarts the device
            exit.setOnClickListener(v -> finish());
            exit.setMinHeight(dp(56));
            pinBottom(exit, Gravity.START);
        }
        exit.setVisibility(View.VISIBLE);
    }

    private Button exit;

    /** Full screen: hide the status bar, navigation buttons and taskbar (a swipe in from the edge
     *  shows them briefly). */
    private void fullScreen() {
        android.view.WindowInsetsController c = getWindow().getInsetsController();
        if (c == null) return;
        c.hide(android.view.WindowInsets.Type.systemBars());
        c.setSystemBarsBehavior(
                android.view.WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus) fullScreen();
    }

    private Countdown countdown;

    /** Adds the button row below the page content (call after the page's views are added). */
    private void footerRow() {
        if (buttons.getParent() != null) ((android.view.ViewGroup) buttons.getParent()).removeView(buttons);
        // Pinned to the bottom-right corner of the screen on every page
        pinBottom(buttons, Gravity.END);
    }

    private void primary(String label, View.OnClickListener l) {
        next.setText(label);
        next.setOnClickListener(l);
        next.setVisibility(View.VISIBLE);
        footerRow();
    }

    private void secondary(String label, View.OnClickListener l) {
        back.setText(label);
        back.setOnClickListener(l);
        back.setVisibility(View.VISIBLE);
        footerRow();
    }

    private TextView text(String s) {
        TextView t = new TextView(this);
        t.setText(s);
        t.setTextAppearance(android.R.style.TextAppearance_DeviceDefault_Medium);
        t.setPadding(0, dp(8), 0, dp(8));
        content.addView(t);
        return t;
    }

    private int accent() {
        TypedValue v = new TypedValue();
        getTheme().resolveAttribute(android.R.attr.colorAccent, v, true);
        return v.data;
    }

    // ---- screens -------------------------------------------------------------------------------

    private void showWelcome() {
        page("Install SurfaceLineage",
                "Copy SurfaceLineage from this USB stick to the device's internal drive, so it "
                        + "starts without the stick.");
        text("The whole drive you choose is erased, and SurfaceLineage uses all of it.");
        text("Connect the charger before you start.");
        primary("Next", v -> findDrives());
    }

    private void findDrives() {
        page("Choose a drive", "Looking for drives…");
        thickTop(true);
        if (preview) {
            // Opened straight onto this page (screenshots): stay on the search for a while
            boolean direct = "drives".equals(getIntent().getStringExtra("page"));
            handler.postDelayed(() -> showDrives(sampleDrives()), direct ? 15000 : 1200);
            return;
        }
        File list = new File(DIR, "drives.txt");
        String stamp = SystemProperties.get("surfacelineage.installer.listed");
        SystemProperties.set(REQUEST, "list");
        long start = System.currentTimeMillis();
        handler.post(new Runnable() {
            @Override
            public void run() {
                if (!stamp.equals(SystemProperties.get("surfacelineage.installer.listed"))) {
                    showDrives(readDrives(list));
                } else if (System.currentTimeMillis() - start > 30000) {
                    showMessage("Couldn't list the drives",
                            "The installer didn't answer. Restart and try again.", true);
                } else {
                    handler.postDelayed(this, 500);
                }
            }
        });
    }

    private static List<Drive> sampleDrives() {
        List<Drive> l = new ArrayList<>();
        Drive d = new Drive();
        d.name = "sda";
        d.model = "HFS064G3AMNB-220";
        d.bytes = 64023257088L;
        d.os = "Windows";
        l.add(d);
        return l;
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
        if (drives.isEmpty()) {
            page("No drive found", "No internal drive was found that SurfaceLineage can be "
                    + "installed to. The USB stick itself is never offered.");
            primary("Close", v -> finish());
            return;
        }
        page("Choose a drive", "SurfaceLineage will be installed to the drive you choose.");
        RadioGroup group = new RadioGroup(this);
        for (int i = 0; i < drives.size(); i++) {
            Drive d = drives.get(i);
            RadioButton rb = new RadioButton(this);
            rb.setId(View.generateViewId());
            rb.setTag(d);
            rb.setTextAppearance(android.R.style.TextAppearance_DeviceDefault_Medium);
            rb.setPadding(dp(12), dp(16), 0, dp(16));
            rb.setText(d.model + "\n" + size(d.bytes)
                    + (d.os.isEmpty() ? "" : " · " + d.os));
            group.addView(rb);
            if (i == 0) rb.setChecked(true);
        }
        content.addView(group);
        primary("Next", v -> {
            RadioButton rb = group.findViewById(group.getCheckedRadioButtonId());
            if (rb != null) showSession((Drive) rb.getTag());
        });
        secondary("Back", v -> showWelcome());
    }

    /** Whether the installed system keeps this live session (apps, Wi-Fi, settings) or starts fresh. */
    private boolean keepSession = true;

    private void showSession(Drive d) {
        page("Keep this session?", "The installed system can carry on from this session, or start "
                + "fresh and run the setup again.");
        RadioGroup group = new RadioGroup(this);
        RadioButton keep = new RadioButton(this);
        keep.setId(View.generateViewId());
        keep.setTextAppearance(android.R.style.TextAppearance_DeviceDefault_Medium);
        keep.setPadding(dp(12), dp(16), 0, dp(16));
        keep.setText("Keep this session\nApps, Wi-Fi networks, accounts and settings come with it");
        RadioButton fresh = new RadioButton(this);
        fresh.setId(View.generateViewId());
        fresh.setTextAppearance(android.R.style.TextAppearance_DeviceDefault_Medium);
        fresh.setPadding(dp(12), dp(16), 0, dp(16));
        fresh.setText("Start fresh\nSet the device up again when it first starts");
        group.addView(keep);
        group.addView(fresh);
        (keepSession ? keep : fresh).setChecked(true);
        content.addView(group);
        primary("Next", v -> {
            keepSession = group.getCheckedRadioButtonId() == keep.getId();
            showWarning(d);
        });
        secondary("Back", v -> findDrives());
    }

    private void showWarning(Drive d) {
        String what = d.os.isEmpty() ? "any existing operating system" : d.os;
        page("Erase " + d.model + "?", "Everything on this " + size(d.bytes) + " drive will be "
                + "erased, including " + what + " and all files. This can't be undone.");
        text("Hold the button below for " + HOLD_SECONDS + " seconds to erase the drive and "
                + "install SurfaceLineage.");
        Button hold = new Button(this);
        hold.setText("Hold to erase and install");
        hold.setAllCaps(false);
        hold.setTextColor(Color.WHITE);
        hold.setTextSize(20);
        android.graphics.drawable.GradientDrawable red = new android.graphics.drawable.GradientDrawable();
        red.setCornerRadius(dp(64));
        red.setColor(Color.rgb(0xB3, 0x26, 0x1E));
        hold.setBackground(red);
        hold.setStateListAnimator(null);
        android.widget.FrameLayout.LayoutParams lp = new android.widget.FrameLayout.LayoutParams(
                dp(634), dp(128), Gravity.TOP | Gravity.CENTER_HORIZONTAL);
        overlay(hold, lp);
        // Centre of the button two-thirds of the way down the screen
        root().post(() -> {
            lp.topMargin = root().getHeight() * 2 / 3 - dp(128) / 2;
            hold.setLayoutParams(lp);
        });

        // Countdown ring on the left (under the title), shown while the button is held
        Countdown ring = new Countdown(this, accent());
        ring.setVisibility(View.INVISIBLE);
        android.widget.FrameLayout.LayoutParams rlp = new android.widget.FrameLayout.LayoutParams(
                dp(200), dp(200), Gravity.TOP | Gravity.CENTER_HORIZONTAL);
        overlay(ring, rlp);
        countdown = ring;
        root().post(() -> {   // bottom of the ring 24dp above the top of the button
            rlp.topMargin = root().getHeight() * 2 / 3 - dp(64) - dp(24) - dp(200);
            ring.setLayoutParams(rlp);
        });
        final long[] downAt = {0};
        final boolean[] down = {false};
        final long shownAt = System.currentTimeMillis();
        final Runnable tick = new Runnable() {
            @Override
            public void run() {
                if (!down[0]) return;   // only counts while a finger is actually on the button
                long held = System.currentTimeMillis() - downAt[0];
                float frac = Math.min(1f, held / (HOLD_SECONDS * 1000f));
                int left = (int) Math.ceil(HOLD_SECONDS - held / 1000f);
                ring.set(frac, Math.max(left, 0));
                if (frac >= 1f) {
                    startInstall(d);
                } else {
                    handler.postDelayed(this, 50);
                }
            }
        };
        hold.setOnTouchListener((v, e) -> {
            if (e.getAction() == MotionEvent.ACTION_DOWN) {
                // Ignore a touch that lands while the page is still appearing (e.g. a double tap
                // on Next), so the hold always starts from a fresh, deliberate press.
                if (System.currentTimeMillis() - shownAt < 600) return true;
                down[0] = true;
                hold.setText("Keep holding…");
                downAt[0] = System.currentTimeMillis();
                ring.setVisibility(View.VISIBLE);
                handler.post(tick);
            } else if (e.getAction() == MotionEvent.ACTION_UP
                    || e.getAction() == MotionEvent.ACTION_CANCEL
                    || (e.getAction() == MotionEvent.ACTION_MOVE && (e.getX() < 0 || e.getY() < 0
                        || e.getX() > v.getWidth() || e.getY() > v.getHeight()))) {
                down[0] = false;
                handler.removeCallbacks(tick);
                if (!installing) {
                    hold.setText("Hold to erase and install");
                    ring.set(0f, HOLD_SECONDS);
                    ring.setVisibility(View.INVISIBLE);
                }
            }
            return true;
        });
        secondary("Back", v -> showSession(d));
    }

    private void startInstall(Drive d) {
        String run = "";
        if (preview) {
            lockedProgress("preview");   // simulated; nothing is sent to the installer
            return;
        }
        if (!installRunning()) {
            run = Long.toString(System.currentTimeMillis());
            getSharedPreferences("installer", MODE_PRIVATE).edit().putString("run", run).commit();
            SystemProperties.set(REQUEST, "install:" + d.name + ":" + run + ":"
                    + (keepSession ? "keep" : "fresh"));
        }
        lockedProgress(run);
    }

    /** Show the progress on the locked installing screen: Android starts InstallingActivity in its
     *  fully locked mode (lockTaskMode="always", allowed for privileged system apps), so there's
     *  no way out (Home, Back, Recents, the notification shade, the Windows button and keys) until
     *  the install finishes or fails; only restarting the device. */
    private void lockedProgress(String run) {
        startActivity(new Intent(this, InstallingActivity.class)
                .putExtra("run", run).putExtra("preview", preview)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK));
        finish();
    }

    /** From the locked installing screen: back to the normal installer with the result (this
     *  ends the locked mode). */
    private void finishInstall(String result, String message) {
        // End the locked mode first: while locked, Android refuses to open another screen
        if (this instanceof InstallingActivity) {
            try {
                stopLockTask();
            } catch (Exception e) {
                android.util.Log.w("SurfaceLineageInstaller", "couldn't end the locked mode", e);
            }
        }
        startActivity(new Intent(this, InstallerActivity.class)
                .putExtra("result", result).putExtra("message", message).putExtra("preview", preview)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK));
        finish();
    }

    private void showProgress(String run) {
        installing = true;
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        page("Installing SurfaceLineage", "Keep the device on and the charger connected.");
        exit.setVisibility(View.GONE);   // can't leave while the drive is being written
        final ProgressBar top = null;   // no second bar under the title
        // "Step X of Y" directly above what it's doing
        TextView stepLabel = text("");
        stepLabel.setPadding(0, dp(8), 0, 0);
        TextView msg = text("Starting…");
        msg.setPadding(0, dp(2), 0, dp(8));
        // One bar across the whole screen, in its vertical centre, with the time left under it
        LinearLayout mid = new LinearLayout(this);
        mid.setOrientation(LinearLayout.VERTICAL);
        ProgressBar bar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        roundBar(bar);
        mid.addView(bar, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(48)));
        TextView eta = new TextView(this);
        eta.setTextAppearance(android.R.style.TextAppearance_DeviceDefault_Medium);
        eta.setGravity(Gravity.END);
        eta.setPadding(0, dp(12), 0, 0);
        mid.addView(eta);
        android.widget.FrameLayout.LayoutParams mlp = new android.widget.FrameLayout.LayoutParams(
                android.widget.FrameLayout.LayoutParams.MATCH_PARENT,
                android.widget.FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.TOP);
        mlp.setMarginStart(dp(48));
        mlp.setMarginEnd(dp(48));
        overlay(mid, mlp);
        // Place it so the bar's centre is at the screen's vertical centre
        root().post(() -> {
            mlp.topMargin = root().getHeight() / 2 - dp(24);
            mid.setLayoutParams(mlp);
        });
        long start = System.currentTimeMillis();
        handler.post(new Runnable() {
            @Override
            public void run() {
                Map<String, String> s = "preview".equals(run)
                        ? simulatedStatus(System.currentTimeMillis() - start, start) : readStatus();
                if (!run.isEmpty() && !"preview".equals(run) && !run.equals(s.get("id"))) {
                    s.clear();   // left over from an earlier attempt
                }
                String state = s.getOrDefault("state", "");
                if (!"preview".equals(run) && !installRunning() && state.isEmpty()
                        && System.currentTimeMillis() - start > 15000) {
                    installing = false;
                    finishInstall("nostart", null);
                    return;
                }
                int pct = parse(s.get("percent"));
                bar.setProgress(pct);
                if (top != null) top.setProgress(pct);
                msg.setText(s.getOrDefault("message", "Starting…"));
                int step = parse(s.get("step")), steps = parse(s.get("steps"));
                stepLabel.setText(step > 0 && steps > 0
                        ? "Step " + Math.min(step, steps) + " of " + steps : "");
                eta.setText(timeLeft(s, start));
                if ("done".equals(state)) {
                    installing = false;
                    finishInstall("done", null);
                } else if ("error".equals(state)) {
                    installing = false;
                    finishInstall("error", s.getOrDefault("message", "Unknown error"));
                } else {
                    handler.postDelayed(this, "preview".equals(run) ? 300 : 1000);
                }
            }
        });
    }

    /** Units of work (1 = copying 1 MB of the system) the installer gets through per second, used
     *  until there's a measured speed: about 50 MB/s on a Surface Pro 3 (USB 3 stick to SATA SSD). */
    private static final double DEFAULT_RATE = 50.0;
    /** Work for a whole install when the installer hasn't said yet (8 GB system, kept session). */
    private static final double DEFAULT_TOTAL = 600 + 8192 + 8192 * 1.45 + 3800 * 0.15 + 50;

    /** Time left for the whole install, from the work the installer reports (see progress() in
     *  installer.sh) and the speed measured since the install started. Early on the measured speed
     *  is blended with the typical speed, so the figure is sensible from the first second and
     *  then settles; it counts down rather than jumping between two values. */
    private static String timeLeft(Map<String, String> s, long appStart) {
        double total = parse(s.get("total")), work = parse(s.get("work"));
        long started = parse(s.get("started"));
        double elapsed = started > 0 ? System.currentTimeMillis() / 1000.0 - started
                : (System.currentTimeMillis() - appStart) / 1000.0;
        if (total <= 0) { total = DEFAULT_TOTAL; work = 0; }
        if (elapsed < 1) elapsed = 1;
        // Weight of the measured speed grows from 0 to 1 over the first 60 seconds of work
        double measured = work / elapsed;
        double w = Math.min(1.0, elapsed / 60.0);
        double rate = w * measured + (1 - w) * DEFAULT_RATE;
        if (rate <= 0) rate = DEFAULT_RATE;
        long secs = Math.round((total - work) / rate);
        if (secs < 45) return "Less than a minute left";
        if (secs < 90) return "About 1 minute left";
        return "About " + Math.round(secs / 60.0) + " minutes left";
    }

    /** Preview only: a made-up install that runs at a real install's pace (about 7 minutes, the
     *  same work units as installer.sh), so the progress and time left look as they will. */
    private static Map<String, String> simulatedStatus(long ms, long startMs) {
        double total = DEFAULT_TOTAL;
        double work = Math.min(total, ms / 1000.0 * DEFAULT_RATE);
        double setup = 600, copy = 8192, check = 8192 * 1.45, session = 3800 * 0.15;
        String msg;
        if (work < 100) msg = "Checking the drive";
        else if (work < 300) msg = "Removing the old partitions";
        else if (work < 550) msg = "Installing the boot loader";
        else if (work < setup) msg = "Preparing the data partitions";
        else if (work < setup + copy) msg = "Copying the system (" + (int) (work - setup) + " of 8192 MB)";
        else if (work < setup + copy + check)
            msg = "Checking the copy (" + (int) ((work - setup - copy) / 1.45) + " of 8192 MB)";
        else if (work < setup + copy + check + session)
            msg = "Copying your apps and settings. The screen may freeze for up to a minute; this is normal.";
        else msg = "Adding SurfaceLineage to the firmware boot list";
        int step = work < 100 ? 1 : work < 300 ? 2 : work < 550 ? 3 : work < setup ? 4
                : work < setup + copy ? 5 : work < setup + copy + check ? 6
                : work < setup + copy + check + session ? 7 : 8;
        Map<String, String> m = new HashMap<>();
        m.put("step", Integer.toString(step));
        m.put("steps", "8");
        m.put("started", Long.toString(startMs / 1000));
        m.put("work", Integer.toString((int) work));
        m.put("total", Integer.toString((int) total));
        m.put("percent", Integer.toString((int) (work * 100 / total)));
        m.put("state", work >= total ? "done" : "running");
        m.put("message", msg);
        return m;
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

    private android.animation.ObjectAnimator sweep;

    /** Shows the setup wizard's line under the title as a thick, rounded bar. When busy is true
     *  it sweeps back and forth (no known progress), otherwise the caller sets its progress. */
    private ProgressBar thickTop(boolean busy) {
        glif.setProgressBarShown(true);
        ProgressBar top = glif.peekProgressBar();
        if (top == null) return null;
        roundBar(top);
        android.view.ViewGroup.LayoutParams tlp = top.getLayoutParams();
        tlp.height = dp(48);
        top.setLayoutParams(tlp);
        top.setScaleY(1f);
        if (busy) {
            sweep = android.animation.ObjectAnimator.ofInt(top, "progress", 10, 100);
            sweep.setDuration(1200);
            sweep.setRepeatMode(android.animation.ValueAnimator.REVERSE);
            sweep.setRepeatCount(android.animation.ValueAnimator.INFINITE);
            sweep.start();
        }
        return top;
    }

    /** Thick progress bar with rounded ends on both the track and the moving edge of the fill. */
    private void roundBar(ProgressBar bar) {
        bar.setIndeterminate(false);
        bar.setMax(100);
        bar.setProgressTintList(null);
        bar.setProgressBackgroundTintList(null);
        bar.setIndeterminateTintList(null);
        android.graphics.drawable.GradientDrawable track = new android.graphics.drawable.GradientDrawable();
        track.setCornerRadius(dp(24));
        track.setColor(Color.argb(50, 255, 255, 255));
        android.graphics.drawable.GradientDrawable fill = new android.graphics.drawable.GradientDrawable();
        fill.setCornerRadius(dp(24));
        fill.setColor(accent());
        // Scale (not clip) the fill so its leading edge stays rounded at every percentage
        android.graphics.drawable.LayerDrawable layers = new android.graphics.drawable.LayerDrawable(
                new android.graphics.drawable.Drawable[] {track,
                        new android.graphics.drawable.ScaleDrawable(fill, Gravity.START, 1f, -1f)});
        layers.setId(0, android.R.id.background);
        layers.setId(1, android.R.id.progress);
        bar.setProgressDrawable(layers);
    }

    private void showDone() {
        showDoneInner();
        exit.setVisibility(View.GONE);   // nothing to exit from once it's installed
    }

    private void showDoneInner() {
        // What installer.sh found: Secure Boot is "on", can be offered ("ask"), or has to be turned
        // on by hand ("manual") because the firmware can't be asked to open its settings
        String secureBoot = preview ? "ask" : SystemProperties.get("surfacelineage.installer.secureboot");
        boolean ask = "ask".equals(secureBoot);
        page("SurfaceLineage is installed",
                (ask ? "Choose whether to set up Secure Boot, then remove the USB stick and restart."
                        : "Remove the USB stick, then restart.")
                        + " The device will start SurfaceLineage from its internal drive.");
        bigIcon(R.drawable.ic_done);
        CheckBox firmware = new CheckBox(this);
        if (ask) {
            firmware.setTextAppearance(android.R.style.TextAppearance_DeviceDefault_Medium);
            firmware.setPadding(dp(12), dp(16), 0, dp(16));
            firmware.setText("Set up Secure Boot (optional)\nRestart opens the firmware settings, "
                    + "where you can turn it on");
            // Asked for straight away, while the USB stick is most likely still connected
            firmware.setOnCheckedChangeListener((v, on) -> {
                if (!preview) SystemProperties.set("surfacelineage.installer.firmware", "");
                requestFirmware(on);
            });
            content.addView(firmware);
        } else if (!"on".equals(secureBoot)) {
            text("If you want to use Secure Boot, you can turn it on now in the firmware settings: "
                    + "turn the device off, then hold Volume Up while you press Power.");
        }
        if (!"on".equals(secureBoot)) {
            text("Allow third-party certificates there too. The next start then asks for the "
                    + "SurfaceLineage key, which needs a keyboard: choose Enroll key from disk, "
                    + "SLBOOT, surfacelineage.cer.");
        }
        primary("Restart", v -> {
            if (preview) {
                finish();
            } else if (!ask) {
                getSystemService(PowerManager.class).reboot(null);
            } else {
                next.setEnabled(false);
                firmware.setEnabled(false);
                restartWhenSet(firmware, System.currentTimeMillis());
            }
        });
    }

    private boolean firmwareRequested;

    private void requestFirmware(boolean open) {
        if (preview) return;
        firmwareRequested = true;
        SystemProperties.set(REQUEST, open ? "firmware:on" : "firmware:off");
    }

    /** Restarts once the firmware has been told whether to open its settings. */
    private void restartWhenSet(CheckBox firmware, long start) {
        boolean open = firmware.isChecked();
        String answer = SystemProperties.get("surfacelineage.installer.firmware");
        // Never ticked: there's nothing to wait for
        if (answer.equals(open ? "on" : "off") || (!open && !firmwareRequested)) {
            getSystemService(PowerManager.class).reboot(null);
        } else if (System.currentTimeMillis() - start > 10000) {
            next.setEnabled(true);
            showMessage("Couldn't open the firmware settings", "SurfaceLineage is installed. To set "
                    + "up Secure Boot, turn the device off, then hold Volume Up while you press "
                    + "Power.", false);
            exit.setVisibility(View.GONE);
            primary("Restart", v -> getSystemService(PowerManager.class).reboot(null));
        } else {
            // Ask again: a request is lost if the installer was still busy with the one before
            requestFirmware(open);
            handler.postDelayed(() -> restartWhenSet(firmware, start), 1500);
        }
    }

    /** A large icon (3x the usual 48dp) at the top, centred across the screen, instead of the
     *  small one above the title; the page moves down to make room for it. */
    private void bigIcon(int drawable) {
        View small = glif.findViewById(com.google.android.setupdesign.R.id.sud_layout_icon);
        if (small != null) small.setVisibility(View.GONE);
        android.widget.ImageView big = new android.widget.ImageView(this);
        big.setImageDrawable(getDrawable(drawable));
        android.widget.FrameLayout.LayoutParams blp = new android.widget.FrameLayout.LayoutParams(
                dp(144), dp(144), Gravity.TOP | Gravity.CENTER_HORIZONTAL);
        blp.topMargin = dp(32);
        overlay(big, blp);
        glif.setPadding(glif.getPaddingLeft(), dp(32 + 144), glif.getPaddingRight(),
                glif.getPaddingBottom());
    }

    /** A failed install: error icon, the reason, where the log is, and "Try again". */
    private void showFailed(String reason) {
        page("Installation failed", reason + "\n\nThe log is in " + DIR + "/install.log.");
        bigIcon(R.drawable.ic_error);
        primary("Try Again", v -> findDrives());
    }

    private void showMessage(String title, String body, boolean back) {
        page(title, body);
        if (back) {
            primary("Back", v -> showWelcome());
        } else {
            primary("Close", v -> finish());
        }
    }

    /** Puts a view in the left (title) column of the Glif layout, or under the content if none. */
    private static class ViewGroupHolder {
        static void addToHeader(InstallerActivity a, GlifLayout glif, View v, int size) {
            android.view.ViewGroup header = glif.findViewById(
                    com.google.android.setupdesign.R.id.sud_layout_header);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(size, size);
            lp.topMargin = a.dp(32);
            lp.gravity = Gravity.CENTER_HORIZONTAL;   // centred in the left column
            if (header instanceof LinearLayout) {
                header.addView(v, lp);
                a.headerExtra = v;
            } else {
                a.content.addView(v, lp);
            }
        }
    }

    private View headerExtra;

    /** Views placed over the whole screen (not in a column); removed when the page changes. */
    private final List<View> overlays = new ArrayList<>();

    private void overlay(View v, android.widget.FrameLayout.LayoutParams lp) {
        root().addView(v, lp);
        overlays.add(v);
    }

    /** The window's full-screen frame. (Views added to the Glif layout itself end up inside its
     *  right-hand column, so anything placed relative to the whole screen goes here.) */
    private android.view.ViewGroup root() {
        return findViewById(android.R.id.content);
    }

    /** Pins a view to a bottom corner of the usable screen area. */
    private void pinBottom(View v, int gravity) {
        android.widget.FrameLayout.LayoutParams lp = new android.widget.FrameLayout.LayoutParams(
                android.widget.FrameLayout.LayoutParams.WRAP_CONTENT,
                android.widget.FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM | gravity);
        lp.setMarginStart(dp(48));
        lp.setMarginEnd(dp(48));
        lp.bottomMargin = dp(40);
        // A fixed distance from the bottom of the screen on every page: the installer is full
        // screen, so it mustn't depend on whether the taskbar's space happens to be reserved
        root().addView(v, lp);
    }

    /** Circular countdown: a ring that fills up, with the seconds left in the middle. */
    private static class Countdown extends View {
        private final Paint track = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint arc = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint num = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final RectF box = new RectF();
        private float frac;
        private int seconds = HOLD_SECONDS;

        Countdown(Context c, int color) {
            super(c);
            float w = 12 * c.getResources().getDisplayMetrics().density;
            track.setStyle(Paint.Style.STROKE);
            track.setStrokeWidth(w);
            track.setColor(Color.argb(60, 255, 255, 255));
            arc.setStyle(Paint.Style.STROKE);
            arc.setStrokeWidth(w);
            arc.setStrokeCap(Paint.Cap.ROUND);
            arc.setColor(Color.rgb(0xE5, 0x3E, 0x35));
            num.setColor(Color.WHITE);
            num.setTextAlign(Paint.Align.CENTER);
            num.setFakeBoldText(true);
        }

        void set(float f, int s) {
            frac = f;
            seconds = s;
            invalidate();
        }

        @Override
        protected void onDraw(Canvas c) {
            float pad = track.getStrokeWidth();
            box.set(pad, pad, getWidth() - pad, getHeight() - pad);
            c.drawArc(box, 0, 360, false, track);
            c.drawArc(box, -90, 360 * frac, false, arc);
            num.setTextSize(getHeight() * 0.42f);
            float y = getHeight() / 2f - (num.descent() + num.ascent()) / 2f;
            c.drawText(Integer.toString(seconds), getWidth() / 2f, y, num);
        }
    }
}
