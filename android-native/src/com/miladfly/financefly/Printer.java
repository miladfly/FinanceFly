package com.miladfly.financefly;

import android.app.Activity;
import android.content.Context;
import android.os.Bundle;
import android.os.CancellationSignal;
import android.os.Handler;
import android.os.Looper;
import android.os.ParcelFileDescriptor;
import android.print.PageRange;
import android.print.PrintAttributes;
import android.print.PrintDocumentAdapter;
import android.print.PrintManager;
import android.view.View;
import android.view.ViewGroup;
import android.webkit.JavascriptInterface;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.Toast;

/**
 * Prints an invoice through Android's print screen (printer or "Save as PDF"). The web app sends a standalone
 * A4 page (client/src/print.js); it is laid out off-screen and kept on one page when it fits.
 */
final class Printer {
    private static final Handler MAIN = new Handler(Looper.getMainLooper());
    private static WebView page; // the off-screen page of the last print job

    /**
     * Runs after the page loaded: shrink to one A4 page (print-fit.js), then make the print layout identical to
     * what was measured: one 794px-wide sheet, margins inside it. Long invoices keep their own print styles.
     */
    static final String FIT_SCRIPT = "(function () {"
            + "var done = function (one) { FinanceFlyPrint.ready(one); };"
            + "var fit = window.__fitInvoice ? window.__fitInvoice() : Promise.resolve(true);"
            + "Promise.resolve(fit).then(function (one) {"
            + "  var inv = document.querySelector('.inv'), sheet = document.querySelector('.print-sheet');"
            + "  if (one !== false && inv && sheet) {"
            + "    var z = parseFloat(inv.style.zoom || '1');"
            + "    for (var k = 0; k < 12 && sheet.getBoundingClientRect().height > 1100 && z > 0.6; k++) { z = z * 0.98; inv.style.zoom = String(z); }"
            + "    var st = document.createElement('style');"
            + "    st.textContent = '@media print { @page { size: A4; margin: 0; } html, body { width: 794px !important; }'"
            + "      + ' .print-sheet { box-sizing: border-box; width: 794px !important; padding: 30px !important; height: 1100px !important; overflow: hidden !important; } }';"
            + "    document.head.appendChild(st);"
            + "  }"
            + "  setTimeout(function () { done(one !== false); }, 150);"
            + "}).catch(function () { done(false); });"
            + "})()";

    private Printer() {
    }

    static void printHtml(Activity activity, ViewGroup host, Lock lock, String baseUrl, String html, String title) {
        dispose();
        final WebView web = new WebView(activity);
        page = web;
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setUseWideViewPort(true);
        s.setTextZoom(100);
        s.setAllowFileAccess(false);
        web.setVisibility(View.INVISIBLE);
        final boolean[] started = {false};
        final Runnable fallback = () -> start(activity, lock, web, title, false, started);
        web.addJavascriptInterface(new Object() {
            @JavascriptInterface
            public void ready(boolean onePage) {
                MAIN.post(() -> {
                    MAIN.removeCallbacks(fallback);
                    start(activity, lock, web, title, onePage, started);
                });
            }
        }, "FinanceFlyPrint");
        web.setWebViewClient(new WebViewClient() {
            @Override
            public void onPageFinished(WebView view, String url) {
                view.evaluateJavascript(FIT_SCRIPT, null);
            }
        });
        float density = activity.getResources().getDisplayMetrics().density;
        host.addView(web, 0, new FrameLayout.LayoutParams(Math.round(794 * density), Math.round(1123 * density)));
        web.loadDataWithBaseURL(baseUrl + "/", html, "text/html", "utf-8", null);
        MAIN.postDelayed(fallback, 8000); // print what there is if something never loads
    }

    private static void start(Activity activity, Lock lock, final WebView web, String title, boolean onePage, boolean[] started) {
        if (started[0] || web != page || activity.isFinishing()) return;
        started[0] = true;
        final PrintDocumentAdapter inner = web.createPrintDocumentAdapter(title);
        PrintDocumentAdapter adapter = new PrintDocumentAdapter() {
            @Override
            public void onStart() {
                inner.onStart();
            }

            @Override
            public void onLayout(PrintAttributes before, PrintAttributes after, CancellationSignal cancel,
                                 LayoutResultCallback callback, Bundle extras) {
                inner.onLayout(before, after, cancel, callback, extras);
            }

            @Override
            public void onWrite(PageRange[] pages, ParcelFileDescriptor to, CancellationSignal cancel,
                                WriteResultCallback callback) {
                inner.onWrite(pages, to, cancel, callback);
            }

            @Override
            public void onFinish() {
                inner.onFinish();
                MAIN.post(() -> {
                    if (web == page) dispose();
                });
            }
        };
        print(activity, lock, adapter, title, onePage
                ? PrintAttributes.Margins.NO_MARGINS // the margins are already inside the sheet
                : new PrintAttributes.Margins(315, 315, 315, 315)); // 8 mm
    }

    /** window.print() of the page itself. */
    static void printPage(Activity activity, Lock lock, WebView web, String title) {
        print(activity, lock, web.createPrintDocumentAdapter(title), title, new PrintAttributes.Margins(315, 315, 315, 315));
    }

    private static void print(Activity activity, Lock lock, PrintDocumentAdapter adapter, String title,
                              PrintAttributes.Margins margins) {
        PrintManager manager = (PrintManager) activity.getSystemService(Context.PRINT_SERVICE);
        if (manager == null) return;
        lock.expectSystemScreen();
        try {
            manager.print(title, adapter, new PrintAttributes.Builder()
                    .setMediaSize(PrintAttributes.MediaSize.ISO_A4)
                    .setMinMargins(margins)
                    .build());
        } catch (RuntimeException e) { // e.g. a phone without a print service
            Toast.makeText(activity, "امکان چاپ روی این گوشی نیست.", Toast.LENGTH_LONG).show();
        }
    }

    static void dispose() {
        if (page == null) return;
        if (page.getParent() instanceof ViewGroup) ((ViewGroup) page.getParent()).removeView(page);
        page.destroy();
        page = null;
    }
}
