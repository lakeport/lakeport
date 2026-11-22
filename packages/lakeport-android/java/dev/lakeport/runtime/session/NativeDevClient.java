package dev.lakeport.runtime.session;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.security.KeyFactory;
import java.security.MessageDigest;
import java.security.PublicKey;
import java.security.Signature;
import java.security.interfaces.ECPublicKey;
import java.security.spec.X509EncodedKeySpec;
import java.util.concurrent.atomic.AtomicInteger;

/** Development-only transport. The initial APK pins a per-server public key;
 * network hashes alone never authorize executable code. Exact signed bytes bind
 * ABI, sequence, kind, code, styles, base generation and the build receipt.
 * No artifact is loaded here: session/frame adoption runs on the owning thread. */
public final class NativeDevClient implements AutoCloseable {
    public interface Dispatcher { void post(Runnable action); }
    public interface Listener { void candidate(Artifact artifact); void rejected(String reason); }
    public static final class Artifact {
        public final long sequence;
        public final String kind,moduleSha256,baseModuleSha256;
        public final File module;
        public final byte[] styles,receipt;
        Artifact(Manifest m,File module,byte[] styles,byte[] receipt) {
            sequence=m.sequence;kind=m.kind;moduleSha256=m.moduleSha;baseModuleSha256=m.base;
            this.module=module;this.styles=styles;this.receipt=receipt;
        }
    }
    public static final class Manifest {
        public final long sequence;
        public final String kind,module,moduleSha,styles,stylesSha,base,receipt,receiptSha;
        private Manifest(String[] lines) {
            sequence=Long.parseLong(value(lines[3]));kind=value(lines[4]);module=value(lines[5]);
            moduleSha=value(lines[6]);styles=value(lines[7]);stylesSha=value(lines[8]);base=value(lines[9]);
            receipt=value(lines[10]);receiptSha=value(lines[11]);
        }
    }
    private final URL base;
    private final String abi;
    private final PublicKey key;
    private final File cache;
    private final Dispatcher dispatcher;
    private final Listener listener;
    private final AtomicInteger generation=new AtomicInteger();
    private volatile boolean running;
    private volatile HttpURLConnection connection;
    private Thread worker;
    private long lastSequence;

    public NativeDevClient(String url,String abi,byte[] pinnedKey,File privateCache,Dispatcher dispatcher,Listener listener) {
        try {
            String root=HmrClient.deriveBaseUrl(HmrClient.stripTrailingSlash(url));
            base=new URL(root+"/");
            if(!("http".equals(base.getProtocol())||"https".equals(base.getProtocol()))||base.getUserInfo()!=null
                    ||base.getQuery()!=null||base.getRef()!=null)throw new IllegalArgumentException("invalid dev origin");
            if(!abi.equals("arm64-v8a")&&!abi.equals("x86_64"))throw new IllegalArgumentException("unsupported module ABI");
            this.abi=abi;
            key=KeyFactory.getInstance("EC").generatePublic(new X509EncodedKeySpec(pinnedKey));
            if(!(key instanceof ECPublicKey)||((ECPublicKey)key).getParams().getOrder().bitLength()!=256)
                throw new IllegalArgumentException("expected pinned P-256 developer key");
            cache=privateCache.getCanonicalFile();
            if(!cache.isDirectory()&&!cache.mkdirs())throw new IOException("cannot create private dev cache");
            this.dispatcher=java.util.Objects.requireNonNull(dispatcher);
            this.listener=java.util.Objects.requireNonNull(listener);
        } catch(Exception e) {throw new IllegalArgumentException("native dev bootstrap failed",e);}
    }
    private static String value(String line) {return line.substring(line.indexOf('=')+1);}
    private static boolean digest(String s) {return s.matches("[0-9a-f]{64}");}
    private static void path(String s) {
        if(!s.matches("__lakeport_native/generations/[A-Za-z0-9_./-]+")||s.contains("..")||s.contains("//"))
            throw new IllegalArgumentException("invalid immutable artifact path");
    }
    public static Manifest verify(byte[] envelope,PublicKey pinnedKey,String abi) throws Exception {
        if(envelope.length>16384)throw new IllegalArgumentException("manifest too large");
        String text=new String(envelope,StandardCharsets.US_ASCII);
        if(!java.util.Arrays.equals(envelope,text.getBytes(StandardCharsets.US_ASCII)))throw new IllegalArgumentException("non-ASCII manifest");
        String[] lines=text.split("\n",-1);
        String[] keys={"platform","abi","sequence","kind","module","moduleSha256","styles","stylesSha256",
                "baseModuleSha256","receipt","receiptSha256","signature"};
        if(lines.length!=14||!lines[0].equals("lakeport.native-dev/1")||!lines[13].isEmpty())
            throw new IllegalArgumentException("invalid signed manifest framing");
        for(int i=0;i<keys.length;i++)if(!lines[i+1].startsWith(keys[i]+"="))
            throw new IllegalArgumentException("noncanonical signed manifest keys");
        if(!value(lines[1]).equals("android")||!value(lines[2]).equals(abi))throw new IllegalArgumentException("manifest platform/ABI mismatch");
        int signatureAt=text.lastIndexOf("signature=");
        Signature signature=Signature.getInstance("SHA256withECDSA");signature.initVerify(pinnedKey);
        signature.update(envelope,0,signatureAt);
        byte[] signed=HostEffects.base64Decode(value(lines[12]));
        if(signed==null||!HostEffects.base64Encode(signed).equals(value(lines[12]))||!signature.verify(signed))
            throw new IllegalArgumentException("developer signature refused");
        Manifest m=new Manifest(lines);
        if(m.sequence<1||m.sequence>0xffffffffL||!value(lines[3]).equals(Long.toString(m.sequence)))
            throw new IllegalArgumentException("invalid sequence");
        if(!m.kind.equals("module")&&!m.kind.equals("styles"))throw new IllegalArgumentException("invalid candidate kind");
        if(!digest(m.moduleSha)||!digest(m.stylesSha)||!digest(m.receiptSha)||!(m.base.equals("-")||digest(m.base)))
            throw new IllegalArgumentException("invalid artifact digest");
        path(m.module);path(m.styles);path(m.receipt);
        return m;
    }
    private byte[] fetch(String relative,int limit) throws IOException {
        URL target=new URL(base,relative);
        if(!target.getProtocol().equals(base.getProtocol())||!target.getHost().equals(base.getHost())||target.getPort()!=base.getPort())
            throw new IOException("cross-origin native artifact");
        HttpURLConnection conn=(HttpURLConnection)target.openConnection();connection=conn;
        conn.setInstanceFollowRedirects(false);conn.setConnectTimeout(3000);conn.setReadTimeout(5000);
        try {
            if(conn.getResponseCode()!=200)throw new IOException("native artifact HTTP "+conn.getResponseCode());
            if(conn.getContentLengthLong()>limit)throw new IOException("native artifact too large");
            try(InputStream in=conn.getInputStream();ByteArrayOutputStream out=new ByteArrayOutputStream()) {
                byte[] buf=new byte[16384];int n;
                while((n=in.read(buf))!=-1) {if(out.size()>limit-n)throw new IOException("native artifact too large");out.write(buf,0,n);}
                return out.toByteArray();
            }
        } finally {connection=null;conn.disconnect();}
    }
    private static String sha(byte[] bytes) throws Exception {
        byte[] digest=MessageDigest.getInstance("SHA-256").digest(bytes);StringBuilder out=new StringBuilder();
        for(byte b:digest)out.append(String.format(java.util.Locale.ROOT,"%02x",b&255));return out.toString();
    }
    private static void verifyDigest(byte[] bytes,String expected) throws Exception {
        if(!sha(bytes).equals(expected))throw new IllegalArgumentException("artifact SHA-256 refused");
    }
    private File store(byte[] bytes,String digest) throws Exception {
        verifyDigest(bytes,digest);
        File target=new File(cache,digest+".so");
        if(target.exists()) {
            // Never rewrite a mapped library, even when a remote file has the same name.
            try(InputStream in=new FileInputStream(target);ByteArrayOutputStream out=new ByteArrayOutputStream()) {
                byte[] buf=new byte[16384];int n;while((n=in.read(buf))!=-1) {
                    if(out.size()>bytes.length-n)throw new IOException("immutable module collision");out.write(buf,0,n);
                }
                verifyDigest(out.toByteArray(),digest);
            }
            return target;
        }
        File temporary=File.createTempFile("candidate-",".so",cache);
        try {
            try(FileOutputStream out=new FileOutputStream(temporary)) {
                // Open once, make read-only before writing, then write through the held FD.
                if(!temporary.setReadOnly())throw new IOException("cannot protect native module");
                out.write(bytes);out.getFD().sync();
            }
            if(!temporary.renameTo(target))throw new IOException("cannot publish immutable module");
            return target;
        } finally {if(temporary.exists()&&!temporary.delete())temporary.deleteOnExit();}
    }
    /** One verified publication. Called only on the transport thread (or a host test). */
    public Artifact poll() throws Exception {
        Manifest m=verify(fetch("__lakeport_native/"+abi+"/current.lpdev",16384),key,abi);
        if(m.sequence<=lastSequence)return null;
        byte[] styles=fetch(m.styles,16*1024*1024);verifyDigest(styles,m.stylesSha);
        byte[] receipt=fetch(m.receipt,16*1024*1024);verifyDigest(receipt,m.receiptSha);
        File module=null;
        if(m.kind.equals("module"))module=store(fetch(m.module,32*1024*1024),m.moduleSha);
        lastSequence=m.sequence;
        return new Artifact(m,module,styles,receipt);
    }
    public synchronized void start() {
        if(running)return;running=true;int token=generation.incrementAndGet();
        worker=new Thread(()->{
            String previousError=null;
            while(running&&generation.get()==token) {
                try {
                    Artifact artifact=poll();previousError=null;
                    if(artifact!=null)dispatcher.post(()->{if(running&&generation.get()==token)listener.candidate(artifact);});
                } catch(Exception e) {
                    String message=e.toString();
                    if(!message.equals(previousError))dispatcher.post(()->{if(running&&generation.get()==token)listener.rejected(message);});
                    previousError=message;
                }
                try {Thread.sleep(250);}catch(InterruptedException stopped){Thread.currentThread().interrupt();break;}
            }
        },"lakeport-native-dev");worker.setDaemon(true);worker.start();
    }
    @Override public synchronized void close() {
        running=false;generation.incrementAndGet();HttpURLConnection c=connection;if(c!=null)c.disconnect();
        if(worker!=null){worker.interrupt();worker=null;}
    }
}
