package com.miladfly.financefly;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.view.View;

/** The FinanceFly mark (as favicon.svg, on a 64-unit grid): a peach tile with a navy "F" and a dot. */
final class LogoView extends View {
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);

    LogoView(Context c) {
        super(c);
        setContentDescription("FinanceFly");
    }

    @Override
    protected void onDraw(Canvas canvas) {
        float u = Math.min(getWidth(), getHeight()) / 64f;
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(Ui.PEACH);
        canvas.drawRoundRect(0, 0, 64 * u, 64 * u, 15 * u, 15 * u, paint);

        paint.setColor(Ui.NAVY);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(7 * u);
        paint.setStrokeCap(Paint.Cap.ROUND);
        paint.setStrokeJoin(Paint.Join.ROUND);
        Path f = new Path();
        f.moveTo(22 * u, 46 * u);
        f.lineTo(22 * u, 20.5f * u);
        f.lineTo(42 * u, 15.5f * u);
        f.moveTo(22 * u, 33.5f * u);
        f.lineTo(34 * u, 30.5f * u);
        canvas.drawPath(f, paint);

        paint.setStyle(Paint.Style.FILL);
        canvas.drawCircle(43 * u, 44 * u, 4.5f * u, paint);
    }
}
