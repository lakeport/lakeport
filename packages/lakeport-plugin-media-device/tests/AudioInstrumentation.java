package dev.lakeport.plugins.media;
import android.app.*;
import android.content.Intent;
import android.os.Bundle;
import dev.lakeport.runtime.plugin.*;
import org.json.*;
import java.io.*;
import java.util.*;
import java.util.concurrent.*;
import java.util.function.Predicate;

/** Actual MediaPlayer/AAC + native owner/FS operations. Fixture is explicitly a
 * generated tone for playback, never a simulated microphone recording. */
public final class AudioInstrumentation extends Instrumentation {
    private String stage="save";
    public void onCreate(Bundle args){super.onCreate(args);stage=args.getString("stage","save");start();}
    static void check(boolean ok,String message){if(!ok)throw new AssertionError(message);}
    static final class Reply {String raw,message;int code=-1;final CountDownLatch done=new CountDownLatch(1);}
    private MediaAudio audio;private AttachmentBridge bridge;
    private final List<JSONObject> events=Collections.synchronizedList(new ArrayList<>());
    private final List<Runnable> cancellations=new ArrayList<>();
    private JSONObject invoke(String method,JSONObject payload)throws Exception{
        Reply reply=new Reply();audio.invoke(getTargetContext(),"audio."+method+".v1",payload.toString(),new LakeportPluginCallback(){
            public void resolve(String value){reply.raw=value;reply.done.countDown();}
            public void reject(int code,String message){reply.code=code;reply.message=message;reply.done.countDown();}
        });
        check(reply.done.await(15,TimeUnit.SECONDS),"native operation timeout: "+method);
        if(reply.code>=0)return new JSONObject().put("error",reply.code).put("message",reply.message);
        return new JSONObject(reply.raw);
    }
    private String owner()throws Exception{
        final String[] token={null};CountDownLatch ready=new CountDownLatch(1);
        Runnable close=audio.subscribe(getTargetContext(),"{}",new LakeportPluginEventSink(){
            public void emit(String value){try{JSONObject event=new JSONObject(value);if(event.has("owner")){token[0]=event.getString("owner");ready.countDown();}else events.add(event);}catch(JSONException e){throw new AssertionError(e);}}
            public void error(int code,String message){throw new AssertionError(code+":"+message);}
        });
        cancellations.add(close);check(ready.await(5,TimeUnit.SECONDS),"owner timeout");return token[0];
    }
    private void await(Predicate<JSONObject> predicate)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(10);
        while(System.nanoTime()<deadline){synchronized(events){for(JSONObject event:events)if(predicate.test(event))return;}Thread.sleep(20);}
        throw new AssertionError("actual native event absent: "+events);
    }
    private static String kind(JSONObject e){return e.optString("type","");}
    private JSONObject params(String owner)throws JSONException{return new JSONObject().put("owner",owner);}
    public void onStart(){Throwable failure=null;Activity activity=null;
        try{
            activity=startActivitySync(new Intent(getTargetContext(),AudioProbeActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            bridge=new AttachmentBridge();audio=new MediaAudio(bridge);
            JSONObject caps=invoke("capabilities",new JSONObject());check(caps.getBoolean("playback"),"AAC playback not advertised");
            String owner=owner();byte[] fixture=AttachmentStore.bounded(getTargetContext().getAssets().open("voice-fixture.m4a"),32768);
            JSONObject file;
            if(stage.equals("restore"))file=invoke("note.restore",params(owner));
            else{
                String handle=bridge.audioStore(getTargetContext()).add(owner,fixture,"audio/mp4","fixture-tone.m4a").getString("handle");
                file=invoke("note.save",params(owner).put("handle",handle));
            }
            check(!file.has("error")&&file.getInt("byteLength")==fixture.length,"actual native save/restore descriptor: "+file);
            String handle=file.getString("handle");
            byte[] restored=AttachmentStore.bounded(new FileInputStream(bridge.mediaFile(getTargetContext(),owner,handle)),32768);
            check(Arrays.equals(restored,fixture),"private restored bytes differ from actual selected fixture");
            check(invoke("play",params(owner).put("handle",handle).put("volumePermille",250).put("ratePermille",1000)).length()==0,"play rejected");
            await(e->kind(e).equals("playing"));await(e->kind(e).equals("progress")&&e.optInt("positionMs")>0);
            check(invoke("play.pause",params(owner)).length()==0,"pause rejected");await(e->kind(e).equals("playbackPaused"));
            check(invoke("play.seek",params(owner).put("positionMs",0)).length()==0,"seek rejected");
            check(invoke("play.resume",params(owner)).length()==0,"resume rejected");await(e->kind(e).equals("ended"));
            check(invoke("play",params(owner).put("handle",handle).put("ratePermille",4001)).optInt("error")==3,"invalid rate admitted");
            String other=owner();check(invoke("play",params(other).put("handle",handle)).has("error"),"foreign handle admitted");
            String bad=bridge.audioStore(getTargetContext()).add(owner,new byte[]{1,2,3},"audio/mp4","invalid.m4a").getString("handle");
            check(invoke("play",params(owner).put("handle",bad)).has("error"),"invalid container admitted");
            events.clear();check(invoke("play",params(owner).put("handle",handle)).length()==0,"second play rejected");await(e->kind(e).equals("playing"));
            for(Runnable close:cancellations)close.run();waitForIdleSync();int count=events.size();Thread.sleep(250);check(events.size()==count,"event after owner revocation");
            check(invoke("note.restore",params(owner)).optInt("error")==5,"revoked owner admitted");
            Bundle result=new Bundle();result.putString("stream","PASS actual Android AAC MediaPlayer/privateFS "+stage+" PID="+android.os.Process.myPid()+" bytes="+fixture.length+" durationMs="+file.getInt("durationMs")+"; play/progress/pause/seek/resume/end, malformed/foreign/invalid-rate/revoked guards and disposal. Generated tone is playback fixture; NO microphone/audible-output claim.\n");finish(-1,result);return;
        }catch(Throwable e){failure=e;}
        finally{for(Runnable close:cancellations)close.run();if(activity!=null){Activity closing=activity;runOnMainSync(closing::finish);}}
        Bundle result=new Bundle();result.putString("stream","FAIL "+failure+"\n");finish(0,result);
    }
}
