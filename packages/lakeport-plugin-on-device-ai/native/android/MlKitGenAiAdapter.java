package dev.lakeport.plugins.ai;

import android.content.Context;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.os.Build;

import java.lang.reflect.InvocationHandler;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;
import java.lang.reflect.Proxy;
import java.util.List;
import java.util.concurrent.Executor;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

import dev.lakeport.runtime.plugin.LakeportPluginErrorCode;

/**
 * Fail-closed Android ML Kit GenAI / Google AICore runtime adapter for {@link OnDeviceAiPlugin}.
 *
 * <p>Design invariants:
 * <ul>
 *   <li>Compiles cleanly against the standard Android SDK ({@code android.jar}, API 24+ DEX) with
 *       zero unverified network Maven downloads.</li>
 *   <li>Probes OS level (Android 14 / API 34+), {@code com.google.android.aicore} package readiness,
 *       linked {@code com.google.mlkit.genai.*} runtime classes, and explicit {@code FeatureStatus}
 *       model availability ({@code AVAILABLE}) before advertising {@code android-aicore}.</li>
 *   <li>Installing {@code com.google.android.aicore} or linking SDK classes without an {@code AVAILABLE}
 *       on-device model NEVER reports {@code available = true} and NEVER triggers implicit background
 *       model downloads.</li>
 *   <li>Never substitutes heuristic text summarization, string rewriting, mock tokens, or remote calls.</li>
 * </ul>
 */
public final class MlKitGenAiAdapter {
    public static final String AICORE_PACKAGE_NAME = "com.google.android.aicore";
    public static final int MIN_AICORE_SDK_INT = 34; // Android 14 (UpsideDownCake)

    public static final String CLASS_FEATURE_STATUS =
            "com.google.mlkit.genai.common.FeatureStatus";
    public static final String CLASS_GENAI_EXCEPTION =
            "com.google.mlkit.genai.common.GenAiException";
    public static final String CLASS_STREAMING_CALLBACK =
            "com.google.mlkit.genai.common.StreamingCallback";
    public static final String CLASS_SUMMARIZATION =
            "com.google.mlkit.genai.summarization.Summarization";
    public static final String CLASS_SUMMARIZER_OPTIONS =
            "com.google.mlkit.genai.summarization.SummarizerOptions";
    public static final String CLASS_SUMMARIZATION_REQUEST =
            "com.google.mlkit.genai.summarization.SummarizationRequest";
    public static final String CLASS_REWRITING =
            "com.google.mlkit.genai.rewriting.Rewriting";
    public static final String CLASS_REWRITER_OPTIONS =
            "com.google.mlkit.genai.rewriting.RewriterOptions";
    public static final String CLASS_REWRITING_REQUEST =
            "com.google.mlkit.genai.rewriting.RewritingRequest";
    public static final String CLASS_PROOFREADING =
            "com.google.mlkit.genai.proofreading.Proofreading";
    public static final String CLASS_PROOFREADER_OPTIONS =
            "com.google.mlkit.genai.proofreading.ProofreaderOptions";
    public static final String CLASS_PROOFREADING_REQUEST =
            "com.google.mlkit.genai.proofreading.ProofreadingRequest";
    public static final String CLASS_GENERATION =
            "com.google.mlkit.genai.prompt.Generation";

    private MlKitGenAiAdapter() {}

    /** Cooperative cancellation handle for in-flight GenAI requests and streams. */
    public interface Cancellable {
        Cancellable NOOP = new Cancellable() {
            @Override
            public void cancel() {}
        };

        void cancel();
    }

    /** Typed unary completion callback for summarize and rewrite requests. */
    public interface TextCallback {
        void onSuccess(String output);

        void onError(int errorCode, String message);
    }

    /** Typed streaming callback for incremental or cumulative snapshot token output. */
    public interface StreamSink {
        void onChunk(String chunkOrSnapshot, boolean isCumulativeSnapshot);

        void onComplete();

        void onError(int errorCode, String message);
    }

    /** Immutable capability probe snapshot returned by {@link Backend#probeCapabilities(Context)}. */
    public static final class CapabilityReport {
        public final boolean available;
        public final boolean supportsStreaming;
        public final String modelName;
        public final int errorCode;
        public final String unavailableReason;

        private CapabilityReport(
                boolean available,
                boolean supportsStreaming,
                String modelName,
                int errorCode,
                String unavailableReason) {
            this.available = available;
            this.supportsStreaming = supportsStreaming;
            this.modelName = modelName != null ? modelName : "";
            this.errorCode = errorCode;
            this.unavailableReason = unavailableReason != null ? unavailableReason : "";
        }

        public static CapabilityReport ready(String modelName, boolean supportsStreaming) {
            if (modelName == null || modelName.trim().isEmpty()) {
                throw new IllegalArgumentException("modelName must be non-empty when available");
            }
            return new CapabilityReport(true, supportsStreaming, modelName.trim(), -1, "");
        }

        public static CapabilityReport unavailable(int errorCode, String reason) {
            String msg = (reason == null || reason.trim().isEmpty())
                    ? "Android ML Kit GenAI / AICore is unavailable"
                    : reason.trim();
            return new CapabilityReport(false, false, "", errorCode, msg);
        }
    }

    /** Pluggable GenAI execution backend (production reflective ML Kit adapter or deterministic test double). */
    public interface Backend {
        CapabilityReport probeCapabilities(Context context);

        Cancellable summarize(Context context, int maxSentences, String text, TextCallback callback);

        Cancellable rewrite(Context context, String tone, String text, TextCallback callback);

        Cancellable streamPrompt(Context context, String prompt, StreamSink sink);
    }

    interface SdkIntSupplier {
        int getSdkInt();
    }

    interface PackageProbe {
        boolean isAiCorePackageEnabled(Context context);
    }

    interface ClassResolver {
        Class<?> resolve(String className) throws ClassNotFoundException;
    }

    private static final Backend DEFAULT_BACKEND = new ReflectiveMlKitGenAiBackend();

    public static Backend defaultBackend() {
        return DEFAULT_BACKEND;
    }

    /**
     * Production reflective adapter probing Google AICore and {@code com.google.mlkit.genai.*}
     * without requiring compile-time Maven artifacts.
     */
    static final class ReflectiveMlKitGenAiBackend implements Backend {
        private static final Executor DIRECT_EXECUTOR = new Executor() {
            @Override
            public void execute(Runnable command) {
                command.run();
            }
        };

        private final SdkIntSupplier sdkIntSupplier;
        private final PackageProbe packageProbe;
        private final ClassResolver classResolver;

        ReflectiveMlKitGenAiBackend() {
            this(
                    new SdkIntSupplier() {
                        @Override
                        public int getSdkInt() {
                            return Build.VERSION.SDK_INT;
                        }
                    },
                    new PackageProbe() {
                        @Override
                        public boolean isAiCorePackageEnabled(Context context) {
                            if (context == null) return false;
                            PackageManager pm = context.getPackageManager();
                            if (pm == null) return false;
                            try {
                                PackageInfo info = pm.getPackageInfo(AICORE_PACKAGE_NAME, 0);
                                if (info == null) return false;
                                ApplicationInfo appInfo = info.applicationInfo;
                                return appInfo == null || appInfo.enabled;
                            } catch (PackageManager.NameNotFoundException e) {
                                return false;
                            } catch (RuntimeException e) {
                                return false;
                            }
                        }
                    },
                    new ClassResolver() {
                        @Override
                        public Class<?> resolve(String className) throws ClassNotFoundException {
                            ClassLoader loader = MlKitGenAiAdapter.class.getClassLoader();
                            return Class.forName(className, false, loader);
                        }
                    });
        }

        ReflectiveMlKitGenAiBackend(
                SdkIntSupplier sdkIntSupplier,
                PackageProbe packageProbe,
                ClassResolver classResolver) {
            if (sdkIntSupplier == null || packageProbe == null || classResolver == null) {
                throw new NullPointerException("ReflectiveMlKitGenAiBackend probes must be non-null");
            }
            this.sdkIntSupplier = sdkIntSupplier;
            this.packageProbe = packageProbe;
            this.classResolver = classResolver;
        }

        private Class<?> tryResolve(String className) {
            try {
                return classResolver.resolve(className);
            } catch (ClassNotFoundException | LinkageError e) {
                return null;
            }
        }

        @Override
        public CapabilityReport probeCapabilities(Context context) {
            int sdkInt = sdkIntSupplier.getSdkInt();
            // Note: Build.VERSION.SDK_INT == 0 on uninitialized host JVM android.jar stubs;
            // real Android devices report >= 1. Pre-Android-14 devices lack system AICore support.
            if (sdkInt >= 1 && sdkInt < MIN_AICORE_SDK_INT) {
                return CapabilityReport.unavailable(
                        LakeportPluginErrorCode.UNSUPPORTED_PLATFORM,
                        "Android on-device AI requires Android 14+ (API "
                                + MIN_AICORE_SDK_INT
                                + "); detected API "
                                + sdkInt);
            }

            Class<?> featureStatusCls = tryResolve(CLASS_FEATURE_STATUS);
            Class<?> summarizationCls = tryResolve(CLASS_SUMMARIZATION);
            Class<?> rewritingCls = tryResolve(CLASS_REWRITING);
            Class<?> generationCls = tryResolve(CLASS_GENERATION);
            if (featureStatusCls == null
                    || (summarizationCls == null && rewritingCls == null && generationCls == null)) {
                return CapabilityReport.unavailable(
                        LakeportPluginErrorCode.UNAVAILABLE,
                        "Android on-device AI unavailable: ML Kit GenAI SDK classes (com.google.mlkit.genai.*) are not linked");
            }

            if (sdkInt < MIN_AICORE_SDK_INT) {
                return CapabilityReport.unavailable(
                        LakeportPluginErrorCode.UNAVAILABLE,
                        "Android on-device AI unavailable: host environment does not provide Android 14+ AICore runtime");
            }

            if (!packageProbe.isAiCorePackageEnabled(context)) {
                if (context == null) {
                    return CapabilityReport.unavailable(
                            LakeportPluginErrorCode.UNAVAILABLE,
                            "Android on-device AI unavailable: Android Context is null");
                }
                return CapabilityReport.unavailable(
                        LakeportPluginErrorCode.UNAVAILABLE,
                        "Android on-device AI unavailable: Google AICore system service ("
                                + AICORE_PACKAGE_NAME
                                + ") is not installed or enabled");
            }

            try {
                int availableConst = featureStatusCls.getField("AVAILABLE").getInt(null);
                Object client = createProbeClient(context, generationCls, summarizationCls);
                if (client == null) {
                    return CapabilityReport.unavailable(
                            LakeportPluginErrorCode.UNAVAILABLE,
                            "Android on-device AI unavailable: unable to construct ML Kit GenAI client");
                }
                try {
                    Integer status = queryFeatureStatus(client);
                    if (status == null) {
                        return CapabilityReport.unavailable(
                                LakeportPluginErrorCode.UNAVAILABLE,
                                "Android on-device AI unavailable: checkFeatureStatus() returned no status");
                    }
                    if (status.intValue() != availableConst) {
                        String statusLabel = describeFeatureStatus(featureStatusCls, status.intValue());
                        return CapabilityReport.unavailable(
                                LakeportPluginErrorCode.UNAVAILABLE,
                                "Android ML Kit GenAI model is not ready (FeatureStatus="
                                        + statusLabel
                                        + "); implicit model downloads are disabled");
                    }
                    boolean canStream = supportsStreamingMethod(client, generationCls);
                    return CapabilityReport.ready("Gemini Nano (ML Kit GenAI / AICore)", canStream);
                } finally {
                    closeQuietly(client);
                }
            } catch (Throwable t) {
                Throwable cause = unwrapThrowable(t);
                return CapabilityReport.unavailable(
                        LakeportPluginErrorCode.UNAVAILABLE,
                        "Android ML Kit GenAI capability probe failed: " + safeMessage(cause));
            }
        }

        @Override
        public Cancellable summarize(
                final Context context,
                final int maxSentences,
                final String text,
                final TextCallback callback) {
            CapabilityReport cap = probeCapabilities(context);
            if (!cap.available) {
                callback.onError(cap.errorCode, cap.unavailableReason);
                return Cancellable.NOOP;
            }
            final AtomicBoolean cancelled = new AtomicBoolean(false);
            Object client = null;
            try {
                client = createSummarizerClient(context);
                if (client != null) {
                    Object req = buildSummarizationRequest(client, context, maxSentences, text);
                    return executeUnaryClientInference(client, req, cancelled, callback);
                }
                // Fallback to direct prompt client on ML Kit GenAI when dedicated Summarization is absent.
                Object genClient = createGenerationClient(context);
                if (genClient == null) {
                    callback.onError(
                            LakeportPluginErrorCode.UNAVAILABLE,
                            "ML Kit GenAI Summarization and Generation clients are unavailable");
                    return Cancellable.NOOP;
                }
                String prompt = "Summarize the following text in at most "
                        + maxSentences
                        + " sentences. Return only the summary:\n\n"
                        + text;
                return executeUnaryGeneration(genClient, prompt, cancelled, callback);
            } catch (Throwable t) {
                closeQuietly(client);
                if (!cancelled.get()) {
                    Throwable cause = unwrapThrowable(t);
                    callback.onError(mapExceptionCode(cause), safeMessage(cause));
                }
                return Cancellable.NOOP;
            }
        }

        @Override
        public Cancellable rewrite(
                final Context context,
                final String tone,
                final String text,
                final TextCallback callback) {
            CapabilityReport cap = probeCapabilities(context);
            if (!cap.available) {
                callback.onError(cap.errorCode, cap.unavailableReason);
                return Cancellable.NOOP;
            }
            final AtomicBoolean cancelled = new AtomicBoolean(false);
            Object client = null;
            try {
                if ("proofread".equals(tone)) {
                    client = createProofreaderClient(context);
                    if (client != null) {
                        Object req = buildProofreadingRequest(text);
                        return executeUnaryClientInference(client, req, cancelled, callback);
                    }
                } else {
                    client = createRewriterClient(context, tone);
                    if (client != null) {
                        Object req = buildRewritingRequest(text);
                        return executeUnaryClientInference(client, req, cancelled, callback);
                    }
                }
                Object genClient = createGenerationClient(context);
                if (genClient == null) {
                    callback.onError(
                            LakeportPluginErrorCode.UNAVAILABLE,
                            "ML Kit GenAI Rewriting and Generation clients are unavailable");
                    return Cancellable.NOOP;
                }
                String prompt = "Rewrite the following text with this instruction: "
                        + tone
                        + ". Return only the rewritten text:\n\n"
                        + text;
                return executeUnaryGeneration(genClient, prompt, cancelled, callback);
            } catch (Throwable t) {
                closeQuietly(client);
                if (!cancelled.get()) {
                    Throwable cause = unwrapThrowable(t);
                    callback.onError(mapExceptionCode(cause), safeMessage(cause));
                }
                return Cancellable.NOOP;
            }
        }

        @Override
        public Cancellable streamPrompt(
                final Context context,
                final String prompt,
                final StreamSink sink) {
            CapabilityReport cap = probeCapabilities(context);
            if (!cap.available) {
                sink.onError(cap.errorCode, cap.unavailableReason);
                return Cancellable.NOOP;
            }
            if (!cap.supportsStreaming) {
                sink.onError(
                        LakeportPluginErrorCode.UNAVAILABLE,
                        "Android ML Kit GenAI streaming is unavailable on this client");
                return Cancellable.NOOP;
            }
            final AtomicBoolean cancelled = new AtomicBoolean(false);
            Object genClient = null;
            try {
                genClient = createGenerationClient(context);
                if (genClient == null) {
                    sink.onError(
                            LakeportPluginErrorCode.UNAVAILABLE,
                            "Android ML Kit GenAI Generation client is unavailable");
                    return Cancellable.NOOP;
                }
                Class<?> streamingCbCls = tryResolve(CLASS_STREAMING_CALLBACK);
                if (streamingCbCls == null) {
                    closeQuietly(genClient);
                    sink.onError(
                            LakeportPluginErrorCode.UNAVAILABLE,
                            "ML Kit GenAI StreamingCallback interface is not linked");
                    return Cancellable.NOOP;
                }
                final Object activeClient = genClient;
                Object cbProxy = Proxy.newProxyInstance(
                        streamingCbCls.getClassLoader(),
                        new Class<?>[]{streamingCbCls},
                        new InvocationHandler() {
                            @Override
                            public Object invoke(Object proxy, Method method, Object[] args) {
                                if ("onNewChunk".equals(method.getName())
                                        && args != null
                                        && args.length == 1
                                        && args[0] instanceof String) {
                                    if (!cancelled.get()) {
                                        sink.onChunk((String) args[0], false);
                                    }
                                }
                                return null;
                            }
                        });
                Method streamMethod = findTwoArgMethod(genClient.getClass(), "generateContent", String.class, streamingCbCls);
                if (streamMethod == null) {
                    streamMethod = findTwoArgMethod(genClient.getClass(), "runInference", String.class, streamingCbCls);
                }
                if (streamMethod == null) {
                    closeQuietly(activeClient);
                    sink.onError(
                            LakeportPluginErrorCode.UNAVAILABLE,
                            "ML Kit GenAI streaming entrypoint not found on Generation client");
                    return Cancellable.NOOP;
                }
                final Object futureObj = streamMethod.invoke(genClient, prompt, cbProxy);
                attachFutureCompletion(
                        futureObj,
                        activeClient,
                        cancelled,
                        new Runnable() {
                            @Override
                            public void run() {
                                if (!cancelled.get()) {
                                    sink.onComplete();
                                }
                            }
                        },
                        new TextCallback() {
                            @Override
                            public void onSuccess(String ignored) {
                                if (!cancelled.get()) {
                                    sink.onComplete();
                                }
                            }

                            @Override
                            public void onError(int errorCode, String message) {
                                if (!cancelled.get()) {
                                    sink.onError(errorCode, message);
                                }
                            }
                        },
                        false);
                return new Cancellable() {
                    @Override
                    public void cancel() {
                        if (cancelled.compareAndSet(false, true)) {
                            cancelFutureQuietly(futureObj);
                            closeQuietly(activeClient);
                        }
                    }
                };
            } catch (Throwable t) {
                closeQuietly(genClient);
                if (!cancelled.get()) {
                    Throwable cause = unwrapThrowable(t);
                    sink.onError(mapExceptionCode(cause), safeMessage(cause));
                }
                return Cancellable.NOOP;
            }
        }

        private Object createProbeClient(Context context, Class<?> generationCls, Class<?> summarizationCls)
                throws Exception {
            if (generationCls != null) {
                Object gen = createGenerationClient(context);
                if (gen != null) return gen;
            }
            if (summarizationCls != null) {
                return createSummarizerClient(context);
            }
            return null;
        }

        private Object createGenerationClient(Context context) throws Exception {
            Class<?> generationCls = tryResolve(CLASS_GENERATION);
            if (generationCls == null) return null;
            for (Method m : generationCls.getMethods()) {
                if ("getClient".equals(m.getName()) && m.getParameterTypes().length == 0) {
                    return m.invoke(null);
                }
                if ("getClient".equals(m.getName())
                        && m.getParameterTypes().length == 1
                        && m.getParameterTypes()[0].isAssignableFrom(Context.class)
                        && context != null) {
                    return m.invoke(null, context);
                }
            }
            return null;
        }

        private Object createSummarizerClient(Context context) throws Exception {
            Class<?> sumCls = tryResolve(CLASS_SUMMARIZATION);
            Class<?> optsCls = tryResolve(CLASS_SUMMARIZER_OPTIONS);
            if (sumCls == null || optsCls == null || context == null) return null;
            Method builderMethod = optsCls.getMethod("builder", Context.class);
            Object builder = builderMethod.invoke(null, context);
            Method buildMethod = builder.getClass().getMethod("build");
            Object opts = buildMethod.invoke(builder);
            Method getClient = sumCls.getMethod("getClient", optsCls);
            return getClient.invoke(null, opts);
        }

        private Object buildSummarizationRequest(
                Object ignoredClient, Context ignoredContext, int maxSentences, String text)
                throws Exception {
            Class<?> reqCls = classResolver.resolve(CLASS_SUMMARIZATION_REQUEST);
            Method builderMethod = reqCls.getMethod("builder", String.class);
            String constrainedText =
                    "Summarize in at most " + maxSentences + " sentence(s):\n" + text;
            Object builder = builderMethod.invoke(null, constrainedText);
            return builder.getClass().getMethod("build").invoke(builder);
        }

        private Object createRewriterClient(Context context, String tone) throws Exception {
            Class<?> rewCls = tryResolve(CLASS_REWRITING);
            Class<?> optsCls = tryResolve(CLASS_REWRITER_OPTIONS);
            if (rewCls == null || optsCls == null || context == null) return null;
            Method builderMethod = optsCls.getMethod("builder", Context.class);
            Object builder = builderMethod.invoke(null, context);
            Class<?> outputTypeCls = tryResolve(CLASS_REWRITER_OPTIONS + "$OutputType");
            if (outputTypeCls != null) {
                String fieldName = mapToneToOutputTypeField(tone);
                if (fieldName != null) {
                    try {
                        int toneCode = outputTypeCls.getField(fieldName).getInt(null);
                        Method setOutputType = builder.getClass().getMethod("setOutputType", int.class);
                        setOutputType.invoke(builder, Integer.valueOf(toneCode));
                    } catch (NoSuchFieldException | NoSuchMethodException ignored) {
                        // Continue with default RewriterOptions if vendor constant name differs.
                    }
                }
            }
            Object opts = builder.getClass().getMethod("build").invoke(builder);
            return rewCls.getMethod("getClient", optsCls).invoke(null, opts);
        }

        private static String mapToneToOutputTypeField(String tone) {
            if ("concise".equals(tone)) return "SHORTEN";
            if ("friendly".equals(tone)) return "FRIENDLY";
            if ("professional".equals(tone)) return "PROFESSIONAL";
            return null;
        }

        private Object buildRewritingRequest(String text) throws Exception {
            Class<?> reqCls = classResolver.resolve(CLASS_REWRITING_REQUEST);
            Object builder = reqCls.getMethod("builder", String.class).invoke(null, text);
            return builder.getClass().getMethod("build").invoke(builder);
        }

        private Object createProofreaderClient(Context context) throws Exception {
            Class<?> prCls = tryResolve(CLASS_PROOFREADING);
            Class<?> optsCls = tryResolve(CLASS_PROOFREADER_OPTIONS);
            if (prCls == null || optsCls == null || context == null) return null;
            Object builder = optsCls.getMethod("builder", Context.class).invoke(null, context);
            Object opts = builder.getClass().getMethod("build").invoke(builder);
            return prCls.getMethod("getClient", optsCls).invoke(null, opts);
        }

        private Object buildProofreadingRequest(String text) throws Exception {
            Class<?> reqCls = classResolver.resolve(CLASS_PROOFREADING_REQUEST);
            Object builder = reqCls.getMethod("builder", String.class).invoke(null, text);
            return builder.getClass().getMethod("build").invoke(builder);
        }

        private Integer queryFeatureStatus(Object client) throws Exception {
            Method checkMethod = client.getClass().getMethod("checkFeatureStatus");
            Object res = checkMethod.invoke(client);
            if (res instanceof Integer) {
                return (Integer) res;
            }
            if (res instanceof Future<?>) {
                Object val = ((Future<?>) res).get(5L, TimeUnit.SECONDS);
                if (val instanceof Integer) {
                    return (Integer) val;
                }
            }
            return null;
        }

        private boolean supportsStreamingMethod(Object client, Class<?> generationCls) {
            Class<?> cbCls = tryResolve(CLASS_STREAMING_CALLBACK);
            if (cbCls == null) return false;
            Class<?> targetCls = client != null ? client.getClass() : generationCls;
            if (targetCls == null) return false;
            return findTwoArgMethod(targetCls, "generateContent", String.class, cbCls) != null
                    || findTwoArgMethod(targetCls, "runInference", String.class, cbCls) != null;
        }

        private static Method findTwoArgMethod(Class<?> cls, String name, Class<?> p0, Class<?> p1) {
            for (Method m : cls.getMethods()) {
                if (!name.equals(m.getName())) continue;
                Class<?>[] pts = m.getParameterTypes();
                if (pts.length == 2 && pts[0].isAssignableFrom(p0) && pts[1].isAssignableFrom(p1)) {
                    return m;
                }
            }
            return null;
        }

        private static Method findSingleArgMethod(Class<?> cls, String name, Class<?> argCls) {
            for (Method m : cls.getMethods()) {
                if (!name.equals(m.getName())) continue;
                Class<?>[] pts = m.getParameterTypes();
                if (pts.length == 1 && pts[0].isAssignableFrom(argCls)) {
                    return m;
                }
            }
            return null;
        }

        private Cancellable executeUnaryClientInference(
                final Object client,
                Object request,
                final AtomicBoolean cancelled,
                final TextCallback callback) throws Exception {
            Method runMethod = findSingleArgMethod(client.getClass(), "runInference", request.getClass());
            if (runMethod == null) {
                closeQuietly(client);
                callback.onError(
                        LakeportPluginErrorCode.UNAVAILABLE,
                        "ML Kit GenAI runInference method not found on client");
                return Cancellable.NOOP;
            }
            final Object futureObj = runMethod.invoke(client, request);
            attachFutureCompletion(futureObj, client, cancelled, null, callback, true);
            return new Cancellable() {
                @Override
                public void cancel() {
                    if (cancelled.compareAndSet(false, true)) {
                        cancelFutureQuietly(futureObj);
                        closeQuietly(client);
                    }
                }
            };
        }

        private Cancellable executeUnaryGeneration(
                final Object genClient,
                String prompt,
                final AtomicBoolean cancelled,
                final TextCallback callback) throws Exception {
            Method genMethod = findSingleArgMethod(genClient.getClass(), "generateContent", String.class);
            if (genMethod == null) {
                genMethod = findSingleArgMethod(genClient.getClass(), "runInference", String.class);
            }
            if (genMethod == null) {
                closeQuietly(genClient);
                callback.onError(
                        LakeportPluginErrorCode.UNAVAILABLE,
                        "ML Kit GenAI unary generation entrypoint not found");
                return Cancellable.NOOP;
            }
            final Object futureObj = genMethod.invoke(genClient, prompt);
            attachFutureCompletion(futureObj, genClient, cancelled, null, callback, true);
            return new Cancellable() {
                @Override
                public void cancel() {
                    if (cancelled.compareAndSet(false, true)) {
                        cancelFutureQuietly(futureObj);
                        closeQuietly(genClient);
                    }
                }
            };
        }

        private void attachFutureCompletion(
                final Object futureObj,
                final Object clientToClose,
                final AtomicBoolean cancelled,
                final Runnable onVoidDone,
                final TextCallback callback,
                final boolean extractTextResult) throws Exception {
            if (!(futureObj instanceof Future<?>)) {
                closeQuietly(clientToClose);
                if (extractTextResult) {
                    String extracted = extractResultText(futureObj);
                    if (extracted == null) {
                        callback.onError(
                                LakeportPluginErrorCode.RUNTIME_ERROR,
                                "ML Kit GenAI returned an empty or unrecognized response object");
                    } else {
                        callback.onSuccess(extracted);
                    }
                } else if (onVoidDone != null) {
                    onVoidDone.run();
                }
                return;
            }

            final Future<?> fut = (Future<?>) futureObj;
            Runnable completionTask = new Runnable() {
                @Override
                public void run() {
                    try {
                        Object rawResult = fut.get();
                        if (cancelled.get()) return;
                        if (extractTextResult) {
                            String textOut = extractResultText(rawResult);
                            if (textOut == null) {
                                callback.onError(
                                        LakeportPluginErrorCode.RUNTIME_ERROR,
                                        "ML Kit GenAI returned no text candidate");
                            } else {
                                callback.onSuccess(textOut);
                            }
                        } else if (onVoidDone != null) {
                            onVoidDone.run();
                        }
                    } catch (Throwable t) {
                        if (!cancelled.get()) {
                            Throwable cause = unwrapThrowable(t);
                            callback.onError(mapExceptionCode(cause), safeMessage(cause));
                        }
                    } finally {
                        closeQuietly(clientToClose);
                    }
                }
            };

            Method addListener = findTwoArgMethod(futureObj.getClass(), "addListener", Runnable.class, Executor.class);
            if (addListener != null) {
                addListener.invoke(futureObj, completionTask, DIRECT_EXECUTOR);
            } else {
                Thread waiter = new Thread(completionTask, "lakeport-mlkit-genai-waiter");
                waiter.setDaemon(true);
                waiter.start();
            }
        }

        private static String extractResultText(Object resultObj) throws Exception {
            if (resultObj == null) return null;
            if (resultObj instanceof String) return (String) resultObj;
            for (String getter : new String[]{"getSummary", "getText"}) {
                try {
                    Method m = resultObj.getClass().getMethod(getter);
                    Object v = m.invoke(resultObj);
                    if (v instanceof String) return (String) v;
                } catch (NoSuchMethodException ignored) {
                }
            }
            for (String listGetter : new String[]{"getResults", "getCandidates"}) {
                try {
                    Method m = resultObj.getClass().getMethod(listGetter);
                    Object listObj = m.invoke(resultObj);
                    if (listObj instanceof List<?> && !((List<?>) listObj).isEmpty()) {
                        Object first = ((List<?>) listObj).get(0);
                        String nested = extractResultText(first);
                        if (nested != null) return nested;
                    }
                } catch (NoSuchMethodException ignored) {
                }
            }
            return null;
        }

        private static String describeFeatureStatus(Class<?> featureStatusCls, int code) {
            for (String field : new String[]{"UNAVAILABLE", "DOWNLOADABLE", "DOWNLOADING", "AVAILABLE"}) {
                try {
                    if (featureStatusCls.getField(field).getInt(null) == code) {
                        return field;
                    }
                } catch (ReflectiveOperationException ignored) {
                }
            }
            return Integer.toString(code);
        }

        private int mapExceptionCode(Throwable cause) {
            Class<?> genAiExCls = tryResolve(CLASS_GENAI_EXCEPTION);
            if (genAiExCls != null && genAiExCls.isInstance(cause)) {
                return LakeportPluginErrorCode.RUNTIME_ERROR;
            }
            return LakeportPluginErrorCode.RUNTIME_ERROR;
        }

        private static Throwable unwrapThrowable(Throwable t) {
            Throwable cur = t;
            while ((cur instanceof InvocationTargetException || cur.getClass().getName().equals("java.util.concurrent.ExecutionException"))
                    && cur.getCause() != null) {
                cur = cur.getCause();
            }
            return cur;
        }

        private static String safeMessage(Throwable t) {
            if (t == null) return "unknown ML Kit GenAI error";
            String msg = t.getMessage();
            return (msg == null || msg.trim().isEmpty()) ? t.getClass().getSimpleName() : msg.trim();
        }

        private static void cancelFutureQuietly(Object futureObj) {
            if (futureObj instanceof Future<?>) {
                try {
                    ((Future<?>) futureObj).cancel(true);
                } catch (RuntimeException ignored) {
                }
            }
        }

        private static void closeQuietly(Object client) {
            if (client == null) return;
            if (client instanceof AutoCloseable) {
                try {
                    ((AutoCloseable) client).close();
                    return;
                } catch (Exception ignored) {
                    return;
                }
            }
            try {
                Method close = client.getClass().getMethod("close");
                close.invoke(client);
            } catch (Throwable ignored) {
            }
        }
    }
}
