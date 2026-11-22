package dev.lakeport.plugins.media;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.PorterDuff;
import android.graphics.PorterDuffXfermode;
import android.util.Base64;
import android.view.View;
import dev.lakeport.runtime.plugin.LakeportPluginCallback;
import dev.lakeport.runtime.plugin.NativeProperties;
import java.io.ByteArrayOutputStream;
import java.util.concurrent.ConcurrentHashMap;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * 2D Canvas Drawing Surface — Android Adapter ({@code dev.lakeport.media.canvas}).
 * Uses {@link Bitmap} + {@link Canvas} with PNG snapshot readback and live {@link View} rendering.
 */
public final class MediaCanvasView extends View {
    private static final ConcurrentHashMap<String, SurfaceState> SURFACES = new ConcurrentHashMap<>();

    private static final class SurfaceState {
        Bitmap bitmap;
        Canvas canvas;
        final Paint fillPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        final Paint strokePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        int width;
        int height;

        SurfaceState(int w, int h) {
            width = w;
            height = h;
            bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
            canvas = new Canvas(bitmap);
            fillPaint.setStyle(Paint.Style.FILL);
            fillPaint.setColor(Color.BLACK);
            strokePaint.setStyle(Paint.Style.STROKE);
            strokePaint.setColor(Color.BLACK);
            strokePaint.setStrokeWidth(1f);
        }
    }

    private String canvasId;

    public MediaCanvasView(Context context, NativeProperties props) {
        super(context);
        update(props);
    }

    public void update(NativeProperties props) {
        if (props == null) return;
        String id = props.getString("canvasId");
        if (id != null && !id.isEmpty()) this.canvasId = id;
        invalidate();
    }

    @Override
    protected void onDraw(Canvas canvas) {
        super.onDraw(canvas);
        if (canvasId == null) return;
        SurfaceState st = SURFACES.get(canvasId);
        if (st != null && st.bitmap != null && !st.bitmap.isRecycled()) {
            canvas.drawBitmap(st.bitmap, 0f, 0f, null);
        }
    }

    private static int parseColorSafe(String hex) {
        try { return Color.parseColor(hex); } catch (Exception e) { return Color.BLACK; }
    }

    public static void invoke(String method, String raw, LakeportPluginCallback cb) {
        try {
            if ("canvas.capabilities.v1".equals(method)) {
                JSONObject out = new JSONObject();
                out.put("available", true);
                out.put("backend", "AndroidCanvas2D");
                out.put("snapshotPng", true);
                out.put("maxDimension", 4096);
                cb.resolve(out.toString());
                return;
            }
            JSONObject p = new JSONObject(raw);
            String cid = p.optString("canvasId", "");
            if (cid.isEmpty()) { cb.reject(3, "canvasId required"); return; }

            if ("canvas.draw.v1".equals(method)) {
                int w = p.optInt("width", 0);
                int h = p.optInt("height", 0);
                if (w < 1 || w > 4096 || h < 1 || h > 4096) {
                    cb.reject(3, "invalid canvas dimensions"); return;
                }
                SurfaceState st = SURFACES.get(cid);
                if (st == null || st.width != w || st.height != h) {
                    st = new SurfaceState(w, h);
                    SURFACES.put(cid, st);
                }
                JSONArray ops = p.optJSONArray("ops");
                if (ops != null) {
                    Paint clearPaint = new Paint();
                    clearPaint.setXfermode(new PorterDuffXfermode(PorterDuff.Mode.CLEAR));
                    for (int i = 0; i < ops.length(); i++) {
                        JSONObject op = ops.getJSONObject(i);
                        String kind = op.optString("op", "");
                        switch (kind) {
                            case "clearRect": {
                                float x = (float) op.optDouble("x", 0), y = (float) op.optDouble("y", 0);
                                float rw = (float) op.optDouble("w", 0), rh = (float) op.optDouble("h", 0);
                                st.canvas.drawRect(x, y, x + rw, y + rh, clearPaint);
                                break;
                            }
                            case "fillRect": {
                                float x = (float) op.optDouble("x", 0), y = (float) op.optDouble("y", 0);
                                float rw = (float) op.optDouble("w", 0), rh = (float) op.optDouble("h", 0);
                                st.canvas.drawRect(x, y, x + rw, y + rh, st.fillPaint);
                                break;
                            }
                            case "strokeRect": {
                                float x = (float) op.optDouble("x", 0), y = (float) op.optDouble("y", 0);
                                float rw = (float) op.optDouble("w", 0), rh = (float) op.optDouble("h", 0);
                                st.canvas.drawRect(x, y, x + rw, y + rh, st.strokePaint);
                                break;
                            }
                            case "fillCircle":
                                st.canvas.drawCircle((float) op.optDouble("cx", 0), (float) op.optDouble("cy", 0),
                                    (float) op.optDouble("r", 0), st.fillPaint);
                                break;
                            case "strokeCircle":
                                st.canvas.drawCircle((float) op.optDouble("cx", 0), (float) op.optDouble("cy", 0),
                                    (float) op.optDouble("r", 0), st.strokePaint);
                                break;
                            case "line":
                                st.canvas.drawLine((float) op.optDouble("x1", 0), (float) op.optDouble("y1", 0),
                                    (float) op.optDouble("x2", 0), (float) op.optDouble("y2", 0), st.strokePaint);
                                break;
                            case "fillText":
                                st.fillPaint.setTextSize((float) op.optDouble("fontSize", 14.0));
                                st.canvas.drawText(op.optString("text", ""), (float) op.optDouble("x", 0),
                                    (float) op.optDouble("y", 0), st.fillPaint);
                                break;
                            case "setFillColor":
                                st.fillPaint.setColor(parseColorSafe(op.optString("color", "#000000")));
                                break;
                            case "setStrokeColor":
                                st.strokePaint.setColor(parseColorSafe(op.optString("color", "#000000")));
                                break;
                            case "setLineWidth":
                                st.strokePaint.setStrokeWidth((float) op.optDouble("width", 1.0));
                                break;
                            case "setAlpha": {
                                int a = Math.max(0, Math.min(255, (int) Math.round(op.optDouble("alpha", 1.0) * 255.0)));
                                st.fillPaint.setAlpha(a);
                                st.strokePaint.setAlpha(a);
                                break;
                            }
                            case "save": st.canvas.save(); break;
                            case "restore": st.canvas.restore(); break;
                            case "translate":
                                st.canvas.translate((float) op.optDouble("dx", 0), (float) op.optDouble("dy", 0));
                                break;
                            case "scale":
                                st.canvas.scale((float) op.optDouble("sx", 1), (float) op.optDouble("sy", 1));
                                break;
                            case "rotate":
                                st.canvas.rotate((float) Math.toDegrees(op.optDouble("radians", 0)));
                                break;
                        }
                    }
                }
                cb.resolve("1");
                return;
            }
            if ("canvas.clear.v1".equals(method)) {
                SurfaceState st = SURFACES.get(cid);
                if (st != null) st.bitmap.eraseColor(Color.TRANSPARENT);
                cb.resolve("1");
                return;
            }
            if ("canvas.snapshot.v1".equals(method)) {
                SurfaceState st = SURFACES.get(cid);
                if (st == null) { cb.reject(4, "unknown canvasId"); return; }
                ByteArrayOutputStream baos = new ByteArrayOutputStream();
                st.bitmap.compress(Bitmap.CompressFormat.PNG, 100, baos);
                JSONObject out = new JSONObject();
                out.put("mime", "image/png");
                out.put("width", st.width);
                out.put("height", st.height);
                out.put("dataBase64", Base64.encodeToString(baos.toByteArray(), Base64.NO_WRAP));
                cb.resolve(out.toString());
                return;
            }
            cb.reject(1, "unknown canvas method: " + method);
        } catch (Exception e) {
            cb.reject(6, String.valueOf(e.getMessage()));
        }
    }
}
