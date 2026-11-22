import dev.lakeport.runtime.LakeportSession;
import dev.lakeport.runtime.session.HostEffects;
import java.nio.charset.StandardCharsets;
import java.util.Base64;
import java.util.concurrent.*;
import java.util.concurrent.atomic.*;
public final class SocketSendProbe {
 static final BlockingQueue<Runnable> callbacks=new LinkedBlockingQueue<>();
 static final LakeportSession.Scheduler scheduler=(run,delay)->callbacks.add(run);
 static final HostEffects.Executor executor=new HostEffects.Executor();
 static final AtomicInteger closed=new AtomicInteger();
 static final AtomicInteger counter=new AtomicInteger(2);
 static String mode; static long begun; static boolean disposed;
 static void command(int op,long req,String body) {
  executor.execute(HostEffects.tryDecodeRequest(HostEffects.encodeTupleRequest(op,req,"1",body)),null,scheduler,SocketSendProbe::response);
 }
 static Object connection() throws Exception {
  java.lang.reflect.Field f=executor.getClass().getDeclaredField("sockets");f.setAccessible(true);
  return ((java.util.Map<?,?>)f.get(executor)).get(1L);
 }
 static void response(int event,byte[] bytes) {
  HostEffects.TupleResponse r=HostEffects.decodeTupleResponse(bytes);
  System.out.println(r.respTag+" "+r.reqId+" "+r.statusOrFound+" "+Base64.getEncoder().encodeToString(r.payload.getBytes(StandardCharsets.UTF_8)));System.out.flush();
  if(r.respTag==10) {closed.incrementAndGet();System.err.println("TERMINAL_MS "+TimeUnit.NANOSECONDS.toMillis(System.nanoTime()-begun));}
  if(r.respTag==7) {
   try {
    if(mode.startsWith("binary:"))command(15,2,mode.substring(7));
    if(mode.equals("sends"))for(int i=0;i<6;i++)command(i%2==0?10:15,i+2,i%2==0?"seq-"+i:Base64.getEncoder().encodeToString(("seq-"+i).getBytes(StandardCharsets.UTF_8)));
    if(mode.equals("queue")) {
     Object c=connection();java.lang.reflect.Field f=c.getClass().getDeclaredField("writes");f.setAccessible(true);
     synchronized(f.get(c)){for(int i=0;i<17;i++)command(10,i+2,"queued-"+i);}
    }
    if(mode.equals("pressure") || mode.equals("cancel-pressure") || mode.equals("dispose-pressure")) {
     Object c=connection();java.lang.reflect.Field f=c.getClass().getDeclaredField("rawSocket");f.setAccessible(true);((java.net.Socket)f.get(c)).setSendBufferSize(1024);
     begun=System.nanoTime();command(10,counter.getAndIncrement(),"x".repeat(65000));
     if(mode.equals("dispose-pressure")) {
      Thread.sleep(100);long t=System.nanoTime();executor.close();System.err.println("DISPOSE_ADMISSION_MS "+TimeUnit.NANOSECONDS.toMillis(System.nanoTime()-t));disposed=true;
     }
     if(mode.equals("cancel-pressure")) {
      Thread.sleep(100);long t=System.nanoTime();command(11,1000,"cancelled");System.err.println("CANCEL_ADMISSION_MS "+TimeUnit.NANOSECONDS.toMillis(System.nanoTime()-t));
     }
    }
   } catch(Exception e) {throw new RuntimeException(e);}
  }
  if(r.respTag==15 && mode.startsWith("binary:"))command(11,3,"done");
  if(r.respTag==9 && mode.equals("pressure"))command(10,counter.getAndIncrement(),"x".repeat(65000));
 }
 public static void main(String[] args)throws Exception {
  mode=args[1];begun=System.nanoTime();
  try {
   executor.execute(HostEffects.tryDecodeRequest(HostEffects.encodeTupleRequest(9,1,args[0],"")),null,scheduler,SocketSendProbe::response);
   long end=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
   while(!disposed && closed.get()==0 && System.nanoTime()<end){Runnable r=callbacks.poll(20,TimeUnit.MILLISECONDS);if(r!=null)r.run();}
   Runnable r;while((r=callbacks.poll())!=null)r.run();
   if(disposed) {Thread.sleep(250);while((r=callbacks.poll())!=null)r.run();if(closed.get()!=0)throw new AssertionError("stale disposal callback");}
   else if(closed.get()!=1)throw new AssertionError("terminal count "+closed);
  } finally {executor.close();}
 }
}
