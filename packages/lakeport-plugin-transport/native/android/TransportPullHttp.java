// Resource policy: canonical effects admit 1048576 bytes; reserve 1024
// bytes for LPDT/plugin metadata. Scoped base64 reads reserve another 512
// bytes: wire permits 785280 decoded bytes; the 1MiB owner queue divided
// across four handles permits 262144, so advertised reads use their minimum.
// Owner/queue caps
// remain independent; exceeding a budget refuses the whole operation.
package dev.lakeport.plugins.transport;

import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Semaphore;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import dev.lakeport.runtime.plugin.LakeportOwnerScope;

/** API24 pull HTTP glue. Native streams/socket buffers are trusted OS state.
 * Physical connection leases stay reserved until cooperative cleanup finishes. */
public final class TransportPullHttp {
    private static final Semaphore PHYSICAL = new Semaphore(4);
    private static final ExecutorService IO = new ThreadPoolExecutor(4,4,0L,TimeUnit.MILLISECONDS,new ArrayBlockingQueue<Runnable>(4),r->{Thread t=new Thread(r,"lakeport-pull");t.setDaemon(true);return t;});
    private static final ExecutorService CLEANUP = Executors.newFixedThreadPool(4,r->{Thread t=new Thread(r,"lakeport-pull-close");t.setDaemon(true);return t;});
    private static final ScheduledExecutorService TIMER = Executors.newSingleThreadScheduledExecutor(r->{Thread t=new Thread(r,"lakeport-pull-deadline");t.setDaemon(true);return t;});
    private final Map<String,Operation> active=new HashMap<>();
    private final Map<String,Failure> failures=new LinkedHashMap<>();
    private static final class Failure {
        final int code; final String message;
        Failure(int code,String message){this.code=code;this.message=message;}
    }
    private synchronized void retired(Operation op,Failure failure) {
        active.remove(op.id);
        if(failure!=null){failures.put(op.id,failure);if(failures.size()>16)failures.remove(failures.keySet().iterator().next());}
    }
    private static String join(String a,String b,String c){return TransportHttp.pack(a,TransportHttp.pack(b,c));}
    void openOwned(String payload,LakeportOwnerScope owner,TransportHttp.Callback callback) {
        try{open(payload,owner,callback);}
        catch(TransportHttp.Rejection e){callback.complete(null,e.code,e.getMessage());}
        catch(Exception e){callback.complete(null,3,"invalid stream request");}
    }
    private void open(String payload,LakeportOwnerScope owner,TransportHttp.Callback callback) throws Exception {
        TransportHttp.Parsed spec=TransportHttp.parse(payload);
        Operation op;
        synchronized(this) {
            if(active.size()>=4 || !PHYSICAL.tryAcquire())throw new TransportHttp.Rejection(4,"STREAM_HANDLE_LIMIT");
            op=new Operation(UUID.randomUUID().toString(),spec,callback);active.put(op.id,op);
        }
        ScheduledFuture<?> deadline=TIMER.schedule(()->op.fail(new Failure(6,"TIMEOUT_UNKNOWN_OUTCOME")),spec.timeout,TimeUnit.MILLISECONDS);
        synchronized(op){if(op.closed)deadline.cancel(false);else op.deadline=deadline;}
        if(owner!=null){
            LakeportOwnerScope.Registration lease=owner.register(()->op.fail(new Failure(5,"OWNER_REVOKED_UNKNOWN_OUTCOME")));
            synchronized(op){if(op.closed)lease.close();else op.ownerLease=lease;}
        }
        execute(op,op::open);
    }
    public boolean invoke(String method,String payload,TransportHttp.Callback callback) {
        try {
            switch(method) {
            case "capabilities.stream.v1":callback.complete(TransportHttp.available()?"http-pull-get-head-post-put-delete-options.v1":"",0,"");break;
            case "open.stream.v1": {
                open(payload,null,callback);
                break;
            }
            case "read.stream.v1": {
                if(payload.length()>256)throw new TransportHttp.Rejection(3,"read wire limit");
                String[] parts=TransportHttp.take(payload);
                if(!parts[1].matches("[1-9][0-9]{0,5}") || Integer.parseInt(parts[1])>262144)throw new TransportHttp.Rejection(3,"read maxBytes must be 1...262144");
                Operation op;Failure failure;
                synchronized(this){op=active.get(parts[0]);failure=op==null?failures.remove(parts[0]):null;}
                if(failure!=null){callback.complete(null,failure.code,failure.message);break;}
                if(op==null)throw new TransportHttp.Rejection(4,"UNKNOWN_OR_RETIRED_STREAM");
                op.read(Integer.parseInt(parts[1]),callback);break;
            }
            case "close.stream.v1": {
                Operation op;synchronized(this){op=active.get(payload);}
                if(op!=null)op.fail(new Failure(5,"CANCELLED_UNKNOWN_OUTCOME"));
                synchronized(this){failures.remove(payload);}
                callback.complete(op==null?"0":"1",0,"");break;
            }
            default:return false;
            }
        } catch(TransportHttp.Rejection e){callback.complete(null,e.code,e.getMessage());}
        catch(Exception e){callback.complete(null,3,"invalid stream request");}
        return true;
    }
    private static void execute(Operation op,Runnable action) {
        try{IO.execute(action);}catch(java.util.concurrent.RejectedExecutionException e){op.fail(new Failure(4,"STREAM_WORKER_LIMIT"));}
    }
    private final class Operation {
        final String id;final TransportHttp.Parsed spec;
        TransportHttp.Callback opened,pending;
        HttpURLConnection connection;InputStream input;
        ScheduledFuture<?> deadline;
        LakeportOwnerScope.Registration ownerLease;
        boolean closed,cleaning;long delivered;long expectedLength=-1;
        Operation(String id,TransportHttp.Parsed spec,TransportHttp.Callback opened){this.id=id;this.spec=spec;this.opened=opened;}
        void cleanup() {
            synchronized(this){if(cleaning)return;cleaning=true;}
            // At most four physical leases exist, so this queue is bounded by
            // construction even if disconnect waits for a pending socket read.
            CLEANUP.execute(()->{
                HttpURLConnection c; synchronized(this){c=connection;}
                try{if(c!=null)c.disconnect();}finally{PHYSICAL.release();}
            });
        }
        void fail(Failure failure) {
            TransportHttp.Callback open,read;
            LakeportOwnerScope.Registration lease;
            synchronized(this){if(closed)return;closed=true;open=opened;read=pending;opened=null;pending=null;lease=ownerLease;ownerLease=null;if(deadline!=null)deadline.cancel(false);}
            if(lease!=null)lease.close();
            retired(this,failure);cleanup();
            if(open!=null)open.complete(null,failure.code,failure.message);
            if(read!=null)read.complete(null,failure.code,failure.message);
        }
        void network(Exception error) {fail(new Failure(6,error instanceof java.net.SocketTimeoutException?"TIMEOUT_UNKNOWN_OUTCOME":"NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME"));}
        void open() {
            try {
                URL target=spec.url;
                for(int redirects=0;;redirects++) {
                    if(!TransportHttp.available())throw new TransportHttp.Rejection(4,"ambient CookieHandler not isolated");
                    HttpURLConnection c=(HttpURLConnection)target.openConnection();
                    synchronized(this){if(closed){c.disconnect();return;}connection=c;}
                    c.setInstanceFollowRedirects(false);c.setConnectTimeout(spec.timeout);c.setReadTimeout(spec.timeout);c.setRequestMethod(spec.method);c.setUseCaches(false);
                    spec.headers.forEach(c::setRequestProperty);
                    if(!spec.method.equals("GET")&&!spec.method.equals("HEAD")){c.setDoOutput(true);c.setFixedLengthStreamingMode(spec.body.length);try(java.io.OutputStream out=c.getOutputStream()){out.write(spec.body);}}
                    int status=c.getResponseCode();
                    if(status>=300&&status<=399&&c.getHeaderField("Location")!=null) {
                        if(!spec.follow)throw new TransportHttp.Rejection(6,"REDIRECT_DISALLOWED_UNKNOWN_OUTCOME");
                        if(!spec.method.equals("GET")&&!spec.method.equals("HEAD"))throw new TransportHttp.Rejection(4,"mutation redirect unavailable");
                        if(redirects>=10)throw new TransportHttp.Rejection(6,"REDIRECT_LIMIT");
                        URL next=new URL(target,c.getHeaderField("Location"));
                        if(!next.getProtocol().matches("https|http")||next.getUserInfo()!=null||(target.getProtocol().equals("https")&&!next.getProtocol().equals("https")))throw new TransportHttp.Rejection(4,"unsafe redirect");
                        c.disconnect();target=next;continue;
                    }
                    StringBuilder headers=new StringBuilder();
                    for(Map.Entry<String,List<String>> h:c.getHeaderFields().entrySet()){
                        if(h.getKey()==null||h.getKey().equalsIgnoreCase("set-cookie"))continue;
                        for(String v:h.getValue())headers.append(TransportHttp.pack(h.getKey(),TransportHttp.pack(v,"")));
                        if(headers.length()>1047552)throw new TransportHttp.Rejection(6,"RESPONSE_HEADERS_LIMIT");
                    }
                    String wire=TransportHttp.pack(id,join(String.valueOf(status),target.toString(),headers.toString()));
                    if(wire.getBytes(StandardCharsets.UTF_8).length>1047552)throw new TransportHttp.Rejection(6,"RESPONSE_HEADERS_LIMIT");
                    long expected=TransportHttp.expectedLength(c,spec.method,status);
                    InputStream in=status>=400?c.getErrorStream():c.getInputStream();
                    TransportHttp.Callback complete;
                    synchronized(this){if(closed){c.disconnect();return;}input=in;expectedLength=expected;complete=opened;opened=null;}
                    if(complete!=null)complete.complete(wire,0,"");return;
                }
            }catch(TransportHttp.Rejection e){fail(new Failure(e.code,e.getMessage()));}catch(Exception e){network(e);}
        }
        void read(int maxBytes,TransportHttp.Callback callback) {
            synchronized(this){
                if(closed){callback.complete(null,4,"UNKNOWN_OR_RETIRED_STREAM");return;}
                if(pending!=null){callback.complete(null,3,"ONE_PENDING_READ_PER_STREAM");return;}
                pending=callback;
            }
            execute(this,()->{
                try {
                    InputStream in;synchronized(this){if(closed)return;in=input;}
                    byte[] bytes=new byte[maxBytes];int count=in==null?-1:in.read(bytes);
                    if(count==0)throw new TransportHttp.Rejection(6,"INVALID_BINARY_CHUNK");
                    TransportHttp.Callback complete;String wire;boolean eof=count<0;
                    synchronized(this){
                        if(closed)return;
                        if(eof && expectedLength>=0 && delivered!=expectedLength)throw new TransportHttp.Rejection(6,"TRUNCATED_HTTP_BODY");
                        if(count>0 && expectedLength>=0 && delivered+count>expectedLength)throw new TransportHttp.Rejection(6,"HTTP_LENGTH_MISMATCH");
                        if(count>0 && delivered+count>spec.limit)throw new TransportHttp.Rejection(6,"RESPONSE_LIMIT");
                        wire=join(String.valueOf(delivered),eof?"1":"0",eof?"":TransportHttp.encode64(java.util.Arrays.copyOf(bytes,count)));
                        if(count>0)delivered+=count;
                        complete=pending;pending=null;
                        if(eof){closed=true;if(deadline!=null)deadline.cancel(false);}
                    }
                    if(eof){LakeportOwnerScope.Registration lease;synchronized(this){lease=ownerLease;ownerLease=null;}if(lease!=null)lease.close();retired(this,null);cleanup();}
                    if(complete!=null)complete.complete(wire,0,"");
                }catch(TransportHttp.Rejection e){fail(new Failure(e.code,e.getMessage()));}catch(Exception e){network(e);}
            });
        }
    }
}
