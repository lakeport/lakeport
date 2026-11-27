package dev.lakeport.plugins.ai;

import android.content.Context;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;

import dev.lakeport.runtime.plugin.LakeportPluginCallback;
import dev.lakeport.runtime.plugin.LakeportPluginErrorCode;
import dev.lakeport.runtime.plugin.LakeportPluginEventSink;

/**
 * JVM unit tests for {@link OnDeviceAiPlugin} and {@link MlKitGenAiAdapter}.
 *
 * <p>Verifies both:
 * <ol>
 *   <li>Fail-closed behavior when ML Kit GenAI / Google AICore is absent, running on pre-Android-14
 *       API levels, missing AICore package, or reporting unready/downloadable {@code FeatureStatus}
 *       (zero silent JS/mock/heuristic fallbacks).</li>
 *   <li>Clean delegation, WirePack request/response framing, argument validation, cumulative-snapshot
 *       delta extraction, prefix-revision rejection, and cooperative cancellation against an injected
 *       mock GenAI backend.</li>
 * </ol>
 */
public final class AndroidAvailabilityTest {

    public static final class FakeFeatureStatus {
        public static final int UNAVAILABLE = 0;
        public static final int DOWNLOADABLE = 1;
        public static final int DOWNLOADING = 2;
        public static final int AVAILABLE = 3;
    }

    public static final class DownloadableGenClient implements AutoCloseable {
        static final AtomicInteger CLOSE_COUNT = new AtomicInteger(0);

        public int checkFeatureStatus() {
            return FakeFeatureStatus.DOWNLOADABLE;
        }

        @Override
        public void close() {
            CLOSE_COUNT.incrementAndGet();
        }
    }

    public static final class FakeGeneration {
        public static DownloadableGenClient getClient() {
            return new DownloadableGenClient();
        }
    }

    private static void assertEq(Object expected, Object actual, String label) {
        if (expected == null ? actual != null : !expected.equals(actual)) {
            throw new AssertionError(label + ": expected <" + expected + ">, got <" + actual + ">");
        }
    }

    private static void assertTrue(boolean cond, String label) {
        if (!cond) {
            throw new AssertionError(label);
        }
    }

    private static void testDefaultAbsentRuntimeFailsClosed() {
        OnDeviceAiPlugin plugin = new OnDeviceAiPlugin();
        final int[] calls = {0};

        plugin.invoke(null, "availability", "", new LakeportPluginCallback() {
            @Override
            public void resolve(String payload) {
                assertTrue(payload.startsWith("0|unavailable|0|"), "availability payload: " + payload);
                calls[0]++;
            }

            @Override
            public void reject(int code, String message) {
                throw new AssertionError("availability should resolve structured unavailable: " + message);
            }
        });

        plugin.invoke(null, "summarize", "2|Text to summarize", new LakeportPluginCallback() {
            @Override
            public void resolve(String payload) {
                throw new AssertionError("Pretend summarize result: " + payload);
            }

            @Override
            public void reject(int code, String message) {
                assertEq(Integer.valueOf(LakeportPluginErrorCode.UNAVAILABLE), Integer.valueOf(code), "summarize absent code");
                calls[0]++;
            }
        });

        plugin.invoke(null, "rewrite", "concise|Text to rewrite", new LakeportPluginCallback() {
            @Override
            public void resolve(String payload) {
                throw new AssertionError("Pretend rewrite result: " + payload);
            }

            @Override
            public void reject(int code, String message) {
                assertEq(Integer.valueOf(LakeportPluginErrorCode.UNAVAILABLE), Integer.valueOf(code), "rewrite absent code");
                calls[0]++;
            }
        });

        plugin.subscribe(null, "streamPrompt", "Prompt text", new LakeportPluginEventSink() {
            @Override
            public void emit(String payload) {
                throw new AssertionError("Pretend streamed AI: " + payload);
            }

            @Override
            public void error(int code, String message) {
                assertEq(Integer.valueOf(LakeportPluginErrorCode.UNAVAILABLE), Integer.valueOf(code), "stream absent code");
                calls[0]++;
            }
        }).run();

        assertEq(Integer.valueOf(4), Integer.valueOf(calls[0]), "default absent runtime settlement count");
    }

    private static void testReflectiveProbesFailClosedOnPre34AndDownloadableModel() {
        // 1. Pre-Android-14 (API 33) -> UNSUPPORTED_PLATFORM (0)
        MlKitGenAiAdapter.Backend api33Backend = new MlKitGenAiAdapter.ReflectiveMlKitGenAiBackend(
                new MlKitGenAiAdapter.SdkIntSupplier() {
                    @Override
                    public int getSdkInt() {
                        return 33;
                    }
                },
                new MlKitGenAiAdapter.PackageProbe() {
                    @Override
                    public boolean isAiCorePackageEnabled(Context context) {
                        return true;
                    }
                },
                new MlKitGenAiAdapter.ClassResolver() {
                    @Override
                    public Class<?> resolve(String className) throws ClassNotFoundException {
                        throw new ClassNotFoundException(className);
                    }
                });
        OnDeviceAiPlugin api33Plugin = new OnDeviceAiPlugin(api33Backend);
        final int[] pre34Code = {-1};
        api33Plugin.invoke(null, "summarize", "3|Hello world", new LakeportPluginCallback() {
            @Override
            public void resolve(String payload) {
                throw new AssertionError("API 33 must not resolve summarize");
            }

            @Override
            public void reject(int code, String message) {
                pre34Code[0] = code;
                assertTrue(message.contains("Android 14+"), "expected Android 14+ diagnostic: " + message);
            }
        });
        assertEq(
                Integer.valueOf(LakeportPluginErrorCode.UNSUPPORTED_PLATFORM),
                Integer.valueOf(pre34Code[0]),
                "API 33 unsupported platform code");

        // 2. Android 14+ with AICore absent -> UNAVAILABLE (4) even when ML Kit GenAI classes exist
        MlKitGenAiAdapter.Backend noAiCoreBackend = new MlKitGenAiAdapter.ReflectiveMlKitGenAiBackend(
                new MlKitGenAiAdapter.SdkIntSupplier() {
                    @Override
                    public int getSdkInt() {
                        return 35;
                    }
                },
                new MlKitGenAiAdapter.PackageProbe() {
                    @Override
                    public boolean isAiCorePackageEnabled(Context context) {
                        return false;
                    }
                },
                new MlKitGenAiAdapter.ClassResolver() {
                    @Override
                    public Class<?> resolve(String className) throws ClassNotFoundException {
                        if (MlKitGenAiAdapter.CLASS_FEATURE_STATUS.equals(className)) {
                            return FakeFeatureStatus.class;
                        }
                        if (MlKitGenAiAdapter.CLASS_GENERATION.equals(className)) {
                            return FakeGeneration.class;
                        }
                        throw new ClassNotFoundException(className);
                    }
                });
        MlKitGenAiAdapter.CapabilityReport noAiCoreCap = noAiCoreBackend.probeCapabilities(null);
        assertEq(Boolean.FALSE, Boolean.valueOf(noAiCoreCap.available), "missing AICore must not be available");
        assertEq(
                Integer.valueOf(LakeportPluginErrorCode.UNAVAILABLE),
                Integer.valueOf(noAiCoreCap.errorCode),
                "missing AICore error code");

        // 3. Android 14+ with AICore installed, ML Kit classes present, but FeatureStatus == DOWNLOADABLE
        //    -> must fail closed with UNAVAILABLE (4) and close the probed client.
        DownloadableGenClient.CLOSE_COUNT.set(0);
        MlKitGenAiAdapter.Backend downloadableBackend = new MlKitGenAiAdapter.ReflectiveMlKitGenAiBackend(
                new MlKitGenAiAdapter.SdkIntSupplier() {
                    @Override
                    public int getSdkInt() {
                        return 35;
                    }
                },
                new MlKitGenAiAdapter.PackageProbe() {
                    @Override
                    public boolean isAiCorePackageEnabled(Context context) {
                        return true;
                    }
                },
                new MlKitGenAiAdapter.ClassResolver() {
                    @Override
                    public Class<?> resolve(String className) throws ClassNotFoundException {
                        if (MlKitGenAiAdapter.CLASS_FEATURE_STATUS.equals(className)) {
                            return FakeFeatureStatus.class;
                        }
                        if (MlKitGenAiAdapter.CLASS_GENERATION.equals(className)) {
                            return FakeGeneration.class;
                        }
                        throw new ClassNotFoundException(className);
                    }
                });
        MlKitGenAiAdapter.CapabilityReport dlCap = downloadableBackend.probeCapabilities(null);
        assertEq(Boolean.FALSE, Boolean.valueOf(dlCap.available), "DOWNLOADABLE must not be marked available");
        assertEq(
                Integer.valueOf(LakeportPluginErrorCode.UNAVAILABLE),
                Integer.valueOf(dlCap.errorCode),
                "DOWNLOADABLE error code");
        assertTrue(dlCap.unavailableReason.contains("DOWNLOADABLE"), "reason mentions DOWNLOADABLE: " + dlCap.unavailableReason);
        assertEq(Integer.valueOf(1), Integer.valueOf(DownloadableGenClient.CLOSE_COUNT.get()), "probed client closed");
    }

    private static void testMockGenAiBackendDelegationStreamingAndCancellation() {
        final List<String> recordedCalls = new ArrayList<String>();
        final AtomicBoolean activeStreamCancelled = new AtomicBoolean(false);
        final MlKitGenAiAdapter.StreamSink[] capturedSink = new MlKitGenAiAdapter.StreamSink[1];
        final boolean[] cumulativeMode = {false};
        final boolean[] failSummarize = {false};

        MlKitGenAiAdapter.Backend mockBackend = new MlKitGenAiAdapter.Backend() {
            @Override
            public MlKitGenAiAdapter.CapabilityReport probeCapabilities(Context context) {
                return MlKitGenAiAdapter.CapabilityReport.ready("Gemini Nano v2 (Mock Test)", true);
            }

            @Override
            public MlKitGenAiAdapter.Cancellable summarize(
                    Context context,
                    int maxSentences,
                    String text,
                    MlKitGenAiAdapter.TextCallback callback) {
                recordedCalls.add("summarize:" + maxSentences + ":" + text);
                if (failSummarize[0]) {
                    callback.onError(LakeportPluginErrorCode.RUNTIME_ERROR, "AICore quota exceeded");
                } else {
                    callback.onSuccess("Condensed(" + maxSentences + "): " + text);
                }
                return MlKitGenAiAdapter.Cancellable.NOOP;
            }

            @Override
            public MlKitGenAiAdapter.Cancellable rewrite(
                    Context context,
                    String tone,
                    String text,
                    MlKitGenAiAdapter.TextCallback callback) {
                recordedCalls.add("rewrite:" + tone + ":" + text);
                callback.onSuccess("[" + tone + "] " + text);
                return MlKitGenAiAdapter.Cancellable.NOOP;
            }

            @Override
            public MlKitGenAiAdapter.Cancellable streamPrompt(
                    Context context,
                    String prompt,
                    MlKitGenAiAdapter.StreamSink sink) {
                recordedCalls.add("stream:" + prompt);
                capturedSink[0] = sink;
                if (!cumulativeMode[0] && "auto-complete".equals(prompt)) {
                    sink.onChunk("Alpha ", false);
                    sink.onChunk("Beta|Gamma", false);
                    sink.onComplete();
                }
                return new MlKitGenAiAdapter.Cancellable() {
                    @Override
                    public void cancel() {
                        activeStreamCancelled.set(true);
                    }
                };
            }
        };

        OnDeviceAiPlugin plugin = new OnDeviceAiPlugin(mockBackend);

        // 1. Availability framing: "1|android-aicore|1|Gemini Nano v2 (Mock Test)"
        final String[] availOut = {null};
        plugin.invoke(null, "availability", "", new LakeportPluginCallback() {
            @Override
            public void resolve(String payload) {
                availOut[0] = payload;
            }

            @Override
            public void reject(int code, String message) {
                throw new AssertionError(message);
            }
        });
        assertEq("1|android-aicore|1|Gemini Nano v2 (Mock Test)", availOut[0], "availability wire encoding");

        // 2. Argument validation rejects BEFORE calling backend
        final int[] badArgCodes = {0, 0, 0};
        plugin.invoke(null, "summarize", "9|Too many sentences", new LakeportPluginCallback() {
            @Override
            public void resolve(String payload) {
                throw new AssertionError("Expected INVALID_ARGS");
            }

            @Override
            public void reject(int code, String message) {
                badArgCodes[0] = code;
            }
        });
        plugin.invoke(null, "summarize", "no-delimiter", new LakeportPluginCallback() {
            @Override
            public void resolve(String payload) {
                throw new AssertionError("Expected INVALID_ARGS");
            }

            @Override
            public void reject(int code, String message) {
                badArgCodes[1] = code;
            }
        });
        plugin.invoke(null, "rewrite", "sarcastic|Hello", new LakeportPluginCallback() {
            @Override
            public void resolve(String payload) {
                throw new AssertionError("Expected INVALID_ARGS");
            }

            @Override
            public void reject(int code, String message) {
                badArgCodes[2] = code;
            }
        });
        assertEq(Integer.valueOf(LakeportPluginErrorCode.INVALID_ARGS), Integer.valueOf(badArgCodes[0]), "maxSentences=9");
        assertEq(Integer.valueOf(LakeportPluginErrorCode.INVALID_ARGS), Integer.valueOf(badArgCodes[1]), "missing pipe");
        assertEq(Integer.valueOf(LakeportPluginErrorCode.INVALID_ARGS), Integer.valueOf(badArgCodes[2]), "invalid tone");
        assertEq(Integer.valueOf(0), Integer.valueOf(recordedCalls.size()), "backend untouched on invalid args");

        // 3. Summarize & Rewrite delegation + WirePack framing (preserving pipes & backslashes in body)
        final String[] sumOut = {null};
        plugin.invoke(null, "summarize", "3|Line A | Line B \\ end", new LakeportPluginCallback() {
            @Override
            public void resolve(String payload) {
                sumOut[0] = payload;
            }

            @Override
            public void reject(int code, String message) {
                throw new AssertionError(message);
            }
        });
        assertEq("android-aicore|Condensed(3): Line A | Line B \\ end", sumOut[0], "summarize output wire");

        final String[] rewOut = {null};
        plugin.invoke(null, "rewrite", "professional|Draft note", new LakeportPluginCallback() {
            @Override
            public void resolve(String payload) {
                rewOut[0] = payload;
            }

            @Override
            public void reject(int code, String message) {
                throw new AssertionError(message);
            }
        });
        assertEq("android-aicore|[professional] Draft note", rewOut[0], "rewrite output wire");

        // 4. Backend runtime error propagation
        failSummarize[0] = true;
        final int[] errCode = {-1};
        final String[] errMsg = {null};
        plugin.invoke(null, "summarize", "2|Trigger quota failure", new LakeportPluginCallback() {
            @Override
            public void resolve(String payload) {
                throw new AssertionError("Expected RUNTIME_ERROR");
            }

            @Override
            public void reject(int code, String message) {
                errCode[0] = code;
                errMsg[0] = message;
            }
        });
        assertEq(Integer.valueOf(LakeportPluginErrorCode.RUNTIME_ERROR), Integer.valueOf(errCode[0]), "runtime error code");
        assertEq("AICore quota exceeded", errMsg[0], "runtime error message");
        failSummarize[0] = false;

        // 5. Streaming incremental deltas -> "0|Alpha ", "0|Beta|Gamma", "1|"
        final List<String> streamEvents = new ArrayList<String>();
        plugin.subscribe(null, "streamPrompt", "auto-complete", new LakeportPluginEventSink() {
            @Override
            public void emit(String payload) {
                streamEvents.add(payload);
            }

            @Override
            public void error(int code, String message) {
                throw new AssertionError("Unexpected stream error: " + code + " " + message);
            }
        });
        assertEq(Integer.valueOf(3), Integer.valueOf(streamEvents.size()), "3 stream frames");
        assertEq("0|Alpha ", streamEvents.get(0), "delta frame 0");
        assertEq("0|Beta|Gamma", streamEvents.get(1), "delta frame 1");
        assertEq("1|", streamEvents.get(2), "done frame");

        // 6. Mid-stream cooperative cancellation suppresses late chunks and terminal completion
        streamEvents.clear();
        activeStreamCancelled.set(false);
        Runnable cancelHandle = plugin.subscribe(null, "streamPrompt", "interactive-cancel", new LakeportPluginEventSink() {
            @Override
            public void emit(String payload) {
                streamEvents.add(payload);
            }

            @Override
            public void error(int code, String message) {
                streamEvents.add("ERR:" + code + ":" + message);
            }
        });
        capturedSink[0].onChunk("First", false);
        cancelHandle.run();
        assertTrue(activeStreamCancelled.get(), "backend Cancellable.cancel() must run");
        capturedSink[0].onChunk("DroppedAfterCancel", false);
        capturedSink[0].onComplete();
        capturedSink[0].onError(LakeportPluginErrorCode.RUNTIME_ERROR, "DroppedErrorAfterCancel");
        assertEq(Integer.valueOf(1), Integer.valueOf(streamEvents.size()), "only pre-cancel chunk emitted");
        assertEq("0|First", streamEvents.get(0), "pre-cancel chunk");

        // 7. Cumulative snapshot mode converts prefixes to deltas and rejects prefix revision
        streamEvents.clear();
        cumulativeMode[0] = true;
        activeStreamCancelled.set(false);
        final int[] revErr = {-1};
        plugin.subscribe(null, "streamPrompt", "snapshot-stream", new LakeportPluginEventSink() {
            @Override
            public void emit(String payload) {
                streamEvents.add(payload);
            }

            @Override
            public void error(int code, String message) {
                revErr[0] = code;
            }
        });
        capturedSink[0].onChunk("Hel", true);
        capturedSink[0].onChunk("Hello", true);
        assertEq(Integer.valueOf(2), Integer.valueOf(streamEvents.size()), "2 snapshot delta frames");
        assertEq("0|Hel", streamEvents.get(0), "snapshot 0");
        assertEq("0|lo", streamEvents.get(1), "snapshot 1 delta");
        capturedSink[0].onChunk("Hey!", true); // mutates already-emitted "Hello" prefix!
        assertEq(Integer.valueOf(LakeportPluginErrorCode.RUNTIME_ERROR), Integer.valueOf(revErr[0]), "prefix revision rejected");
        assertTrue(activeStreamCancelled.get(), "prefix revision cancels underlying stream");
    }

    public static void main(String[] args) {
        testDefaultAbsentRuntimeFailsClosed();
        testReflectiveProbesFailClosedOnPre34AndDownloadableModel();
        testMockGenAiBackendDelegationStreamingAndCancellation();
        System.out.println(
                "ANDROID_MLKIT_GENAI_ADAPTER_TESTS_PASSED (fail-closed absent/pre34/downloadable + mock generate/stream/cancel)");
    }
}
