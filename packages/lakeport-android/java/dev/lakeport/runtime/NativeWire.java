package dev.lakeport.runtime;

/** Checked DTO boundary to the canonical C11 Request2 encoder. No Java byte codec. */
public final class NativeWire {
    private NativeWire() {}
    public static final class Pointer {
        public long id, x, y, buttons, pressure;
        public boolean shift, control, alt, meta;
    }
    /** Ordinals are Core.Element.EventKind (0 through 16). Coordinates are fixed-point integers. */
    public static final class Event {
        public int kind;
        public Pointer pointer = new Pointer();
        public String key = "", code = "";
        public boolean repeat;
        public long x, y, deltaX, deltaY, scale;
        public Pointer[] contacts = new Pointer[0];
    }
    public static byte[] request(Wire2.Request request, Event event) {
        if (!Lp2Native.ensureLoaded()) throw new IllegalStateException(Lp2Native.loadError());
        return request0(request, event);
    }
    public static Wire2.Reject reject(byte[] bytes) {
        loaded();long[] n=reject0(bytes);Wire2.Reject r=Wire2.rejectReasonFromFields(n[0],n[1],n[2],n[3]);r.fields=n;return r;
    }
    private static native long[] reject0(byte[] bytes);
    public static Wire2.Message reply(byte[] bytes) { loaded(); return reply0(bytes); }
    public static Wire2.Snapshot snapshot(byte[] bytes) { loaded(); return snapshot0(bytes); }
    private static void loaded() { if (!Lp2Native.ensureLoaded()) throw new IllegalStateException(Lp2Native.loadError()); }
    private static native Wire2.Message reply0(byte[] bytes);
    private static native Wire2.Snapshot snapshot0(byte[] bytes);
    // These factories project already validated native values; they do not parse a wire format.
    private static Wire2.Message message(long[] n) {
        Wire2.Message m = new Wire2.Message(); Wire2.Header h = new Wire2.Header(); m.header=h;
        h.outcome=Wire2.OUTCOMES[(int)n[0]]; h.noCommit=n[0]==0?Wire2.NO_COMMIT[(int)n[1]]:null;
        h.epoch=new Wire2.Epoch(n[2],n[3],n[4]); h.generation=n[5]; h.hostDeliveryCommit=n[6];
        h.nextTransportSeq=n[7]; h.phase=Wire2.PHASES[(int)n[8]]; h.releasedThrough=n[9];
        h.held=n[10]==0?null:new Wire2.Summary(n[11],n[12]);
        h.undispatched=n[13]==0?null:new Wire2.Summary(n[14],n[15]);
        h.inputConsumed=n[16]!=0; h.readiness=Wire2.READINESS[(int)n[17]]; return m;
    }
    private static Wire2.Op op(String kind,long id,boolean enabled,Long parent,long index,String label,String value,String error,Object[] element,Object[] policy) {
        Wire2.Op o=new Wire2.Op(); o.type=kind;
        o.id=id;o.enabled=enabled;o.parent=parent;o.index=index;o.label=label;o.value=value;o.error=error;o.element=element;o.valueWrite=policy;return o;
    }
    private static void metadataDto(Wire2.Message message,long[] n,Wire2.Code code) {
        Wire2.Metadata m=new Wire2.Metadata();message.metadata=m;
        m.type=n[0]==1?"legacy":"app";
        if(n[0]==1){m.value=Wire2.LEGACY_METADATA[(int)n[2]];return;}
        m.disposition=Wire2.DISPOSITIONS[(int)n[1]];
        if(n[3]==0)return;
        Wire2.Diagnostic d=new Wire2.Diagnostic();m.diagnostic=d;
        d.category=new Wire2.Category();
        d.category.tag=n[4]==0?"domain":n[4]==1?"subscription":Wire2.plainCategory(n[4]);
        d.category.reason=n[4]==0?Wire2.DOMAIN_DIAGNOSTICS[(int)n[5]]:n[4]==1?Wire2.DECLARATION_DIAGNOSTICS[(int)n[5]]:null;
        d.step=n[6];d.subjectTag=new String[]{"none","oldLive","tentative"}[(int)n[7]];d.tentativeIndex=n[8];
        d.graphEpoch=n[9];d.moduleEpoch=n[10];d.namespaceId=n[11];d.owner=n[12];d.index=n[13];d.generation=n[14];d.outputCode=code;
    }
    private static void appInfoDto(Wire2.Message message,long mode,byte[] descriptor) {
        Wire2.AppInfo a=new Wire2.AppInfo();message.appInfo=a;a.mode=Wire2.MODES[(int)mode];a.descriptor=descriptor;
    }
    private static void addOp(Wire2.Message m,Wire2.Op o) { m.ops.add(o); }
    private static void presented(Wire2.Message m,long commit,long index,byte[] bytes) {
        Wire2.Presented p=new Wire2.Presented();p.commitId=commit;p.index=index;p.bytes=bytes;m.presented.add(p);
    }
    private static Wire2.Snapshot snapshotDto(long[] n,byte[][] images) {
        Wire2.Snapshot s=new Wire2.Snapshot(); Wire2.Binding b=new Wire2.Binding();s.binding=b;
        b.hostEpoch=new Wire2.Epoch(n[0],n[1],n[2]);b.requestSeq=n[3];b.generation=n[4];
        b.presentationCommit=n[5];b.appCommit=n[6];b.count=n[7];b.imageBytes=n[8];
        java.util.Collections.addAll(s.images,images);return s;
    }
    public static native ViewMirror.Node[] mirrorNodes(long handle);
    public static native void mirrorObserve(long handle,long id,long generation,String text);
    public static native long mirrorOpen();
    public static native void mirrorClose(long handle);
    public static native ViewMirror.Node[] mirrorInstall(long handle,byte[] reply,boolean reset);
    private static ViewMirror.Node nodeDto(long id,int kind,long parent,long[] children,boolean enabled,String label,String value,String error,Object[] element) {
        ViewMirror.Node n=new ViewMirror.Node(id,element==null?"text":"element");
        n.parent=parent<0?null:parent; for(long child:children)n.children.add(child);
        n.enabled=enabled;n.label=label;n.value=value;n.error=error;n.element=element;return n;
    }
    static byte[] dataEncode(java.math.BigInteger epoch,Wire2.Code code,Wire2.Term term,int cap) { loaded();return dataEncode0(epoch,code,term,cap); }
    static Wire2.DataPayload dataDecode(byte[] bytes,int cap) { loaded();return dataDecode0(bytes,cap); }
    private static native byte[] dataEncode0(java.math.BigInteger epoch,Wire2.Code code,Wire2.Term term,int cap);
    private static native Wire2.DataPayload dataDecode0(byte[] bytes,int cap);
    private static void dataError(String reason) { throw Wire2.dataErr(reason.startsWith("data.")?reason.substring(5):reason); }
    private static byte[] natBytes(java.math.BigInteger n) { return Wire2.magnitude(n); }
    private static java.math.BigInteger nat(byte[] le) {
        byte[] be=new byte[le.length];for(int i=0;i<le.length;i++)be[i]=le[le.length-1-i];
        return new java.math.BigInteger(1,be);
    }
    private static Wire2.Code codeDto(int tag,Wire2.Code a,Wire2.Code b,byte[] id) {
        return new Wire2.Code(new String[]{"unit","bool","nat","int","string","bytes","prod","sum","list","option","handle","named"}[tag],a,b,nat(id));
    }
    private static Wire2.Term termDto(int tag,byte[] n,byte[] n2,byte[] blob,Wire2.Term a,Wire2.Term b,byte[][] hn,Wire2.Code code) {
        Wire2.Term t=new Wire2.Term(new String[]{"unit","bool","bool","nat","int","int","string","bytes","pair","left","right","nil","cons","none","some","handle","ctor"}[tag]);
        t.a=a;t.b=b;t.n=nat(n);if(tag==5)t.n=t.n.negate().subtract(java.math.BigInteger.ONE);
        t.value=tag==2;t.bytes=blob;if(tag==6)t.s=new String(blob,java.nio.charset.StandardCharsets.UTF_8);
        if(tag==16){t.id=nat(n);t.ctorTag=nat(n2);}
        if(tag==15){t.h=new Wire2.Handle();t.h.graphEpoch=nat(hn[0]);t.h.moduleEpoch=nat(hn[1]);t.h.namespaceId=nat(hn[2]);t.h.owner=nat(hn[3]);t.h.index=nat(hn[4]);t.h.generation=nat(hn[5]);t.h.outputCode=code;}
        return t;
    }
    private static Wire2.DataPayload dataDto(byte[] epoch,Wire2.Code code,Wire2.Term term) {
        Wire2.DataPayload p=new Wire2.DataPayload();p.moduleEpoch=nat(epoch);p.code=code;p.term=term;return p;
    }
    public static long rawFrameExtent(byte[] bytes) { loaded();return rawFrameExtent0(bytes); }
    private static native long rawFrameExtent0(byte[] bytes);
    static byte[] rawEncode(long schema,Wire2.RawRecord[] records) { loaded();return rawEncode0(schema,records); }
    static Wire2.RawFrame rawDecode(byte[] bytes) { loaded();return rawDecode0(bytes); }
    private static Wire2.RawRecord rawRecord(long tag,long[] nums,String[] texts,Wire2.Term payload) {
        Wire2.RawRecord r=new Wire2.RawRecord(tag,nums,texts);r.payload=payload;return r;
    }
    private static Wire2.RawFrame rawFrame(long schema,Wire2.RawRecord[] records) {
        return new Wire2.RawFrame(schema,java.util.Arrays.asList(records));
    }
    private static native byte[] rawEncode0(long schema,Wire2.RawRecord[] records);
    private static native Wire2.RawFrame rawDecode0(byte[] bytes);
    private static native byte[] request0(Wire2.Request request, Event event);
}
