package com.miladfly.financefly;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.Dialog;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.res.Configuration;
import android.os.Build;
import android.os.Bundle;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.inputmethod.InputMethodManager;
import android.webkit.CookieManager;
import android.widget.FrameLayout;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/** The only screen: the server setup or the web app, with the lock screen on top when needed. */
public class MainActivity extends Activity {
    Ui ui;
    SharedPreferences prefs;
    Lock lock;
    LoginStore logins;
    private FrameLayout root;
    private BrowserScreen browser;
    private SetupScreen setup;
    private LockScreen lockScreen;
    private final List<Dialog> dialogs = new ArrayList<>();

    @Override
    protected void attachBaseContext(Context base) {
        super.attachBaseContext(base);
        // the app is Persian: right-to-left everywhere, including system dialogs. Only the configuration is
        // overridden: a separate configuration context would break system services that need the activity
        // (printing: "Can print only from an activity").
        Configuration config = new Configuration();
        config.fontScale = 0; // keep the user's text size
        config.setLocale(new Locale("fa"));
        applyOverrideConfiguration(config);
    }

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().getDecorView().setLayoutDirection(View.LAYOUT_DIRECTION_RTL);
        prefs = getSharedPreferences("app", MODE_PRIVATE);
        ui = new Ui(this);
        ui.dark = prefs.getBoolean("dark", false);
        lock = new Lock(this, prefs);
        logins = new LoginStore(this);
        root = new FrameLayout(this);
        setContentView(root);

        String server = prefs.getString("server", "");
        if (server.isEmpty()) showSetup();
        else showBrowser(server);
        if (lock.enabled()) showLock();
    }

    /* ---------- screens ---------- */

    private static FrameLayout.LayoutParams fill() {
        return new FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT);
    }

    private void showSetup() {
        removeScreens();
        String initial = prefs.getString("lastServer", "");
        if (initial.isEmpty()) initial = Ui.readAsset(this, "default-server.txt");
        setup = new SetupScreen(this, ui, initial, server -> {
            hideKeyboard();
            prefs.edit().putString("server", server).apply();
            showBrowser(server);
        });
        root.addView(setup, 0, fill());
        applyBars();
    }

    private void showBrowser(String server) {
        removeScreens();
        browser = new BrowserScreen(this, server);
        root.addView(browser, 0, fill());
        applyBars();
    }

    private void removeScreens() {
        closeDialogs();
        Printer.dispose();
        if (browser != null) {
            root.removeView(browser);
            browser.destroy();
            browser = null;
        }
        if (setup != null) {
            root.removeView(setup);
            setup = null;
        }
    }

    void changeServer() {
        String current = prefs.getString("server", "");
        prefs.edit().putString("lastServer", current).remove("server").apply();
        showSetup();
    }

    /** After the page's process crashed: start the page again. */
    void reloadBrowser() {
        String server = prefs.getString("server", "");
        if (!server.isEmpty()) showBrowser(server);
    }

    /* ---------- lock ---------- */

    boolean isLocked() {
        return lockScreen != null;
    }

    private void showLock() {
        if (lockScreen != null) return;
        closeDialogs();
        hideKeyboard();
        lockScreen = new LockScreen(this, ui, lock.name(), this::unlock);
        root.addView(lockScreen, fill());
        applyBars();
        lockScreen.postDelayed(this::unlock, 450);
    }

    private void unlock() {
        if (lockScreen == null || lock.busy()) return;
        lock.authenticate("باز کردن FinanceFly", ok -> {
            if (!ok || lockScreen == null) return;
            final View screen = lockScreen;
            lockScreen = null;
            screen.animate().alpha(0).setDuration(220).withEndAction(() -> root.removeView(screen)).start();
            applyBars();
            if (browser != null) browser.afterUnlock();
        });
    }

    /* ---------- dialogs: tracked so the lock screen is never under one ---------- */

    AlertDialog.Builder dialog() {
        return new AlertDialog.Builder(this, ui.dark
                ? android.R.style.Theme_Material_Dialog_Alert
                : android.R.style.Theme_Material_Light_Dialog_Alert);
    }

    void show(Dialog d) {
        for (int i = dialogs.size() - 1; i >= 0; i--) if (!dialogs.get(i).isShowing()) dialogs.remove(i);
        dialogs.add(d);
        d.show();
        Window w = d.getWindow();
        if (w != null) w.getDecorView().setLayoutDirection(View.LAYOUT_DIRECTION_RTL);
    }

    private void closeDialogs() {
        for (Dialog d : new ArrayList<>(dialogs)) if (d.isShowing()) d.cancel();
        dialogs.clear();
    }

    /* ---------- system ---------- */

    void applyBars() {
        boolean full = setup != null || lockScreen != null; // the whole screen is navy
        Window w = getWindow();
        int top = full ? Ui.NAVY : ui.band();
        w.setStatusBarColor(top);
        w.setNavigationBarColor(full ? Ui.NAVY : ui.ground());
        root.setBackgroundColor(top);
        View decor = w.getDecorView();
        int flags = decor.getSystemUiVisibility() & ~(View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
        if (Ui.isLight(top)) flags |= View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
        if (!full && !ui.dark) flags |= View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
        decor.setSystemUiVisibility(flags);
    }

    private void hideKeyboard() {
        View focused = getCurrentFocus();
        if (focused == null) return;
        InputMethodManager im = (InputMethodManager) getSystemService(Context.INPUT_METHOD_SERVICE);
        if (im != null) im.hideSoftInputFromWindow(focused.getWindowToken(), 0);
        focused.clearFocus();
    }

    @Override
    protected void onStart() {
        super.onStart();
        if (lock.shouldRelock()) showLock();
    }

    @Override
    protected void onResume() {
        super.onResume();
        lock.resumed();
    }

    @Override
    protected void onPause() {
        super.onPause();
        CookieManager.getInstance().flush();
        // hide the contents in the recent-apps list while the lock is on
        if (Build.VERSION.SDK_INT >= 33) setRecentsScreenshotEnabled(!lock.enabled());
    }

    @Override
    protected void onStop() {
        super.onStop();
        lock.stopped();
    }

    @Override
    protected void onDestroy() {
        removeScreens();
        super.onDestroy();
    }

    @Override
    protected void onActivityResult(int request, int result, Intent data) {
        if (request == Lock.REQ_CREDENTIAL) lock.credentialResult(result);
        else if (browser != null && request == BrowserScreen.REQ_FILE) browser.onFileResult(result, data);
        else if (browser != null && request == BrowserScreen.REQ_SAVE) browser.onSaveResult(result, data);
    }

    @Override
    @SuppressWarnings("deprecation")
    public void onBackPressed() {
        if (lockScreen == null && browser != null && browser.goBack()) return;
        moveTaskToBack(true);
    }

    /** For tests. */
    ViewGroup rootView() {
        return root;
    }
}
