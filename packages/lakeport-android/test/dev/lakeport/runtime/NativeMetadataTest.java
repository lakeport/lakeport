package dev.lakeport.runtime;
/** Synthetic Reply2 vectors built with canonical C Raw2; no Java metadata parser. */
public final class NativeMetadataTest {
    private NativeMetadataTest() {}
    private static long[] packed(long[] prefix,byte[] bytes) {
        long[] out=java.util.Arrays.copyOf(prefix,prefix.length+(bytes.length+3)/4);
        for(int i=0;i<bytes.length;i++)out[prefix.length+i/4]|=(bytes[i]&255L)<<(8*(i%4));
        return out;
    }
    private static byte[] reply(long[] metadata,byte[] descriptor) {
        return Wire2.encodeRawFrame(3,java.util.List.of(
            new Wire2.RawRecord(Wire2.TAG_HEADER,new long[]{1,0,1,2,3,4,0,1,1,0,1,0,0,0,0,0,1,0},new String[0]),
            new Wire2.RawRecord(Wire2.TAG_METADATA,metadata,new String[0]),
            new Wire2.RawRecord(Wire2.TAG_APP_INFO,packed(new long[]{0,descriptor.length},descriptor),new String[0])));
    }
    public static void main(String[] args) {
        int depth=4096,width=256;
        byte[] code=new byte[depth+1+4+width];java.util.Arrays.fill(code,0,depth,(byte)8);code[depth]=11;
        code[depth+1]=0;code[depth+2]=1;java.util.Arrays.fill(code,depth+5,code.length,(byte)255);
        long[] fields=packed(new long[]{0,0,1,0,0,9,1,1,2,3,4,5,6,0,code.length},code);
        byte[] descriptor={0,(byte)255,0,42};
        Wire2.Message m=Wire2.decodeReply2(reply(fields,descriptor));
        Wire2.Diagnostic d=m.metadata.diagnostic;
        if(d.step!=9||!"oldLive".equals(d.subjectTag)||d.graphEpoch!=1||d.generation!=6)throw new AssertionError("metadata fields");
        Wire2.Code c=d.outputCode;
        for(int i=0;i<depth;i++){if(!"list".equals(c.tag))throw new AssertionError("deep code");c=c.a;}
        if(!"named".equals(c.tag)||c.id.bitLength()!=2048)throw new AssertionError("arbitrary width name");
        if(!java.util.Arrays.equals(descriptor,m.appInfo.descriptor))throw new AssertionError("binary descriptor");
        long[] malformed=fields.clone();malformed[1]=999;
        try {Wire2.decodeReply2(reply(malformed,descriptor));throw new AssertionError("invalid metadata accepted");}
        catch(IllegalArgumentException expected) { /* same canonical C validator */ }
        System.out.println("NativeMetadataTest: PASS (4096-deep Code, 2048-bit named id, oldLive fields, binary app-info, C refusal)");
    }
}
