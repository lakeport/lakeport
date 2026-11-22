package dev.lakeport.runtime;
import java.util.*;
/** Test author of canonical Raw frames; every install uses the shared C validator. */
public final class MirrorFixture {
 private MirrorFixture() {}
 public static Object[] props(int tag) { return PresentationFixture.props(tag,"","",Collections.emptyList(),Collections.emptyList()); }
 public static List<ViewMirror.Node> apply(ViewMirror m,Wire2.Op o) {
  Wire2.RawRecord r;
  switch(o.type) {
   case "createElement": case "setElement":
    Object[] p=o.element==null?props(0):o.element;
    Wire2.Term payload=PresentationFixture.wire(o,p);
    if(o.type.equals("setElement"))payload=Wire2.Term.pair(payload,CompleteElementTest.ctor(5,0,Wire2.Term.unit()));
    r=new Wire2.RawRecord(o.type.equals("createElement")?0x261a:0x261b,new long[]{o.id},new String[0]);r.payload=payload;break;
   case "createText": case "setText": r=new Wire2.RawRecord(o.type.equals("createText")?0x2610:0x2616,new long[]{o.id},new String[]{o.value});break;
   case "remove": r=new Wire2.RawRecord(0x2614,new long[]{o.id},new String[0]);break;
   case "place": r=new Wire2.RawRecord(0x2615,new long[]{o.id,o.parent==null?0:1,o.parent==null?0:o.parent,o.index},new String[0]);break;
   default: throw new IllegalArgumentException("noncanonical fixture op: "+o.type);
  }
  return m.install(Wire2.encodeRawFrame(3,List.of(new Wire2.RawRecord(Wire2.TAG_HEADER,new long[]{1,0,1,2,3,4,0,1,1,0,1,0,0,0,0,0,1,0},new String[0]),r)),false);
 }
}
