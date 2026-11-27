package dev.lakeport.plugins.ai;

import android.content.Context;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.widget.TextView;

import java.util.concurrent.atomic.AtomicBoolean;

import dev.lakeport.runtime.plugin.LakeportNativeViewFactory;
import dev.lakeport.runtime.plugin.LakeportPlugin;
import dev.lakeport.runtime.plugin.LakeportPluginCallback;
import dev.lakeport.runtime.plugin.LakeportPluginErrorCode;
import dev.lakeport.runtime.plugin.LakeportPluginEventSink;
import dev.lakeport.runtime.plugin.LakeportPluginRegistry;
import dev.lakeport.runtime.plugin.NativeProperties;

/**
 * Android on-device AI plugin ({@code dev.lakeport.on-device-ai}) backed by {@link MlKitGenAiAdapter}.
 *
 * <p>Delegates to Google AICore / ML Kit GenAI when explicitly probed ready on Android 14+ (API 34+),
 * and fails closed with typed {@link LakeportPluginErrorCode#UNAVAILABLE} or
 * {@link LakeportPluginErrorCode#UNSUPPORTED_PLATFORM} errors when absent. Never substitutes
 * string/NLP heuristics, fake tokens, or remote calls.
 */
public final class OnDeviceAiPlugin implements LakeportPlugin {
    public static final String PLUGIN_ID = "dev.lakeport.on-device-ai";
    public static final String BADGE_VIEW_TYPE = "dev.lakeport.on-device-ai.badge";
    public static final String BACKEND_WIRE_AICORE = "android-aicore";
    public static final String BACKEND_WIRE_UNAVAILABLE = "unavailable";

    private final MlKitGenAiAdapter.Backend backend;

    public OnDeviceAiPlugin() {
        this(MlKitGenAiAdapter.defaultBackend());
    }

    public OnDeviceAiPlugin(MlKitGenAiAdapter.Backend backend) {
        if (backend == null) {
            throw new NullPointerException("MlKitGenAiAdapter.Backend must not be null");
        }
        this.backend = backend;
    }

    @Override
    public String pluginId() {
        return PLUGIN_ID;
    }

    @Override
    public void registerViews(LakeportPluginRegistry registry) {
        registry.registerView(BADGE_VIEW_TYPE, new LakeportNativeViewFactory() {
            @Override
            public View createView(Context context, NativeProperties propsJson) {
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
            public void updateView(View view, NativeProperties propsJson) {
                if (view instanceof TextView) {
                    applyBadgeProps((TextView) view, propsJson);
                }
            }
        });
    }

    private static void applyBadgeProps(TextView tv, NativeProperties propsJson) {
        String label = propsJson.optString("label", "Android AICore");
        String status = propsJson.optString("status", "unverified");
        tv.setText("✦ " + label + " · " + status);
    }

    static String escSeg(String s) {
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

    static String packPair(String a, String b) {
        return escSeg(a) + b;
    }

    /**
     * Unpack a {@code WirePack.packPair} string into {@code [first, second]}, or {@code null} if
     * {@code raw} contains no unescaped {@code '|'} delimiter or ends with a trailing lone backslash.
     */
    static String[] unpackPairOrNull(String raw) {
        if (raw == null) return null;
        StringBuilder first = new StringBuilder();
        int n = raw.length();
        for (int i = 0; i < n; i++) {
            char c = raw.charAt(i);
            if (c == '\\') {
                if (i + 1 >= n) {
                    return null;
                }
                char next = raw.charAt(i + 1);
                if (next == '\\') {
                    first.append('\\');
                    i++;
                    continue;
                } else if (next == 'p') {
                    first.append('|');
                    i++;
                    continue;
                }
            }
            if (c == '|') {
                return new String[]{first.toString(), raw.substring(i + 1)};
            }
            first.append(c);
        }
        return null;
    }

    private static int parseMaxSentences(String arg) {
        if (arg == null || arg.isEmpty() || arg.length() > 2) return -1;
        for (int i = 0; i < arg.length(); i++) {
            char c = arg.charAt(i);
            if (c < '0' || c > '9') return -1;
        }
        try {
            int count = Integer.parseInt(arg);
            return (count >= 1 && count <= 8) ? count : -1;
        } catch (NumberFormatException e) {
            return -1;
        }
    }

    private static boolean isValidRewriteTone(String tone) {
        return "concise".equals(tone)
                || "friendly".equals(tone)
                || "professional".equals(tone)
                || "proofread".equals(tone);
    }

    @Override
    public void invoke(Context context, String method, String payload, final LakeportPluginCallback callback) {
        if (callback == null) return;
        if (method == null) {
            callback.reject(LakeportPluginErrorCode.INVALID_ARGS, "Plugin method must not be null");
            return;
        }

        switch (method) {
            case "availability": {
                MlKitGenAiAdapter.CapabilityReport cap = backend.probeCapabilities(context);
                if (cap.available) {
                    callback.resolve(
                            packPair(
                                    "1",
                                    packPair(
                                            BACKEND_WIRE_AICORE,
                                            packPair(cap.supportsStreaming ? "1" : "0", cap.modelName))));
                } else {
                    callback.resolve(
                            packPair(
                                    "0",
                                    packPair(
                                            BACKEND_WIRE_UNAVAILABLE,
                                            packPair("0", cap.unavailableReason))));
                }
                return;
            }
            case "summarize": {
                String[] parts = unpackPairOrNull(payload);
                if (parts == null) {
                    callback.reject(LakeportPluginErrorCode.INVALID_ARGS, "Malformed summarize WirePack payload");
                    return;
                }
                int maxSentences = parseMaxSentences(parts[0]);
                if (maxSentences < 1) {
                    callback.reject(LakeportPluginErrorCode.INVALID_ARGS, "maxSentences must be 1...8");
                    return;
                }
                final AtomicBoolean settled = new AtomicBoolean(false);
                backend.summarize(context, maxSentences, parts[1], new MlKitGenAiAdapter.TextCallback() {
                    @Override
                    public void onSuccess(String output) {
                        if (!settled.compareAndSet(false, true)) return;
                        if (output == null) {
                            callback.reject(LakeportPluginErrorCode.RUNTIME_ERROR, "Model returned null summary");
                            return;
                        }
                        callback.resolve(packPair(BACKEND_WIRE_AICORE, output));
                    }

                    @Override
                    public void onError(int errorCode, String message) {
                        if (!settled.compareAndSet(false, true)) return;
                        callback.reject(
                                errorCode,
                                (message == null || message.isEmpty()) ? "Android summarize failed" : message);
                    }
                });
                return;
            }
            case "rewrite": {
                String[] parts = unpackPairOrNull(payload);
                if (parts == null) {
                    callback.reject(LakeportPluginErrorCode.INVALID_ARGS, "Malformed rewrite WirePack payload");
                    return;
                }
                String tone = parts[0];
                if (!isValidRewriteTone(tone)) {
                    callback.reject(LakeportPluginErrorCode.INVALID_ARGS, "Invalid rewrite tone");
                    return;
                }
                final AtomicBoolean settled = new AtomicBoolean(false);
                backend.rewrite(context, tone, parts[1], new MlKitGenAiAdapter.TextCallback() {
                    @Override
                    public void onSuccess(String output) {
                        if (!settled.compareAndSet(false, true)) return;
                        if (output == null) {
                            callback.reject(LakeportPluginErrorCode.RUNTIME_ERROR, "Model returned null rewrite");
                            return;
                        }
                        callback.resolve(packPair(BACKEND_WIRE_AICORE, output));
                    }

                    @Override
                    public void onError(int errorCode, String message) {
                        if (!settled.compareAndSet(false, true)) return;
                        callback.reject(
                                errorCode,
                                (message == null || message.isEmpty()) ? "Android rewrite failed" : message);
                    }
                });
                return;
            }
            default:
                callback.reject(
                        LakeportPluginErrorCode.NOT_IMPLEMENTED,
                        "Unknown method '" + method + "' on " + PLUGIN_ID);
        }
    }

    @Override
    public Runnable subscribe(
            Context context,
            String event,
            String payload,
            final LakeportPluginEventSink sink) {
        if (!"streamPrompt".equals(event)) {
            if (sink != null) {
                sink.error(
                        LakeportPluginErrorCode.NOT_IMPLEMENTED,
                        "Unknown stream '" + event + "' on " + PLUGIN_ID);
            }
            return new Runnable() {
                @Override
                public void run() {}
            };
        }
        if (payload == null) {
            if (sink != null) {
                sink.error(LakeportPluginErrorCode.INVALID_ARGS, "streamPrompt payload must not be null");
            }
            return new Runnable() {
                @Override
                public void run() {}
            };
        }

        final AtomicBoolean closed = new AtomicBoolean(false);
        final String[] previousSnapshot = new String[]{""};
        final MlKitGenAiAdapter.Cancellable[] handleRef =
                new MlKitGenAiAdapter.Cancellable[]{MlKitGenAiAdapter.Cancellable.NOOP};

        MlKitGenAiAdapter.Cancellable handle = backend.streamPrompt(
                context,
                payload,
                new MlKitGenAiAdapter.StreamSink() {
                    @Override
                    public void onChunk(String chunkOrSnapshot, boolean isCumulativeSnapshot) {
                        if (closed.get() || sink == null || chunkOrSnapshot == null) return;
                        String delta;
                        if (isCumulativeSnapshot) {
                            String prev = previousSnapshot[0];
                            if (!chunkOrSnapshot.startsWith(prev)) {
                                if (closed.compareAndSet(false, true)) {
                                    handleRef[0].cancel();
                                    sink.error(
                                            LakeportPluginErrorCode.RUNTIME_ERROR,
                                            "Model revised an already emitted prefix");
                                }
                                return;
                            }
                            delta = chunkOrSnapshot.substring(prev.length());
                            previousSnapshot[0] = chunkOrSnapshot;
                        } else {
                            delta = chunkOrSnapshot;
                        }
                        if (!delta.isEmpty() && !closed.get()) {
                            sink.emit(packPair("0", delta));
                        }
                    }

                    @Override
                    public void onComplete() {
                        if (closed.compareAndSet(false, true) && sink != null) {
                            sink.emit(packPair("1", ""));
                        }
                    }

                    @Override
                    public void onError(int errorCode, String message) {
                        if (closed.compareAndSet(false, true) && sink != null) {
                            sink.error(
                                    errorCode,
                                    (message == null || message.isEmpty())
                                            ? "Android streamPrompt failed"
                                            : message);
                        }
                    }
                });

        if (handle != null) {
            handleRef[0] = handle;
        }
        if (closed.get()) {
            handleRef[0].cancel();
        }

        return new Runnable() {
            @Override
            public void run() {
                if (closed.compareAndSet(false, true)) {
                    handleRef[0].cancel();
                }
            }
        };
    }
}
