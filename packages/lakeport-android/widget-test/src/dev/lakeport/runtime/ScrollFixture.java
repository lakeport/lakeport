package dev.lakeport.runtime;
import java.util.List;
public final class ScrollFixture {
 private ScrollFixture(){}
 static void apply(LakeportSession session,Wire2.Op op){
  Wire2.RawRecord record;if(op.type.equals("createElement")){record=new Wire2.RawRecord(0x261a,new long[]{op.id},new String[0]);record.payload=PresentationFixture.wire(op,op.element);}else record=new Wire2.RawRecord(0x2615,new long[]{op.id,1,op.parent,op.index},new String[0]);Wire2.Epoch e=session.hostEpoch;
  byte[] bytes=Wire2.encodeRawFrame(3,List.of(new Wire2.RawRecord(Wire2.TAG_HEADER,new long[]{1,0,e.owner,e.lifetime,e.reload,4,0,1,1,0,1,0,0,0,0,0,1,0},new String[0]),record));Wire2.Header h=Wire2.decodeReply2(bytes).header;session.mirror.install(bytes,false);session.state.generation=h.generation;session.state.commit=h.hostDeliveryCommit;session.state.nextSeq=h.nextTransportSeq;
 }
 public static void create(LakeportSession session){
  for(int id=1;id<=2;id++){Wire2.Op op=new Wire2.Op();op.type="createElement";op.id=id;op.value="";op.label="";op.enabled=true;op.element=PresentationFixture.props(0,id==1?"scroller":"content","",List.of(),List.of());apply(session,op);}
  Wire2.Op op=new Wire2.Op();op.type="place";op.id=2;op.parent=1L;op.index=0;apply(session,op);
 }
}
