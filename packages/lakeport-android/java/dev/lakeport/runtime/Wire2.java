package dev.lakeport.runtime;

import java.math.BigInteger;
import java.nio.ByteBuffer;
import java.nio.CharBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.CharsetEncoder;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;

/** DTOs for the canonical shared C wire/Data codec and human-readable diagnostics.
 * JNI projects owned C values directly; no remote execution fallback.
 */
public final class Wire2 {
    private Wire2() {}

    public static final long RAW_MAGIC = 0x5452504cL; // "LPRT"
    public static final long FRAME_VERSION = 2;
    public static final long SCHEMA_VERSION = 3;
    public static final long RAW_MAX_BYTES = 0x7fffffffL;
    public static final int REJECTX_BYTES = 52;
    public static final long DATA_MAGIC = 0x5444504cL; // "LPDT"
    public static final long DATA_GRAMMAR_VERSION = 1;

    public static final int TAG_CAPTURE = 0x2400, TAG_ACK = 0x2401, TAG_PRESENTATION_FAILED = 0x2402,
            TAG_RECOVER = 0x2403, TAG_NAMED = 0x2404, TAG_DRAIN = 0x2405, TAG_RETIRE = 0x2406,
            TAG_INITIALIZE = 0x2407, TAG_REJECTX = 0x2500, TAG_HEADER = 0x2600, TAG_CREATE_TEXT = 0x2610,
            TAG_REMOVE = 0x2614,
            TAG_PLACE = 0x2615, TAG_SET_TEXT = 0x2616,
            TAG_PRESENTED = 0x2620, TAG_METADATA = 0x2630, TAG_APP_INFO = 0x2640,
            TAG_SNAPSHOT_HEADER = 0x2700, TAG_SNAPSHOT_IMAGE = 0x2701;

    static final String NS_RAW = "Lakeport.Web.Wire.Raw", NS_PACK = "Lakeport.Web.Wire2.Pack",
            NS_REQ = "Lakeport.Web.Wire2.Request2", NS_REPLY = "Lakeport.Web.Wire2.Reply2",
            NS_SNAP = "Lakeport.Web.Wire2.Snapshot", NS_REJECT = "Lakeport.Web.Wire2.Reject",
            NS_DATA = "Lakeport.DataCodec", NS_SIGNALS = "Lakeport.Signals";

    /* ============================================================================ errors */

    public static final class Wire2Error extends RuntimeException {
        private static final long serialVersionUID = 1L;
        public final String layer, code, lean;

        public Wire2Error(String layer, String code, String lean) {
            super(layer + ": " + code);
            this.layer = layer;
            this.code = code;
            this.lean = lean == null ? code : lean;
        }
    }

    static Wire2Error dataErr(String c) { return new Wire2Error("data", c, NS_DATA + ".Error." + c); }

    public static byte[] utf8(String s) {
        CharsetEncoder e = StandardCharsets.UTF_8.newEncoder().onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT);
        try {
            ByteBuffer bb = e.encode(CharBuffer.wrap(s));
            byte[] out = new byte[bb.remaining()];
            bb.get(out);
            return out;
        } catch (CharacterCodingException x) {
            throw new Wire2Error("encode", "malformedUTF16", "lone surrogate in text");
        }
    }

    private static final char[] HEX = "0123456789abcdef".toCharArray();

    public static String toHex(byte[] b) {
        char[] out = new char[b.length * 2];
        for (int k = 0; k < b.length; k++) {
            out[2 * k] = HEX[(b[k] >> 4) & 15];
            out[2 * k + 1] = HEX[b[k] & 15];
        }
        return new String(out);
    }

    public static byte[] fromHex(String h) {
        if (h.length() % 2 != 0) throw new Wire2Error("hex", "malformed", "malformed hex");
        byte[] out = new byte[h.length() / 2];
        for (int k = 0; k < out.length; k++) {
            int hi = Character.digit(h.charAt(2 * k), 16), lo = Character.digit(h.charAt(2 * k + 1), 16);
            if (hi < 0 || lo < 0) throw new Wire2Error("hex", "malformed", "malformed hex");
            out[k] = (byte) ((hi << 4) | lo);
        }
        return out;
    }

    /* ============================================================================ raw frame */

    public static final class RawRecord {
        public Term payload;
        public final long tag;
        public final long[] numbers;
        public final String[] texts;

        public RawRecord(long tag, long[] numbers, String[] texts) {
            this.tag = tag;
            this.numbers = numbers;
            this.texts = texts;
        }
    }

    public static final class RawFrame {
        public final long schemaVersion;
        public final List<RawRecord> records;

        RawFrame(long schemaVersion, List<RawRecord> records) {
            this.schemaVersion = schemaVersion;
            this.records = records;
        }
    }

    public static byte[] encodeRawFrame(long schemaVersion, List<RawRecord> records) {
        return NativeWire.rawEncode(schemaVersion,records.toArray(new RawRecord[0]));
    }

    /** Raw.decodeCount with the Lean decoder's error precedence. */
    public static RawFrame decodeRawFrame(byte[] b) {
        return NativeWire.rawDecode(b);
    }

    /* ============================================================================ Request2 */

    public static final String[] EVENT_KINDS = {"click", "input", "compositionStart", "compositionUpdate", "compositionEnd"};
    public static final String[] ORIGINS = {"captured", "resync"};

    public static final class Epoch {
        public final long owner, lifetime, reload;

        public Epoch(long owner, long lifetime, long reload) {
            this.owner = owner;
            this.lifetime = lifetime;
            this.reload = reload;
        }

        public boolean same(Epoch o) { return o != null && owner == o.owner && lifetime == o.lifetime && reload == o.reload; }

        public String key() { return owner + "/" + lifetime + "/" + reload; }
    }

    /** A Request2 payload (type: capture|ack|presentationFailed|recoverHostInvariant|named|drain|retire|initialize). */
    public static final class Payload {
        public NativeWire.Event event;
        public String type;
        public long serial, capturedGen, compSeq, generation, hostDeliveryCommit, messageId;
        public int kind, origin;
        public String text = "";
        public byte[] bytes;

        public static Payload of(String type) {
            Payload p = new Payload();
            p.type = type;
            return p;
        }

        public static Payload capture(long serial, long capturedGen) {
            Payload p = of("capture");
            p.serial = serial;
            p.capturedGen = capturedGen;
            return p;
        }

        public static Payload ack(long generation, long commit) {
            Payload p = of("ack");
            p.generation = generation;
            p.hostDeliveryCommit = commit;
            return p;
        }

        public static Payload named(long messageId, byte[] bytes) {
            Payload p = of("named");
            p.messageId = messageId;
            p.bytes = bytes;
            return p;
        }
    }

    public static final class Request {
        public final Epoch epoch;
        public final long transportSeq;
        public final Payload payload;

        public Request(Epoch epoch, long transportSeq, Payload payload) {
            this.epoch = epoch;
            this.transportSeq = transportSeq;
            this.payload = payload;
        }
    }

    public static RawRecord request2Record(Request r) {
        return decodeRawFrame(encodeRequest2(r)).records.get(0);
    }

    public static byte[] encodeRequest2(Request r) {
        return NativeWire.request(r,r.payload.event);
    }

    /* ============================================================================ DataCodec */

    public static final class Code {
        public final String tag;
        public final Code a, b;
        public final BigInteger id;

        Code(String tag, Code a, Code b, BigInteger id) {
            this.tag = tag;
            this.a = a;
            this.b = b;
            this.id = id;
        }

        public static final Code UNIT = new Code("unit", null, null, null), BOOL = new Code("bool", null, null, null),
                NAT = new Code("nat", null, null, null), INT = new Code("int", null, null, null),
                STRING = new Code("string", null, null, null), BYTES = new Code("bytes", null, null, null);

        public static Code prod(Code a, Code b) { return new Code("prod", a, b, null); }
        public static Code sum(Code a, Code b) { return new Code("sum", a, b, null); }
        public static Code list(Code a) { return new Code("list", a, null, null); }
        public static Code option(Code a) { return new Code("option", a, null, null); }
        public static Code handle(Code a) { return new Code("handle", a, null, null); }
        public static Code named(BigInteger id) { return new Code("named", null, null, id); }

        public boolean eq(Code o) {
            if (!tag.equals(o.tag)) return false;
            if (tag.equals("prod") || tag.equals("sum")) return a.eq(o.a) && b.eq(o.b);
            if (tag.equals("list") || tag.equals("option") || tag.equals("handle")) return a.eq(o.a);
            if (tag.equals("named")) return id.equals(o.id);
            return true;
        }
    }

    public static final class Handle {
        public BigInteger graphEpoch, moduleEpoch, namespaceId, owner, index, generation;
        public Code outputCode;
    }

    public static final class Term {
        public final String tag;
        public boolean value;
        public BigInteger n; // nat, or the signed value of an int
        public String s;
        public byte[] bytes;
        public Term a, b;
        public Handle h;
        public BigInteger id, ctorTag;

        Term(String tag) { this.tag = tag; }

        public static final Term UNIT = new Term("unit");

        public static Term unit() { return new Term("unit"); }
        public static Term bool(boolean v) { Term t = new Term("bool"); t.value = v; return t; }
        public static Term nat(long v) { Term t = new Term("nat"); t.n = BigInteger.valueOf(v); return t; }
        public static Term natBig(BigInteger v) { Term t = new Term("nat"); t.n = v; return t; }
        public static Term string(String v) { Term t = new Term("string"); t.s = v == null ? "" : v; return t; }
        public static Term bytes(byte[] v) { Term t = new Term("bytes"); t.bytes = v == null ? new byte[0] : v; return t; }
        public static Term pair(Term a, Term b) { Term t = new Term("pair"); t.a = a; t.b = b; return t; }
        public static Term left(Term inner) { Term t = new Term("left"); t.a = inner; return t; }
        public static Term left(Term inner, Code rightCode) { return left(inner); }
        public static Term right(Term inner) { Term t = new Term("right"); t.a = inner; return t; }
        public static Term right(Code leftCode, Term inner) { return right(inner); }
        public static Term nil() { return new Term("nil"); }
        public static Term cons(Term head, Term tail) { Term t = new Term("cons"); t.a = head; t.b = tail; return t; }
        public static Term none() { return new Term("none"); }
        public static Term none(Code elemCode) { return none(); }
        public static Term some(Term inner) { Term t = new Term("some"); t.a = inner; return t; }
    }

    public static final int LIMIT_MAX_BYTES = 512, EFFECT_LIMIT_MAX_BYTES = 1048576,
            LIMIT_MAX_DEPTH = 32, LIMIT_MAX_NAT_BYTES = 16;

    public static byte[] magnitude(BigInteger v) {
        if (v.signum() < 0) throw dataErr("tooLarge");
        byte[] be = v.toByteArray();
        int st = 0;
        while (st < be.length && be[st] == 0) st++;
        byte[] le = new byte[be.length - st];
        for (int k = 0; k < le.length; k++) le[k] = be[be.length - 1 - k];
        return le;
    }

    public static byte[] encodeDataPayload(BigInteger moduleEpoch, Code code, Term term) {
        return encodeDataPayload(moduleEpoch, code, term, LIMIT_MAX_BYTES);
    }

    public static byte[] encodeDataPayload(BigInteger moduleEpoch, Code code, Term term, int maxBytes) {
        return NativeWire.dataEncode(moduleEpoch,code,term,maxBytes);
    }

    public static final class DataPayload {
        public BigInteger moduleEpoch;
        public Code code;
        public Term term;
    }

    public static DataPayload decodeDataPayload(byte[] bytes) {
        return decodeDataPayload(bytes, LIMIT_MAX_BYTES);
    }

    public static DataPayload decodeDataPayload(byte[] bytes, int maxBytes) {
        return NativeWire.dataDecode(bytes,maxBytes);
    }

    /* ============================================================================ Reply2 */

    public static final String[] NO_COMMIT = {"denied", "noHandler", "observationOnly"};
    public static final String[] OUTCOMES = {"noCommit", "committed", "presented", "remounting", "retired"};
    public static final String[] PHASES = {"idle", "awaitAck", "awaitRemountAck", "retired"};
    public static final String[] READINESS = {"acceptExternal", "drainObserver", "halted"};
    public static final String[] MODES = {"publicOnly", "coordinator"};
    public static final String[] DISPOSITIONS = {"external", "observer", "adminConsumed", "skipped", "rejected", "deferred",
            "halted", "hostRejected"};
    public static final String[] DOMAIN_DIAGNOSTICS = {"denied", "counterCap", "formRequired", "staleEpoch", "staleReply",
            "unsupportedSchema", "keyReuse", "duplicate", "missingOwner"};
    public static final String[] DECLARATION_DIAGNOSTICS = {"deadOwner", "unboundOwner", "deadTarget", "unboundTarget",
            "unknownReaction", "unknownCode", "targetCode", "parameter", "capacity", "invariant"};
    public static final String[] LEGACY_METADATA = {"accepted", "denied", "noHandler"};

    static String at(String[] table, long i) { return i >= 0 && i < table.length ? table[(int) i] : null; }

    static String plainCategory(long c) {
        switch ((int) c) {
            case 2: return "rejected";
            case 3: return "semantic";
            case 4: return "fuel";
            case 5: return "schema";
            case 6: return "invalidView";
            case 7: return "resource";
            default: return null;
        }
    }

    /** Commit summary {commitId, count}; null for "none". */
    public static final class Summary {
        public final long commitId, count;

        Summary(long commitId, long count) {
            this.commitId = commitId;
            this.count = count;
        }
    }

    public static final class Header {
        public String outcome, noCommit;
        public Epoch epoch;
        public long generation, hostDeliveryCommit, nextTransportSeq, releasedThrough;
        public String phase, readiness;
        public Summary held, undispatched;
        public boolean inputConsumed;

        public String outcomeText() { return noCommit != null ? outcome + "(" + noCommit + ")" : outcome; }
    }

    public static final class Op {
        public String type;
        public Object[] element;
        public Object[] valueWrite;
        public long id;
        public boolean enabled;
        public String label, value, error;
        public Long parent; // null = root
        public long index;
    }

    public static final class Presented {
        public long commitId, index;
        public byte[] bytes;
    }

    public static final class Category {
        public String tag; // domain | subscription | rejected | semantic | ...
        public String reason; // for domain / subscription

        public String text() { return reason != null ? reason : tag; }
    }

    public static final class Diagnostic {
        public Category category;
        public long step;
        public String subjectTag; // none | tentative | oldLive
        public long tentativeIndex;
        public long graphEpoch, moduleEpoch, namespaceId, owner, index, generation;
        public Code outputCode;
    }

    public static final class Metadata {
        public String type; // legacy | app
        public String value; // legacy
        public String disposition;
        public Diagnostic diagnostic;
    }

    public static final class AppInfo {
        public String mode;
        public byte[] descriptor;
    }

    public static final class Message {
        public Header header;
        public List<Op> ops = new ArrayList<Op>();
        public List<Presented> presented = new ArrayList<Presented>();
        public Metadata metadata;
        public AppInfo appInfo;
    }

    public static Message decodeReply2Frame(RawFrame f) {
        return decodeReply2(encodeRawFrame(f.schemaVersion,f.records));
    }

    public static Message decodeReply2(byte[] bytes) {
        return NativeWire.reply(bytes);
    }

    /* ============================================================================ Snapshot (held) */

    public static final class Binding {
        public Epoch hostEpoch;
        public long requestSeq, generation, presentationCommit, appCommit, count, imageBytes;
    }

    public static final class Snapshot {
        public Binding binding;
        public List<byte[]> images = new ArrayList<byte[]>();
    }

    public static Snapshot decodeSnapshot(byte[] bytes) {
        return NativeWire.snapshot(bytes);
    }

    public static Snapshot decodeSnapshotOptional(byte[] bytes) { return bytes.length == 0 ? null : decodeSnapshot(bytes); }

    /* ============================================================================ RejectX */

    public static final String[] TRANSPORT = {"malformed", "epoch", "sequence", "deadTarget", "disabled", "wrongKind",
            "oldValueGeneration", "compositionSequence", "busy", "desync", "wrongPhase", "wrongAckPhase",
            "wrongAckGeneration", "wrongAckCommit", "wrongRecoveryGeneration", "retired"};
    public static final String[] CODEC_ERRORS = {"truncated", "badMagic", "badVersion", "badTag", "nonCanonicalNat",
            "malformedUTF8", "trailingBytes", "tooLarge", "tooDeep", "natTooWide"};
    public static final String[] RESOURCES = {"allocationExhausted", "wireValueOutOfRange", "identifierExhausted"};
    public static final String[] REQUEST_DECODE = {"rawTooLarge", "rawTruncated", "rawBadMagic", "rawBadVersion",
            "rawMalformedUTF8", "rawTrailingBytes", "rawImpossibleCount", "invalidSchema", "invalidRecord", "invalidKind",
            "invalidOrigin", "reservedWord", "packWrongCount", "packNonzeroPadding"};

    static String refusal(long code) {
        switch ((int) code) {
            case 0: return "busy";
            case 1: return "halted";
            case 2: return "deferred";
            case 3: return "routeWrongCode";
            case 4: return "routeUnknownCode";
            case 5: return "routeNoncanonical";
            case 6: return "routeStale";
            case 7: return "activationMissingCode";
            case 8: return "activationParameterCode";
            case 9: return "activationParameterIllTyped";
            case 256: return "legacyNoRoute";
            case 257: return "legacyInvalidMappedView";
            case 258: return "legacyEmptyDrain";
            case 259: return "legacyUnready";
            default: return null;
        }
    }

    static String legacyInbound(long code) {
        return code == 256 ? "wrongCode" : code == 257 ? "malformed" : code == 258 ? "unknownId" : null;
    }

    public static final class Reject {
        public String kind;
        public String reason; // transport/refused/resource/requestDecode/legacyInbound
        public String error; // inboundCodec / commandCodec
        public long index, needPublic, needHeld;
        public long[] fields;

        public String describe() {
            return describe(null);
        }

        public String describe(String payloadType) {
            boolean isDrain = "drain".equals(payloadType);
            if ("commandTooMany".equals(kind)) {
                String field = isDrain
                        ? "StyledApp.profile.drain.maxCount"
                        : (payloadType != null
                            ? "StyledApp.profile.input.maxCount"
                            : "StyledApp.profile.input.maxCount (or StyledApp.profile.drain.maxCount for drain calls)");
                String example = isDrain
                        ? "profile := ⟨⟨64, 131072⟩, ⟨128, 131072⟩⟩"
                        : "profile := ⟨⟨128, 131072⟩, ⟨64, 131072⟩⟩";
                return "commandTooMany: step emitted more commands than " + field
                        + " (default 64). Override `profile` on your StyledApp/ReactiveStyledApp/KeyedReactiveStyledApp"
                        + " record (e.g. `" + example + "`); see `lakeport docs command-limits`.";
            }
            if ("commandTotalTooLarge".equals(kind)) {
                String field = isDrain
                        ? "StyledApp.profile.drain.maxTotalBytes"
                        : (payloadType != null
                            ? "StyledApp.profile.input.maxTotalBytes"
                            : "StyledApp.profile.input.maxTotalBytes (or StyledApp.profile.drain.maxTotalBytes for drain calls)");
                String example = isDrain
                        ? "profile := ⟨⟨64, 131072⟩, ⟨64, 262144⟩⟩"
                        : "profile := ⟨⟨64, 262144⟩, ⟨64, 131072⟩⟩";
                return "commandTotalTooLarge: step encoded command bytes exceeded " + field
                        + " (default 131072 bytes). Override `profile` on your StyledApp/ReactiveStyledApp/KeyedReactiveStyledApp"
                        + " record (e.g. `" + example + "`); see `lakeport docs command-limits`.";
            }
            if (kind.equals("capacity")) return "capacity(needPublic " + needPublic + ", needHeld " + needHeld + ")";
            if (reason != null) return kind + ": " + reason;
            if (kind.equals("inboundCodec")) return "inboundCodec: " + error;
            if (kind.equals("commandNotCommand")) return "commandNotCommand #" + index;
            if (kind.equals("commandCodec")) return "commandCodec #" + index + ": " + error;
            return kind;
        }
    }

    static Reject plain(String kind, String name, long a, long b) {
        if (a != 0 || b != 0 || name == null) return null;
        Reject r = new Reject();
        r.kind = kind;
        r.reason = name;
        return r;
    }

    public static Reject rejectReasonFromFields(long kind, long code, long a, long b) {
        Reject r = new Reject();
        switch ((int) kind) {
            case 0: return plain("transport", at(TRANSPORT, code), a, b);
            case 1: return plain("refused", refusal(code), a, b);
            case 2:
                if (a != 0 || b != 0 || at(CODEC_ERRORS, code) == null) return null;
                r.kind = "inboundCodec"; r.error = CODEC_ERRORS[(int) code]; return r;
            case 3: if (code == 0 && a == 0 && b == 0) { r.kind = "wrongModuleEpoch"; return r; } return null;
            case 4: if (code == 0 && a == 0 && b == 0) { r.kind = "commandTooMany"; return r; } return null;
            case 5: if (code == 0 && b == 0) { r.kind = "commandNotCommand"; r.index = a; return r; } return null;
            case 6:
                if (b != 0 || at(CODEC_ERRORS, code) == null) return null;
                r.kind = "commandCodec"; r.index = a; r.error = CODEC_ERRORS[(int) code]; return r;
            case 7: if (code == 0 && a == 0 && b == 0) { r.kind = "commandTotalTooLarge"; return r; } return null;
            case 8: return plain("resource", at(RESOURCES, code), a, b);
            case 9: if (code == 0) { r.kind = "capacity"; r.needPublic = a; r.needHeld = b; return r; } return null;
            case 10: return plain("requestDecode", at(REQUEST_DECODE, code), a, b);
            case 11: return plain("legacyInbound", legacyInbound(code), a, b);
            default: return null;
        }
    }

    public static Reject decodeRejectX(byte[] bytes) { return NativeWire.reject(bytes); }


    public static byte[] encodeRejectX(long[] fields) {
        List<RawRecord> one = new ArrayList<RawRecord>();
        one.add(new RawRecord(TAG_REJECTX, new long[] {fields[0], fields[1], fields[2], fields[3], 0, 0}, new String[0]));
        return encodeRawFrame(SCHEMA_VERSION, one);
    }

    /* ============================================================================ Lean repr renderers */

    static String leanQuote(String s) {
        StringBuilder o = new StringBuilder("\"");
        for (int k = 0; k < s.length(); ) {
            int c = s.codePointAt(k);
            k += Character.charCount(c);
            if (c == '"') o.append("\\\"");
            else if (c == '\\') o.append("\\\\");
            else if (c == '\n') o.append("\\n");
            else if (c == '\t') o.append("\\t");
            else if (c < 0x20 || c == 0x7f) o.append(String.format("\\x%02x", c));
            else o.appendCodePoint(c);
        }
        return o.append('"').toString();
    }

    static final String R = NS_REPLY;

    static String struct(String... kv) {
        StringBuilder b = new StringBuilder("{ ");
        for (int k = 0; k < kv.length; k += 2) {
            if (k > 0) b.append(", ");
            b.append(kv[k]).append(" := ").append(kv[k + 1]);
        }
        return b.append(" }").toString();
    }

    static String bytesRepr(byte[] bs) {
        StringBuilder b = new StringBuilder("[");
        for (int k = 0; k < bs.length; k++) {
            if (k > 0) b.append(", ");
            b.append(bs[k] & 0xff);
        }
        return b.append(']').toString();
    }

    static String epochRepr(Epoch e) { return struct("owner", "" + e.owner, "lifetime", "" + e.lifetime, "reload", "" + e.reload); }

    static String reprDataCode(Code c, boolean arg) {
        String D = NS_SIGNALS + ".DataCode", s;
        String t = c.tag;
        if (t.equals("prod") || t.equals("sum")) s = D + "." + t + " " + reprDataCode(c.a, true) + " " + reprDataCode(c.b, true);
        else if (t.equals("list") || t.equals("option") || t.equals("handle")) s = D + "." + t + " " + reprDataCode(c.a, true);
        else if (t.equals("named")) s = D + ".named " + c.id;
        else s = D + "." + t;
        return arg ? "(" + s + ")" : s;
    }

    static String sumRepr(Summary v) { return v == null ? "none" : "some " + struct("commitId", "" + v.commitId, "count", "" + v.count); }

    static String reprHeader(Header h) {
        String outcome = h.outcome.equals("noCommit") ? R + ".Outcome.noCommit (" + R + ".NoCommit." + h.noCommit + ")"
                : R + ".Outcome." + h.outcome;
        return struct("outcome", outcome, "epoch", epochRepr(h.epoch), "generation", "" + h.generation,
                "hostDeliveryCommit", "" + h.hostDeliveryCommit, "nextTransportSeq", "" + h.nextTransportSeq,
                "phase", R + ".Phase." + h.phase, "releasedThrough", "" + h.releasedThrough, "held", sumRepr(h.held),
                "undispatched", sumRepr(h.undispatched), "inputConsumed", "" + h.inputConsumed,
                "readiness", R + ".Readiness." + h.readiness);
    }

    static String optArg(String v) { return v == null ? "none" : "(some " + leanQuote(v) + ")"; }

    public static String reprOp(Op op) {
        String O = R + ".Op." + op.type;
        String t = op.type;
        if (t.equals("createText") || t.equals("setText")) return O + " " + op.id + " " + leanQuote(op.value);
        if (t.equals("remove")) return O + " " + op.id;
        if (t.equals("place")) return O + " " + op.id + " " + (op.parent == null ? "none" : "(some " + op.parent + ")") + " " + op.index;
        return O;
    }

    static String reprCategory(Category c) {
        if (c.tag.equals("domain")) return R + ".AbortCategory.domain (" + R + ".DomainDiagnostic." + c.reason + ")";
        if (c.tag.equals("subscription")) return R + ".AbortCategory.subscription (" + R + ".DeclarationDiagnostic." + c.reason + ")";
        return R + ".AbortCategory." + c.tag;
    }

    static String reprSubject(Diagnostic d) {
        if (d.subjectTag.equals("none")) return R + ".Subject.none";
        if (d.subjectTag.equals("tentative")) return R + ".Subject.tentative " + d.tentativeIndex;
        return R + ".Subject.oldLive " + struct("graphEpoch", "" + d.graphEpoch, "moduleEpoch", "" + d.moduleEpoch,
                "namespaceId", "" + d.namespaceId, "owner", "" + d.owner, "index", "" + d.index, "generation", "" + d.generation,
                "outputCode", reprDataCode(d.outputCode, false));
    }

    static String reprMetadata(Metadata m) {
        if (m.type.equals("legacy")) return R + ".Metadata.legacy (" + R + ".LegacyMetadata." + m.value + ")";
        String d = m.diagnostic == null ? "none" : "(some " + struct("category", reprCategory(m.diagnostic.category),
                "step", "" + m.diagnostic.step, "subject", reprSubject(m.diagnostic)) + ")";
        return R + ".Metadata.app (" + R + ".Disposition." + m.disposition + ") " + d;
    }

    public static String reprReply2(Message msg) {
        StringBuilder ops = new StringBuilder("[");
        for (int k = 0; k < msg.ops.size(); k++) ops.append(k > 0 ? ", " : "").append(reprOp(msg.ops.get(k)));
        ops.append(']');
        StringBuilder pres = new StringBuilder("[");
        for (int k = 0; k < msg.presented.size(); k++) {
            Presented p = msg.presented.get(k);
            pres.append(k > 0 ? ", " : "").append(struct("commitId", "" + p.commitId, "index", "" + p.index, "bytes", bytesRepr(p.bytes)));
        }
        pres.append(']');
        String md = msg.metadata == null ? "none" : "some (" + reprMetadata(msg.metadata) + ")";
        String ai = msg.appInfo == null ? "none"
                : "some " + struct("mode", R + ".Mode." + msg.appInfo.mode, "descriptor", bytesRepr(msg.appInfo.descriptor));
        return struct("header", reprHeader(msg.header), "ops", ops.toString(), "presented", pres.toString(), "metadata", md,
                "appInfo", ai);
    }

    public static String reprSnapshotOptional(Snapshot s) {
        if (s == null) return "none";
        Binding b = s.binding;
        StringBuilder imgs = new StringBuilder("[");
        for (int k = 0; k < s.images.size(); k++) imgs.append(k > 0 ? ", " : "").append(bytesRepr(s.images.get(k)));
        imgs.append(']');
        return "some " + struct("binding", struct("hostEpoch", epochRepr(b.hostEpoch), "requestSeq", "" + b.requestSeq,
                "generation", "" + b.generation, "presentationCommit", "" + b.presentationCommit, "appCommit", "" + b.appCommit,
                "count", "" + b.count, "imageBytes", "" + b.imageBytes), "images", imgs.toString());
    }

    public static String reprPublicDecoded(byte[] bytes) {
        try {
            return reprReply2(decodeReply2(bytes));
        } catch (Wire2Error e) {
            return "reply-decode-error: " + e.lean;
        }
    }

    public static String reprHeldDecoded(byte[] bytes) {
        try {
            return reprSnapshotOptional(decodeSnapshotOptional(bytes));
        } catch (Wire2Error e) {
            return "snapshot-decode-error: " + e.lean;
        }
    }

    public static String normalizeRepr(String s) { return s.replaceAll("\\s+", " ").trim(); }

    /** Human description of a request payload (telemetry). */
    public static String describePayload(Payload p) {
        if (p == null) return "undecodable";
        if (p.type.equals("capture")) return "capture serial " + p.serial + " gen " + p.capturedGen + " (" + EVENT_KINDS[p.kind] + ")";
        if (p.type.equals("ack")) return "ack gen " + p.generation + " commit " + p.hostDeliveryCommit;
        if (p.type.equals("named")) return "named " + p.messageId + " (" + p.bytes.length + " bytes)";
        return p.type;
    }
}
