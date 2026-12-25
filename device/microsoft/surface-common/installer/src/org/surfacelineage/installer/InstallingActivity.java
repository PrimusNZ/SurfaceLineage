package org.surfacelineage.installer;

import android.os.Bundle;
import android.window.OnBackInvokedDispatcher;

/**
 * The installing screen. The manifest gives it lockTaskMode="always", so Android starts it in its
 * fully locked mode: Home, Back, Recents, the notification shade and the Windows button and keys
 * can't leave it, and there's no unpin gesture. It hands back to InstallerActivity with the result
 * when the install finishes or fails, which ends the locked mode. Only restarting the device gets
 * out sooner (the install itself runs in init, independently of this screen).
 */
public class InstallingActivity extends InstallerActivity {
    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        // Back does nothing here
        getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                OnBackInvokedDispatcher.PRIORITY_OVERLAY, () -> { });
    }

    @Override
    @SuppressWarnings("deprecation")
    public void onBackPressed() {
        // Back does nothing here
    }
}
