package dev.lakeport.runtime.plugin;

import android.content.Context;

/**
 * Contract implemented by Android native modules and view providers in Lakeport applications.
 */
public interface LakeportPlugin {
    String pluginId();

    void invoke(Context context, String method, String payload, LakeportPluginCallback callback);

    default Runnable subscribe(Context context, String event, String payload, LakeportPluginEventSink sink) {
        if (sink != null) {
            sink.error(LakeportPluginErrorCode.NOT_IMPLEMENTED,
                    "Event '" + event + "' is not implemented on plugin '" + pluginId() + "'");
        }
        return () -> {};
    }

    default void registerViews(LakeportPluginRegistry registry) {}
}
