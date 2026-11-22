package dev.lakeport.runtime;

/**
 * JNI surface of liblakeport_lp2.so (Android) / liblakeport_lp2_host_jni.so (host JVM test), built
 * by the APK packager (or build-host-jni.sh) from c/lp2_jni.c, the instance runtime and the app's
 * compiled Lean root (-DLP_ROOT_INIT). Methods take an owned handle from lakeport.h ABI 5.
 * Callers serialize access to each individual instance.
 */
public final class Lp2Native {
    private Lp2Native() {}

    private static boolean loaded;
    private static String loadError;

    /** Loads the library once. Host tests pass -Dlp2.lib=/abs/path/liblakeport_lp2_host_jni.so. */
    public static synchronized boolean ensureLoaded() {
        if (loaded) return true;
        if (loadError != null) return false;
        try {
            String p = System.getProperty("lp2.lib");
            if (p != null && !p.isEmpty()) System.load(p);
            else System.loadLibrary("lakeport_lp2");
            loaded = true;
        } catch (Throwable t) {
            loadError = t.toString();
        }
        return loaded;
    }

    public static synchronized String loadError() { return loadError; }

    /* meta[] indices of dispatch0 (mirror of lp2_jni.c) */
    public static final int M_STATUS = 0, M_TOKEN_BEFORE = 1, M_TOKEN = 2, M_OUT_STATUS_BEFORE = 3,
            M_OUT_STATUS_AFTER = 4, M_PUBLIC_LEN = 5, M_HELD_LEN = 6, M_LIFECYCLE = 7,
            M_PUBLIC_PTR_OK = 8, M_HELD_PTR_OK = 9, M_STALE_NEXT_STATUS = 10, M_PREV_STATUS = 11,
            M_COUNT = 12;

    public static native int open();
    /** Development only: caller admits an immutable, authenticated absolute artifact before loading. */
    public static native int openModule(String absolutePath);
    public static native byte[] checkpoint(int handle);
    public static native int restore(int handle, byte[] checkpoint, long reload);
    public static native int release(int handle);
    public static native int glueAbi(int handle);
    public static native int wireSchema(int handle);
    public static native int ptrBytes(int handle);
    public static native int inCap(int handle);
    public static native int publicCap(int handle);
    public static native int heldCap(int handle);
    public static native int minPublicCap(int handle);
    public static native int lifecycle(int handle);
    public static native int callToken(int handle);
    public static native int init(int handle);
    public static native int dispose(int handle);
    public static native int outputStatus(int handle, int token);
    public static native int publicLen(int handle, int token);
    public static native int[] nativeFacts(int handle);
    /** Returns {int[] meta, byte[] public, byte[] held}; byte arrays are fresh copies. */
    public static native Object[] dispatch0(int handle, byte[] request, int publicCap, int heldCap);
}
