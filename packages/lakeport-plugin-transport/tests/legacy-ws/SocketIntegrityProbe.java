import dev.lakeport.runtime.LakeportSession;
import dev.lakeport.runtime.session.HostEffects;
import java.nio.charset.StandardCharsets;
import java.util.Base64;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicInteger;
public final class SocketIntegrityProbe {
 public static void main(String[] args) throws Exception {
  String ca=System.getenv("WS_TEST_CA");
  if(ca!=null) {
   java.security.KeyStore trust=java.security.KeyStore.getInstance(java.security.KeyStore.getDefaultType());trust.load(null,null);
   try(java.io.InputStream in=new java.io.FileInputStream(ca)){trust.setCertificateEntry("fixture",java.security.cert.CertificateFactory.getInstance("X.509").generateCertificate(in));}
   javax.net.ssl.TrustManagerFactory tm=javax.net.ssl.TrustManagerFactory.getInstance(javax.net.ssl.TrustManagerFactory.getDefaultAlgorithm());tm.init(trust);
   javax.net.ssl.SSLContext tls=javax.net.ssl.SSLContext.getInstance("TLS");tls.init(null,tm.getTrustManagers(),null);javax.net.ssl.SSLContext.setDefault(tls);
  }
  BlockingQueue<Runnable> callbacks=new LinkedBlockingQueue<>();
  LakeportSession.Scheduler scheduler=(run,delay)->callbacks.add(run);
  AtomicInteger closed=new AtomicInteger();
  try(HostEffects.Executor executor=new HostEffects.Executor()) {
   HostEffects.ResponseSink sink=(event,bytes)->{
    HostEffects.TupleResponse r=HostEffects.decodeTupleResponse(bytes);
    System.out.println(r.respTag+" "+r.reqId+" "+r.statusOrFound+" "+Base64.getEncoder().encodeToString(r.payload.getBytes(StandardCharsets.UTF_8)));
    if(r.respTag==10)closed.incrementAndGet();
    if(r.respTag==7 && args[1].equals("clientclose"))executor.execute(HostEffects.tryDecodeRequest(HostEffects.encodeTupleRequest(11,2,"1","cancelled")),null,scheduler,(e,b)->{
      HostEffects.TupleResponse c=HostEffects.decodeTupleResponse(b);System.out.println(c.respTag+" "+c.reqId+" "+c.statusOrFound+" "+Base64.getEncoder().encodeToString(c.payload.getBytes(StandardCharsets.UTF_8)));if(c.respTag==10)closed.incrementAndGet();
    });
   };
   if(args[1].equals("quota")) {
    for(int i=0;i<5;i++)executor.execute(HostEffects.tryDecodeRequest(HostEffects.encodeTupleRequest(9,i+1,args[0],"")),null,scheduler,sink);
    long end=System.nanoTime()+TimeUnit.SECONDS.toNanos(5);
    while(closed.get()<5 && System.nanoTime()<end){Runnable run=callbacks.poll(20,TimeUnit.MILLISECONDS);if(run!=null)run.run();}
    if(closed.get()!=5)throw new AssertionError("quota timeout");return;
   }
   int rounds=args[1].equals("reconnect")?12:1;
   for(int i=0;i<rounds;i++) {
    executor.execute(HostEffects.tryDecodeRequest(HostEffects.encodeTupleRequest(9,i+1,args[0],"")),null,scheduler,sink);
    if(args[1].equals("burst"))Thread.sleep(400);
    long end=System.nanoTime()+TimeUnit.SECONDS.toNanos(5);
    while(closed.get()<=i && System.nanoTime()<end){Runnable run=callbacks.poll(20,TimeUnit.MILLISECONDS);if(run!=null)run.run();}
    if(closed.get()<=i)throw new AssertionError("timeout");
    Thread.sleep(20);
   }
   Runnable run;while((run=callbacks.poll())!=null)run.run();
   if(callbacks.size()>68)throw new AssertionError("unbounded callbacks");
  }
 }
}
