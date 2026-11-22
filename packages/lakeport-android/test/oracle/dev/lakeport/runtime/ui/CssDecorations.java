package dev.lakeport.runtime.ui;

import android.graphics.Bitmap;
import android.graphics.BitmapShader;
import android.graphics.Canvas;
import android.graphics.ColorFilter;
import android.graphics.DashPathEffect;
import android.graphics.LinearGradient;
import android.graphics.Matrix;
import android.graphics.Outline;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.graphics.RadialGradient;
import android.graphics.Rect;
import android.graphics.RectF;
import android.graphics.Shader;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;

import dev.lakeport.runtime.css.ComputedStyle;
import dev.lakeport.runtime.css.CssGradient;
import dev.lakeport.runtime.css.CssLength;

/**
 * CSS background/border/outline painting. {@link #create} returns a platform {@link GradientDrawable} when the
 * computed decoration is exactly expressible by it (solid colour or a 0/90/180/270deg gradient with evenly
 * spaced stops, one uniform solid/dashed/dotted border, circular absolute corner radii, no outline) and otherwise a
 * {@link CssBoxDrawable}: per-side border widths and colours, arbitrary gradient angles / stop positions / radial
 * gradients (circle & ellipse with custom centers), percentage and elliptical radii (CSS Backgrounds 3 radius
 * clamping), non-layout-affecting CSS {@code outline} + {@code outline-offset}, and a matching outline for
 * elevation shadows.
 */
public final class CssDecorations {
    private CssDecorations() {}

    public static boolean paints(ComputedStyle s) {
        return (s.backgroundColor >>> 24) != 0 || s.backgroundImage != null || s.hasBorder() || s.hasOutline();
    }

    static boolean circularAbsoluteRadii(ComputedStyle s) {
        for (int i = 0; i < 8; i += 2) {
            CssLength x = s.radii[i], y = s.radii[i + 1];
            if (!x.isAbsolute() || !y.isAbsolute() || x.px != y.px) return false;
        }
        return true;
    }

    static GradientDrawable.Orientation orientation(float deg) {
        int a = Math.round(((deg % 360) + 360) % 360);
        switch (a) {
            case 0: return GradientDrawable.Orientation.BOTTOM_TOP;
            case 90: return GradientDrawable.Orientation.LEFT_RIGHT;
            case 180: return GradientDrawable.Orientation.TOP_BOTTOM;
            case 270: return GradientDrawable.Orientation.RIGHT_LEFT;
            default: return null;
        }
    }

    /** True when {@link GradientDrawable} renders this decoration exactly. */
    public static boolean platformExpressible(ComputedStyle s) {
        if (s.hasOutline() || !s.uniformBorder() || !circularAbsoluteRadii(s)) return false;
        CssGradient g = s.backgroundImage;
        if (g == null) return true;
        if (g.type != CssGradient.LINEAR || (g.cornerX != 0 && g.cornerY != 0)) return false;
        if (orientation(g.angleFor(1, 1)) == null) return false;
        if ((s.backgroundColor >>> 24) != 0) return false; // colour under a gradient needs two layers
        for (CssLength p : g.positions) if (p != null) return false;
        return true;
    }

    public static Drawable create(ComputedStyle s, float density) {
        return create(s, density, null);
    }

    public static Drawable create(ComputedStyle s, float density, Bitmap coverBitmap) {
        if (coverBitmap == null && !paints(s)) return null;
        if (coverBitmap == null && platformExpressible(s)) return gradientDrawable(s, density);
        return new CssBoxDrawable(s, density, coverBitmap);
    }

    static GradientDrawable gradientDrawable(ComputedStyle s, float d) {
        GradientDrawable g = new GradientDrawable();
        g.setShape(GradientDrawable.RECTANGLE);
        CssGradient img = s.backgroundImage;
        if (img != null) {
            g.setOrientation(orientation(img.angleFor(1, 1)));
            g.setColors(img.argb());
        } else {
            g.setColor(s.backgroundColor);
        }
        float[] r = new float[8];
        for (int i = 0; i < 8; i++) r[i] = s.radii[i].px * d;
        g.setCornerRadii(r);
        if (s.hasBorder()) {
            int w = Math.max(1, Math.round(s.borderTop * d));
            if (s.borderTopStyle == ComputedStyle.BS_DASHED) g.setStroke(w, s.borderTopColor, 3 * w, 3 * w);
            else if (s.borderTopStyle == ComputedStyle.BS_DOTTED) g.setStroke(w, s.borderTopColor, w, w);
            else g.setStroke(w, s.borderTopColor);
        }
        return g;
    }

    /** Custom CSS box painter (see class comment). */
    public static final class CssBoxDrawable extends Drawable {
        private final ComputedStyle s;
        private final float d;
        private final BitmapShader imgShader;
        private final int imgW, imgH;
        private final Matrix imgMatrix = new Matrix();
        private final Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG), stroke = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Path outer = new Path(), inner = new Path(), ring = new Path();
        private final RectF box = new RectF(), in = new RectF();
        private float[] radii = new float[8];
        private int alpha = 255;

        CssBoxDrawable(ComputedStyle s, float density) {
            this(s, density, null);
        }

        CssBoxDrawable(ComputedStyle s, float density, Bitmap coverBitmap) {
            this.s = s;
            this.d = density;
            if (coverBitmap != null && coverBitmap.getWidth() > 0 && coverBitmap.getHeight() > 0) {
                this.imgShader = new BitmapShader(coverBitmap, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP);
                this.imgW = coverBitmap.getWidth();
                this.imgH = coverBitmap.getHeight();
            } else {
                this.imgShader = null;
                this.imgW = 0;
                this.imgH = 0;
            }
        }

        /** Used corner radii in px with the CSS overlap scaling (Backgrounds 3 §5.5). */
        static float[] usedRadii(ComputedStyle s, float w, float h, float d) {
            float[] r = new float[8];
            for (int i = 0; i < 8; i++) {
                float basis = (i % 2 == 0) ? w / d : h / d;
                r[i] = Math.max(0, s.radii[i].resolveOrZero(basis)) * d;
            }
            float f = 1f;
            float top = r[0] + r[2], bottom = r[6] + r[4], left = r[1] + r[7], right = r[3] + r[5];
            if (top > w) f = Math.min(f, w / top);
            if (bottom > w) f = Math.min(f, w / bottom);
            if (left > h) f = Math.min(f, h / left);
            if (right > h) f = Math.min(f, h / right);
            if (f < 1f) for (int i = 0; i < 8; i++) r[i] *= f;
            return r;
        }

        @Override
        public void draw(Canvas c) {
            Rect b = getBounds();
            float w = b.width(), h = b.height();
            if (w <= 0 || h <= 0) return;
            box.set(b);
            radii = usedRadii(s, w, h, d);
            outer.reset();
            outer.addRoundRect(box, radii, Path.Direction.CW);
            float bt = s.borderTop * d, br = s.borderRight * d, bb = s.borderBottom * d, bl = s.borderLeft * d;
            // Background (painted to the border box, like background-clip: border-box).
            if ((s.backgroundColor >>> 24) != 0) {
                fill.setShader(null);
                fill.setStyle(Paint.Style.FILL);
                fill.setColor(s.backgroundColor);
                fill.setAlpha(mul(s.backgroundColor >>> 24));
                c.drawPath(outer, fill);
            }
            CssGradient g = s.backgroundImage;
            if (g != null) {
                fill.setColor(0xff000000);
                fill.setAlpha(alpha);
                fill.setShader(shader(g, box, d));
                c.drawPath(outer, fill);
                fill.setShader(null);
            }
            if (imgShader != null && imgW > 0 && imgH > 0) {
                float scale = Math.max(w / (float) imgW, h / (float) imgH);
                float ox = b.left + (w - imgW * scale) * 0.5f;
                float oy = b.top + (h - imgH * scale) * 0.5f;
                imgMatrix.reset();
                imgMatrix.postScale(scale, scale);
                imgMatrix.postTranslate(ox, oy);
                imgShader.setLocalMatrix(imgMatrix);
                fill.setStyle(Paint.Style.FILL);
                fill.setColor(0xff000000);
                fill.setAlpha(alpha);
                fill.setFilterBitmap(true);
                fill.setShader(imgShader);
                c.drawPath(outer, fill);
                fill.setShader(null);
            }
            if (bt > 0 || br > 0 || bb > 0 || bl > 0) {
                drawBorder(c, bt, br, bb, bl);
            }
            if (s.hasOutline()) {
                drawOutline(c);
            }
        }

        private void drawBorder(Canvas c, float bt, float br, float bb, float bl) {
            in.set(box.left + bl, box.top + bt, box.right - br, box.bottom - bb);
            float[] ir = {Math.max(0, radii[0] - bl), Math.max(0, radii[1] - bt), Math.max(0, radii[2] - br), Math.max(0, radii[3] - bt),
                    Math.max(0, radii[4] - br), Math.max(0, radii[5] - bb), Math.max(0, radii[6] - bl), Math.max(0, radii[7] - bb)};
            inner.reset();
            if (in.width() > 0 && in.height() > 0) inner.addRoundRect(in, ir, Path.Direction.CW);
            boolean uniform = s.uniformBorder();
            if (uniform && s.borderTopStyle != ComputedStyle.BS_SOLID) {
                float sw = bt;
                stroke.setStyle(Paint.Style.STROKE);
                stroke.setStrokeWidth(sw);
                stroke.setColor(s.borderTopColor);
                stroke.setAlpha(mul(s.borderTopColor >>> 24));
                float on = s.borderTopStyle == ComputedStyle.BS_DOTTED ? sw : 3 * sw;
                stroke.setPathEffect(new DashPathEffect(new float[] {on, on}, 0));
                RectF mid = new RectF(box.left + sw / 2, box.top + sw / 2, box.right - sw / 2, box.bottom - sw / 2);
                float[] mr = new float[8];
                for (int i = 0; i < 8; i++) mr[i] = Math.max(0, radii[i] - sw / 2);
                Path p = new Path();
                p.addRoundRect(mid, mr, Path.Direction.CW);
                c.drawPath(p, stroke);
                stroke.setPathEffect(null);
                return;
            }
            ring.reset();
            ring.setFillType(Path.FillType.EVEN_ODD);
            ring.addPath(outer);
            ring.addPath(inner);
            if (uniform || sameColors()) {
                fill.setShader(null);
                fill.setStyle(Paint.Style.FILL);
                fill.setColor(s.borderTopColor);
                fill.setAlpha(mul(s.borderTopColor >>> 24));
                c.drawPath(ring, fill);
                return;
            }
            int save = c.save();
            c.clipPath(ring);
            side(c, s.borderTopColor, s.borderTop, box.left, box.top, box.right, box.top, in.right, in.top, in.left, in.top);
            side(c, s.borderRightColor, s.borderRight, box.right, box.top, box.right, box.bottom, in.right, in.bottom, in.right, in.top);
            side(c, s.borderBottomColor, s.borderBottom, box.right, box.bottom, box.left, box.bottom, in.left, in.bottom, in.right, in.bottom);
            side(c, s.borderLeftColor, s.borderLeft, box.left, box.bottom, box.left, box.top, in.left, in.top, in.left, in.bottom);
            c.restoreToCount(save);
        }

        private void drawOutline(Canvas c) {
            float ow = s.outlineWidth * d;
            if (ow <= 0 || (s.outlineColor >>> 24) == 0) return;
            float expand = s.outlineOffset * d + ow * 0.5f;
            RectF obox = new RectF(box.left - expand, box.top - expand, box.right + expand, box.bottom + expand);
            if (obox.width() <= 0 || obox.height() <= 0) return;
            float[] or = new float[8];
            for (int i = 0; i < 8; i++) or[i] = radii[i] > 0 ? Math.max(0, radii[i] + expand) : 0;
            stroke.setStyle(Paint.Style.STROKE);
            stroke.setStrokeWidth(ow);
            stroke.setColor(s.outlineColor);
            stroke.setAlpha(mul(s.outlineColor >>> 24));
            if (s.outlineStyle == ComputedStyle.BS_DASHED || s.outlineStyle == ComputedStyle.BS_DOTTED) {
                float on = s.outlineStyle == ComputedStyle.BS_DOTTED ? ow : 3 * ow;
                stroke.setPathEffect(new DashPathEffect(new float[] {on, on}, 0));
            } else {
                stroke.setPathEffect(null);
            }
            Path p = new Path();
            p.addRoundRect(obox, or, Path.Direction.CW);
            c.drawPath(p, stroke);
            stroke.setPathEffect(null);
        }

        private boolean sameColors() {
            return s.borderTopColor == s.borderRightColor && s.borderTopColor == s.borderBottomColor && s.borderTopColor == s.borderLeftColor
                    && s.borderTopStyle == s.borderRightStyle && s.borderTopStyle == s.borderBottomStyle && s.borderTopStyle == s.borderLeftStyle;
        }

        private void side(Canvas c, int color, float width, float x0, float y0, float x1, float y1, float x2, float y2, float x3, float y3) {
            if (width <= 0 || (color >>> 24) == 0) return;
            Path p = new Path();
            p.moveTo(x0, y0);
            p.lineTo(x1, y1);
            p.lineTo(x2, y2);
            p.lineTo(x3, y3);
            p.close();
            fill.setShader(null);
            fill.setStyle(Paint.Style.FILL);
            fill.setColor(color);
            fill.setAlpha(mul(color >>> 24));
            c.drawPath(p, fill);
        }

        private int mul(int a) { return a * alpha / 255; }

        /** CSS gradient line for the box (px); stop positions are CSS px, so the line length is converted back to dp. */
        static Shader shader(CssGradient g, RectF box, float density) {
            float w = box.width(), h = box.height();
            float wd = w / density, hd = h / density;
            if (g.type == CssGradient.RADIAL) {
                float[] e = g.radialShape(wd, hd); // dp, box-relative (CSS Images 3 §3.2.2 ending shape)
                float cx = box.left + e[0] * density, cy = box.top + e[1] * density;
                float rx = Math.max(1f, e[2] * density), ry = Math.max(1f, e[3] * density);
                CssGradient.Stops st = g.resolveStops(rx / density);
                RadialGradient rg = new RadialGradient(cx, cy, rx, st.colors, st.positions, Shader.TileMode.CLAMP);
                if (Math.abs(ry - rx) > 0.01f) {
                    Matrix m = new Matrix();
                    m.setScale(1f, ry / rx, cx, cy);
                    rg.setLocalMatrix(m);
                }
                return rg;
            }
            float[] l = g.linearLine(wd, hd); // dp, box-relative (CSS Images 3 §3.1.1 gradient line)
            CssGradient.Stops st = g.resolveStops(l[4]);
            return new LinearGradient(box.left + l[0] * density, box.top + l[1] * density, box.left + l[2] * density,
                    box.top + l[3] * density, st.colors, st.positions, Shader.TileMode.CLAMP);
        }

        @Override
        public void getOutline(Outline o) {
            Rect b = getBounds();
            float[] r = usedRadii(s, b.width(), b.height(), d);
            boolean same = true;
            for (float x : r) same &= x == r[0];
            if (same) {
                o.setRoundRect(b, r[0]);
            } else {
                Path p = new Path();
                p.addRoundRect(new RectF(b), r, Path.Direction.CW);
                setPathOutline(o, p);
            }
            o.setAlpha((s.backgroundColor >>> 24) / 255f);
        }

        @SuppressWarnings("deprecation") // setConvexPath is the API 21-29 form of setPath
        static void setPathOutline(Outline o, Path p) {
            if (Build.VERSION.SDK_INT >= 30) o.setPath(p);
            else o.setConvexPath(p);
        }

        @Override
        public void setAlpha(int a) {
            alpha = a;
            invalidateSelf();
        }

        @Override
        public int getAlpha() { return alpha; }

        @Override
        public void setColorFilter(ColorFilter cf) {
            fill.setColorFilter(cf);
            stroke.setColorFilter(cf);
            invalidateSelf();
        }

        @Override
        @SuppressWarnings("deprecation")
        public int getOpacity() { return PixelFormat.TRANSLUCENT; }
    }
}
