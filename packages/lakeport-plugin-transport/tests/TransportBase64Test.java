package dev.lakeport.plugins.transport;
import java.util.Arrays;
import java.util.Base64;
import java.util.Random;
/** Host oracle only: production source must not reference the API26 codec. */
public final class TransportBase64Test {
    public static void main(String[] args) {
        Random random=new Random(15024);
        int[] lengths={0,1,2,3,4,5,255,256,257,1024,24576,32768,45000};
        for(int length:lengths) {
            byte[] bytes=new byte[length]; random.nextBytes(bytes);
            String expected=Base64.getEncoder().encodeToString(bytes),actual=TransportHttp.encode64(bytes);
            if(!expected.equals(actual) || !Arrays.equals(bytes,TransportHttp.decode64(actual)))throw new AssertionError("length "+length);
        }
        for(int i=0;i<256;i++)for(int j=0;j<256;j++) {
            byte[] b={(byte)i,(byte)j};
            if(!Arrays.equals(b,TransportHttp.decode64(TransportHttp.encode64(b))))throw new AssertionError("octets");
        }
        for(String invalid:new String[]{"A","AAA","AAAAA","=AAA","A=AA","AA=A","AA==AAAA","AAA=AAAA","Zh==","Zm9=","Zg===","Zg==\n","Zg-_","Zgé=","!!!!"}) {
            try {TransportHttp.decode64(invalid);throw new AssertionError("accepted malformed "+invalid);}
            catch(IllegalArgumentException expected) { /* rejected */ }
        }
        System.out.println("PASS API24 codec: reference bytes at all padding lengths and app bounds, all65536 two-byte values, malformed/padding/noncanonical rejection");
    }
}
