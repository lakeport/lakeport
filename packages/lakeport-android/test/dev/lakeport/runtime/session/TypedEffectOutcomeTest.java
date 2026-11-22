package dev.lakeport.runtime.session;

import dev.lakeport.runtime.Wire2;
import java.util.concurrent.atomic.AtomicReference;

/** Actual tuple outcomes, using explicitly injected platform models. */
public final class TypedEffectOutcomeTest {
    private static int checks;
    private static void check(boolean yes) {
        checks++;
        if (!yes) throw new AssertionError("check " + checks);
    }
    private static final class Model implements HostEffects.Platform {
        String value;
        RuntimeException failure;
        void attempt() { if (failure != null) throw failure; }
        public String kvGet(String key) { attempt(); return value; }
        public void kvSet(String key, String text) { attempt(); value = text; }
        public void kvDelete(String key) { attempt(); value = null; }
        public String clipboardRead() { attempt(); return value; }
        public void clipboardWrite(String text) { attempt(); }
        public void haptics(int style) { attempt(); }
    }
    private static HostEffects.TupleResponse run(int op, String a, String b, HostEffects.Platform p) {
        AtomicReference<byte[]> out = new AtomicReference<>();
        HostEffects.execute(HostEffects.tryDecodeRequest(HostEffects.encodeTupleRequest(op, 42, a, b)),
                p, (r, delay) -> r.run(), (id, bytes) -> out.set(bytes));
        return HostEffects.decodeTupleResponse(out.get());
    }
    private static void invalid(long tag, long status, String body) {
        Wire2.Code code = Wire2.Code.prod(Wire2.Code.NAT, Wire2.Code.prod(Wire2.Code.NAT,
                Wire2.Code.prod(Wire2.Code.NAT, Wire2.Code.STRING)));
        byte[] wire = Wire2.encodeDataPayload(HostEffects.MODULE_EPOCH, code,
                Wire2.Term.pair(Wire2.Term.nat(tag), Wire2.Term.pair(Wire2.Term.nat(42),
                        Wire2.Term.pair(Wire2.Term.nat(status), Wire2.Term.string(body)))),
                Wire2.EFFECT_LIMIT_MAX_BYTES);
        boolean refused = false;
        try { HostEffects.decodeTupleResponse(wire); }
        catch (IllegalArgumentException expected) { refused = true; }
        check(refused);
    }
    public static void main(String[] args) {
        Model p = new Model();
        String key = "key\0🚀";
        check(run(3, key, "", p).statusOrFound == 0);
        check(run(4, key, "", p).statusOrFound == 0);
        check(run(3, key, "", p).statusOrFound == 1);
        check(run(3, key, "", p).payload.isEmpty());
        p.value = "A\0🚀é";
        check(run(3, key, "", p).payload.equals(p.value));
        RuntimeException[] errors = {new UnsupportedOperationException(), new SecurityException(),
                new HostEffects.PlatformFailure(3, "quota"), new IllegalStateException()};
        for (int i = 0; i < errors.length; i++) {
            p.failure = errors[i];
            HostEffects.TupleResponse read = run(3, key, "", p);
            check(read.statusOrFound == i + 2 && read.payload.isEmpty());
            for (int op : new int[]{4, 5, 7, 8}) {
                HostEffects.TupleResponse r = run(op, op == 8 ? "light" : key, "", p);
                check(r.statusOrFound == i + 1);
                check(r.payload.equals(op == 4 || op == 5 ? key : ""));
            }
        }
        check(run(3, key, "", null).statusOrFound == 2);
        check(run(7, "text", "", null).statusOrFound == 1);
        check(run(8, "light", "", null).statusOrFound == 1);
        invalid(2, 0, "nonempty");
        invalid(2, 2, "nonempty");
        invalid(2, 6, "");
        invalid(3, 5, key);
        invalid(5, 1, "nonempty");
        invalid(6, 4, "nonempty");
        invalid(4, 1, "");
        invalid(2, 4294967296L, "");
        invalid(4294967298L, 0, "");
        System.out.println("typed effect outcomes: PASS (" + checks + " checks)");
    }
}
