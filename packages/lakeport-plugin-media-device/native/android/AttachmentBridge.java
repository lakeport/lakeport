package dev.lakeport.plugins.media;
import android.app.Activity;
import android.content.Context;
import android.graphics.BitmapFactory;
import android.os.*;
import android.util.Base64;
import dev.lakeport.runtime.plugin.*;
import org.json.*;
import java.util.*;

final class AttachmentBridge {
    private final Handler main=new Handler(Looper.getMainLooper());
    private AttachmentStore store;
    private final Map<String,AttachmentPicker> pickers=new HashMap<>();
    private final Set<String> reading=new HashSet<>();
    final MediaViewHub mediaViews=new MediaViewHub();
    private synchronized AttachmentStore store(Context c)throws java.io.IOException{if(store==null)store=new AttachmentStore(c);return store;}
    Runnable subscribe(Context context,LakeportPluginEventSink sink){
        try{
            AttachmentStore fs=store(context);String owner=fs.owner();sink.emit(new JSONObject().put("owner",owner).toString());
            return ()->{fs.revoke(owner);main.post(()->{AttachmentPicker p=pickers.remove(owner);if(p!=null)p.cancel();});};
        }catch(Exception e){sink.error(4,e.toString());return ()->{};}
    }
    java.io.File mediaFile(Context context,String owner,String handle)throws java.io.IOException{return store(context).entry(owner,handle).file;}
    AttachmentStore audioStore(Context context)throws java.io.IOException{return store(context);}
    Runnable subscribeMedia(Context context,LakeportPluginEventSink sink){
        final String[] owner={null};
        Runnable cancel=subscribe(context,new LakeportPluginEventSink(){
            public void emit(String ready){try{owner[0]=new JSONObject(ready).getString("owner");mediaViews.activate(owner[0],sink);sink.emit(ready);}
                catch(JSONException e){sink.error(6,"Invalid native media owner");}}
            public void error(int code,String message){sink.error(code,message);}
        });
        return ()->{if(owner[0]!=null)mediaViews.revoke(owner[0]);cancel.run();};
    }
    void invoke(Context context,String method,String payload,LakeportPluginCallback cb){
        final JSONObject p;final String owner;
        try{p=new JSONObject(payload);owner=p.getString("owner");}
        catch(JSONException e){cb.reject(3,"Invalid attachment JSON/owner");return;}
        if(method.equals("attachment.read.v1")){synchronized(reading){if(!reading.add(owner)){cb.reject(4,"One read already pending");return;}}}
        main.post(()->{
            try{
                AttachmentStore fs=store(context);fs.owned(owner);JSONObject result=new JSONObject();
                switch(method){
                case "attachment.read.v1":{
                    Object off=p.get("offset"),max=p.get("maxBytes");
                    if(!(off instanceof Integer)||!(max instanceof Integer))throw new IllegalArgumentException("Integer read bounds required");
                    result=fs.read(owner,p.getString("handle"),(Integer)off,(Integer)max);break;}
                case "attachment.release.v1":fs.release(owner,p.getString("handle"));break;
                case "attachment.persist.v1":result.put("id",fs.persist(owner,p.getString("handle")));break;
                case "attachment.restore.v1":result=fs.restore(owner,p.getString("id"));break;
                case "attachment.draft.save.v1":
                    if(p.getString("text").getBytes(java.nio.charset.StandardCharsets.UTF_8).length>8192)throw new IllegalArgumentException("Draft text exceeds8192 bytes");
                    fs.saveDraft(owner,p.getString("text"),p.isNull("attachment")?null:p.getString("attachment"));break;
                case "attachment.draft.load.v1":result=fs.loadDraft(owner);break;
                case "attachment.import.v1":{
                    String raw=p.getString("base64"),mime=p.getString("mime");if(raw.length()>43692)throw new IllegalArgumentException("32KiB photo limit");
                    byte[] data=Base64.decode(raw,Base64.DEFAULT);
                    if(data.length>32768||!mime.startsWith("image/")||BitmapFactory.decodeByteArray(data,0,data.length)==null)throw new IllegalArgumentException("Invalid image");
                    result=fs.add(owner,data,mime,p.getString("name"));break;}
                case "attachment.pick.v1":{
                    String source=p.getString("source");if(!source.equals("library")&&!source.equals("camera-thumbnail"))throw new IllegalArgumentException("Choose library or explicit camera-thumbnail");
                    Activity a=MediaPresentationContext.currentForegroundActivity();
                    if(a==null){cb.reject(4,"No resumed Activity");return;}
                    if(pickers.containsKey(owner)){cb.reject(4,"Selection already pending");return;}
                    AttachmentPicker picker=AttachmentPicker.open(a,source.equals("camera-thumbnail"),(data,mime,name,e)->{
                        pickers.remove(owner);
                        if(e!=null){reject(cb,e);return;}
                        try{cb.resolve(fs.add(owner,data,mime,name).toString());}catch(Exception failure){reject(cb,failure);}
                    });
                    pickers.put(owner,picker);return;}
                default:cb.reject(1,"Unknown attachment method");return;
                }
                cb.resolve(result.toString());
            }catch(Exception e){reject(cb,e);}
            finally{if(method.equals("attachment.read.v1")){synchronized(reading){reading.remove(owner);}}}
        });
    }
    private static void reject(LakeportPluginCallback cb,Exception e){
        cb.reject(e instanceof SecurityException?2:e instanceof java.util.concurrent.CancellationException?5:
            e instanceof IllegalArgumentException||e instanceof JSONException?3:4,e.getMessage()==null?e.toString():e.getMessage());
    }
}
