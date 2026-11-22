package dev.lakeport.runtime.session;

import com.sun.net.httpserver.HttpServer;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.MessageDigest;
import java.security.Signature;
import java.security.spec.ECGenParameterSpec;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

/** Transport/authentication tests, independent of native-code/platform admission. */
public final class NativeDevTransportTest {
    private NativeDevTransportTest() {}
    private static void check(boolean v,String m) {if(!v)throw new AssertionError(m);}
    private static String sha(byte[] b) throws Exception {
        StringBuilder out=new StringBuilder();for(byte x:MessageDigest.getInstance("SHA-256").digest(b))
            out.append(String.format(java.util.Locale.ROOT,"%02x",x&255));return out.toString();
    }
    private static byte[] sign(KeyPair key,long sequence,String abi,byte[] module,byte[] styles,byte[] receipt) throws Exception {
        String raw="lakeport.native-dev/1\nplatform=android\nabi="+abi+"\nsequence="+sequence+"\nkind=module\n"
                +"module=__lakeport_native/generations/test/module.so\nmoduleSha256="+sha(module)+"\n"
                +"styles=__lakeport_native/generations/test/bundle.lpcss\nstylesSha256="+sha(styles)+"\nbaseModuleSha256=-\n"
                +"receipt=__lakeport_native/generations/test/receipt.json\nreceiptSha256="+sha(receipt)+"\n";
        Signature signer=Signature.getInstance("SHA256withECDSA");signer.initSign(key.getPrivate());signer.update(raw.getBytes(StandardCharsets.US_ASCII));
        return (raw+"signature="+HostEffects.base64Encode(signer.sign())+"\n").getBytes(StandardCharsets.US_ASCII);
    }
    private static void refused(RunnableChecked r,String why) throws Exception {
        try {r.run();throw new AssertionError("accepted "+why);}catch(IllegalArgumentException expected) { }
    }
    private interface RunnableChecked {void run() throws Exception;}
    public static void main(String[] args) throws Exception {
        Path parent=Path.of(args[0]);Files.createDirectories(parent);Path task=Files.createTempDirectory(parent,"attempt-");
        KeyPairGenerator generator=KeyPairGenerator.getInstance("EC");generator.initialize(new ECGenParameterSpec("secp256r1"));
        KeyPair key=generator.generateKeyPair(),other=generator.generateKeyPair();
        byte[] module="transport-only inert bytes, not executable evidence".getBytes(StandardCharsets.US_ASCII);
        byte[] styles="lpcss transport-only".getBytes(StandardCharsets.US_ASCII),receipt="{\"test\":\"transport-only\"}".getBytes(StandardCharsets.US_ASCII);
        byte[] signed=sign(key,1,"x86_64",module,styles,receipt);
        check(NativeDevClient.verify(signed,key.getPublic(),"x86_64").sequence==1,"valid signature");
        refused(()->NativeDevClient.verify(signed,other.getPublic(),"x86_64"),"untrusted signer");
        refused(()->NativeDevClient.verify(signed,key.getPublic(),"arm64-v8a"),"ABI mismatch");
        byte[] altered=new String(signed,StandardCharsets.US_ASCII).replace("sequence=1","sequence=2").getBytes(StandardCharsets.US_ASCII);
        refused(()->NativeDevClient.verify(altered,key.getPublic(),"x86_64"),"tampered publication");
        byte[] duplicate=new String(signed,StandardCharsets.US_ASCII).replace("kind=module\n","kind=module\nkind=styles\n").getBytes(StandardCharsets.US_ASCII);
        refused(()->NativeDevClient.verify(duplicate,key.getPublic(),"x86_64"),"duplicate field");
        Map<String,byte[]> routes=new java.util.concurrent.ConcurrentHashMap<>();
        String manifest="/__lakeport_native/x86_64/current.lpdev";
        routes.put(manifest,signed);routes.put("/__lakeport_native/generations/test/module.so",module);
        routes.put("/__lakeport_native/generations/test/bundle.lpcss",styles);routes.put("/__lakeport_native/generations/test/receipt.json",receipt);
        HttpServer server=HttpServer.create(new InetSocketAddress("127.0.0.1",0),0);
        server.createContext("/",exchange->{byte[] bytes=routes.get(exchange.getRequestURI().getPath());
            if(bytes==null){exchange.sendResponseHeaders(404,-1);exchange.close();return;}
            exchange.sendResponseHeaders(200,bytes.length);try(java.io.OutputStream out=exchange.getResponseBody()){out.write(bytes);}});
        server.start();
        try {
        String origin="http://127.0.0.1:"+server.getAddress().getPort();
        AtomicInteger deliveries=new AtomicInteger();
        NativeDevClient.Listener listener=new NativeDevClient.Listener(){
            @Override public void candidate(NativeDevClient.Artifact a){deliveries.incrementAndGet();}
            @Override public void rejected(String reason){throw new AssertionError(reason);}
        };
        try(NativeDevClient client=new NativeDevClient(origin,"x86_64",key.getPublic().getEncoded(),task.toFile(),Runnable::run,listener)) {
            NativeDevClient.Artifact first=client.poll();check(first!=null&&first.module.isFile(),"authenticated immutable artifact");
            check(java.util.Arrays.equals(Files.readAllBytes(first.module.toPath()),module),"exact copy");
            check(client.poll()==null,"same sequence not replayed");
            routes.put(manifest,sign(key,2,"x86_64",module,styles,receipt));
            routes.put("/__lakeport_native/generations/test/module.so",new byte[]{1,2,3});
            refused(client::poll,"content substitution");
            routes.put("/__lakeport_native/generations/test/module.so",module);
            check(client.poll()!=null,"failed transfer can recover at same signed sequence");
            // The stored content is never rewritten, including after local tampering.
            check(first.module.setWritable(true),"test may mutate its owned inert fixture");
            Files.write(first.module.toPath(),new byte[]{9});
            routes.put(manifest,sign(key,3,"x86_64",module,styles,receipt));
            refused(client::poll,"existing immutable path collision");
        }
        // Stop invalidates already queued UI delivery; it must not enter a later session.
        Path otherCache=task.resolve("stop");CountDownLatch queued=new CountDownLatch(1);
        java.util.List<Runnable> main=new java.util.concurrent.CopyOnWriteArrayList<>();
        NativeDevClient queuedClient=new NativeDevClient(origin,"x86_64",key.getPublic().getEncoded(),otherCache.toFile(),r->{main.add(r);queued.countDown();},listener);
        try {
            queuedClient.start();check(queued.await(10,TimeUnit.SECONDS),"candidate queued");queuedClient.close();
            for(Runnable r:main)r.run();check(deliveries.get()==0,"stopped transport delivered stale candidate");
        } finally {queuedClient.close();}
        } finally {server.stop(0);}
        System.out.println("NativeDevTransportTest: PASS (pinned signature, ABI/framing/tamper/digest/collision refusal, replay suppression, transfer recovery, stopped delivery; inert transport fixtures)");
    }
}
