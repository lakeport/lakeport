package dev.lakeport.runtime;

/**
 * Per-instance Lakeport ABI client over JNI: version and
 * capacity checks, token-checked copies, status classification and host-contract checks. It never
 * synthesises a reply: publicBytes/heldBytes are the exact bytes the compiled root produced.
 */
public final class Lp2Client {
    private int handle;

    public static final int GLUE_ABI = 5, WIRE_SCHEMA = 3, MIN_PUBLIC_CAP = 56;
    public static final int UNINIT = 0, READY = 1, DISPOSED = 2, INIT_FAILED = 3, RETIRED = 4;
    public static final String[] LIFECYCLE_NAME = {"LP2_UNINIT", "LP2_READY", "LP2_DISPOSED", "LP2_INIT_FAILED", "LP2_RETIRED"};
    public static final int OK = 0, FRAME_REFUSED = 1, FRAME_INSTALLED = 2, E_BAD_INPUT_LENGTH = -2, E_BAD_CAPS = -3,
            E_STALE_TOKEN = -9;

    public static String statusName(int s) {
        switch (s) {
            case 0: return "LP2_OK";
            case 1: return "LP2_FRAME_REFUSED";
            case 2: return "LP2_FRAME_INSTALLED";
            case -1: return "LP2_E_NOT_READY";
            case -2: return "LP2_E_BAD_INPUT_LENGTH";
            case -3: return "LP2_E_BAD_CAPS";
            case -4: return "LP2_E_INIT_FAILED";
            case -5: return "LP2_E_ALREADY_READY";
            case -6: return "LP2_E_DISPOSED";
            case -7: return "LP2_E_RETIRED";
            case -8: return "LP2_E_CONTRACT";
            case -9: return "LP2_E_STALE_TOKEN";
            case -10: return "LP2_E_TOKEN_EXHAUSTED";
            case -11: return "LP2_E_TERMINAL";
            case -12: return "LP2_E_CONTEXT_MOUNT";
            case -13: return "LP2_E_CONTEXT_GENESIS";
            case -14: return "LP_E_INVALID_HANDLE";
            case -15: return "LP_E_ALLOCATION";
            default: return "LP2_STATUS_" + s;
        }
    }

    public static String lifecycleName(int l) { return l >= 0 && l < LIFECYCLE_NAME.length ? LIFECYCLE_NAME[l] : "LP2_LIFECYCLE_" + l; }

    /** Result of one lp2_dispatch. */
    public static final class Dispatch {
        public int status, token, tokenBefore, lifecycle;
        public String statusName, lifecycleName;
        public String klass; // installed | refused | preflight | error
        public byte[] publicBytes = new byte[0], heldBytes = new byte[0];
        public int[] meta;
        public String hostContract; // non-null when a host-side ABI contract check failed
    }

    public static final class Init {
        public int status, lifecycle;
        public boolean ok;
        public String statusName, lifecycleName, error;
    }

    public final int glueAbi, wireSchema, ptrBytes, inCap, publicCap, heldCap, minPublicCap;
    public final boolean adapterInputPtr;

    public Lp2Client() { this(null); }

    /** Loads compiled Lean code only in a host built with LP_NATIVE_DEV. No execution fallback. */
    public static Lp2Client fromModule(String admittedAbsolutePath) {
        if (admittedAbsolutePath == null) throw new IllegalArgumentException("module path required");
        return new Lp2Client(admittedAbsolutePath);
    }

    private Lp2Client(String modulePath) {
        if (!Lp2Native.ensureLoaded()) throw new IllegalStateException("native library: " + Lp2Native.loadError());
        handle = modulePath == null ? Lp2Native.open() : Lp2Native.openModule(modulePath);
        if (handle == 0) throw new IllegalStateException("native instance allocation failed");
        try {
        glueAbi = Lp2Native.glueAbi(handle);
        wireSchema = Lp2Native.wireSchema(handle);
        ptrBytes = Lp2Native.ptrBytes(handle);
        inCap = Lp2Native.inCap(handle);
        publicCap = Lp2Native.publicCap(handle);
        heldCap = Lp2Native.heldCap(handle);
        minPublicCap = Lp2Native.minPublicCap(handle);
        int[] facts = Lp2Native.nativeFacts(handle);
        adapterInputPtr = facts[1] == 1;
        // Exact-equality version contracts (never orderings).
        if (glueAbi != GLUE_ABI) throw new IllegalStateException("glue ABI " + glueAbi + " != 5");
        if (wireSchema != WIRE_SCHEMA) throw new IllegalStateException("wire schema " + wireSchema + " != " + WIRE_SCHEMA);
        if (minPublicCap != MIN_PUBLIC_CAP) throw new IllegalStateException("min public cap " + minPublicCap);
        if (ptrBytes != 8 || facts[0] != 8) throw new IllegalStateException("not a 64-bit ABI");
        if (!adapterInputPtr) throw new IllegalStateException("native input reservation missing");
        } catch (RuntimeException | Error error) { Lp2Native.release(handle); handle = 0; throw error; }
    }

    public byte[] checkpoint() { return Lp2Native.checkpoint(handle); }

    /** Restore is accepted only before the fresh instance has dispatched any request. */
    public int restore(byte[] checkpoint, long reload) { return Lp2Native.restore(handle, checkpoint, reload); }

    public int release() { int status = Lp2Native.release(handle); if (status == OK) handle = 0; return status; }
    public int lifecycle() { return Lp2Native.lifecycle(handle); }

    public int token() { return Lp2Native.callToken(handle); }

    public Init init() {
        Init r = new Init();
        r.status = Lp2Native.init(handle);
        r.lifecycle = Lp2Native.lifecycle(handle);
        r.ok = r.status == OK && r.lifecycle == READY;
        r.statusName = statusName(r.status);
        r.lifecycleName = lifecycleName(r.lifecycle);
        return r;
    }

    public Init dispose() {
        Init r = new Init();
        r.status = Lp2Native.dispose(handle);
        r.lifecycle = Lp2Native.lifecycle(handle);
        r.ok = r.status == OK;
        r.statusName = statusName(r.status);
        r.lifecycleName = lifecycleName(r.lifecycle);
        return r;
    }

    public Dispatch dispatch(byte[] request, int pubCap, int hCap) {
        Dispatch d = new Dispatch();
        Object[] out = Lp2Native.dispatch0(handle, request, pubCap, hCap);
        if (out == null) throw new IllegalStateException("JNI dispatch allocation failed");
        int[] m = (int[]) out[0];
        d.meta = m;
        d.status = m[Lp2Native.M_STATUS];
        d.token = m[Lp2Native.M_TOKEN];
        d.tokenBefore = m[Lp2Native.M_TOKEN_BEFORE];
        d.lifecycle = m[Lp2Native.M_LIFECYCLE];
        d.statusName = statusName(d.status);
        d.lifecycleName = lifecycleName(d.lifecycle);
        if (d.status == FRAME_INSTALLED || d.status == FRAME_REFUSED) {
            d.publicBytes = (byte[]) out[1];
            d.heldBytes = (byte[]) out[2];
            d.klass = d.status == FRAME_INSTALLED ? "installed" : "refused";
            // Host2 copy discipline + status-table-v2 packet contract.
            if (m[Lp2Native.M_OUT_STATUS_BEFORE] != d.status || m[Lp2Native.M_OUT_STATUS_AFTER] != d.status)
                d.hostContract = "output_status changed across the copy";
            else if (d.token != d.tokenBefore + 1) d.hostContract = "token did not advance by 1";
            else if (m[Lp2Native.M_PUBLIC_PTR_OK] != 1) d.hostContract = "public pointer missing";
            else if (d.publicBytes.length != m[Lp2Native.M_PUBLIC_LEN] || d.heldBytes.length != m[Lp2Native.M_HELD_LEN])
                d.hostContract = "copy length differs from token-checked length";
            else if ((m[Lp2Native.M_HELD_LEN] == 0) != (m[Lp2Native.M_HELD_PTR_OK] == 0)) d.hostContract = "held pointer/length";
            else if (m[Lp2Native.M_STALE_NEXT_STATUS] != E_STALE_TOKEN) d.hostContract = "token+1 not stale";
            else if (d.tokenBefore != 0 && m[Lp2Native.M_PREV_STATUS] != E_STALE_TOKEN) d.hostContract = "previous packet still valid";
            else if (d.status == FRAME_REFUSED && (d.publicBytes.length != MIN_PUBLIC_CAP || d.heldBytes.length != 0))
                d.hostContract = "refusal is not exactly " + MIN_PUBLIC_CAP + "/0";
            else if (d.status == FRAME_INSTALLED && (d.publicBytes.length < 1 || d.publicBytes.length > pubCap || d.heldBytes.length > hCap))
                d.hostContract = "installed sizes exceed caps";
            if (d.hostContract != null) d.klass = "error";
        } else if (d.status == E_BAD_INPUT_LENGTH || d.status == E_BAD_CAPS) {
            d.klass = "preflight";
        } else {
            d.klass = "error";
        }
        return d;
    }
}
