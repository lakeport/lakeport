package dev.lakeport.plugins.media;
import android.os.Handler;
import android.os.Looper;
import dev.lakeport.runtime.plugin.LakeportPluginEventSink;
import org.json.*;
import java.lang.ref.WeakReference;
import java.util.*;

/** Owner revocation suppresses callbacks synchronously, then closes UI resources. */
final class MediaViewHub {
    interface OwnedView { void closeMediaView(); }
    private static final Handler MAIN=new Handler(Looper.getMainLooper());
    private static final class Owner {
        final LakeportPluginEventSink sink;
        final Map<String,WeakReference<OwnedView>> views=new HashMap<>();
        Owner(LakeportPluginEventSink sink){this.sink=sink;}
    }
    private final Map<String,Owner> owners=new HashMap<>();
    synchronized void activate(String id,LakeportPluginEventSink sink){owners.put(id,new Owner(sink));}
    synchronized boolean attach(String owner,String id,OwnedView view){
        Owner o=owners.get(owner);if(o==null)return false;
        WeakReference<OwnedView> old=o.views.get(id);
        if(old!=null&&old.get()!=null&&old.get()!=view)return false;
        if(old==null&&o.views.size()>=64)return false;
        o.views.put(id,new WeakReference<>(view));return true;
    }
    synchronized void detach(String owner,String id,OwnedView view){
        Owner o=owners.get(owner);if(o==null)return;
        WeakReference<OwnedView> old=o.views.get(id);if(old!=null&&old.get()==view)o.views.remove(id);
    }
    synchronized void emit(String owner,String id,String kind,Object... pairs){
        Owner o=owners.get(owner);if(o==null)return;
        try{
            JSONObject event=new JSONObject().put("id",id).put("type",kind);
            for(int i=0;i<pairs.length;i+=2)event.put((String)pairs[i],pairs[i+1]);
            o.sink.emit(event.toString());
        }catch(JSONException e){throw new IllegalArgumentException(e);}
    }
    void revoke(String owner){
        final List<OwnedView> views=new ArrayList<>();
        synchronized(this){Owner o=owners.remove(owner);if(o==null)return;
            for(WeakReference<OwnedView> ref:o.views.values()){OwnedView view=ref.get();if(view!=null)views.add(view);}}
        Runnable close=()->{for(OwnedView view:views)view.closeMediaView();};
        if(Looper.myLooper()==Looper.getMainLooper())close.run();else MAIN.post(close);
    }
}
