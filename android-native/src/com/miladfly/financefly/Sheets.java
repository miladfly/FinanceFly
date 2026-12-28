package com.miladfly.financefly;

import android.app.Dialog;
import android.content.pm.PackageManager;
import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.GradientDrawable;
import android.view.Gravity;
import android.view.View;
import android.view.Window;
import android.view.WindowManager;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Switch;
import android.widget.TextView;

/** The "+" sheet and the "more" sheet that slide up from the bottom. */
final class Sheets {
    private Sheets() {
    }

    private static Dialog open(BrowserScreen s, View body) {
        Ui ui = s.ui;
        Dialog dialog = new Dialog(s.activity);
        dialog.requestWindowFeature(Window.FEATURE_NO_TITLE);

        LinearLayout panel = ui.column();
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(ui.sheet());
        float r = ui.dp(28);
        bg.setCornerRadii(new float[]{r, r, r, r, 0, 0, 0, 0});
        panel.setBackground(bg);
        panel.setLayoutDirection(View.LAYOUT_DIRECTION_RTL);

        View handle = new View(s.activity);
        handle.setBackground(ui.round(Ui.alpha(ui.text2(), 0.45f), 3));
        LinearLayout.LayoutParams hp = new LinearLayout.LayoutParams(ui.dp(40), ui.dp(5));
        hp.gravity = Gravity.CENTER_HORIZONTAL;
        hp.topMargin = ui.dp(10);
        panel.addView(handle, hp);

        ScrollView scroll = new ScrollView(s.activity);
        scroll.addView(body);
        panel.addView(scroll, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT));
        dialog.setContentView(panel);

        Window w = dialog.getWindow();
        w.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
        w.setLayout(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.WRAP_CONTENT);
        w.setGravity(Gravity.BOTTOM);
        w.setDimAmount(0.4f);
        w.getAttributes().windowAnimations = R.style.SheetAnimation;
        s.activity.show(dialog);
        return dialog;
    }

    /* ---------- "+" ---------- */

    static Dialog quick(final BrowserScreen s) {
        Ui ui = s.ui;
        LinearLayout body = ui.column();
        body.setPadding(ui.dp(20), ui.dp(10), ui.dp(20), ui.dp(24));
        body.addView(ui.text("ثبت سریع", 21, ui.text(), 700));

        final Dialog[] dialog = new Dialog[1];
        LinearLayout first = ui.row();
        first.addView(tile(s, dialog, "ثبت دریافتی", "پول از مشتری", R.drawable.ic_receive, () -> s.quick("in")), half(ui, 0));
        first.addView(tile(s, dialog, "ثبت پرداختی", "به تامین‌کننده", R.drawable.ic_pay, () -> s.quick("out")), half(ui, 12));
        body.addView(first, block(ui, 16));

        LinearLayout second = ui.row();
        second.addView(tile(s, dialog, "فاکتور فروش", "قطعه یا خدمات", R.drawable.ic_cart,
                () -> s.navigate("/invoices/new?kind=sale")), half(ui, 0));
        second.addView(tile(s, dialog, "فاکتور خرید", "از تامین‌کننده", R.drawable.ic_box,
                () -> s.navigate("/invoices/new?kind=purchase")), half(ui, 12));
        body.addView(second, block(ui, 12));

        LinearLayout wide = ui.row();
        wide.setPadding(ui.dp(14), ui.dp(14), ui.dp(14), ui.dp(14));
        wide.setBackground(ui.pressable(ui.round(Ui.alpha(ui.accent(), 0.08f), 22), 22));
        wide.addView(chip(ui, R.drawable.ic_quote), new LinearLayout.LayoutParams(ui.dp(44), ui.dp(44)));
        LinearLayout texts = ui.column();
        texts.addView(ui.text("پیش‌فاکتور", 16, ui.text(), 500));
        texts.addView(ui.text("قیمت پیشنهادی برای مشتری", 12.5f, ui.text2(), 400));
        LinearLayout.LayoutParams tp = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1);
        tp.setMarginStart(ui.dp(12));
        wide.addView(texts, tp);
        wide.addView(ui.icon(R.drawable.ic_chevron, ui.text2()), new LinearLayout.LayoutParams(ui.dp(16), ui.dp(16)));
        wide.setOnClickListener(v -> run(v, dialog, () -> s.navigate("/quotes/new")));
        body.addView(wide, block(ui, 12));

        dialog[0] = open(s, body);
        return dialog[0];
    }

    private static View tile(BrowserScreen s, Dialog[] dialog, String title, String subtitle, int icon, Runnable action) {
        Ui ui = s.ui;
        LinearLayout t = ui.column();
        t.setPadding(ui.dp(14), ui.dp(14), ui.dp(14), ui.dp(14));
        t.setBackground(ui.pressable(ui.round(Ui.alpha(ui.accent(), 0.08f), 22), 22));
        t.addView(chip(ui, icon), new LinearLayout.LayoutParams(ui.dp(44), ui.dp(44)));
        TextView name = ui.text(title, 16, ui.text(), 500);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = ui.dp(10);
        t.addView(name, lp);
        t.addView(ui.text(subtitle, 12.5f, ui.text2(), 400));
        t.setOnClickListener(v -> run(v, dialog, action));
        return t;
    }

    private static void run(View v, Dialog[] dialog, Runnable action) {
        Ui.haptic(v);
        dialog[0].dismiss();
        action.run();
    }

    private static View chip(Ui ui, int icon) {
        ImageView v = ui.icon(icon, ui.accent());
        v.setBackground(ui.round(Ui.alpha(ui.accent(), 0.14f), 13));
        v.setPadding(ui.dp(10), ui.dp(10), ui.dp(10), ui.dp(10));
        return v;
    }

    private static LinearLayout.LayoutParams half(Ui ui, int gapStart) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, 1);
        lp.setMarginStart(ui.dp(gapStart));
        return lp;
    }

    private static LinearLayout.LayoutParams block(Ui ui, int top) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = ui.dp(top);
        return lp;
    }

    /* ---------- "more" ---------- */

    static Dialog more(final BrowserScreen s) {
        final Ui ui = s.ui;
        final Dialog[] dialog = new Dialog[1];
        LinearLayout body = ui.column();
        body.setPadding(ui.dp(16), ui.dp(12), ui.dp(16), ui.dp(20));

        LinearLayout user = card(ui);
        LinearLayout header = ui.row();
        header.setPadding(ui.dp(16), ui.dp(12), ui.dp(16), ui.dp(12));
        String name = s.username.isEmpty() ? "کاربر" : s.username;
        TextView avatar = ui.text(name.substring(0, name.offsetByCodePoints(0, 1)).toUpperCase(), 21, ui.onFill(), 700);
        avatar.setGravity(Gravity.CENTER);
        avatar.setBackground(ui.round(ui.fill(), 27));
        header.addView(avatar, new LinearLayout.LayoutParams(ui.dp(54), ui.dp(54)));
        LinearLayout who = ui.column();
        TextView title = ui.text(name, 17, ui.text(), 500);
        TextView host = ui.text(s.host(), 13, ui.text2(), 400);
        host.setTextDirection(View.TEXT_DIRECTION_LTR);
        host.setTypeface(Typeface.DEFAULT);
        for (TextView t : new TextView[]{title, host}) {
            t.setTextAlignment(View.TEXT_ALIGNMENT_VIEW_START); // next to the avatar, even for Latin names
            who.addView(t);
        }
        LinearLayout.LayoutParams wp = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1);
        wp.setMarginStart(ui.dp(14));
        header.addView(who, wp);
        user.addView(header);
        body.addView(user);

        body.addView(sectionTitle(ui, "حساب‌ها"), block(ui, 18));
        LinearLayout money = card(ui);
        page(s, dialog, money, "پیش‌فاکتورها", R.drawable.ic_quote, "/quotes");
        page(s, dialog, money, "دریافت و پرداخت", R.drawable.ic_swap, "/payments");
        page(s, dialog, money, "مشتریان و تامین‌کنندگان", R.drawable.ic_building, "/parties");
        page(s, dialog, money, "شرکا و تسهیم", R.drawable.ic_users, "/partners");
        page(s, dialog, money, "چک‌ها", R.drawable.ic_cheque, "/cheques");
        body.addView(money, block(ui, 6));

        body.addView(sectionTitle(ui, "تنظیمات"), block(ui, 18));
        LinearLayout settings = card(ui);
        page(s, dialog, settings, "تنظیمات کسب‌وکار", R.drawable.ic_settings, "/settings");

        final Switch dark = toggle(ui, ui.dark);
        dark.setOnClickListener(v -> {
            dialog[0].dismiss();
            s.chooseTheme(dark.isChecked());
        });
        addRow(ui, settings, "تم تاریک", R.drawable.ic_moon, dark, null);

        if (s.lock.biometricsAvailable()) {
            final Switch lockSwitch = toggle(ui, s.lock.enabled());
            lockSwitch.setOnClickListener(v -> s.setLockEnabled(lockSwitch.isChecked(),
                    () -> lockSwitch.setChecked(s.lock.enabled())));
            addRow(ui, settings, "قفل و ورود با " + s.lock.name(), R.drawable.ic_fingerprint, lockSwitch, null);
        }
        addRow(ui, settings, "تازه‌سازی صفحه", R.drawable.ic_refresh, null, v -> {
            dialog[0].dismiss();
            s.reload();
        });
        body.addView(settings, block(ui, 6));

        LinearLayout last = card(ui);
        addRow(ui, last, "تغییر آدرس سرور", R.drawable.ic_server, null, v -> {
            dialog[0].dismiss();
            s.activity.changeServer();
        });
        View logout = addRow(ui, last, "خروج از حساب", R.drawable.ic_logout, null, v -> s.activity.show(s.activity.dialog()
                .setTitle("از حساب خارج می‌شوید؟")
                .setPositiveButton("خروج", (d, w) -> {
                    dialog[0].dismiss();
                    s.logout();
                })
                .setNegativeButton("انصراف", null)
                .create()));
        tint(ui, (LinearLayout) logout, ui.dark ? 0xFFFF8A75 : Ui.RED);
        body.addView(last, block(ui, 18));

        TextView footer = ui.text("FinanceFly " + version(s) + " · Android", 13, ui.text2(), 400);
        footer.setGravity(Gravity.CENTER);
        body.addView(footer, block(ui, 14));

        dialog[0] = open(s, body);
        return dialog[0];
    }

    private static String version(BrowserScreen s) {
        try {
            return s.activity.getPackageManager().getPackageInfo(s.activity.getPackageName(), 0).versionName;
        } catch (PackageManager.NameNotFoundException e) {
            return "";
        }
    }

    private static LinearLayout card(Ui ui) {
        LinearLayout c = ui.column();
        c.setBackground(ui.round(ui.card(), 16));
        c.setClipToOutline(true);
        return c;
    }

    private static TextView sectionTitle(Ui ui, String title) {
        TextView t = ui.text(title, 13, ui.text2(), 500);
        t.setPadding(ui.dp(16), 0, ui.dp(16), 0);
        return t;
    }

    private static void page(BrowserScreen s, Dialog[] dialog, LinearLayout card, String title, int icon, String path) {
        addRow(s.ui, card, title, icon, null, v -> {
            Ui.haptic(v);
            dialog[0].dismiss();
            s.navigate(path);
        });
    }

    /** One row of a card: icon, title, then a chevron (tap rows) or a control. */
    private static LinearLayout addRow(Ui ui, LinearLayout card, String title, int icon, View control, View.OnClickListener tap) {
        if (card.getChildCount() > 0) {
            View line = new View(ui.ctx);
            line.setBackgroundColor(ui.line());
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, Math.max(1, ui.dp(0.6f)));
            lp.setMarginStart(ui.dp(58));
            card.addView(line, lp);
        }
        LinearLayout row = ui.row();
        row.setPadding(ui.dp(16), 0, ui.dp(16), 0);
        row.setMinimumHeight(ui.dp(52));
        ImageView chip = ui.icon(icon, ui.accent());
        chip.setBackground(ui.round(Ui.alpha(ui.accent(), 0.14f), 8));
        chip.setPadding(ui.dp(7), ui.dp(7), ui.dp(7), ui.dp(7));
        row.addView(chip, new LinearLayout.LayoutParams(ui.dp(30), ui.dp(30)));
        TextView label = ui.text(title, 15.5f, ui.text(), 400);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1);
        lp.setMarginStart(ui.dp(12));
        row.addView(label, lp);
        if (control != null) {
            row.addView(control);
        } else {
            row.addView(ui.icon(R.drawable.ic_chevron, ui.text2()), new LinearLayout.LayoutParams(ui.dp(15), ui.dp(15)));
        }
        if (tap != null) {
            row.setBackground(ui.pressable(ui.round(Color.TRANSPARENT, 0), 0));
            row.setOnClickListener(tap);
        }
        card.addView(row);
        return row;
    }

    private static void tint(Ui ui, LinearLayout row, int color) {
        ImageView chip = (ImageView) row.getChildAt(0);
        chip.setImageTintList(ColorStateList.valueOf(color));
        chip.setBackground(ui.round(Ui.alpha(color, 0.14f), 8));
        ((TextView) row.getChildAt(1)).setTextColor(color);
    }

    private static Switch toggle(Ui ui, boolean on) {
        Switch sw = new Switch(ui.ctx);
        sw.setChecked(on);
        int[][] states = {{android.R.attr.state_checked}, {}};
        sw.setThumbTintList(new ColorStateList(states, new int[]{ui.accent(), ui.dark ? 0xFFB7C4C0 : 0xFFF4F4F4}));
        sw.setTrackTintList(new ColorStateList(states, new int[]{Ui.alpha(ui.accent(), 0.5f), Ui.alpha(ui.text2(), 0.45f)}));
        return sw;
    }
}
