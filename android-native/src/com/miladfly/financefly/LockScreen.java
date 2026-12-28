package com.miladfly.financefly;

import android.content.Context;
import android.graphics.Color;
import android.view.Gravity;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

/** Shown at launch and after the app was away, until fingerprint / face / PIN. */
final class LockScreen extends FrameLayout {
    LockScreen(Context c, Ui ui, String methodName, Runnable unlock) {
        super(c);
        setBackgroundColor(Ui.GREEN);
        setClickable(true); // nothing underneath can be touched
        setElevation(ui.dp(40));

        LinearLayout middle = ui.column();
        middle.setGravity(Gravity.CENTER_HORIZONTAL);
        middle.addView(new LogoView(c), new LinearLayout.LayoutParams(ui.dp(96), ui.dp(96)));
        TextView name = ui.text("FinanceFly", 32, Color.WHITE, 700);
        name.setGravity(Gravity.CENTER);
        middle.addView(name, spaced(ui, 20));
        TextView hint = ui.text("برای ادامه، هویت خود را تأیید کنید", 15, Ui.alpha(Color.WHITE, 0.75f), 400);
        hint.setGravity(Gravity.CENTER);
        middle.addView(hint, spaced(ui, 8));
        addView(middle, new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT, Gravity.CENTER));

        LinearLayout button = ui.row();
        button.setGravity(Gravity.CENTER);
        button.setBackground(ui.pressable(ui.round(Ui.LIME, 18), 18));
        button.setPadding(0, ui.dp(16), 0, ui.dp(16));
        ImageView icon = ui.icon(R.drawable.ic_fingerprint, Ui.GREEN);
        button.addView(icon, new LinearLayout.LayoutParams(ui.dp(22), ui.dp(22)));
        TextView label = ui.text("باز کردن با " + methodName, 16.5f, Ui.GREEN, 700);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.setMarginStart(ui.dp(10));
        button.addView(label, lp);
        button.setOnClickListener(v -> unlock.run());
        LayoutParams bp = new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT, Gravity.BOTTOM);
        bp.setMargins(ui.dp(28), 0, ui.dp(28), ui.dp(40));
        addView(button, bp);
    }

    private static LinearLayout.LayoutParams spaced(Ui ui, int top) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = ui.dp(top);
        return lp;
    }
}
