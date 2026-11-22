package dev.lakeport.runtime;
import java.util.List;
/** Enabled element 1 containing text node 2, installed through the real wire/mirror path. */
public final class TextPointerFixture {
 private TextPointerFixture(){}
 static void apply(LakeportSession session,Wire2.Op op,Object[] props){
  Wire2.RawRecord record;
  if(op.type.equals("place"))record=new Wire2.RawRecord(0x2615,new long[]{op.id,1,op.parent,op.index},new String[0]);
  else{record=new Wire2.RawRecord(0x261a,new long[]{op.id},new String[0]);record.payload=PresentationFixture.wire(op,props);}
  Wire2.Epoch e=session.hostEpoch;
  byte[] bytes=Wire2.encodeRawFrame(3,List.of(new Wire2.RawRecord(Wire2.TAG_HEADER,new long[]{1,0,e.owner,e.lifetime,e.reload,4,0,1,1,0,1,0,0,0,0,0,1,0},new String[0]),record));
  Wire2.Header h=Wire2.decodeReply2(bytes).header;session.mirror.install(bytes,false);
  session.state.generation=h.generation;session.state.commit=h.hostDeliveryCommit;session.state.nextSeq=h.nextTransportSeq;
 }
 public static void create(LakeportSession session){
  Wire2.Op box=new Wire2.Op();box.type="createElement";box.id=1;box.value="";box.label="";box.enabled=true;
  apply(session,box,PresentationFixture.props(0,"box","",List.of(),List.of()));
  Wire2.Op text=new Wire2.Op();text.type="createText";text.id=2;text.value="Increment";text.label="";text.enabled=false; // as emitted for actual Lean text nodes (device view flags V..D)
  apply(session,text,PresentationFixture.props(0,"","",List.of(),List.of()));
  Wire2.Op place=new Wire2.Op();place.type="place";place.id=2;place.parent=1L;place.index=0;apply(session,place,null);
 }
}
