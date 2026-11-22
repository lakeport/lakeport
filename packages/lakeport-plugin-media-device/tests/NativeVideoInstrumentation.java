package dev.lakeport.plugins.media;
import android.app.Instrumentation;
import android.content.Intent;
import android.graphics.Bitmap;
import android.os.Bundle;
import android.view.TextureView;
import android.widget.FrameLayout;
import dev.lakeport.runtime.plugin.*;
import org.json.*;
import java.util.*;
import java.util.function.BooleanSupplier;

/** Actual Android H264 decoder, TextureView and lifecycle; no modeled player. */
public final class NativeVideoInstrumentation extends Instrumentation {
    public void onCreate(Bundle b){super.onCreate(b);start();}
    static void check(boolean ok,String message){if(!ok)throw new AssertionError(message);}
    private void waitFor(BooleanSupplier done,String message)throws InterruptedException{
        long end=android.os.SystemClock.elapsedRealtime()+15000;
        while(!done.getAsBoolean()&&android.os.SystemClock.elapsedRealtime()<end)Thread.sleep(20);
        check(done.getAsBoolean(),message);
    }
    public void onStart(){Throwable failure=null;VideoProbeActivity activity=null;
        try{
            activity=(VideoProbeActivity)startActivitySync(new Intent(getTargetContext(),VideoProbeActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            final VideoProbeActivity host=activity;
            List<JSONObject> events=Collections.synchronizedList(new ArrayList<>());String[] owner={null};Runnable[] cancel={null};MediaVideoView[] view={null};
            AttachmentBridge bridge=new AttachmentBridge();
            runOnMainSync(()->{
                cancel[0]=bridge.subscribeMedia(host,new LakeportPluginEventSink(){
                    public void emit(String raw){try{JSONObject p=new JSONObject(raw);if(p.has("owner"))owner[0]=p.getString("owner");else events.add(p);}catch(JSONException e){throw new RuntimeException(e);}}
                    public void error(int code,String message){throw new AssertionError(code+":"+message);}
                });
                check(owner[0]!=null,"missing scoped media owner");
                view[0]=new MediaVideoView(host,props(owner[0],"{}"),bridge,bridge.mediaViews);
                host.root.addView(view[0],new FrameLayout.LayoutParams(640,360));
            });
            waitFor(()->has(events,"end"),"real video did not reach end: "+events);
            check(has(events,"load")&&has(events,"progress")&&has(events,"renderingStart"),"missing real decoder/render events: "+events);
            check(!has(events,"error"),"native playback error: "+events);
            runOnMainSync(()->{
                TextureView texture=(TextureView)view[0].getChildAt(0);Bitmap frame=texture.getBitmap();
                check(frame!=null&&frame.getWidth()==640&&frame.getHeight()==360,"actual TextureView frame missing");
                Set<Integer> colors=new HashSet<>();for(int y=20;y<frame.getHeight();y+=20)for(int x=20;x<frame.getWidth();x+=20)colors.add(frame.getPixel(x,y)&0xffffff);
                check(colors.size()>8,"decoded fixture frame has no color detail");frame.recycle();
                view[0].update(props(owner[0],"{\"paused\":true,\"seekId\":\"again\",\"seekMillis\":100,\"volumePermille\":250,\"ratePermille\":1500}"));
                check(!view[0].isPlaying(),"pause failed");
            });
            waitFor(()->has(events,"seeked"),"native seek did not settle");
            runOnMainSync(()->{
                view[0].update(props(owner[0],"{\"ratePermille\":5000}"));check(lastCode(events)==3,"invalid rate not rejected");
                view[0].update(props(owner[0],"{\"src\":\"asset:/../secret\"}"));check(lastCode(events)==3,"asset traversal admitted");
                view[0].update(props(owner[0],"{\"src\":\"asset:/missing.mp4\"}"));check(lastCode(events)==4,"missing asset not unavailable");
                view[0].update(props(owner[0],"{\"paused\":true}"));
                cancel[0].run();cancel[0].run();view[0].closeMediaView();
                host.root.removeView(view[0]);
            });
            int count=events.size();Thread.sleep(300);check(events.size()==count,"late event after owner cancellation");
        }catch(Throwable e){failure=e;}
        finally{if(activity!=null){VideoProbeActivity host=activity;runOnMainSync(host::finish);}}
        Bundle result=new Bundle();result.putString("stream",failure==null?
            "PASS real Android H264/TextureView: load/progress/rendering/end, sampled decoded frame colors, pause/seek, invalid rate/path and missing asset rejection, owner revoke and no late callbacks. Own probe UID; no Harbor UI/audio/background claim.\n":"FAIL "+failure+"\n");
        finish(failure==null?-1:0,result);
    }
    private static boolean has(List<JSONObject> events,String kind){synchronized(events){for(JSONObject e:events)if(kind.equals(e.optString("type")))return true;}return false;}
    private static int lastCode(List<JSONObject> events){synchronized(events){return events.get(events.size()-1).optInt("code",-1);}}
    private static dev.lakeport.runtime.plugin.NativeProperties props(String owner,String changes){try{
        JSONObject p=new JSONObject().put("owner",owner).put("id","clip").put("src","asset:/clip.mp4").put("paused",false).put("muted",true).put("progressMs",50);
        JSONObject c=new JSONObject(changes);Iterator<String> keys=c.keys();while(keys.hasNext()){String k=keys.next();p.put(k,c.get(k));}java.util.List<Object> pairs=new java.util.ArrayList<>();Iterator<String> names=p.keys();while(names.hasNext()){String name=names.next();Object value=p.get(name);Object[] tagged=value instanceof Boolean?new Object[]{"boolean",value}:value instanceof Number?new Object[]{"integer",value.toString()}:new Object[]{"string",(String)value};pairs.add(new Object[]{name,tagged});}return new dev.lakeport.runtime.plugin.NativeProperties(pairs.toArray());
    }catch(JSONException e){throw new RuntimeException(e);}}
}
