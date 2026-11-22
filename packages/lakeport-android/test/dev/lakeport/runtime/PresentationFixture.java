package dev.lakeport.runtime;
import java.util.List;
/** Authors complete nine-field semantic DTOs for platform-free presentation tests. */
final class PresentationFixture {
 static Object[] props(int tag,String cls,String placeholder,List<String[]> vars,List<String[]> attrs) {
 Object[] content=tag==12?new Object[]{1L}:tag==13||tag==14?new Object[]{2L,"",null,placeholder,tag==14?1L:0L}:new Object[]{0L,(long)tag};
 return new Object[]{content,"",true,new Object[0],null,null,new Object[]{cls,vars.toArray(),attrs.toArray()},null,null};
 }
 static Wire2.Term seq(java.util.List<Wire2.Term> v){if(v.isEmpty())return CompleteElementTest.ctor(1,0,Wire2.Term.unit());if(v.size()==1)return CompleteElementTest.ctor(1,1,v.get(0));int h=v.size()/2;return CompleteElementTest.ctor(1,2,Wire2.Term.pair(seq(v.subList(0,h)),seq(v.subList(h,v.size()))));}
 static Wire2.Term pairs(Object[] values){java.util.List<Wire2.Term> out=new java.util.ArrayList<>();for(Object v:values){Object[] kv=(Object[])v;out.add(Wire2.Term.pair(Wire2.Term.string((String)kv[0]),Wire2.Term.string((String)kv[1])));}return seq(out);}
 static Wire2.Term wire(Wire2.Op op,Object[] p){
 Object[] c=(Object[])p[0],pres=(Object[])p[6];int kind=((Number)c[0]).intValue();Wire2.Term content;
 if(op.type.equals("createText")){int tag=kind==0?((Number)c[1]).intValue():1;int textTag=tag==8?1:tag==9?2:tag==10?3:tag==11?4:0;content=CompleteElementTest.ctor(3,6,Wire2.Term.pair(Wire2.Term.nat(textTag),Wire2.Term.string(op.value)));}
 else if(kind==2)content=CompleteElementTest.ctor(3,2,CompleteElementTest.record(Wire2.Term.string(op.value),Wire2.Term.unit(),op.error==null?Wire2.Term.none():Wire2.Term.some(Wire2.Term.string(op.error)),Wire2.Term.string((String)c[3]),Wire2.Term.nat(((Number)c[4]).longValue())));
 else content=CompleteElementTest.ctor(3,kind,kind==0?Wire2.Term.nat(((Number)c[1]).longValue()):Wire2.Term.unit());
 return CompleteElementTest.ctor(4,0,CompleteElementTest.record(content,Wire2.Term.string(op.label==null?"":op.label),Wire2.Term.bool(op.enabled),seq(java.util.Collections.emptyList()),Wire2.Term.none(),Wire2.Term.none(),CompleteElementTest.record(Wire2.Term.string((String)pres[0]),pairs((Object[])pres[1]),pairs((Object[])pres[2])),p[7]==null?Wire2.Term.none():Wire2.Term.some(Wire2.Term.nat(((Number)p[7]).longValue())),p[8]==null?Wire2.Term.none():Wire2.Term.some(Wire2.Term.nat(((Number)p[8]).longValue()))));
 }
 static void set(ViewMirror m,long id,int tag,String cls,String placeholder,List<String[]> vars,List<String[]> attrs){m.get(id).element=props(tag,cls,placeholder,vars,attrs);}
}
