package dev.lakeport.plugins.transport;
import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
public final class TransportPullProbe {
    public static void main(String[] args)throws Exception {
        TransportPullHttp streams=new TransportPullHttp();TransportHttp http=new TransportHttp();
        BufferedReader input=new BufferedReader(new InputStreamReader(System.in,StandardCharsets.UTF_8));String line;
        while((line=input.readLine())!=null) {
            String wire=new String(TransportHttp.decode64(line),StandardCharsets.UTF_8);
            String[] id=TransportHttp.take(wire),method=TransportHttp.take(id[1]);
            TransportHttp.Callback complete=(result,code,message)->{
                String output=TransportHttp.pack(id[0],TransportHttp.pack(code==0?"ok":String.valueOf(code),code==0?result:message));
                System.out.println(TransportHttp.encode64(output.getBytes(StandardCharsets.UTF_8)));
            };
            if(streams.invoke(method[0],method[1],complete))continue;
            if(method[0].equals("capabilities.v1"))complete.complete("http-binary-get-head-post-put-delete-options.v1",0,"");
            else if(method[0].equals("request.v1"))http.request(method[1],complete);
            else complete.complete(null,1,"unknown method");
        }
    }
}
