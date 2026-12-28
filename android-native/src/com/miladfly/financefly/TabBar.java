package com.miladfly.financefly;

import android.content.Context;
import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.Space;
import android.widget.TextView;

/** Floating bottom bar with a raised "+" in the middle, as in the iPhone app. */
final class TabBar extends FrameLayout {
    static final int HEIGHT = 82; // dp: the 66dp bar plus the part of "+" above it

    interface Listener {
        void onTab(String tab);

        void onPlus();
    }

    private static final String[] TABS = {"home", "contracts", "invoices", "more"};
    private static final String[] LABELS = {"خانه", "قراردادها", "فاکتورها", "بیشتر"};
    private static final int[] ICONS = {R.drawable.ic_home, R.drawable.ic_contract, R.drawable.ic_invoice, R.drawable.ic_grid};

    private final Ui ui;
    private final View background;
    private final LinearLayout[] items = new LinearLayout[TABS.length];
    private final ImageView plus;
    private String selected = "home";

    TabBar(Context c, Ui ui, final Listener listener) {
        super(c);
        this.ui = ui;
        setClipChildren(false);
        setClipToPadding(false);

        background = new View(c);
        background.setElevation(ui.dp(10));
        addView(background, new LayoutParams(LayoutParams.MATCH_PARENT, ui.dp(66), Gravity.BOTTOM));

        LinearLayout row = ui.row();
        row.setElevation(ui.dp(10));
        row.setPadding(ui.dp(6), 0, ui.dp(6), 0);
        for (int i = 0; i < TABS.length; i++) {
            if (i == 2) row.addView(new Space(c), new LinearLayout.LayoutParams(0, 1, 1)); // under "+"
            final String tab = TABS[i];
            LinearLayout item = ui.column();
            item.setGravity(Gravity.CENTER);
            item.setContentDescription(LABELS[i]);
            item.addView(new ImageView(c), new LinearLayout.LayoutParams(ui.dp(22), ui.dp(22)));
            TextView label = new TextView(c);
            label.setText(LABELS[i]);
            label.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 11); // fixed: must fit the bar
            label.setSingleLine(true);
            label.setGravity(Gravity.CENTER);
            item.addView(label, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT));
            item.setOnClickListener(v -> {
                Ui.haptic(v);
                listener.onTab(tab);
            });
            items[i] = item;
            row.addView(item, new LinearLayout.LayoutParams(0, ui.dp(54), 1));
        }
        addView(row, new LayoutParams(LayoutParams.MATCH_PARENT, ui.dp(66), Gravity.BOTTOM));

        plus = new ImageView(c);
        plus.setImageResource(R.drawable.ic_plus);
        plus.setPadding(ui.dp(16), ui.dp(16), ui.dp(16), ui.dp(16));
        plus.setElevation(ui.dp(14));
        plus.setContentDescription("ثبت سریع");
        plus.setOnClickListener(v -> {
            Ui.haptic(v);
            listener.onPlus();
        });
        addView(plus, new LayoutParams(ui.dp(58), ui.dp(58), Gravity.TOP | Gravity.CENTER_HORIZONTAL));
        restyle();
    }

    static String tabFor(String path) {
        String p = path.split("\\?", 2)[0];
        if (p.isEmpty() || p.equals("/")) return "home";
        if (p.startsWith("/contracts")) return "contracts";
        if (p.startsWith("/invoices") || p.startsWith("/quotes")) return "invoices";
        return "more";
    }

    void select(String tab) {
        selected = tab;
        for (int i = 0; i < TABS.length; i++) style(i);
    }

    void restyle() {
        GradientDrawable bg = ui.round(ui.dark ? 0xFF15241F : Color.WHITE, 28);
        bg.setStroke(Math.max(1, ui.dp(0.7f)), ui.line());
        background.setBackground(bg);
        for (int i = 0; i < TABS.length; i++) style(i);

        GradientDrawable circle = new GradientDrawable();
        circle.setShape(GradientDrawable.OVAL);
        circle.setColor(ui.fill());
        circle.setStroke(ui.dp(1), 0x40FFFFFF);
        plus.setBackground(circle);
        plus.setImageTintList(ColorStateList.valueOf(ui.onFill()));
    }

    private void style(int i) {
        boolean on = TABS[i].equals(selected);
        int color = on ? ui.accent() : ui.text2();
        LinearLayout item = items[i];
        item.setSelected(on);
        item.setBackground(ui.pressable(ui.round(on ? Ui.alpha(ui.accent(), 0.14f) : Color.TRANSPARENT, 20), 20));
        ImageView icon = (ImageView) item.getChildAt(0);
        icon.setImageResource(ICONS[i]);
        icon.setImageTintList(ColorStateList.valueOf(color));
        TextView label = (TextView) item.getChildAt(1);
        label.setTextColor(color);
        label.setTypeface(ui.font(on ? 700 : 500));
    }
}
