package dev.lakeport.runtime;
import java.math.BigInteger;
/** Actual JNI/C codec round trips and malformed DTO admission. Synthetic values, no app proof claim. */
public final class NativeDataTest {
    private NativeDataTest() {}
    private static void check(boolean v) { if(!v)throw new AssertionError(); }
    private static void refuse(Runnable r) {
        try {r.run();}catch(RuntimeException expected){return;}throw new AssertionError("malformed DTO accepted");
    }
    private static byte[] encode(Wire2.Code c,Wire2.Term t) {
        return Wire2.encodeDataPayload(BigInteger.ONE,c,t,Wire2.EFFECT_LIMIT_MAX_BYTES);
    }
    public static void main(String[] args) {
        for(String text:new String[]{"","a\u0000b🚀","🚀".repeat(25000)}) {
            byte[] b=encode(Wire2.Code.STRING,Wire2.Term.string(text));
            check(text.equals(Wire2.decodeDataPayload(b,Wire2.EFFECT_LIMIT_MAX_BYTES).term.s));
        }
        for(BigInteger n:new BigInteger[]{BigInteger.ZERO,BigInteger.ONE,BigInteger.ONE.shiftLeft(127).subtract(BigInteger.ONE)}) {
            check(n.equals(Wire2.decodeDataPayload(encode(Wire2.Code.NAT,Wire2.Term.natBig(n)),Wire2.EFFECT_LIMIT_MAX_BYTES).term.n));
            Wire2.Term t=new Wire2.Term("int");t.n=n.negate().subtract(BigInteger.ONE);
            check(t.n.equals(Wire2.decodeDataPayload(encode(Wire2.Code.INT,t),Wire2.EFFECT_LIMIT_MAX_BYTES).term.n));
        }
        Wire2.Term depth32 = Wire2.Term.UNIT;
        Wire2.Code code32 = Wire2.Code.UNIT;
        for (int i = 1; i < 32; i++) { depth32 = Wire2.Term.some(depth32); code32 = Wire2.Code.option(code32); }
        check(encode(code32, depth32).length > 0);
        final Wire2.Term depth33 = Wire2.Term.some(depth32);
        final Wire2.Code code33 = Wire2.Code.option(code32);
        refuse(()->encode(code33, depth33));
        Wire2.Term tooLarge = new Wire2.Term("bytes"); tooLarge.bytes = new byte[1048577];
        refuse(()->encode(Wire2.Code.BYTES, tooLarge));
        refuse(()->encode(Wire2.Code.NAT,Wire2.Term.nat(-1)));
        refuse(()->encode(Wire2.Code.NAT,Wire2.Term.natBig(BigInteger.ONE.shiftLeft(128))));
        refuse(()->encode(Wire2.Code.STRING,Wire2.Term.string("\ud800")));
        refuse(()->encode(Wire2.Code.STRING,Wire2.Term.string("\udc00")));
        refuse(()->encode(Wire2.Code.STRING,Wire2.Term.string("a\ud800b")));
        refuse(()->encode(null,Wire2.Term.UNIT));
        refuse(()->encode(Wire2.Code.UNIT,null));
        Wire2.Term cycle=Wire2.Term.some(null);cycle.a=cycle;refuse(()->encode(Wire2.Code.option(Wire2.Code.UNIT),cycle));
        refuse(()->encode(Wire2.Code.INT,new Wire2.Term("int")));
        refuse(()->encode(Wire2.Code.NAT,new Wire2.Term("nat")));
        refuse(()->encode(Wire2.Code.handle(Wire2.Code.UNIT),new Wire2.Term("handle")));
        Wire2.Term absent=new Wire2.Term("string");refuse(()->encode(Wire2.Code.STRING,absent));
        refuse(()->Wire2.decodeDataPayload(new byte[]{1,2,3}));
        System.out.println("NativeDataTest: PASS (C round trips, NUL/nonBMP/large, signed integers, malformed DTO refusal)");
    }
}
