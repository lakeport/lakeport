package dev.lakeport.runtime.plugin;

/**
 * Canonical structured rejection codes for Lakeport native plugins ({@code LakeportEffects.PluginErrorCode}).
 */
public final class LakeportPluginErrorCode {
    private LakeportPluginErrorCode() {}

    public static final int UNSUPPORTED_PLATFORM = 0;
    public static final int NOT_IMPLEMENTED = 1;
    public static final int PERMISSION_DENIED = 2;
    public static final int INVALID_ARGS = 3;
    public static final int UNAVAILABLE = 4;
    public static final int CANCELLED = 5;
    public static final int RUNTIME_ERROR = 6;
}
