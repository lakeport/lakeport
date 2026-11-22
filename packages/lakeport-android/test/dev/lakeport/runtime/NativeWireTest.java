package dev.lakeport.runtime;

import java.util.Arrays;

/** Exercises the actual shared C encoder through JNI, never a Java wire oracle. */
public final class NativeWireTest {
    private NativeWireTest() {}
    private static void check(boolean v) { if (!v) throw new AssertionError(); }
    private static byte[] capture(NativeWire.Event e) {
        return NativeWire.request(new Wire2.Request(new Wire2.Epoch(1, 2, 3), 4,
                Wire2.Payload.capture(5, 6)), e);
    }
    private static byte[] raw(Wire2.Term term) {
        Wire2.RawRecord r = new Wire2.RawRecord(999, new long[0], new String[0]);
        r.payload = term;
        return Wire2.encodeRawFrame(Wire2.SCHEMA_VERSION, java.util.Collections.singletonList(r));
    }
    private static void refuseRaw(Wire2.Term term) {
        try { raw(term); } catch (IllegalArgumentException expected) { return; }
        throw new AssertionError("Raw bounds accepted");
    }
    private static void rawBounds() {
        // Raw structural naturals are arbitrary width within the Raw byte cap.
        java.math.BigInteger large = java.math.BigInteger.ONE.shiftLeft(2048);
        for (Wire2.Term term : new Wire2.Term[] {Wire2.Term.natBig(large), Wire2.Term.UNIT}) {
            byte[] bytes = raw(term);
            check(Arrays.equals(bytes, raw(Wire2.decodeRawFrame(bytes).records.get(0).payload)));
        }
        Wire2.Term negative = new Wire2.Term("int"); negative.n = large.negate();
        byte[] signed = raw(negative);
        check(negative.n.equals(Wire2.decodeRawFrame(signed).records.get(0).payload.n));
        Wire2.Term deep = Wire2.Term.UNIT;
        for (int i = 1; i < 512; i++) deep = Wire2.Term.some(deep);
        byte[] boundary = raw(deep);
        check(Arrays.equals(boundary, raw(Wire2.decodeRawFrame(boundary).records.get(0).payload)));
        refuseRaw(Wire2.Term.some(deep));
        Wire2.Term cycle = Wire2.Term.some(null); cycle.a = cycle; refuseRaw(cycle);
        Wire2.Term blob = new Wire2.Term("bytes"); blob.bytes = new byte[1048577];
        byte[] bigBlob = raw(blob);
        check(Wire2.decodeRawFrame(bigBlob).records.get(0).payload.bytes.length == blob.bytes.length);
    }
    public static void main(String[] args) {
        rawBounds();
        byte[][] frames = new byte[17][];
        for (int kind = 0; kind < 17; kind++) {
            NativeWire.Event event = new NativeWire.Event();
            event.kind = kind;
            event.pointer.id = 7; event.pointer.x = -123; event.pointer.y = 456;
            event.pointer.pressure = 999; event.pointer.control = true;
            event.key = "Enter\u0000🚀"; event.code = "Enter"; event.repeat = true;
            event.x = -987; event.deltaY = 123; event.scale = 1000;
            event.contacts = new NativeWire.Pointer[] {event.pointer};
            frames[kind] = capture(event);
            check(frames[kind].length > 16 && frames[kind][4] == 2);
            Wire2.RawFrame raw=Wire2.decodeRawFrame(frames[kind]);
            check(raw.records.get(0).numbers[5]==6&&raw.records.get(0).numbers[6]==5);
            check(raw.records.get(0).payload!=null);
            check(Arrays.equals(frames[kind],Wire2.encodeRawFrame(raw.schemaVersion,raw.records)));
            for (int previous = 0; previous < kind; previous++)
                check(!Arrays.equals(frames[kind], frames[previous]));
        }
        for(int kind=0;kind<5;kind++) {
            Wire2.Payload p=Wire2.Payload.capture(55,66);p.kind=kind;p.compSeq=77;p.origin=1;p.text="legacy\u0000🚀";
            Wire2.Request request=new Wire2.Request(new Wire2.Epoch(1,2,3),4,p);
            Wire2.RawRecord decoded=Wire2.request2Record(request);
            check(decoded.numbers[7]==kind&&decoded.numbers[6]==55&&decoded.numbers[5]==66);
            check(decoded.numbers[8]==77&&decoded.numbers[9]==1&&p.text.equals(decoded.texts[0]));
        }
        NativeWire.Event e = new NativeWire.Event(); e.kind = 5; e.key = "a\u0000b";
        byte[] withNul = capture(e); e.key = "a";
        check(!Arrays.equals(withNul, capture(e)));
        e.key = "x".repeat(70000); check(capture(e).length > 65536);
        e.kind = 17;
        try { capture(e); throw new AssertionError("invalid event accepted"); }
        catch (IllegalArgumentException expected) { /* checked DTO */ }
        e.kind = 1; e.pointer.id = -1;
        try { capture(e); throw new AssertionError("negative natural accepted"); }
        catch (IllegalArgumentException expected) { /* checked DTO */ }
        e.kind = 5; e.key = "\ud800";
        try { capture(e); throw new AssertionError("unpaired surrogate accepted"); }
        catch (IllegalArgumentException expected) { /* standard UTF-8 */ }
        System.out.println("NativeWireTest: PASS (17 event variants, NUL, >64KiB, checked refusal)");
    }
}
