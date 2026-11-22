package dev.lakeport.runtime.plugin;

/**
 * Streaming event sink for {@link LakeportPlugin#subscribe}.
 */
public interface LakeportPluginEventSink {
    void emit(String payload);

    void error(int code, String message);
}
