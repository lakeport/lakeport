package dev.lakeport.plugins.ai;

import android.content.Context;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.widget.TextView;

import org.json.JSONObject;

import dev.lakeport.runtime.plugin.LakeportNativeViewFactory;
import dev.lakeport.runtime.plugin.LakeportPlugin;
import dev.lakeport.runtime.plugin.LakeportPluginCallback;
import dev.lakeport.runtime.plugin.LakeportPluginErrorCode;
import dev.lakeport.runtime.plugin.LakeportPluginEventSink;
import dev.lakeport.runtime.plugin.LakeportPluginRegistry;

/** Native view plus explicit unavailable capability until an ML Kit GenAI adapter is linked.
 * Installing AICore is not evidence of an executable Gemini Nano API.
 */
public final class OnDeviceAiPlugin implements LakeportPlugin {
    public static final String PLUGIN_ID = "dev.lakeport.on-device-ai";
    public static final String BADGE_VIEW_TYPE = "dev.lakeport.on-device-ai.badge";
    private static final String UNAVAILABLE_REASON =
            "Android on-device AI unavailable: ML Kit GenAI adapter is not linked";

    public OnDeviceAiPlugin() {}

    @Override
    public String pluginId() {
        return PLUGIN_ID;
    }

    @Override
    public void registerViews(LakeportPluginRegistry registry) {
        registry.registerView(BADGE_VIEW_TYPE, new LakeportNativeViewFactory() {
            @Override
            public View createView(Context context, dev.lakeport.runtime.plugin.NativeProperties propsJson) {
                TextView tv = new TextView(context);
                float density = context.getResources().getDisplayMetrics().density;
                int padH = Math.round(10f * density);
                int padV = Math.round(4f * density);
                tv.setPadding(padH, padV, padH, padV);
                tv.setGravity(Gravity.CENTER_VERTICAL);
                tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f);
                tv.setTypeface(Typeface.DEFAULT_BOLD);
                tv.setTextColor(Color.parseColor("#4F46E5"));
                GradientDrawable bg = new GradientDrawable();
                bg.setCornerRadius(11f * density);
                bg.setColor(Color.argb(30, 79, 70, 229));
                bg.setStroke(Math.max(1, Math.round(1f * density)), Color.argb(115, 79, 70, 229));
                tv.setBackground(bg);
                applyBadgeProps(tv, propsJson);
                return tv;
            }

            @Override
            public void updateView(View view, dev.lakeport.runtime.plugin.NativeProperties propsJson) {
                if (view instanceof TextView) {
                    applyBadgeProps((TextView) view, propsJson);
                }
            }
        });
    }

    private static void applyBadgeProps(TextView tv, dev.lakeport.runtime.plugin.NativeProperties propsJson) {
        String label = "Android AICore";
        String status = "unavailable";
        label = propsJson.optString("label", label);
        status = propsJson.optString("status", status);
        tv.setText("✦ " + label + " · " + status);
    }

    private static String escSeg(String s) {
        StringBuilder sb = new StringBuilder(s.length() + 4);
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c == '\\') {
                sb.append("\\\\");
            } else if (c == '|') {
                sb.append("\\p");
            } else {
                sb.append(c);
            }
        }
        sb.append('|');
        return sb.toString();
    }

    private static String packPair(String a, String b) {
        return escSeg(a) + b;
    }

    @Override
    public void invoke(Context context, String method, String payload, LakeportPluginCallback callback) {
        switch (method) {
            case "availability":
                callback.resolve(packPair("0", packPair("unavailable", packPair("0", UNAVAILABLE_REASON))));
                return;
            case "summarize":
            case "rewrite":
                callback.reject(LakeportPluginErrorCode.UNAVAILABLE, UNAVAILABLE_REASON);
                return;
            default:
                callback.reject(LakeportPluginErrorCode.NOT_IMPLEMENTED, "Unknown method '" + method + "' on " + PLUGIN_ID);
        }
    }

    @Override
    public Runnable subscribe(Context context, String event, String payload, LakeportPluginEventSink sink) {
        if ("streamPrompt".equals(event)) {
            sink.error(LakeportPluginErrorCode.UNAVAILABLE, UNAVAILABLE_REASON);
        } else {
            sink.error(LakeportPluginErrorCode.NOT_IMPLEMENTED, "Unknown stream '" + event + "' on " + PLUGIN_ID);
        }
        return () -> {};
    }
}
