package io.github.therogue76.ridge;

import android.app.Activity;
import android.content.Context;
import android.graphics.*;
import android.os.Bundle;
import android.view.*;
import android.widget.*;

/** Ridge, a made-up trail guide: a list of trails, each with a drawn scene. */
public class MainActivity extends Activity {
    static final Object[][] TRAILS = {
        {2, "Two Lakes", "8.1 km, 310 m up", new int[]{0x2E8BA8, 0x7CC7C9, 0xD9F0DC}, new int[]{0x8CC2B4, 0x4F9A92, 0x23696C, 0x0E3D45}, 0xFFFBE6, 0.3f, 0.34f},
        {5, "Copper Gorge", "9.7 km, 560 m up", new int[]{0xE8785A, 0xF7B77E, 0xFCE8C4}, new int[]{0xDD8A62, 0xB5583E, 0x7A3029, 0x3E1518}, 0xFFF6DC, 0.55f, 0.38f},
        {1, "Lantern Ridge", "12.4 km, 840 m up", new int[]{0x3B1E5E, 0xB8417A, 0xFF9A62, 0xFFD9A0}, new int[]{0xC46A86, 0x8E4478, 0x5A2B62, 0x2C1640}, 0xFFF0C2, 0.68f, 0.52f},
        {4, "Heron Pass", "14.6 km, 920 m up", new int[]{0x3C78D8, 0x8FBDF2, 0xE9F3FB}, new int[]{0x9DB9D6, 0x6E9A8C, 0x3F7352, 0x1C4430}, 0xFFFFFF, 0.22f, 0.26f},
    };

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        float d = getResources().getDisplayMetrics().density;
        LinearLayout list = new LinearLayout(this);
        list.setOrientation(LinearLayout.VERTICAL);
        list.setPadding((int) (16 * d), (int) (28 * d), (int) (16 * d), (int) (16 * d));
        TextView title = new TextView(this);
        title.setText("Trails near you"); title.setTextSize(32); title.setTextColor(0xFF1C1B1F); title.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        title.setPadding((int) (4 * d), 0, 0, (int) (16 * d));
        list.addView(title);
        for (int i = 0; i < TRAILS.length; i++) {
            LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, (int) ((i == 0 ? 300 : 190) * d));
            p.bottomMargin = (int) (14 * d);
            list.addView(new SceneView(this, TRAILS[i], d), p);
        }
        ScrollView scroll = new ScrollView(this);
        scroll.setVerticalScrollBarEnabled(false);
        scroll.addView(list);
        scroll.setFitsSystemWindows(true);
        setContentView(scroll);
    }

    /** A trail's landscape with its name over it. */
    static class SceneView extends View {
        final Object[] trail; final float d; boolean on;
        final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        SceneView(Context c, Object[] trail, float d) {
            super(c); this.trail = trail; this.d = d;
            setContentDescription((String) trail[1]); setClickable(true); setClipToOutline(true);
            setOutlineProvider(new ViewOutlineProvider() { public void getOutline(View v, Outline o) { o.setRoundRect(0, 0, v.getWidth(), v.getHeight(), 28 * d); } });
            setOnClickListener(v -> { on = !on; invalidate(); });
        }
        static double height(double x, double s) { return (Math.sin(x * 5.1 + s * 2.3) * .5 + Math.sin(x * 11.7 + s * 5.9) * .27 + Math.sin(x * 23.3 + s * 1.7) * .13 + Math.sin(x * 51 + s * 8.1) * .05 + .95) / 1.9; }
        static double fold(double v) { return 1 - Math.abs(Math.sin(v)); }
        static double crest(double x, double s) { return Math.min(1, 1.25 * (fold(x * 2.9 + s * 1.3) * .56 + fold(x * 6.7 + s * 2.9) * .25 + fold(x * 15.1 + s * 4.1) * .12 + fold(x * 37 + s) * .07)); }
        static int c(int rgb, int a) { return a << 24 | rgb; }
        @Override protected void onDraw(Canvas g) {
            float w = getWidth(), h = getHeight(); int id = (Integer) trail[0]; int[] sky = ((int[]) trail[3]).clone(), hills = (int[]) trail[4]; int sun = (Integer) trail[5];
            for (int i = 0; i < sky.length; i++) sky[i] = c(sky[i], 255);
            paint.setShader(new LinearGradient(0, 0, 0, h * .8f, sky, null, Shader.TileMode.CLAMP)); g.drawRect(0, 0, w, h, paint);
            float r = Math.min(w, h) * .085f, px = (Float) trail[6] * w, py = (Float) trail[7] * h;
            paint.setShader(new RadialGradient(px, py, r * 4, new int[]{c(sun, 140), c(sun, 140), c(sun, 0)}, new float[]{0, .25f, 1}, Shader.TileMode.CLAMP)); g.drawCircle(px, py, r * 4, paint);
            paint.setShader(null); paint.setColor(c(sun, 255)); g.drawCircle(px, py, r, paint);
            for (int i = 0; i < 4; i++) {
                double base = h * (.50 + .135 * i), amp = h * (.30 - .05 * i), seed = id * 7 + i * 3;
                Path path = new Path(); path.moveTo(0, h);
                for (float x = 0; x <= w + 2; x += 2) { double u = x / w * (.75 + .2 * i); path.lineTo(x, (float) (base + amp * (.55 - (i < 2 ? crest(u, seed) : height(u, seed))))); }
                path.lineTo(w, h); path.close();
                paint.setShader(new LinearGradient(0, (float) (base - amp * .4), 0, h * 1.15f, c(hills[i], 255), c(hills[Math.min(3, i + 1)], 235), Shader.TileMode.CLAMP)); g.drawPath(path, paint);
                if (i == 3) {
                    paint.setShader(null); paint.setColor(c(hills[3], 255));
                    for (double k = 0; k < w; k += h * (.03 + .045 * Math.abs(Math.cos(k / d * .9)))) {
                        double u = k / w * 1.35, y = base + amp * (.55 - height(u, seed)), s = h * (.05 + .05 * Math.abs(Math.sin(k / d * 1.7)));
                        for (int l = 0; l < 3; l++) { double ly = y - s * (.25 + .3 * l), lw = s * (.24 - .06 * l); Path t = new Path(); t.moveTo((float) (k - lw), (float) (ly + s * .35)); t.lineTo((float) k, (float) (ly - s * .22)); t.lineTo((float) (k + lw), (float) (ly + s * .35)); t.close(); g.drawPath(t, paint); }
                    }
                }
            }
            paint.setShader(null); paint.setColor(0xFFFFFFFF); paint.setShadowLayer(8 * d, 0, 0, 0x66000000);
            paint.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL)); paint.setTextSize(26 * d); g.drawText((String) trail[1], 20 * d, h - 44 * d, paint);
            paint.setTypeface(Typeface.DEFAULT); paint.setTextSize(15 * d); g.drawText((String) trail[2], 20 * d, h - 20 * d, paint);
            paint.clearShadowLayer();
            float hx = w - 38 * d, hy = 38 * d, s = 10 * d; paint.setColor(0x59000000); g.drawCircle(hx, hy, 22 * d, paint);
            Path heart = new Path(); heart.moveTo(hx, hy + s * .95f); heart.cubicTo(hx - s * 1.9f, hy - s * .3f, hx - s * .8f, hy - s * 1.5f, hx, hy - s * .45f); heart.cubicTo(hx + s * .8f, hy - s * 1.5f, hx + s * 1.9f, hy - s * .3f, hx, hy + s * .95f);
            paint.setColor(0xFFFFFFFF); paint.setStyle(on ? Paint.Style.FILL : Paint.Style.STROKE); paint.setStrokeWidth(2 * d); g.drawPath(heart, paint); paint.setStyle(Paint.Style.FILL);
        }
    }
}
