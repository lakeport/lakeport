package dev.lakeport.runtime.session;

import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyFactory;
import java.security.MessageDigest;
import java.security.spec.X509EncodedKeySpec;
/** Checks actual CLI-produced manifest and immutable artifact bytes through the
 * production verifier. Does not execute Android code or claim device admission. */
public final class SignedPublicationTest {
    private SignedPublicationTest() {}
    private static void digest(Path file,String expected) throws Exception {
        MessageDigest md=MessageDigest.getInstance("SHA-256");
        try(java.io.InputStream in=Files.newInputStream(file)) {byte[] b=new byte[16384];int n;while((n=in.read(b))!=-1)md.update(b,0,n);}
        StringBuilder actual=new StringBuilder();for(byte b:md.digest())actual.append(String.format(java.util.Locale.ROOT,"%02x",b&255));
        if(!actual.toString().equals(expected))throw new AssertionError("artifact binding: "+file);
    }
    public static void main(String[] args) throws Exception {
        java.security.PublicKey key=KeyFactory.getInstance("EC").generatePublic(new X509EncodedKeySpec(Files.readAllBytes(Path.of(args[0]))));
        NativeDevClient.Manifest m=NativeDevClient.verify(Files.readAllBytes(Path.of(args[1])),key,args[2]);
        Path root=Path.of(args[3]);digest(root.resolve(m.module),m.moduleSha);
        digest(root.resolve(m.styles),m.stylesSha);digest(root.resolve(m.receipt),m.receiptSha);
        System.out.println("SignedPublicationTest: PASS actual CLI signature/artifacts abi="+args[2]+" sequence="+m.sequence+" kind="+m.kind);
    }
}
