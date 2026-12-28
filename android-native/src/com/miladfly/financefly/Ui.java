package com.miladfly.financefly;

import android.content.Context;
import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.util.TypedValue;
import android.view.HapticFeedbackConstants;
import android.view.View;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;

/** Colours (the website's identity), sizes, fonts and small view builders. */
final class Ui {
    static final int GREEN = 0xFF00463C;       // the band, the logo tile, filled buttons by day
    static final int BAND_NIGHT = 0xFF0B3029;  // the band in the dark theme
    static final int NIGHT = 0xFF0A1412;       // the page ground in the dark theme
    static final int LIME = 0xFFE6F5C8;
    static final int CORAL_ON_BAND = 0xFFFFB4A6;
    static final int RED = 0xFFC2341D;
    static final int INK = 0xFF0F231E;

    final Context ctx;
    boolean dark;
    private final Typeface regular;
    private final Typeface medium;
    private final Typeface bold;

    Ui(Context ctx) {
        this.ctx = ctx;
        // The licensed IRANSans files are added at build time (android-native/fonts); without them the system font is used.
        String[] files = fontFiles(ctx);
        Typeface r = load(ctx, pick(files, null), Typeface.DEFAULT);
        regular = r;
        medium = load(ctx, pick(files, "Medium"), r == Typeface.DEFAULT ? Typeface.create("sans-serif-medium", Typeface.NORMAL) : r);
        bold = load(ctx, pick(files, "Bold"), Typeface.create(r, Typeface.BOLD));
    }

    private static String[] fontFiles(Context ctx) {
        try {
            String[] list = ctx.getAssets().list("fonts");
            return list == null ? new String[0] : list;
        } catch (IOException e) {
            return new String[0];
        }
    }

    private static String pick(String[] files, String weight) {
        String best = null;
        for (String f : files) {
            boolean match = weight == null
                    ? !(f.contains("Bold") || f.contains("Medium") || f.contains("Light") || f.contains("Black"))
                    : f.contains(weight) && !f.contains("Ultra");
            if (match && (best == null || (f.contains("FaNum") && !best.contains("FaNum")))) best = f; // Persian digits first
        }
        return best;
    }

    private static Typeface load(Context ctx, String file, Typeface fallback) {
        if (file == null) return fallback;
        try {
            return Typeface.createFromAsset(ctx.getAssets(), "fonts/" + file);
        } catch (RuntimeException e) {
            return fallback;
        }
    }

    Typeface font(int weight) {
        return weight >= 700 ? bold : weight >= 500 ? medium : regular;
    }

    int accent() { return dark ? 0xFF93DBB7 : GREEN; }          // icons and selected items
    int fill() { return dark ? 0xFFD6EFB4 : GREEN; }            // filled controls
    int onFill() { return dark ? 0xFF062B25 : Color.WHITE; }    // ...and the ink on them
    int band() { return dark ? BAND_NIGHT : GREEN; }
    int ground() { return dark ? NIGHT : Color.WHITE; }
    int sheet() { return dark ? 0xFF0E1A17 : 0xFFF1F4F2; }
    int card() { return dark ? 0xFF172622 : Color.WHITE; }
    int text() { return dark ? 0xFFEAF3EF : INK; }
    int text2() { return dark ? 0xFF9DB1AA : 0xFF66756F; }
    int line() { return dark ? 0x1FFFFFFF : 0x14000000; }

    int dp(float v) {
        return Math.round(TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, ctx.getResources().getDisplayMetrics()));
    }

    static int alpha(int color, float a) {
        return (color & 0x00FFFFFF) | (Math.round(a * 255) << 24);
    }

    GradientDrawable round(int color, float radiusDp) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(color);
        d.setCornerRadius(dp(radiusDp));
        return d;
    }

    /** `content` with a touch ripple of the same rounded shape. */
    Drawable pressable(Drawable content, float radiusDp) {
        int ripple = alpha(dark ? Color.WHITE : Color.BLACK, 0.12f);
        return new RippleDrawable(ColorStateList.valueOf(ripple), content, round(Color.WHITE, radiusDp));
    }

    TextView text(CharSequence s, float sizeSp, int color, int weight) {
        TextView t = new TextView(ctx);
        t.setText(s);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sizeSp);
        t.setTextColor(color);
        t.setTypeface(font(weight));
        t.setLineSpacing(0, 1.15f);
        return t;
    }

    ImageView icon(int res, int color) {
        ImageView v = new ImageView(ctx);
        v.setImageResource(res);
        v.setImageTintList(ColorStateList.valueOf(color));
        v.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        return v;
    }

    LinearLayout column() {
        LinearLayout l = new LinearLayout(ctx);
        l.setOrientation(LinearLayout.VERTICAL);
        return l;
    }

    LinearLayout row() {
        LinearLayout l = new LinearLayout(ctx);
        l.setOrientation(LinearLayout.HORIZONTAL);
        l.setGravity(android.view.Gravity.CENTER_VERTICAL);
        return l;
    }

    static void haptic(View v) {
        v.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY);
    }

    static String readAsset(Context c, String name) {
        try (InputStream in = c.getAssets().open(name)) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buf = new byte[4096];
            for (int n; (n = in.read(buf)) > 0; ) out.write(buf, 0, n);
            return new String(out.toByteArray(), StandardCharsets.UTF_8).trim();
        } catch (IOException e) {
            return "";
        }
    }
}
