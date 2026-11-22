package dev.lakeport.plugins.transport;
import android.content.Context;
import dev.lakeport.runtime.plugin.LakeportPlugin;
import dev.lakeport.runtime.plugin.LakeportPluginCallback;
import dev.lakeport.runtime.plugin.LakeportPluginEventSink;

public final class TransportPlugin implements LakeportPlugin {
    private final TransportHttp http = new TransportHttp();
    private final TransportPullHttp streams = new TransportPullHttp();
    private final TransportScopedHttp scoped = new TransportScopedHttp(streams);
    private final TransportTransferV2 transferV2 = new TransportTransferV2();
    private final TransportWebSocketV2 wsV2 = new TransportWebSocketV2();
    public String pluginId() { return "dev.lakeport.transport"; }
    public Runnable subscribe(Context context,String event,String payload,LakeportPluginEventSink sink) {
        if(event.equals("transfer.progress.v2")) return transferV2.subscribeProgress(sink::emit);
        if(event.equals("ws.events.v2")) return wsV2.subscribeEvents(sink::emit);
        if(!event.equals("owner.stream.v2")){sink.error(1,"unknown transport stream");return ()->{};}
        return scoped.subscribe(payload,new TransportScopedHttp.Events(){public void emit(String value){sink.emit(value);}public void error(int code,String message){sink.error(code,message);}});
    }
    public void invoke(Context context, String method, String payload, LakeportPluginCallback callback) {
        if(transferV2.invoke(context,method,payload,(result,code,message)->{if(code==0)callback.resolve(result);else callback.reject(code,message);}))return;
        if(wsV2.invoke(method,payload,(result,code,message)->{if(code==0)callback.resolve(result);else callback.reject(code,message);}))return;
        if(scoped.invoke(method,payload,(result,code,message)->{if(code==0)callback.resolve(result);else callback.reject(code,message);}))return;
        if(streams.invoke(method,payload,(result,code,message)->{if(code==0)callback.resolve(result);else callback.reject(code,message);}))return;
        switch(method) {
            // PATCH is unavailable; never use the full capability token.
            case "capabilities.v1": callback.resolve(TransportHttp.available()?"http-binary-get-head-post-put-delete-options.v1":""); break;
            case "cancel.v1": callback.resolve(http.cancel(payload)); break;
            case "request.v1": http.request(payload,(result,code,message)->{if(code==0)callback.resolve(result);else callback.reject(code,message);}); break;
            default: callback.reject(1,"unknown transport version/method");
        }
    }
}
