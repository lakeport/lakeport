package dev.lakeport.runtime.ui;

import android.graphics.Canvas;
import android.graphics.ColorFilter;
import android.graphics.LinearGradient;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.graphics.RadialGradient;
import android.graphics.Rect;
import android.graphics.RectF;
import android.graphics.Shader;
import android.graphics.drawable.Drawable;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Paints an {@code lp-svg} container's {@link SvgModel.Drawing} on {@link Canvas}, supporting all SVG shapes
 * ({@code path} incl. cubic arcs, {@code circle}, {@code ellipse}, {@code rect}, {@code line}, {@code polyline},
 * {@code polygon}), nested {@code <g>} transforms &amp; opacities, {@code fill-rule} / {@code clip-rule},
 * {@code <clipPath>} ({@code canvas.clipPath}), and {@code <linearGradient>} / {@code <radialGradient>} shaders.
 */
final class SvgDrawable extends Drawable {
    private SvgModel.Drawing drawing;
    private final List<Path> paths = new ArrayList<Path>();
    private final List<RectF> shapeBounds = new ArrayList<RectF>();
    private final List<Matrix> shapeMatrices = new ArrayList<Matrix>();
    private final Map<String, Path> userSpaceClips = new HashMap<String, Path>();
    private float density = 1f, contentL, contentT, contentW, contentH;
    private boolean visible = true;
    private int alpha = 255;
    private ColorFilter filter;
    private final Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint stroke = new Paint(Paint.ANTI_ALIAS_FLAG);

    SvgDrawable() {
        fill.setStyle(Paint.Style.FILL);
        stroke.setStyle(Paint.Style.STROKE);
    }

    /** Content box (dp, relative to the view's border box) and the drawing; rebuilds paths when the drawing changed. */
    void set(SvgModel.Drawing d, float density, float l, float t, float w, float h, boolean visible) {
        boolean changed = d != drawing;
        this.drawing = d;
        this.density = density;
        this.contentL = l;
        this.contentT = t;
        this.contentW = w;
        this.contentH = h;
        this.visible = visible;
        if (changed) rebuild();
        invalidateSelf();
    }

    private static Path buildGeometryPath(SvgModel.Shape s, int rule) {
        Path p = new Path();
        p.setFillType(rule == SvgModel.RULE_EVENODD ? Path.FillType.EVEN_ODD : Path.FillType.WINDING);
        switch (s.kind) {
            case SvgModel.SHAPE_CIRCLE:
                p.addCircle(s.cx, s.cy, s.r, Path.Direction.CW);
                break;
            case SvgModel.SHAPE_ELLIPSE:
                p.addOval(new RectF(s.cx - s.rx, s.cy - s.ry, s.cx + s.rx, s.cy + s.ry), Path.Direction.CW);
                break;
            case SvgModel.SHAPE_RECT:
                if (s.rx > 0f || s.ry > 0f) {
                    p.addRoundRect(new RectF(s.x, s.y, s.x + s.w, s.y + s.h), s.rx, s.ry, Path.Direction.CW);
                } else {
                    p.addRect(s.x, s.y, s.x + s.w, s.y + s.h, Path.Direction.CW);
                }
                break;
            case SvgModel.SHAPE_LINE:
                p.moveTo(s.x, s.y);
                p.lineTo(s.w, s.h);
                break;
            case SvgModel.SHAPE_POLYLINE:
            case SvgModel.SHAPE_POLYGON: {
                float[] pts = s.points;
                if (pts != null && pts.length >= 2) {
                    p.moveTo(pts[0], pts[1]);
                    for (int i = 2; i + 1 < pts.length; i += 2) {
                        p.lineTo(pts[i], pts[i + 1]);
                    }
                    if (s.kind == SvgModel.SHAPE_POLYGON) {
                        p.close();
                    }
                }
                break;
            }
            default: {
                if (s.path != null) {
                    float[] c = s.path.coords;
                    int k = 0;
                    for (byte op : s.path.ops) {
                        switch (op) {
                            case SvgPathParser.MOVE: p.moveTo(c[k], c[k + 1]); k += 2; break;
                            case SvgPathParser.LINE: p.lineTo(c[k], c[k + 1]); k += 2; break;
                            case SvgPathParser.QUAD: p.quadTo(c[k], c[k + 1], c[k + 2], c[k + 3]); k += 4; break;
                            case SvgPathParser.CUBIC:
                                p.cubicTo(c[k], c[k + 1], c[k + 2], c[k + 3], c[k + 4], c[k + 5]);
                                k += 6;
                                break;
                            default: p.close(); break;
                        }
                    }
                }
                break;
            }
        }
        return p;
    }

    private static Matrix toMatrix(float[] m) {
        if (m == null) return null;
        Matrix mat = new Matrix();
        mat.setValues(new float[] {
            m[0], m[2], m[4],
            m[1], m[3], m[5],
            0f, 0f, 1f
        });
        return mat;
    }

    @SuppressWarnings("deprecation")
    private static RectF computeTightBounds(SvgModel.Shape s, Path p) {
        if (s.kind == SvgModel.SHAPE_LINE) {
            return new RectF(Math.min(s.x, s.w), Math.min(s.y, s.h),
                    Math.max(s.x, s.w), Math.max(s.y, s.h));
        }
        RectF r = new RectF();
        p.computeBounds(r, true);
        return r;
    }

    private void rebuild() {
        paths.clear();
        shapeBounds.clear();
        shapeMatrices.clear();
        userSpaceClips.clear();
        if (drawing == null) return;
        for (SvgModel.Shape s : drawing.shapes) {
            Path p = buildGeometryPath(s, s.fillRule);
            paths.add(p);
            shapeBounds.add(computeTightBounds(s, p));
            shapeMatrices.add(toMatrix(s.transform));
        }
        for (Map.Entry<String, SvgModel.ClipDef> e : drawing.clipPaths.entrySet()) {
            SvgModel.ClipDef cd = e.getValue();
            if (cd.units == SvgModel.UNITS_USER_SPACE) {
                userSpaceClips.put(e.getKey(), buildClipPath(cd, null));
            }
        }
    }

    private static Path buildClipPath(SvgModel.ClipDef cd, RectF bbox) {
        Path combined = new Path();
        for (SvgModel.Shape cs : cd.shapes) {
            Path sp = buildGeometryPath(cs, cs.clipRule);
            if (cs.transform != null) {
                Matrix sm = toMatrix(cs.transform);
                if (sm != null) sp.transform(sm);
            }
            combined.op(sp, Path.Op.UNION);
        }
        if (cd.transform != null) {
            Matrix cm = toMatrix(cd.transform);
            if (cm != null) combined.transform(cm);
        }
        if (cd.units == SvgModel.UNITS_OBJECT_BBOX && bbox != null) {
            Matrix bm = new Matrix();
            bm.setScale(bbox.width(), bbox.height());
            bm.postTranslate(bbox.left, bbox.top);
            combined.transform(bm);
        }
        return combined;
    }

    private Shader buildShader(String gradId, RectF bbox) {
        if (gradId == null || drawing == null) return null;
        SvgModel.LinearGrad lg = drawing.linearGradients.get(gradId);
        if (lg != null) {
            if (lg.stops.isEmpty()) return null;
            int n = Math.max(2, lg.stops.size());
            int[] colors = new int[n];
            float[] pos = new float[n];
            if (lg.stops.size() == 1) {
                colors[0] = colors[1] = lg.stops.get(0).argb;
                pos[0] = 0f;
                pos[1] = 1f;
            } else {
                for (int i = 0; i < n; i++) {
                    colors[i] = lg.stops.get(i).argb;
                    pos[i] = lg.stops.get(i).offset;
                }
            }
            float x1 = lg.x1, y1 = lg.y1, x2 = lg.x2, y2 = lg.y2;
            if (x1 == x2 && y1 == y2) {
                x2 = x1 + 1e-4f;
            }
            LinearGradient shader = new LinearGradient(x1, y1, x2, y2, colors, pos, Shader.TileMode.CLAMP);
            Matrix local = buildGradientLocalMatrix(lg.units, lg.transform, bbox);
            if (local != null) shader.setLocalMatrix(local);
            return shader;
        }
        SvgModel.RadialGrad rg = drawing.radialGradients.get(gradId);
        if (rg != null) {
            if (rg.stops.isEmpty()) return null;
            int n = Math.max(2, rg.stops.size());
            int[] colors = new int[n];
            float[] pos = new float[n];
            if (rg.stops.size() == 1) {
                colors[0] = colors[1] = rg.stops.get(0).argb;
                pos[0] = 0f;
                pos[1] = 1f;
            } else {
                for (int i = 0; i < n; i++) {
                    colors[i] = rg.stops.get(i).argb;
                    pos[i] = rg.stops.get(i).offset;
                }
            }
            float radius = Math.max(1e-4f, rg.r);
            RadialGradient shader = new RadialGradient(rg.cx, rg.cy, radius, colors, pos, Shader.TileMode.CLAMP);
            Matrix local = buildGradientLocalMatrix(rg.units, rg.transform, bbox);
            if (local != null) shader.setLocalMatrix(local);
            return shader;
        }
        return null;
    }

    private static Matrix buildGradientLocalMatrix(int units, float[] gradTransform, RectF bbox) {
        Matrix m = null;
        if (gradTransform != null) {
            m = toMatrix(gradTransform);
        }
        if (units == SvgModel.UNITS_OBJECT_BBOX && bbox != null) {
            Matrix bboxMat = new Matrix();
            float bw = Math.max(1e-4f, bbox.width());
            float bh = Math.max(1e-4f, bbox.height());
            bboxMat.setScale(bw, bh);
            bboxMat.postTranslate(bbox.left, bbox.top);
            if (m == null) {
                m = bboxMat;
            } else {
                m.postConcat(bboxMat);
            }
        }
        return m;
    }

    private static Paint.Cap toPaintCap(int cap) {
        switch (cap) {
            case SvgModel.CAP_ROUND: return Paint.Cap.ROUND;
            case SvgModel.CAP_SQUARE: return Paint.Cap.SQUARE;
            default: return Paint.Cap.BUTT;
        }
    }

    private static Paint.Join toPaintJoin(int join) {
        switch (join) {
            case SvgModel.JOIN_ROUND: return Paint.Join.ROUND;
            case SvgModel.JOIN_BEVEL: return Paint.Join.BEVEL;
            default: return Paint.Join.MITER;
        }
    }

    @Override
    public void draw(Canvas canvas) {
        if (drawing == null || !visible || contentW <= 0 || contentH <= 0) return;
        Rect b = getBounds();
        float[] m = SvgModel.meet(drawing.viewBox, contentW, contentH);
        int rootSave = canvas.save();
        canvas.translate(b.left + (contentL + m[1]) * density, b.top + (contentT + m[2]) * density);
        canvas.scale(m[0] * density, m[0] * density);
        for (int i = 0; i < paths.size(); i++) {
            SvgModel.Shape s = drawing.shapes.get(i);
            Path p = paths.get(i);
            RectF bbox = shapeBounds.get(i);
            Matrix sm = shapeMatrices.get(i);

            boolean needsSave = sm != null || !s.clipPathIds.isEmpty();
            int shapeSave = needsSave ? canvas.save() : -1;
            if (sm != null) {
                canvas.concat(sm);
            }
            if (!s.clipPathIds.isEmpty()) {
                boolean skip = false;
                for (String cpId : s.clipPathIds) {
                    SvgModel.ClipDef cd = drawing.clipPaths.get(cpId);
                    if (cd == null) {
                        skip = true;
                        break;
                    }
                    Path cp = cd.units == SvgModel.UNITS_USER_SPACE
                            ? userSpaceClips.get(cpId)
                            : buildClipPath(cd, bbox);
                    if (cp != null) {
                        canvas.clipPath(cp);
                    }
                }
                if (skip) {
                    canvas.restoreToCount(shapeSave);
                    continue;
                }
            }

            if (s.filled()) {
                fill.setColorFilter(filter);
                if (s.fill == SvgModel.PAINT_URL) {
                    Shader sh = buildShader(s.fillUrlId, bbox);
                    if (sh != null) {
                        fill.setColor(0xffffffff);
                        fill.setShader(sh);
                        int a = Math.max(0, Math.min(255, Math.round(s.opacity * s.fillOpacity * alpha)));
                        fill.setAlpha(a);
                        canvas.drawPath(p, fill);
                        fill.setShader(null);
                    } else if (s.fillFallback != SvgModel.PAINT_NONE && ((s.fillFallback >>> 24) & 0xffL) != 0) {
                        fill.setShader(null);
                        fill.setColor((int) s.fillFallback);
                        int baseA = (int) ((s.fillFallback >>> 24) & 0xffL);
                        int a = Math.max(0, Math.min(255, Math.round(baseA * s.opacity * s.fillOpacity * alpha / 255f)));
                        fill.setAlpha(a);
                        canvas.drawPath(p, fill);
                    }
                } else {
                    fill.setShader(null);
                    fill.setColor((int) s.fill);
                    int baseA = (int) ((s.fill >>> 24) & 0xffL);
                    int a = Math.max(0, Math.min(255, Math.round(baseA * s.opacity * s.fillOpacity * alpha / 255f)));
                    fill.setAlpha(a);
                    canvas.drawPath(p, fill);
                }
            }
            if (s.stroked()) {
                stroke.setColorFilter(filter);
                stroke.setStrokeWidth(s.strokeWidth);
                stroke.setStrokeCap(toPaintCap(s.strokeLinecap));
                stroke.setStrokeJoin(toPaintJoin(s.strokeLinejoin));
                stroke.setStrokeMiter(s.strokeMiterlimit >= 1f && Float.isFinite(s.strokeMiterlimit) ? s.strokeMiterlimit : 4f);
                if (s.stroke == SvgModel.PAINT_URL) {
                    Shader sh = buildShader(s.strokeUrlId, bbox);
                    if (sh != null) {
                        stroke.setColor(0xffffffff);
                        stroke.setShader(sh);
                        int a = Math.max(0, Math.min(255, Math.round(s.opacity * s.strokeOpacity * alpha)));
                        stroke.setAlpha(a);
                        canvas.drawPath(p, stroke);
                        stroke.setShader(null);
                    } else if (s.strokeFallback != SvgModel.PAINT_NONE && ((s.strokeFallback >>> 24) & 0xffL) != 0) {
                        stroke.setShader(null);
                        stroke.setColor((int) s.strokeFallback);
                        int baseA = (int) ((s.strokeFallback >>> 24) & 0xffL);
                        int a = Math.max(0, Math.min(255, Math.round(baseA * s.opacity * s.strokeOpacity * alpha / 255f)));
                        stroke.setAlpha(a);
                        canvas.drawPath(p, stroke);
                    }
                } else {
                    stroke.setShader(null);
                    stroke.setColor((int) s.stroke);
                    int baseA = (int) ((s.stroke >>> 24) & 0xffL);
                    int a = Math.max(0, Math.min(255, Math.round(baseA * s.opacity * s.strokeOpacity * alpha / 255f)));
                    stroke.setAlpha(a);
                    canvas.drawPath(p, stroke);
                }
            }

            if (needsSave) {
                canvas.restoreToCount(shapeSave);
            }
        }
        canvas.restoreToCount(rootSave);
    }

    @Override
    public void setAlpha(int a) {
        alpha = a;
        invalidateSelf();
    }

    @Override
    public void setColorFilter(ColorFilter cf) {
        filter = cf;
        invalidateSelf();
    }

    @Override
    @SuppressWarnings("deprecation")
    public int getOpacity() { return PixelFormat.TRANSLUCENT; }
}
