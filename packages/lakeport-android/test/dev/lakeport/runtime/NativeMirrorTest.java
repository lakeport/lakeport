package dev.lakeport.runtime;
import java.nio.file.Files;
import java.nio.file.Path;
/** Runs against a canonical-C-produced Raw2 fixture; no Java physical encoder. */
public final class NativeMirrorTest {
    private NativeMirrorTest() {}
    private static Wire2.RawRecord group(long id) {
        Wire2.Op op=new Wire2.Op();op.type="createElement";op.enabled=true;
        Wire2.RawRecord r=new Wire2.RawRecord(0x261a,new long[]{id},new String[0]);
        r.payload=PresentationFixture.wire(op,MirrorFixture.props(0));return r;
    }
    private static byte[] fixture() {
        return Wire2.encodeRawFrame(3,java.util.List.of(
            new Wire2.RawRecord(Wire2.TAG_HEADER,new long[]{1,0,1,2,3,4,0,1,1,0,1,0,0,0,0,0,1,0},new String[0]),
            group(1),
            new Wire2.RawRecord(Wire2.TAG_PLACE,new long[]{1,0,0,0},new String[0])));
    }
    private static byte[] semantic(long[] header, Wire2.RawRecord... tail) {
        java.util.ArrayList<Wire2.RawRecord> records=new java.util.ArrayList<>();
        records.add(new Wire2.RawRecord(Wire2.TAG_HEADER,header,new String[0]));
        java.util.Collections.addAll(records,tail);
        return Wire2.encodeRawFrame(3,records); // Structural authoring deliberately admits negatives.
    }
    private static Wire2.RawRecord command(long commit,long index) {
        return new Wire2.RawRecord(Wire2.TAG_PRESENTED,new long[]{commit,index,0},new String[0]);
    }
    private static void semanticAdmission() {
        long[] committed={1,0,1,2,3,4,7,8,1,6,1,7,1,0,0,0,1,0};
        long[] presented={2,0,1,2,3,4,7,8,0,7,0,0,0,0,0,0,1,0};
        // A committed nonempty held batch remains above its release watermark.
        Wire2.decodeReply2(semantic(committed,group(9)));
        Wire2.decodeReply2(semantic(presented,command(7,0),command(7,1)));
        java.util.ArrayList<byte[]> bad=new java.util.ArrayList<>();
        long[] corrective=committed.clone();corrective[0]=0;corrective[12]=0;
        Wire2.decodeReply2(semantic(corrective,group(9)));
        corrective[12]=1;bad.add(semantic(corrective,group(9)));
        for(int[] mutant:new int[][]{{8,0},{11,6},{9,8},{9,7},{0,2}}) {
            long[] h=committed.clone();h[mutant[0]]=mutant[1];bad.add(semantic(h,group(9)));
        }
        bad.add(semantic(presented,command(6,0)));
        bad.add(semantic(presented,command(7,1)));
        bad.add(semantic(presented,command(7,0),command(7,0)));
        bad.add(semantic(presented,command(7,0),new Wire2.RawRecord(Wire2.TAG_APP_INFO,new long[]{0,0},new String[0])));
        long[] zero=presented.clone();zero[6]=0;zero[9]=0;bad.add(semantic(zero,command(0,0)));
        long[] unreleased=presented.clone();unreleased[9]=6;bad.add(semantic(unreleased,command(7,0)));
        bad.add(semantic(presented,group(9)));
        try(ViewMirror mirror=new ViewMirror()) {
            mirror.install(fixture(),false);
            for(byte[] bytes:bad) for(boolean reset:new boolean[]{false,true}) {
                ViewMirror.Node prior=mirror.get(1);long handle=mirror.nativeHandle();
                try {Wire2.decodeReply2(bytes);throw new AssertionError("semantic DTO accepted");}
                catch(IllegalArgumentException expected) {}
                try {mirror.install(bytes,reset);throw new AssertionError("semantic install accepted");}
                catch(IllegalArgumentException expected) {}
                if(mirror.nativeHandle()!=handle||mirror.size()!=1||mirror.get(1)!=prior||mirror.roots().get(0)!=prior)
                    throw new AssertionError("semantic refusal changed accepted projection");
                // Reproject actual native state with a valid no-op presentation to detect native partial mutation.
                mirror.install(semantic(presented),false);
                ViewMirror.Node current=mirror.get(1);
                if(mirror.size()!=1||current.id!=prior.id||!current.type.equals(prior.type)||
                   !java.util.Objects.equals(current.parent,prior.parent)||!current.children.equals(prior.children)||
                   current.enabled!=prior.enabled||!java.util.Objects.equals(current.label,prior.label)||
                   !java.util.Objects.equals(current.value,prior.value)||!java.util.Objects.equals(current.error,prior.error)||
                   !java.util.Arrays.deepEquals(current.element,prior.element))
                    throw new AssertionError("semantic refusal changed native state");
            }
        }
        System.out.println("Semantic JNI admission: PASS (13 negatives, reset/incremental rollback, corrective held.count=1 refused)");
    }
    public static void main(String[] args) throws Exception {
        semanticAdmission();
        for(int retired:new int[]{0x2611,0x2612,0x2613,0x2617,0x2618,0x2619}) {
            try {Wire2.decodeReply2(CompleteElementTest.frame(retired,1,null));throw new AssertionError("retired operation accepted");}
            catch(IllegalArgumentException expected) {}
        }
        byte[] bytes=args.length==0?fixture():Files.readAllBytes(Path.of(args[0]));
        try(ViewMirror spans=new ViewMirror()) {
            Wire2.Op input=new Wire2.Op();input.element=dev.lakeport.runtime.MirrorFixture.props(13);input.type="createElement";input.id=42;input.enabled=true;
            input.label="label\u0000🚀";input.value="value\u0000🚀";input.error="";dev.lakeport.runtime.MirrorFixture.apply(spans,input);
            spans.install(bytes,false);
            ViewMirror.Node n=spans.get(42);
            if(!input.label.equals(n.label)||!input.value.equals(n.value)||!"".equals(n.error))throw new AssertionError("clone spans / present empty");
            Wire2.Op meta=new Wire2.Op();meta.element=dev.lakeport.runtime.MirrorFixture.props(13);meta.type="setElement";meta.id=42;meta.enabled=true;meta.label=input.label;meta.error=null;dev.lakeport.runtime.MirrorFixture.apply(spans,meta);
            if(spans.get(42).error!=null)throw new AssertionError("absent error");
            meta.error="error\u0000🚀";dev.lakeport.runtime.MirrorFixture.apply(spans,meta);
            if(!meta.error.equals(spans.get(42).error))throw new AssertionError("error span");
            meta.label="\ud800";
            try {dev.lakeport.runtime.MirrorFixture.apply(spans,meta);throw new AssertionError("malformed string accepted");}
            catch(IllegalArgumentException expected) { /* exact span must be valid UTF-8 */ }
            if(!input.label.equals(spans.get(42).label))throw new AssertionError("failed span update mutated mirror");
        }
        Wire2.Message message=Wire2.decodeReply2(bytes);
        if(message.header.generation!=4 || message.ops.size()!=2)throw new AssertionError("reply DTO");
        try(ViewMirror mirror=new ViewMirror()) {
            mirror.install(bytes,false);
            if(mirror.size()!=1 || mirror.roots().size()!=1 || !mirror.get(1).isGroup())throw new AssertionError("projection");
            Wire2.Op text=new Wire2.Op();text.type="createText";text.id=2;text.value="hello\u0000🚀";dev.lakeport.runtime.MirrorFixture.apply(mirror,text);
            if(!text.value.equals(mirror.get(2).value))throw new AssertionError("span projection");
            Wire2.Op place=new Wire2.Op();place.type="place";place.id=2;place.parent=1L;dev.lakeport.runtime.MirrorFixture.apply(mirror,place);
            if(!mirror.get(1).children.equals(java.util.List.of(2L)))throw new AssertionError("children");
            Wire2.Op remove=new Wire2.Op();remove.type="remove";remove.id=1;
            if(dev.lakeport.runtime.MirrorFixture.apply(mirror,remove).size()!=2 || mirror.size()!=0)throw new AssertionError("subtree removal");
            try { mirror.install(bytes,true); } catch(IllegalArgumentException unexpected) { throw new AssertionError(unexpected); }
            byte[] invalid=Wire2.encodeRawFrame(3,java.util.List.of(
                Wire2.decodeRawFrame(bytes).records.get(0),
                group(9),
                new Wire2.RawRecord(Wire2.TAG_PLACE,new long[]{9,1,999,0},new String[0])));
            for(boolean reset:new boolean[]{false,true}) {
                try {mirror.install(invalid,reset);throw new AssertionError("invalid install accepted");}
                catch(IllegalArgumentException expected) { /* all prior operations must roll back */ }
                if(mirror.size()!=1||mirror.get(1)==null||mirror.get(9)!=null)throw new AssertionError("transaction rollback");
            }
            mirror.reset();if(mirror.size()!=0)throw new AssertionError("reset");
            mirror.install(bytes,false);
        }
        System.out.println("NativeMirrorTest: PASS (reply DTO, shared install, place, subtree removal, reset, close)");
    }
}
