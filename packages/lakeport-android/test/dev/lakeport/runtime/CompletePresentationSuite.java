package dev.lakeport.runtime;
import java.util.*;
final class CompletePresentationSuite {
 private CompletePresentationSuite(){}
 static TestSupport run(){
 TestSupport t=new TestSupport("complete-presentation-wire");
 byte[] frame=CompleteElementTest.frame(0x261a,7,CompleteElementTest.props("value\u0000😀LPST"));
 Wire2.Message decoded=Wire2.decodeReply2(frame);
 t.eq("one complete create",1,decoded.ops.size());
 Object[] props=decoded.ops.get(0).element;
 t.eq("all ten fields",10,props.length);
 t.eq("numeric input tag",2L,((Object[])props[0])[0]);
 t.eq("exact value span","value\u0000😀LPST",((Object[])props[0])[1]);
 t.eq("placeholder span","hint\u0000😀",((Object[])props[0])[3]);
 for(int n=0;n<frame.length;n++){final byte[] cut=Arrays.copyOf(frame,n);t.throwsIt("canonical truncation "+n,()->Wire2.decodeReply2(cut));}
 byte[] extra=Arrays.copyOf(frame,frame.length+1);t.throwsIt("canonical trailing byte",()->Wire2.decodeReply2(extra));
 byte[] version=frame.clone();version[8]=2;t.throwsIt("schema2 refused",()->Wire2.decodeReply2(version));
 t.scenario("Complete props replace LPST bytes/footer/split/negative assertions with exact semantic spans and exhaustive canonical truncations");
        Wire2.Op group=new Wire2.Op();group.element=dev.lakeport.runtime.MirrorFixture.props(0);group.type="createElement";
        Wire2.Term groupProps=PresentationFixture.wire(group,PresentationFixture.props(0,"","",Collections.emptyList(),Collections.emptyList()));
        try(ViewMirror roots=new ViewMirror()){
            for(long id:new long[]{9,1,0xffffffffL})roots.install(CompleteElementTest.frame(0x261a,id,groupProps),false);
            t.eq("sparse roots retain creation order",Arrays.asList(9L,1L,0xffffffffL),Arrays.asList(roots.roots().get(0).id,roots.roots().get(1).id,roots.roots().get(2).id));
            Wire2.Op place=new Wire2.Op();place.type="place";place.id=0xffffffffL;place.index=0;dev.lakeport.runtime.MirrorFixture.apply(roots,place);
            t.eq("explicit root rank",0xffffffffL,roots.roots().get(0).id);
            Wire2.Op remove=new Wire2.Op();remove.type="remove";remove.id=9;dev.lakeport.runtime.MirrorFixture.apply(roots,remove);
            t.eq("root removal keeps ranks",Arrays.asList(0xffffffffL,1L),Arrays.asList(roots.roots().get(0).id,roots.roots().get(1).id));
        }
        // named 2 drag-and-drop payload: DataCodec magic LPDT v1, epoch 0, code prod(nat,nat), term pair(nat 42, nat 3).
        byte[] dd = LakeportSession.encodeDragDrop(42, 3);
        t.eq("named 2 payload bytes", "4c504454" + "01000000" + "00000000" + "06" + "02" + "02" + "08" + "03" + "01000000" + "2a"
                + "03" + "01000000" + "03", Wire2.toHex(dd));
        long[] back = LakeportSession.decodeDragDrop(dd);
        t.check("named 2 payload round trip", back[0] == 42 && back[1] == 3);
        Wire2.RawRecord rq = Wire2.request2Record(new Wire2.Request(new Wire2.Epoch(42, 1, 1), 5,
                Wire2.Payload.named(LakeportSession.NAMED_DRAG_DROP, dd)));
        t.check("Request2.named(2) encodes/decodes with the packed payload", rq.tag==Wire2.TAG_NAMED && rq.numbers[5] == 2
                && Wire2.toHex(Wire2.encodeRawFrame(3,java.util.List.of(rq))).equals("4c505254020000000300000001000000042400000e0000002a00000001000000010000000500000000000000020000001c0000004c50445401000000000000000602020803010000002a0301000000030000000000000000"));
        byte[] ack = LakeportSession.encodeSaveAck(7);
        t.eq("named 1 save ack (.nat 7)", "4c504454" + "01000000" + "00000000" + "02" + "03" + "01000000" + "07", Wire2.toHex(ack));
        t.eq("save command decode", 7L, LakeportSession.decodeSaveCommand(ack));
        t.throwsIt("non-save held command fails closed", () -> LakeportSession.decodeSaveCommand(dd));
        t.scenario("named 2 (prod nat nat, pair (nat drag) (nat drop)) and named 1 save-ack payload bytes");
        return t;
    }
}
