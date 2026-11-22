package dev.lakeport.runtime;
import java.math.BigInteger;
import java.util.List;
import static dev.lakeport.runtime.Wire2.Term.*;
/** Structurally authored schema3 fixture, independent of the Lean producer. */
public final class CompleteElementTest {
    static Wire2.Term ctor(int type,int tag,Wire2.Term payload){Wire2.Term t=new Wire2.Term("ctor");t.id=BigInteger.valueOf(type);t.ctorTag=BigInteger.valueOf(tag);t.a=payload;return t;}
    static Wire2.Term record(Wire2.Term... fields){Wire2.Term out=unit();for(int i=fields.length-1;i>=0;i--)out=pair(fields[i],out);return out;}
    static Wire2.Term props(String value){return ctor(4,0,record(ctor(3,2,record(string(value),unit(),none(),string("hint\u0000😀"),nat(0))),string("label"),bool(true),ctor(1,0,unit()),none(),none(),record(string("input"),ctor(1,0,unit()),ctor(1,0,unit())),none(),none()));}
    static byte[] frame(long tag,long id,Wire2.Term payload){Wire2.RawRecord op=new Wire2.RawRecord(tag,new long[]{id},new String[0]);op.payload=payload;return Wire2.encodeRawFrame(3,List.of(new Wire2.RawRecord(Wire2.TAG_HEADER,new long[]{1,0,1,2,3,4,0,1,1,0,1,0,0,0,0,0,1,0},new String[0]),op));}
    public static void main(String[] args){try(ViewMirror m=new ViewMirror()){
        long id=0xffffffffL;m.install(frame(0x261a,id,props("old\u0000😀")),false);
        if(!m.get(id).value.equals("old\u0000😀"))throw new AssertionError("initial span");
        byte[] preserve=frame(0x261b,id,pair(props("committed"),ctor(5,0,unit())));
        Wire2.Op op=Wire2.decodeReply2(preserve).ops.get(0);if(!op.valueWrite[0].equals(0L))throw new AssertionError("policy projection");
        m.install(preserve,false);if(!m.get(id).value.equals("old\u0000😀")||!((Object[])m.get(id).element[0])[1].equals("committed"))throw new AssertionError("physical/committed separation");
        for(boolean reset:new boolean[]{false,true}){try{m.install(frame(0x261b,id,pair(props("bad"),ctor(5,1,string("mismatch")))),reset);throw new AssertionError("accepted mismatch");}catch(IllegalArgumentException expected){}if(!m.get(id).value.equals("old\u0000😀"))throw new AssertionError("rollback");}
        m.install(frame(0x261b,id,pair(props("committed"),ctor(5,1,string("committed")))),false);if(!m.get(id).value.equals("committed"))throw new AssertionError("equal props write");
        Wire2.Term incompatible=props("committed");incompatible.a.a=ctor(3,1,unit());
        try {m.install(frame(0x261b,id,pair(incompatible,ctor(5,0,unit()))),false);throw new AssertionError("mount key change accepted");}catch(IllegalArgumentException expected){}
        if(!m.get(id).isInput()||!m.get(id).value.equals("committed"))throw new AssertionError("mount refusal rollback");
        System.out.println("PASS complete schema3 fixture: sparse ID, NUL/nonBMP, preserve, changed committed, equal props write, mismatch rollback/remount");
    }}
}
