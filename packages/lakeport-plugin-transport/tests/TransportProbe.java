import dev.lakeport.plugins.transport.TransportHttp;
import java.util.Base64;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
public final class TransportProbe {
    public static void main(String[] args) throws Exception {
        TransportHttp http=new TransportHttp(); CountDownLatch done=new CountDownLatch(1);
        if(args[0].equals("capabilities.v1")) {
            String caps=TransportHttp.available()?"http-binary-get-head-post-put-delete-options.v1":"";
            System.out.println("OK:"+Base64.getEncoder().encodeToString(caps.getBytes(java.nio.charset.StandardCharsets.UTF_8))); return;
        }
        http.request(args[1],(result,code,message)->{
            System.out.println(code==0 ? "OK:"+Base64.getEncoder().encodeToString(result.getBytes(java.nio.charset.StandardCharsets.UTF_8)) : "ERR:"+code+":"+message); done.countDown();
        });
        if(args.length>2)http.cancel(args[2]);
        if(!done.await(10,TimeUnit.SECONDS))throw new IllegalStateException("probe timeout");
    }
}
