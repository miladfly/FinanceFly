package com.miladfly.financefly;

import android.content.Context;
import android.graphics.Color;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.text.InputType;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.Locale;

import javax.net.ssl.SSLException;

/** First run (or "change server"): where is FinanceFly installed? */
final class SetupScreen extends ScrollView {
    interface Connected {
        void to(String server);
    }

    private static final String NOT_OURS = "این آدرس جواب داد ولی سرور FinanceFly نیست.";

    private final Ui ui;
    private final Connected done;
    final EditText address;
    final TextView error;
    final TextView button;
    private final Handler main = new Handler(Looper.getMainLooper());
    private boolean checking;

    SetupScreen(Context c, Ui ui, String initial, Connected done) {
        super(c);
        this.ui = ui;
        this.done = done;
        setBackgroundColor(Ui.GREEN);
        setFillViewport(true);

        LinearLayout body = ui.column();
        body.setPadding(ui.dp(24), ui.dp(56), ui.dp(24), ui.dp(24));
        body.addView(new LogoView(c), new LinearLayout.LayoutParams(ui.dp(76), ui.dp(76)));
        body.addView(ui.text("اتصال به سرور", 32, Color.WHITE, 700), spaced(22));
        body.addView(ui.text("آدرس سایتی را وارد کنید که FinanceFly روی آن نصب شده است. فقط یک بار لازم است.",
                15.5f, Ui.alpha(Color.WHITE, 0.8f), 400), spaced(10));
        body.addView(ui.text("آدرس سرور", 14, Ui.alpha(Color.WHITE, 0.8f), 500), spaced(26));

        address = new EditText(c);
        address.setSingleLine(true);
        address.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        address.setImeOptions(EditorInfo.IME_ACTION_GO);
        address.setTextDirection(View.TEXT_DIRECTION_LTR);
        address.setLayoutDirection(View.LAYOUT_DIRECTION_LTR);
        address.setHint("https://finance.example.com");
        address.setText(initial);
        address.setTextColor(Ui.INK);
        address.setHintTextColor(0xFF93A29D);
        address.setTextSize(16);
        address.setBackground(ui.round(Color.WHITE, 12));
        address.setPadding(ui.dp(14), ui.dp(14), ui.dp(14), ui.dp(14));
        address.setOnEditorActionListener((v, action, event) -> {
            boolean enter = event != null && event.getKeyCode() == KeyEvent.KEYCODE_ENTER && event.getAction() == KeyEvent.ACTION_DOWN;
            if (action == EditorInfo.IME_ACTION_GO || enter) {
                connect();
                return true;
            }
            return false;
        });
        body.addView(address, spaced(8));
        TextView example = ui.text("مثلاً finance.example.com — برای تست در شبکه خانه: http://192.168.1.10:3000",
                13, Ui.alpha(Color.WHITE, 0.66f), 400);
        example.setTypeface(Typeface.DEFAULT);
        body.addView(example, spaced(8));

        error = ui.text("", 14.5f, Ui.CORAL_ON_BAND, 500);
        error.setVisibility(GONE);
        body.addView(error, spaced(16));

        button = ui.text("اتصال", 16.5f, Ui.GREEN, 700);
        button.setGravity(Gravity.CENTER);
        button.setPadding(0, ui.dp(15), 0, ui.dp(15));
        button.setBackground(ui.pressable(ui.round(Ui.LIME, 14), 14));
        button.setOnClickListener(v -> connect());
        body.addView(button, spaced(20));
        addView(body);
    }

    private LinearLayout.LayoutParams spaced(int top) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = ui.dp(top);
        return lp;
    }

    private void connect() {
        if (checking) return;
        error.setVisibility(GONE);
        final String base;
        try {
            base = normalize(address.getText().toString());
        } catch (IllegalArgumentException e) {
            showError(e.getMessage());
            return;
        }
        busy(true);
        new Thread(() -> {
            final String problem = probe(base);
            main.post(() -> {
                busy(false);
                if (problem == null) done.to(base);
                else showError(problem);
            });
        }).start();
    }

    private void busy(boolean on) {
        checking = on;
        button.setText(on ? "در حال بررسی..." : "اتصال");
        button.setAlpha(on ? 0.7f : 1f);
    }

    private void showError(String message) {
        error.setText(message);
        error.setVisibility(VISIBLE);
    }

    /** "finance.example.com" -> "https://finance.example.com". Persian digits allowed; a trailing / or /api is dropped. */
    static String normalize(String raw) {
        StringBuilder b = new StringBuilder();
        for (char c : raw.trim().toCharArray()) {
            int fa = "۰۱۲۳۴۵۶۷۸۹".indexOf(c);
            b.append(fa >= 0 ? (char) ('0' + fa) : c);
        }
        String s = b.toString();
        if (s.isEmpty()) throw new IllegalArgumentException("آدرس سرور را وارد کنید.");
        String lower = s.toLowerCase(Locale.ROOT);
        if (!lower.startsWith("http://") && !lower.startsWith("https://")) s = "https://" + s;
        Uri u = Uri.parse(s);
        String host = u.getHost();
        if (host == null || host.isEmpty() || s.contains(" ")) throw new IllegalArgumentException("آدرس وارد شده معتبر نیست.");
        String scheme = u.getScheme().toLowerCase(Locale.ROOT);
        if (scheme.equals("http") && !isLocal(host)) {
            throw new IllegalArgumentException("برای آدرس اینترنتی از https استفاده کنید؛ http فقط برای شبکه داخلی است.");
        }
        String path = u.getEncodedPath() == null ? "" : u.getEncodedPath();
        while (path.endsWith("/")) path = path.substring(0, path.length() - 1);
        if (path.toLowerCase(Locale.ROOT).endsWith("/api")) path = path.substring(0, path.length() - 4);
        return scheme + "://" + u.getEncodedAuthority().toLowerCase(Locale.ROOT) + path;
    }

    static boolean isLocal(String host) {
        return host.equals("localhost") || host.endsWith(".local")
                || host.matches("(10|127|192\\.168|172\\.(1[6-9]|2\\d|3[01]))(\\.\\d{1,3}){1,3}");
    }

    /** Null when a FinanceFly server answers there, otherwise what is wrong. */
    private static String probe(String base) {
        try {
            HttpURLConnection c = (HttpURLConnection) new URL(base + "/api/auth/status").openConnection();
            c.setConnectTimeout(10_000);
            c.setReadTimeout(10_000);
            try {
                if (c.getResponseCode() != 200) return NOT_OURS;
                try (InputStream in = c.getInputStream()) {
                    ByteArrayOutputStream out = new ByteArrayOutputStream();
                    byte[] buf = new byte[4096];
                    for (int n; out.size() < 65536 && (n = in.read(buf)) > 0; ) out.write(buf, 0, n);
                    String body = new String(out.toByteArray(), StandardCharsets.UTF_8);
                    return new JSONObject(body).has("needsSetup") ? null : NOT_OURS;
                }
            } finally {
                c.disconnect();
            }
        } catch (JSONException e) {
            return NOT_OURS;
        } catch (SSLException e) {
            return "گواهی امنیتی (SSL) سرور معتبر نیست.";
        } catch (IOException e) {
            return "سرور پاسخ نداد. آدرس، اینترنت و روشن بودن سرور را بررسی کنید.";
        }
    }
}
