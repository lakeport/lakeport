package dev.lakeport.runtime;

import dev.lakeport.runtime.session.HostEffects;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Base64;
import java.util.concurrent.*;

/** Real TCP upgrade, masking, fragmented text, ping/pong and reentrant send test. */
public final class NativeWebSocketTest {
    private NativeWebSocketTest() {}
    private static final String LARGE="SUB\u0000🚀".repeat(20000);
    private static void frame(OutputStream out,int op,byte[] data) throws IOException {
        out.write(128|op);out.write(127);long n=data.length;
        for(int shift=56;shift>=0;shift-=8)out.write((int)(n>>>shift)&255);
        out.write(data);
    }
    public static void main(String[] args) throws Exception {
        try (ServerSocket server = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) {
            ExecutorService peer = Executors.newSingleThreadExecutor();
            Future<?> serving = peer.submit(() -> {
                try (Socket socket = server.accept()) {
                    socket.setSoTimeout(5000);
                    InputStream in = socket.getInputStream(); OutputStream out = socket.getOutputStream();
                    ByteArrayOutputStream h = new ByteArrayOutputStream();
                    while (!h.toString("US-ASCII").endsWith("\r\n\r\n")) h.write(in.read());
                    String key = null;
                    for (String line : h.toString("US-ASCII").split("\r\n"))
                        if (line.startsWith("Sec-WebSocket-Key: ")) key = line.substring(19);
                    String accept = Base64.getEncoder().encodeToString(MessageDigest.getInstance("SHA-1").digest((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").getBytes(StandardCharsets.US_ASCII)));
                    out.write(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: " + accept + "\r\n\r\n").getBytes(StandardCharsets.US_ASCII));
                    out.write(new byte[]{1,2,'h','e', (byte)137,1,'x', (byte)128,3,'l','l','o'}); out.flush();
                    frame(out,1,LARGE.getBytes(StandardCharsets.UTF_8));
                    frame(out,2,LARGE.getBytes(StandardCharsets.UTF_8));out.flush();
                    boolean sent=false, pong=false;
                    while (!sent || !pong) {
                        int op=in.read()&15, n=in.read();
                        if ((n&128)==0) throw new AssertionError("unmasked"); n &=127;
                        if(n==126)n=(in.read()<<8)|in.read();
                        else if(n==127){long count=0;for(int i=0;i<8;i++)count=(count<<8)|in.read();if(count>1048576)throw new AssertionError("too large");n=(int)count;}
                        byte[] mask=in.readNBytes(4), data=in.readNBytes(n);
                        for(int i=0;i<n;i++) data[i]^=mask[i%4];
                        if(op==1) { if(!LARGE.equals(new String(data,StandardCharsets.UTF_8))) throw new AssertionError("send"); sent=true; }
                        if(op==10) { if(data[0]!='x') throw new AssertionError("pong"); pong=true; }
                    }
                    out.write(new byte[]{(byte)136,2,3,(byte)232}); out.flush();
                    in.readNBytes(8);
                } catch (Exception e) { throw new RuntimeException(e); }
            });
            ScheduledExecutorService ui = Executors.newSingleThreadScheduledExecutor();
            BlockingQueue<HostEffects.TupleResponse> events = new LinkedBlockingQueue<>();
            try (HostEffects.Executor executor = new HostEffects.Executor()) {
                LakeportSession.Scheduler scheduler=(run,delay)->ui.schedule(run,delay,TimeUnit.MILLISECONDS);
                HostEffects.ResponseSink[] sink = new HostEffects.ResponseSink[1];
                sink[0]=(id,bytes)->{
                    if(id!=5 || bytes.length>Wire2.EFFECT_LIMIT_MAX_BYTES) throw new AssertionError("envelope");
                    HostEffects.TupleResponse r=HostEffects.decodeTupleResponse(bytes); events.add(r);
                    if(r.respTag==7) executor.execute(HostEffects.tryDecodeRequest(HostEffects.encodeTupleRequest(10,2,"1",LARGE)),null,scheduler,sink[0]);
                };
                executor.execute(HostEffects.tryDecodeRequest(HostEffects.encodeTupleRequest(9,1,"ws://127.0.0.1:"+server.getLocalPort()+"/", "")),null,scheduler,sink[0]);
                boolean opened=false,message=false,sent=false,closed=false,largeText=false,largeBinary=false;
                for(int i=0;i<6;i++) {
                    HostEffects.TupleResponse r=events.poll(8,TimeUnit.SECONDS);
                    if(r==null) throw new AssertionError("timeout");
                    if(r.respTag==7) opened=r.statusOrFound==101;
                    if(r.respTag==8&&r.statusOrFound==0)message=r.payload.equals("hello");
                    if(r.respTag==8&&r.statusOrFound==1)largeText=r.payload.equals(LARGE);
                    if(r.respTag==15)largeBinary=java.util.Arrays.equals(Base64.getDecoder().decode(r.payload),LARGE.getBytes(StandardCharsets.UTF_8));
                    if(r.respTag==9) sent=r.reqId==2 && r.statusOrFound==1;
                    if(r.respTag==10) closed=r.statusOrFound==1000;
                }
                if(!opened||!message||!sent||!closed||!largeText||!largeBinary) throw new AssertionError("events");
                serving.get(5,TimeUnit.SECONDS);
                if(events.poll(100,TimeUnit.MILLISECONDS)!=null) throw new AssertionError("duplicate close");
                String large="😀".repeat(20000);
                HostEffects.TupleResponse capped=HostEffects.decodeTupleResponse(HostEffects.encodeTupleResponse(8,1,0,large));
                if(!large.equals(capped.payload)) throw new AssertionError("full UTF8 bytes");
                System.out.println("NativeWebSocketTest PASS");
            } finally { ui.shutdownNow(); peer.shutdownNow(); }
        }
    }
}
