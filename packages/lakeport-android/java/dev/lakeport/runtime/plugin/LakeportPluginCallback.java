package dev.lakeport.runtime.plugin;

/**
 * Asynchronous completion callback for {@link LakeportPlugin#invoke}.
 */
public interface LakeportPluginCallback {
    void resolve(String payload);

    void reject(int code, String message);
}
