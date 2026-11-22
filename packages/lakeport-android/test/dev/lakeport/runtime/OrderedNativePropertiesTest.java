package dev.lakeport.runtime;
import dev.lakeport.runtime.plugin.NativeProperties;
import java.math.BigInteger;
public final class OrderedNativePropertiesTest {
    private static Object[] pair(String k,int tag,Object v){return new Object[]{k,new Object[]{(long)tag,v}};}
    private static void check(boolean ok){if(!ok)throw new AssertionError();}
    public static void main(String[] args){
        Object[] entries={pair("x",3,"first"),pair("x",3,"last\u0000😀"),pair("huge",2,BigInteger.ONE.shiftLeft(2048)),pair("nested",5,new Object[]{pair("a",1,true),pair("a",1,false)})};
        NativeProperties p=new NativeProperties(entries);
        check(p.source.entries.size()==4);check(p.source.entries.get(0).value.value.equals("first"));
        check(p.getString("x").equals("last\u0000😀"));check(p.opt("huge").equals(BigInteger.ONE.shiftLeft(2048)));
        check(((NativeProperties.NativeObject)p.opt("nested")).entries.size()==2);
        check(!p.equals(new NativeProperties(new Object[]{entries[1],entries[2],entries[3]})));
        entries[0]=pair("x",3,"mutated");check(p.source.entries.get(0).value.value.equals("first"));
        Object[] deep=new Object[]{0L};for(int i=0;i<10001;i++)deep=new Object[]{4L,new Object[]{deep}};
        NativeProperties d=new NativeProperties(new Object[]{new Object[]{"deep",deep}});
        NativeProperties.NativeValue v=d.typed("deep");for(int i=0;i<10001;i++)v=(NativeProperties.NativeValue)((java.util.List<?>)v.value).get(0);check(v.tag==0);
        System.out.println("PASS ordered native properties: 8 assertions, duplicate source, nested pairs, exact integer/span, immutable source, depth10001");
    }
}
