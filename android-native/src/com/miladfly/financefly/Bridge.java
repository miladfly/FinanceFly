package com.miladfly.financefly;

import android.util.Base64;
import android.webkit.JavascriptInterface;

/** The page's window.FinanceFlyNative. Methods run on a WebView thread, so they hand over to the UI thread. */
final class Bridge {
    private final BrowserScreen screen;

    Bridge(BrowserScreen screen) {
        this.screen = screen;
    }

    /** A message from the web app (JSON with an "action"). */
    @JavascriptInterface
    public void post(final String json) {
        screen.main.post(() -> screen.onMessage(json));
    }

    /** "Change server" on the login and settings pages. */
    @JavascriptInterface
    public void changeServer() {
        post("{\"action\":\"changeServer\"}");
    }

    /** A file the page wants to save (backup, Excel export). */
    @JavascriptInterface
    public void saveFile(final String name, final String mime, String base64) {
        final byte[] data = Base64.decode(base64, Base64.DEFAULT);
        screen.main.post(() -> screen.saveFile(name, mime, data));
    }
}
