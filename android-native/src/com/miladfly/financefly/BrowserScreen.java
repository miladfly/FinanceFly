package com.miladfly.financefly;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.ClipData;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.content.res.ColorStateList;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.Rect;
import android.graphics.Typeface;
import android.net.Uri;
import android.net.http.SslError;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.Gravity;
import android.view.View;
import android.webkit.CookieManager;
import android.webkit.JsResult;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.SslErrorHandler;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.TextView;
import android.widget.Toast;

import org.json.JSONException;
import org.json.JSONObject;

import java.io.OutputStream;
import java.util.Objects;

/**
 * The FinanceFly web app from the user's server, with the native tab bar, saved fingerprint login,
 * printing, file save/upload and an offline screen. The JavaScript side is assets/bridge.js.
 */
final class BrowserScreen extends FrameLayout {
    static final int REQ_FILE = 42;
    static final int REQ_SAVE = 43;
    private static final int MIN_WEBVIEW = 111; // the web app uses color-mix() and other Chrome 111 features

    final MainActivity activity;
    final Ui ui;
    final Lock lock;
    private final LoginStore logins;
    private final String server;
    private final Uri serverUri;
    final Handler main = new Handler(Looper.getMainLooper());

    final WebView web;
    private final View loader;
    private final View offline;
    private final TextView offlineMessage;
    final TabBar bar;
    private final String bridgeScript;

    private boolean loadedOnce;
    private boolean loadError;
    private boolean loggedIn;
    private boolean modalOpen;
    private boolean keyboardOpen;
    String username = "";

    private boolean suppressAutoLogin;   // after "log out", don't sign straight back in
    private boolean pendingAutoLogin;    // wait for the lock screen first
    private boolean loginInProgress;
    private long loginSentAt;
    private PackageInfo oldWebView;      // too old: tell the user (after unlocking)

    private ValueCallback<Uri[]> fileCallback;
    private byte[] saveData;
    private String saveMime;

    BrowserScreen(MainActivity activity, String server) {
        super(activity);
        this.activity = activity;
        this.ui = activity.ui;
        this.lock = activity.lock;
        this.logins = activity.logins;
        this.server = server;
        this.serverUri = Uri.parse(server);
        this.bridgeScript = Ui.readAsset(activity, "bridge.js");

        web = new WebView(activity);
        setUpWebView();
        addView(web, fill());

        loader = buildLoader();
        addView(loader, fill());

        LinearLayout off = buildOffline();
        offlineMessage = (TextView) off.findViewWithTag("message");
        offline = off;
        offline.setVisibility(GONE);
        addView(offline, fill());

        bar = new TabBar(activity, ui, new TabBar.Listener() {
            @Override
            public void onTab(String tab) {
                if ("more".equals(tab)) Sheets.more(BrowserScreen.this);
                else navigate("home".equals(tab) ? "/" : "/" + tab);
            }

            @Override
            public void onPlus() {
                Sheets.quick(BrowserScreen.this);
            }
        });
        LayoutParams lp = new LayoutParams(LayoutParams.MATCH_PARENT, ui.dp(TabBar.HEIGHT), Gravity.BOTTOM);
        lp.setMargins(ui.dp(12), 0, ui.dp(12), ui.dp(10));
        bar.setVisibility(GONE);
        addView(bar, lp);

        setBackgroundColor(ui.band());
        getViewTreeObserver().addOnGlobalLayoutListener(this::checkKeyboard);
        web.loadUrl(server + "/");
        main.post(this::checkWebView);
    }

    private void checkWebView() {
        PackageInfo info = WebView.getCurrentWebViewPackage();
        if (info == null || info.versionName == null) return;
        String major = info.versionName.split("\\.")[0];
        if (!major.matches("\\d{1,4}") || Integer.parseInt(major) >= MIN_WEBVIEW) return;
        oldWebView = info;
        if (!activity.isLocked()) noticeOldWebView();
    }

    private void noticeOldWebView() {
        if (oldWebView == null || activity.isFinishing()) return;
        final String name = oldWebView.packageName;
        String version = oldWebView.versionName.split("\\.")[0];
        oldWebView = null;
        activity.show(activity.dialog()
                .setTitle("مرورگر داخلی گوشی قدیمی است")
                .setMessage("نسخه آن " + version + " است و ممکن است صفحه‌ها درست نمایش داده نشوند یا سفید بمانند. "
                        + "برنامه Android System WebView (یا Chrome) را از Google Play به‌روز کنید.")
                .setPositiveButton("به‌روزرسانی", (d, w) -> {
                    try {
                        activity.startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=" + name)));
                    } catch (ActivityNotFoundException e) {
                        openOutside(Uri.parse("https://play.google.com/store/apps/details?id=" + name));
                    }
                })
                .setNegativeButton("ادامه", null)
                .create());
    }

    private static LayoutParams fill() {
        return new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT);
    }

    private void setUpWebView() {
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setTextZoom(100);
        s.setAllowFileAccess(false);
        s.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        s.setUserAgentString(s.getUserAgentString() + " FinanceFlyAndroid/1.0");
        CookieManager.getInstance().setAcceptCookie(true);
        web.addJavascriptInterface(new Bridge(this), "FinanceFlyNative");
        web.setWebViewClient(new Client());
        web.setWebChromeClient(new Chrome());
        web.setDownloadListener((url, userAgent, disposition, mime, length) ->
                web.evaluateJavascript("window.__ffDownload&&window.__ffDownload(" + JSONObject.quote(url) + ")", null));
    }

    /* ---------- pages ---------- */

    private final class Client extends WebViewClient {
        @Override
        public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
            Uri url = request.getUrl();
            if (isServer(url)) return false;
            openOutside(url);
            return true;
        }

        @Override
        public void onPageStarted(WebView view, String url, Bitmap favicon) {
            loadError = false;
            modalOpen = false;
            inject();
        }

        @Override
        public void onPageCommitVisible(WebView view, String url) {
            inject();
        }

        @Override
        public void onPageFinished(WebView view, String url) {
            inject();
            if (loadError) return;
            loadedOnce = true;
            loader.setVisibility(GONE);
            offline.setVisibility(GONE);
            web.setVisibility(VISIBLE);
            updateBar();
        }

        @Override
        public void onReceivedError(WebView view, WebResourceRequest request, WebResourceError error) {
            if (request.isForMainFrame()) fail("اینترنت، آدرس سرور و روشن بودن سرور را بررسی کنید.");
        }

        @Override
        public void onReceivedHttpError(WebView view, WebResourceRequest request, WebResourceResponse response) {
            if (request.isForMainFrame() && response.getStatusCode() >= 500) {
                fail("سرور خطا داد (کد " + response.getStatusCode() + "). چند دقیقه دیگر دوباره تلاش کنید.");
            }
        }

        @Override
        public void onReceivedSslError(WebView view, SslErrorHandler handler, SslError error) {
            handler.cancel(); // never continue past a bad certificate
            if (isServer(Uri.parse(error.getUrl()))) fail("گواهی امنیتی (SSL) سرور معتبر نیست.");
        }

        @Override
        public boolean onRenderProcessGone(WebView view, RenderProcessGoneDetail detail) {
            main.post(activity::reloadBrowser);
            return true;
        }
    }

    private void inject() {
        web.evaluateJavascript(bridgeScript, null);
    }

    private void fail(String message) {
        loadError = true;
        offlineMessage.setText(message);
        loader.setVisibility(GONE);
        offline.setVisibility(VISIBLE);
        web.setVisibility(INVISIBLE);
        updateBar();
    }

    void reload() {
        if (offline.getVisibility() == VISIBLE) {
            offline.setVisibility(GONE);
            loader.setVisibility(VISIBLE);
        }
        loadError = false;
        if (web.getUrl() == null) web.loadUrl(server + "/");
        else web.reload();
    }

    private static int port(Uri u) {
        return u.getPort() != -1 ? u.getPort() : "https".equalsIgnoreCase(u.getScheme()) ? 443 : 80;
    }

    /** Same scheme, host and port as the configured server. */
    private boolean isServer(Uri u) {
        return u.getScheme() != null && u.getScheme().equalsIgnoreCase(serverUri.getScheme())
                && u.getHost() != null && u.getHost().equalsIgnoreCase(serverUri.getHost())
                && port(u) == port(serverUri);
    }

    private void openOutside(Uri u) {
        String s = u.getScheme();
        if (!("http".equals(s) || "https".equals(s) || "tel".equals(s) || "mailto".equals(s))) return;
        try {
            activity.startActivity(new Intent(Intent.ACTION_VIEW, u));
        } catch (ActivityNotFoundException ignored) {
            // no app for it on this phone
        }
    }

    String host() {
        int p = serverUri.getPort();
        return serverUri.getHost() + (p != -1 ? ":" + p : "");
    }

    /* ---------- messages from the page ---------- */

    void onMessage(String json) {
        String url = web.getUrl();
        if (url == null || !isServer(Uri.parse(url))) return; // only our own pages may talk to the app
        JSONObject m;
        try {
            m = new JSONObject(json);
        } catch (JSONException e) {
            return;
        }
        switch (m.optString("action")) {
            case "theme":
                setTheme("dark".equals(m.optString("value")), m.optString("bar"));
                break;
            case "route":
                bar.select(TabBar.tabFor(m.optString("path", "/")));
                break;
            case "modal":
                modalOpen = m.optBoolean("open");
                updateBar();
                break;
            case "auth":
                loggedIn = m.optBoolean("loggedIn");
                username = m.optString("username");
                loginInProgress = false;
                updateBar();
                break;
            case "loginPage":
                loggedIn = false;
                modalOpen = false;
                updateBar();
                onLoginPage();
                break;
            case "loggedIn":
                String user = m.optString("username");
                String pass = m.optString("password");
                if (!user.isEmpty() && !pass.isEmpty()) onLoggedIn(new LoginStore.Login(user, pass));
                break;
            case "loggedOut":
                suppressAutoLogin = true;
                loggedIn = false;
                updateBar();
                break;
            case "faceLogin":
                savedLogin();
                break;
            case "faceLoginFailed":
                logins.delete(host());
                break;
            case "print":
                Printer.printPage(activity, lock, web, m.optString("title", "FinanceFly"));
                break;
            case "printHTML":
                Printer.printHtml(activity, this, lock, server, m.optString("html"), m.optString("title", "FinanceFly"));
                break;
            case "changeServer":
                activity.changeServer();
                break;
            case "downloadFailed":
                toast("دریافت فایل ناموفق بود.");
                break;
            default:
                break;
        }
    }

    /* ---------- calls into the page ---------- */

    private void callApp(String fn, String argument) {
        web.evaluateJavascript("window.FinanceFlyApp&&window.FinanceFlyApp." + fn
                + "&&window.FinanceFlyApp." + fn + "(" + argument + ")", null);
    }

    void navigate(String path) {
        callApp("navigate", JSONObject.quote(path));
    }

    void quick(String direction) {
        callApp("quick", JSONObject.quote(direction));
    }

    void chooseTheme(boolean dark) {
        setTheme(dark, ""); // the page sends its header colour right after
        callApp("setTheme", JSONObject.quote(dark ? "dark" : "light"));
    }

    void logout() {
        callApp("logout", "''");
    }

    private void setTheme(boolean dark, String pageColor) {
        Integer color = pageColor.matches("#[0-9a-fA-F]{6}") ? Color.parseColor(pageColor) : null;
        if (ui.dark == dark && Objects.equals(ui.pageBar, color)) return;
        ui.dark = dark;
        ui.pageBar = color;
        activity.prefs.edit().putBoolean("dark", dark).apply();
        activity.applyBars();
        setBackgroundColor(ui.band());
        bar.restyle();
    }

    private void updateBar() {
        boolean show = loggedIn && loadedOnce && !loadError && !modalOpen && !keyboardOpen;
        if (show && bar.getVisibility() != VISIBLE) {
            bar.setTranslationY(ui.dp(40));
            bar.setAlpha(0);
            bar.animate().translationY(0).alpha(1).setDuration(220).start();
        }
        bar.setVisibility(show ? VISIBLE : GONE);
    }

    private void checkKeyboard() {
        Rect visible = new Rect();
        getWindowVisibleDisplayFrame(visible);
        int total = getRootView().getHeight();
        boolean open = total > 0 && total - visible.bottom > total * 0.15f;
        if (open != keyboardOpen) {
            keyboardOpen = open;
            updateBar();
        }
    }

    /** The back button: closes the page's dialog, then goes back a page. False: nothing left to do. */
    boolean goBack() {
        if (offline.getVisibility() == VISIBLE) return false;
        if (modalOpen) {
            web.evaluateJavascript("document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}))", null);
            return true;
        }
        if (web.canGoBack()) {
            web.goBack();
            return true;
        }
        return false;
    }

    /* ---------- saved login with fingerprint ---------- */

    private void onLoginPage() {
        if (logins.load(host()) == null) return;
        callApp("showFaceLogin", JSONObject.quote(lock.name()));
        if (suppressAutoLogin) return;
        if (activity.isLocked()) pendingAutoLogin = true;
        else savedLogin();
    }

    void afterUnlock() {
        noticeOldWebView();
        if (pendingAutoLogin) {
            pendingAutoLogin = false;
            savedLogin();
        }
    }

    private void savedLogin() {
        final LoginStore.Login login = logins.load(host());
        if (login == null || loginInProgress) return;
        if (lock.justUnlocked()) {
            send(login);
            return;
        }
        loginInProgress = true;
        lock.authenticate("ورود به FinanceFly", ok -> {
            loginInProgress = false;
            if (ok) send(login);
        });
    }

    private void send(LoginStore.Login login) {
        if (SystemClock.elapsedRealtime() - loginSentAt < 3000) return; // the login page asked twice
        loginSentAt = SystemClock.elapsedRealtime();
        try {
            callApp("login", new JSONObject().put("username", login.username).put("password", login.password).toString());
        } catch (JSONException ignored) {
            // two plain strings always fit in JSON
        }
    }

    private void onLoggedIn(final LoginStore.Login login) {
        suppressAutoLogin = false;
        if (lock.enabled()) {
            logins.save(host(), login);
            return;
        }
        String asked = "asked-" + host();
        if (!lock.biometricsAvailable() || activity.prefs.getBoolean(asked, false)) return;
        activity.prefs.edit().putBoolean(asked, true).apply();
        main.postDelayed(() -> offerBiometrics(login), 800);
    }

    private void offerBiometrics(final LoginStore.Login login) {
        if (activity.isFinishing() || !isAttachedToWindow()) return;
        final String name = lock.name();
        activity.show(activity.dialog()
                .setTitle("ورود با " + name)
                .setMessage("دفعه بعد بدون وارد کردن رمز و فقط با " + name + " وارد شوید. اپ هم با " + name + " قفل می‌شود.")
                .setPositiveButton("فعال شود", (d, w) -> lock.authenticate("فعال‌سازی ورود با " + name, ok -> {
                    if (!ok) return;
                    logins.save(host(), login);
                    lock.setEnabled(true);
                    Ui.haptic(this);
                }))
                .setNegativeButton("الان نه", null)
                .create());
    }

    /** The lock switch in "more". */
    void setLockEnabled(boolean on, final Runnable changed) {
        if (on) {
            lock.authenticate("فعال‌سازی قفل FinanceFly", ok -> {
                if (ok) lock.setEnabled(true);
                changed.run();
            });
        } else {
            lock.setEnabled(false);
            logins.delete(host());
            changed.run();
        }
    }

    /* ---------- files ---------- */

    void saveFile(String name, String mime, byte[] data) {
        saveData = data;
        String type = mime == null ? "" : mime.split(";")[0].trim();
        saveMime = type.isEmpty() ? "application/octet-stream" : type;
        Intent i = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType(saveMime)
                .putExtra(Intent.EXTRA_TITLE, name.replaceAll("[\\\\/:*?\"<>|]", "_"));
        lock.expectSystemScreen();
        try {
            activity.startActivityForResult(i, REQ_SAVE);
        } catch (ActivityNotFoundException e) {
            toast("برنامه‌ای برای ذخیره فایل پیدا نشد.");
        }
    }

    void onSaveResult(int resultCode, Intent data) {
        final byte[] bytes = saveData;
        saveData = null;
        if (resultCode != Activity.RESULT_OK || data == null || data.getData() == null || bytes == null) return;
        final Uri uri = data.getData();
        final String mime = saveMime;
        new Thread(() -> {
            boolean ok;
            try (OutputStream out = activity.getContentResolver().openOutputStream(uri)) {
                out.write(bytes);
                ok = true;
            } catch (Exception e) {
                ok = false;
            }
            final boolean saved = ok;
            main.post(() -> {
                if (saved) offerShare(uri, mime);
                else toast("ذخیره فایل ناموفق بود.");
            });
        }).start();
    }

    private void offerShare(final Uri uri, final String mime) {
        if (activity.isFinishing()) return;
        activity.show(activity.dialog()
                .setMessage("فایل ذخیره شد.")
                .setPositiveButton("اشتراک‌گذاری", (d, w) -> {
                    Intent send = new Intent(Intent.ACTION_SEND)
                            .setType(mime)
                            .putExtra(Intent.EXTRA_STREAM, uri)
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                    send.setClipData(ClipData.newRawUri("", uri));
                    lock.expectSystemScreen();
                    activity.startActivity(Intent.createChooser(send, null));
                })
                .setNegativeButton("باشه", null)
                .create());
    }

    private final class Chrome extends WebChromeClient {
        @Override
        public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> callback, FileChooserParams params) {
            if (fileCallback != null) fileCallback.onReceiveValue(null);
            fileCallback = callback;
            boolean images = String.join(",", params.getAcceptTypes()).contains("image");
            Intent i = new Intent(Intent.ACTION_GET_CONTENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType(images ? "image/*" : "*/*"); // some file managers don't label .json backups
            lock.expectSystemScreen();
            try {
                activity.startActivityForResult(i, REQ_FILE);
            } catch (ActivityNotFoundException e) {
                fileCallback = null;
                return false;
            }
            return true;
        }

        @Override
        public boolean onJsAlert(WebView view, String url, String message, final JsResult result) {
            activity.show(activity.dialog().setMessage(message)
                    .setPositiveButton("باشه", (d, w) -> result.confirm())
                    .setOnCancelListener(d -> result.cancel())
                    .create());
            return true;
        }

        @Override
        public boolean onJsConfirm(WebView view, String url, String message, final JsResult result) {
            activity.show(activity.dialog().setMessage(message)
                    .setPositiveButton("تایید", (d, w) -> result.confirm())
                    .setNegativeButton("انصراف", (d, w) -> result.cancel())
                    .setOnCancelListener(d -> result.cancel())
                    .create());
            return true;
        }
    }

    void onFileResult(int resultCode, Intent data) {
        if (fileCallback == null) return;
        fileCallback.onReceiveValue(WebChromeClient.FileChooserParams.parseResult(resultCode, data));
        fileCallback = null;
    }

    void toast(String text) {
        Toast.makeText(activity, text, Toast.LENGTH_LONG).show();
    }

    void destroy() {
        if (fileCallback != null) fileCallback.onReceiveValue(null);
        fileCallback = null;
        removeView(web);
        web.destroy();
    }

    /* ---------- loading and offline ---------- */

    private View buildLoader() {
        LinearLayout l = ui.column();
        l.setGravity(Gravity.CENTER);
        l.setBackgroundColor(ui.band());
        l.addView(new LogoView(activity), new LinearLayout.LayoutParams(ui.dp(72), ui.dp(72)));
        ProgressBar spinner = new ProgressBar(activity);
        spinner.setIndeterminateTintList(ColorStateList.valueOf(ui.accent()));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(ui.dp(32), ui.dp(32));
        lp.topMargin = ui.dp(20);
        l.addView(spinner, lp);
        return l;
    }

    private LinearLayout buildOffline() {
        LinearLayout l = ui.column();
        l.setGravity(Gravity.CENTER);
        l.setBackgroundColor(Ui.NAVY);
        l.setPadding(ui.dp(28), ui.dp(28), ui.dp(28), ui.dp(28));
        l.setClickable(true);

        ImageView icon = ui.icon(R.drawable.ic_wifi_off, Ui.PEACH);
        l.addView(icon, new LinearLayout.LayoutParams(ui.dp(52), ui.dp(52)));
        l.addView(centered(ui.text("اتصال به سرور برقرار نشد", 22, Color.WHITE, 700)), spaced(18));
        TextView message = centered(ui.text("", 15, Ui.alpha(Color.WHITE, 0.8f), 400));
        message.setTag("message");
        l.addView(message, spaced(10));
        TextView address = centered(ui.text(server, 13, Ui.alpha(Color.WHITE, 0.6f), 400));
        address.setTextDirection(TEXT_DIRECTION_LTR);
        address.setTypeface(Typeface.DEFAULT);
        l.addView(address, spaced(8));

        TextView retry = centered(ui.text("تلاش دوباره", 16, Ui.NAVY, 700));
        retry.setBackground(ui.pressable(ui.round(Ui.PEACH, 14), 14));
        retry.setPadding(0, ui.dp(14), 0, ui.dp(14));
        retry.setOnClickListener(v -> reload());
        l.addView(retry, spaced(22));

        TextView change = centered(ui.text("تغییر آدرس سرور", 15, Color.WHITE, 500));
        change.setPadding(0, ui.dp(12), 0, ui.dp(12));
        change.setOnClickListener(v -> activity.changeServer());
        l.addView(change, spaced(6));
        return l;
    }

    private static TextView centered(TextView t) {
        t.setGravity(Gravity.CENTER);
        return t;
    }

    private LinearLayout.LayoutParams spaced(int top) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = ui.dp(top);
        return lp;
    }
}
