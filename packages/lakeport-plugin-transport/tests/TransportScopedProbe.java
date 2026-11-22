package dev.lakeport.plugins.transport;
import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;
public final class TransportScopedProbe {
    public static void main(String[] args)throws Exception {
        TransportPullHttp pull=new TransportPullHttp();TransportScopedHttp scoped=new TransportScopedHttp(pull);Map<String,Runnable> subscriptions=new HashMap<>();
        BufferedReader input=new BufferedReader(new InputStreamReader(System.in,StandardCharsets.UTF_8));String line;
        while((line=input.readLine())!=null){
            String[] id=TransportHttp.take(new String(TransportHttp.decode64(line),StandardCharsets.UTF_8)),method=TransportHttp.take(id[1]);
            java.util.function.BiConsumer<String,String> response=(code,body)->{
                String out=TransportHttp.pack(id[0],TransportHttp.pack(code,body));System.out.println(TransportHttp.encode64(out.getBytes(StandardCharsets.UTF_8)));
            };
            TransportHttp.Callback done=(result,code,message)->response.accept(code==0?"ok":String.valueOf(code),code==0?result:message);
            if(method[0].equals("subscribe:owner.stream.v2")){
                subscriptions.put(id[0],scoped.subscribe(method[1],new TransportScopedHttp.Events(){public void emit(String value){response.accept("event",value);}public void error(int code,String message){response.accept(String.valueOf(code),message);}}));
            }else if(method[0].equals("unsubscribe")){
                Runnable close=subscriptions.remove(method[1]);if(close!=null)close.run();response.accept("ok","");
            }else if(!scoped.invoke(method[0],method[1],done)&&!pull.invoke(method[0],method[1],done))done.complete(null,1,"unknown method");
        }
        for(Runnable close:subscriptions.values())close.run();
    }
}
