package dev.lakeport.runtime.session;

import java.nio.file.Files;
import java.nio.file.Path;
/** Downloads actual CLI Android artifacts with the initial APK's extracted pin.
 * Android ELF bytes are authenticated/stored here, never executed on this JVM. */
public final class SignedDownloadTest {
    private SignedDownloadTest() {}
    public static void main(String[] args) throws Exception {
        NativeDevClient.Listener listener=new NativeDevClient.Listener() {
            @Override public void candidate(NativeDevClient.Artifact a){throw new AssertionError("poll must not dispatch");}
            @Override public void rejected(String error){throw new AssertionError(error);}
        };
        try(NativeDevClient client=new NativeDevClient(args[0],args[1],Files.readAllBytes(Path.of(args[2])),
                Path.of(args[3]).toFile(),Runnable::run,listener)) {
            NativeDevClient.Artifact artifact=client.poll();
            if(artifact==null||(!artifact.kind.equals("module"))||artifact.module==null||!artifact.module.isFile()
                    ||artifact.module.length()>32*1024*1024||artifact.styles.length<24||artifact.receipt.length==0)
                throw new AssertionError("actual signed module publication");
            if(client.poll()!=null)throw new AssertionError("publication replay");
            System.out.println("SignedDownloadTest: PASS actual CLI Android ELF authenticated/copied, abi="+args[1]+" bytes="+artifact.module.length()+" (not executed on host JVM)");
        }
    }
}
