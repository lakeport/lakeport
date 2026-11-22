package dev.lakeport.plugins.media;

import android.Manifest;
import android.app.*;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.media.*;
import android.os.*;
import android.util.AtomicFile;
import dev.lakeport.runtime.plugin.*;
import org.json.*;
import java.io.*;
import java.lang.ref.WeakReference;
import java.util.*;
import java.util.concurrent.atomic.AtomicBoolean;

/** Real foreground MediaRecorder/MediaPlayer. The owner stream is a resource
 * lease; permission requests have independent terminal registrations. No raw
 * caller paths, synthesized capture, background service or upload are admitted. */
@SuppressWarnings("deprecation")
final class MediaAudio {
    static final int MAX_BYTES=32768,MAX_MS=8000;
    private final AttachmentBridge files;
    private final Handler main=new Handler(Looper.getMainLooper());
    private final Map<String,Owner> owners=new HashMap<>();
    MediaAudio(AttachmentBridge files){this.files=files;}
    private static JSONObject args(String raw)throws JSONException{return new JSONObject(raw);}
    private static int integer(JSONObject p,String name,int fallback,int min,int max)throws JSONException{
        Object raw=p.opt(name);if(raw==null)return fallback;
        if(!(raw instanceof Integer)||(Integer)raw<min||(Integer)raw>max)throw new IllegalArgumentException("Invalid "+name);
        return (Integer)raw;
    }
    private synchronized Owner owner(String token){Owner o=owners.get(token);if(o==null||o.closed.get())throw new java.util.concurrent.CancellationException("Audio owner revoked");return o;}
    private static int code(Exception e){return e instanceof SecurityException?2:e instanceof java.util.concurrent.CancellationException?5:e instanceof IllegalArgumentException||e instanceof JSONException?3:4;}
    private static String message(Exception e){
        if(e instanceof IOException)return "Native audio encoder or private file unavailable";
        return e.getMessage()==null?e.getClass().getSimpleName():e.getMessage();
    }
    private final class Call implements LakeportPluginCallback {
        final AtomicBoolean terminal=new AtomicBoolean();final LakeportPluginCallback target;
        final LakeportOwnerScope.Registration registration;
        Call(LakeportOwnerScope scope,LakeportPluginCallback target){
            this.target=target;registration=scope.register(()->{if(terminal.compareAndSet(false,true))main.post(()->target.reject(5,"Audio owner revoked"));});
        }
        public void resolve(String value){if(registration.finish()&&terminal.compareAndSet(false,true))target.resolve(value);}
        public void reject(int code,String message){if(registration.finish()&&terminal.compareAndSet(false,true))target.reject(code,message);}
    }
    private static boolean aac(boolean encode){
        for(MediaCodecInfo c:new MediaCodecList(MediaCodecList.ALL_CODECS).getCodecInfos())if(c.isEncoder()==encode)
            for(String type:c.getSupportedTypes())if(type.equalsIgnoreCase("audio/mp4a-latm"))return true;
        return false;
    }
    String capabilities(Context c,String raw)throws JSONException{
        args(raw);return MediaDevicePlugin.json("version",1,"record",c.getPackageManager().hasSystemFeature(PackageManager.FEATURE_MICROPHONE)&&aac(true),
            "playback",aac(false),"persistence",true,"chooseFile",true,"maxBytes",MAX_BYTES,"maxDurationMs",MAX_MS,"mime","audio/mp4","foregroundOnly",true);
    }
    Runnable subscribe(Context context,String raw,LakeportPluginEventSink sink){
        final Owner[] holder={null};final Runnable cancelFiles;
        try{
            args(raw);
            cancelFiles=files.subscribe(context,new LakeportPluginEventSink(){
                public void emit(String ready){try{
                    Owner o=new Owner(context,new JSONObject(ready).getString("owner"),sink);holder[0]=o;
                    synchronized(MediaAudio.this){owners.put(o.token,o);}sink.emit(ready);
                }catch(Exception e){sink.error(code(e),message(e));}}
                public void error(int c,String m){sink.error(c,m);}
            });
        }catch(Exception e){sink.error(code(e),message(e));return ()->{};}
        return ()->{Owner o=holder[0];if(o!=null){synchronized(MediaAudio.this){owners.remove(o.token);}o.close();}cancelFiles.run();};
    }
    void invoke(Context context,String method,String raw,LakeportPluginCallback cb){
        main.post(()->{
            LakeportPluginCallback settled=cb;
            try{
                if(context==null){cb.reject(4,"Android audio context unavailable");return;}
                if(method.equals("audio.capabilities.v1")){cb.resolve(capabilities(context,raw));return;}
                JSONObject p=args(raw);Owner o=owner(p.getString("owner"));settled=new Call(o.scope,cb);
                switch(method){
                case "audio.record.start.v1":o.start(settled);return;
                case "audio.record.pause.v1":o.pauseRecording();break;
                case "audio.record.resume.v1":o.resumeRecording();break;
                case "audio.record.stop.v1":o.finishRecording();break;
                case "audio.record.cancel.v1":o.abortRecording("Recording cancelled",false);o.emit("recordingCancelled");break;
                case "audio.play.v1":o.play(p.getString("handle"),integer(p,"volumePermille",1000,0,1000),integer(p,"ratePermille",1000,500,2000));break;
                case "audio.play.pause.v1":if(o.player==null||!o.prepared)throw new IllegalStateException("No prepared voice note");o.pausePlayback();break;
                case "audio.play.resume.v1":o.resumePlayback();break;
                case "audio.play.stop.v1":o.clearPlayer();o.emit("stopped");break;
                case "audio.play.seek.v1":o.seek(integer(p,"positionMs",0,0,MAX_MS));break;
                case "audio.note.save.v1":settled.resolve(o.save(p.getString("handle")).toString());return;
                case "audio.note.restore.v1":settled.resolve(o.restore().toString());return;
                case "audio.note.choose.v1":o.choose(settled);return;
                default:settled.reject(1,"Unknown local voice-note method");return;
                }
                settled.resolve("{}");
            }catch(Exception e){settled.reject(code(e),message(e));}
        });
    }
    private final class Owner implements Application.ActivityLifecycleCallbacks {
        final Context context;final Application application;final String token;final LakeportPluginEventSink sink;
        final LakeportOwnerScope scope=new LakeportOwnerScope();final AtomicBoolean closed=new AtomicBoolean();
        WeakReference<Activity> activity=new WeakReference<>(null);
        MediaRecorder recorder;MediaPlayer player;File recording;
        LakeportPluginCallback starting;boolean permissionPending,recordPaused,prepared;
        int permissionCode=-1,playDuration,playEpoch;long activeMs,activeSince;
        String currentHandle="";
        final AudioManager audio;
        boolean focus;
        final AudioManager.OnAudioFocusChangeListener focusListener=change->{
            if(change<0)main.post(()->{if(!closed.get()&&player!=null){
                if(prepared)pausePlayback();else{clearPlayer();emit("error","code",4,"message","Audio focus lost while loading");}
            }});
        };
        final Runnable deadline=()->{if(!closed.get()&&recorder!=null)try{finishRecording();}catch(Exception e){abortRecording(message(e),true);}};
        final Runnable idleExpiry=()->{if(!closed.get()&&recorder!=null)abortRecording("Paused recording expired",true);};
        final Runnable progress=new Runnable(){public void run(){
            if(closed.get()||player==null||!prepared)return;
            try{emit("progress","positionMs",Math.min(MAX_MS,Math.max(0,player.getCurrentPosition())),"durationMs",playDuration);main.postDelayed(this,200);}
            catch(RuntimeException e){clearPlayer();emit("error","code",6,"message","Audio playback failed");}
        }};
        Owner(Context c,String token,LakeportPluginEventSink sink){
            context=c.getApplicationContext();application=(Application)context;this.token=token;this.sink=sink;
            audio=(AudioManager)context.getSystemService(Context.AUDIO_SERVICE);application.registerActivityLifecycleCallbacks(this);
        }
        void emit(String type,Object... fields){
            if(closed.get())return;
            Object[] all=new Object[fields.length+2];all[0]="type";all[1]=type;System.arraycopy(fields,0,all,2,fields.length);
            sink.emit(MediaDevicePlugin.json(all));
        }
        void close(){
            if(!closed.compareAndSet(false,true))return;scope.close();
            main.post(()->{abortRecording("Audio owner cancelled",false);clearPlayer();application.unregisterActivityLifecycleCallbacks(this);});
        }
        void foreground(){
            Activity a=LakeportActivityContext.currentForegroundActivity();
            if(a==null)throw new IllegalStateException("No resumed Activity for audio operation");activity=new WeakReference<>(a);
        }
        void start(LakeportPluginCallback cb)throws Exception{
            if(starting!=null||recorder!=null)throw new IllegalStateException("Recording already active");foreground();
            if(!context.getPackageManager().hasSystemFeature(PackageManager.FEATURE_MICROPHONE)||!aac(true))throw new IllegalStateException("Microphone/AAC encoder unavailable");
            clearPlayer();starting=cb;
            if(context.checkSelfPermission(Manifest.permission.RECORD_AUDIO)==PackageManager.PERMISSION_GRANTED){beginRecording();return;}
            permissionPending=true;
            permissionCode=LakeportActivityContext.requestPermissions(scope,new String[]{Manifest.permission.RECORD_AUDIO},new LakeportActivityContext.PermissionResult(){
                public void completed(String[] permissions,int[] results){
                    permissionPending=false;permissionCode=-1;if(closed.get()||starting==null)return;
                    if(results.length!=1||results[0]!=PackageManager.PERMISSION_GRANTED){failStart(2,"Microphone permission denied");return;}
                    // OS permission completion may precede Activity.onResume.
                    if(LakeportActivityContext.currentForegroundActivity()==activity.get())beginRecording();
                }
                public void failed(int c,String m){permissionPending=false;permissionCode=-1;failStart(c,m);}
            });
        }
        void failStart(int c,String m){LakeportPluginCallback cb=starting;starting=null;if(cb!=null)cb.reject(c,m);}
        void beginRecording(){
            if(closed.get()||starting==null||permissionPending)return;
            try{
                if(LakeportActivityContext.currentForegroundActivity()!=activity.get())throw new IllegalStateException("Recording requires the original resumed Activity");
                File dir=new File(context.getCacheDir().getCanonicalFile(),"lakeport-voice");
                if(!dir.isDirectory()&&!dir.mkdirs())throw new IOException("Private recording directory unavailable");
                if(!dir.getCanonicalPath().equals(dir.getAbsolutePath()))throw new IOException("Invalid recording directory");
                recording=File.createTempFile("voice-",".m4a",dir);recorder=new MediaRecorder();
                recorder.setAudioSource(MediaRecorder.AudioSource.MIC);recorder.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4);
                recorder.setAudioEncoder(MediaRecorder.AudioEncoder.AAC);recorder.setAudioChannels(1);recorder.setAudioSamplingRate(16000);recorder.setAudioEncodingBitRate(24000);
                recorder.setOutputFile(recording.getPath());recorder.setMaxFileSize(MAX_BYTES);
                recorder.setOnErrorListener((r,what,extra)->{if(recorder==r)abortRecording("Native audio recorder error",true);});
                recorder.setOnInfoListener((r,what,extra)->{if(recorder==r&&what==MediaRecorder.MEDIA_RECORDER_INFO_MAX_FILESIZE_REACHED)try{finishRecording();}catch(Exception e){abortRecording(message(e),true);}});
                recorder.prepare();recorder.start();activeMs=0;activeSince=SystemClock.elapsedRealtime();recordPaused=false;
                main.postDelayed(deadline,7500);emit("recording");LakeportPluginCallback cb=starting;starting=null;cb.resolve("{}");
            }catch(Exception e){
                LakeportPluginCallback cb=starting;starting=null;abortRecording(message(e),false);
                if(cb!=null)cb.reject(code(e),message(e));
            }
        }
        void pauseRecording(){
            if(recorder==null||recordPaused)throw new IllegalStateException("Recording is not active");
            recorder.pause();activeMs+=SystemClock.elapsedRealtime()-activeSince;recordPaused=true;main.removeCallbacks(deadline);main.postDelayed(idleExpiry,60000);emit("recordingPaused");
        }
        void resumeRecording(){
            if(recorder==null||!recordPaused)throw new IllegalStateException("Recording is not paused");foreground();
            recorder.resume();recordPaused=false;activeSince=SystemClock.elapsedRealtime();main.removeCallbacks(idleExpiry);main.postDelayed(deadline,Math.max(1,7500-activeMs));emit("recording");
        }
        void abortRecording(String reason,boolean notify){
            main.removeCallbacks(deadline);main.removeCallbacks(idleExpiry);
            int request=permissionCode;permissionCode=-1;permissionPending=false;
            if(request>=0)LakeportActivityContext.cancel(scope,request);
            MediaRecorder r=recorder;recorder=null;if(r!=null){try{r.reset();}catch(RuntimeException ignored){}r.release();}
            if(recording!=null){recording.delete();recording=null;}recordPaused=false;
            if(starting!=null){LakeportPluginCallback cb=starting;starting=null;cb.reject(5,reason);}
            if(notify)emit("error","code",5,"message",reason);
        }
        JSONObject inspect(String handle)throws Exception{
            AttachmentStore.Entry e=files.audioStore(context).entry(token,handle);
            if(!e.mime.equals("audio/mp4")||e.size<1||e.size>MAX_BYTES||e.file.length()!=e.size)throw new IllegalArgumentException("Voice note must be bounded audio/mp4");
            MediaMetadataRetriever m=new MediaMetadataRetriever();int duration;
            try{m.setDataSource(e.file.getPath());String ms=m.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION);duration=ms==null?0:Integer.parseInt(ms);
                if(!"yes".equals(m.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO))||"yes".equals(m.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_VIDEO)))throw new IllegalArgumentException("Audio-only voice note required");
                String mime=m.extractMetadata(MediaMetadataRetriever.METADATA_KEY_MIMETYPE);
                if(!"audio/mp4".equals(mime)&&!"video/mp4".equals(mime))throw new IllegalArgumentException("Only AAC/M4A voice notes are supported");
            }finally{m.release();}
            MediaExtractor extractor=new MediaExtractor();int tracks=0;
            try{extractor.setDataSource(e.file.getPath());for(int i=0;i<extractor.getTrackCount();i++){
                String type=extractor.getTrackFormat(i).getString(MediaFormat.KEY_MIME);
                if(type!=null&&type.startsWith("audio/")){tracks++;if(!type.equals("audio/mp4a-latm"))throw new IllegalArgumentException("AAC audio required");}
            }}finally{extractor.release();}
            if(tracks!=1)throw new IllegalArgumentException("One AAC audio track required");
            if(duration<1||duration>MAX_MS)throw new IllegalArgumentException("Voice note exceeds8000ms or contains no audio duration");
            return new JSONObject().put("handle",handle).put("mime",e.mime).put("name",e.name).put("byteLength",e.size).put("durationMs",duration);
        }
        void replaceHandle(String next)throws Exception{
            if(!currentHandle.isEmpty()&&!currentHandle.equals(next))files.audioStore(context).release(token,currentHandle);currentHandle=next;
        }
        void finishRecording()throws Exception{
            if(recorder==null)throw new IllegalStateException("No active recording");
            main.removeCallbacks(deadline);main.removeCallbacks(idleExpiry);MediaRecorder r=recorder;recorder=null;
            File f=recording;recording=null;
            try{
                r.stop();r.release();r=null;
                if(f==null||f.length()<1||f.length()>MAX_BYTES)throw new IllegalArgumentException("Voice note exceeds32768 bytes or contains no encoded data");
                byte[] bytes=AttachmentStore.bounded(new FileInputStream(f),MAX_BYTES);
                JSONObject added=files.audioStore(context).add(token,bytes,"audio/mp4","voice-note.m4a");String h=added.getString("handle");
                JSONObject result;
                try{result=inspect(h);replaceHandle(h);}catch(Exception e){files.audioStore(context).release(token,h);throw e;}
                Object[] fields=new Object[result.length()*2];Iterator<String> keys=result.keys();int i=0;while(keys.hasNext()){String k=keys.next();fields[i++]=k;fields[i++]=result.get(k);}emit("recorded",fields);
            }catch(Exception e){emit("error","code",code(e),"message",message(e));throw e;}
            finally{if(r!=null)r.release();if(f!=null)f.delete();recordPaused=false;}
        }
        boolean requestFocus(){
            if(audio==null)return false;
            focus=audio.requestAudioFocus(focusListener,AudioManager.STREAM_MUSIC,AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)==AudioManager.AUDIOFOCUS_REQUEST_GRANTED;return focus;
        }
        void clearPlayer(){
            playEpoch++;main.removeCallbacks(progress);MediaPlayer p=player;player=null;prepared=false;
            if(p!=null){p.setOnPreparedListener(null);p.setOnCompletionListener(null);p.setOnErrorListener(null);p.setOnSeekCompleteListener(null);p.release();}
            if(focus&&audio!=null)audio.abandonAudioFocus(focusListener);focus=false;
        }
        void play(String handle,int volume,int rate)throws Exception{
            if(recorder!=null||starting!=null)throw new IllegalStateException("Stop recording before playback");foreground();
            JSONObject info=inspect(handle);File file=files.mediaFile(context,token,handle);clearPlayer();if(!requestFocus())throw new IllegalStateException("Audio focus unavailable");
            player=new MediaPlayer();MediaPlayer p=player;int epoch=playEpoch;playDuration=info.getInt("durationMs");
            try{
            p.setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build());p.setDataSource(file.getPath());
            p.setOnPreparedListener(value->{
                if(closed.get()||player!=value||epoch!=playEpoch)return;
                try{if(!focus||LakeportActivityContext.currentForegroundActivity()!=activity.get())throw new IllegalStateException("Playback lost foreground or audio focus");
                    prepared=true;value.setVolume(volume/1000f,volume/1000f);value.setPlaybackParams(new PlaybackParams().setSpeed(rate/1000f));value.start();emit("playing");main.post(progress);
                }catch(Exception e){clearPlayer();emit("error","code",code(e),"message",message(e));}
            });
            p.setOnCompletionListener(value->{if(!closed.get()&&player==value){clearPlayer();emit("ended");}});
            p.setOnSeekCompleteListener(value->{if(!closed.get()&&player==value&&prepared)emit("progress","positionMs",Math.min(MAX_MS,Math.max(0,value.getCurrentPosition())),"durationMs",playDuration);});
            p.setOnErrorListener((value,what,extra)->{if(!closed.get()&&player==value){clearPlayer();emit("error","code",4,"message","Audio decode/playback failed");}return true;});
            p.prepareAsync();}catch(Exception e){clearPlayer();throw e;}
        }
        void pausePlayback(){if(player!=null&&prepared){
            main.removeCallbacks(progress);
            try{player.pause();if(focus&&audio!=null)audio.abandonAudioFocus(focusListener);focus=false;emit("playbackPaused");}
            catch(RuntimeException e){clearPlayer();emit("error","code",4,"message","Audio pause failed");}
        }}
        void resumePlayback(){
            if(player==null||!prepared)throw new IllegalStateException("No prepared voice note");foreground();if(!requestFocus())throw new IllegalStateException("Audio focus unavailable");player.start();emit("playing");main.removeCallbacks(progress);main.post(progress);
        }
        void seek(int ms){if(player==null||!prepared||ms>playDuration)throw new IllegalArgumentException("Seek outside prepared note");player.seekTo(ms);}
        File pointer()throws IOException{
            File f=new File(context.getFilesDir().getCanonicalFile(),"voice-note-v1.json");if(!f.getCanonicalPath().equals(f.getAbsolutePath()))throw new IOException("Invalid voice-note storage");return f;
        }
        JSONObject save(String handle)throws Exception{
            JSONObject result=inspect(handle);String id=files.audioStore(context).persist(token,handle);AtomicFile storage=new AtomicFile(pointer());FileOutputStream stream=null;
            try{stream=storage.startWrite();stream.write(new JSONObject().put("version",1).put("id",id).toString().getBytes(java.nio.charset.StandardCharsets.UTF_8));storage.finishWrite(stream);}
            catch(Exception e){if(stream!=null)storage.failWrite(stream);throw e;}
            return result.put("id",id);
        }
        JSONObject restore()throws Exception{
            if(recorder!=null||starting!=null)throw new IllegalStateException("Finish recording before restore");clearPlayer();File f=pointer();if(!f.exists())return new JSONObject().put("absent",true);
            JSONObject saved=new JSONObject(new String(AttachmentStore.bounded(new FileInputStream(f),4096),java.nio.charset.StandardCharsets.UTF_8));
            if(saved.getInt("version")!=1)throw new IllegalArgumentException("Unknown saved voice-note version");
            String id=saved.getString("id"),handle=files.audioStore(context).restore(token,id).getString("handle");
            try{JSONObject result=inspect(handle);replaceHandle(handle);return result.put("id",id);}
            catch(Exception e){files.audioStore(context).release(token,handle);throw e;}
        }
        void choose(LakeportPluginCallback cb){
            if(recorder!=null||starting!=null)throw new IllegalStateException("Finish recording before selecting audio");foreground();clearPlayer();
            // Providers use inconsistent MIME aliases for M4A (including
            // audio/mpeg). MIME is only a picker hint: inspect() below still
            // requires an audio-only MP4 container with one AAC track.
            Intent intent=new Intent(Intent.ACTION_OPEN_DOCUMENT).setType("audio/*").addCategory(Intent.CATEGORY_OPENABLE);
            LakeportActivityContext.startActivityForResult(scope,intent,new LakeportActivityContext.ActivityResult(){
                public void completed(int resultCode,Intent data){
                    if(closed.get())return;
                    if(resultCode!=Activity.RESULT_OK||data==null||data.getData()==null){cb.reject(5,"Audio selection cancelled");return;}
                    try{
                        if(!"content".equals(data.getData().getScheme()))throw new IllegalArgumentException("Audio picker must return an OS content handle");
                        InputStream input=context.getContentResolver().openInputStream(data.getData());if(input==null)throw new IOException("Audio file unavailable");
                        byte[] bytes=AttachmentStore.bounded(input,MAX_BYTES);
                        String handle=files.audioStore(context).add(token,bytes,"audio/mp4","selected-audio.m4a").getString("handle");
                        try{JSONObject value=inspect(handle);replaceHandle(handle);cb.resolve(value.toString());}
                        catch(Exception e){files.audioStore(context).release(token,handle);throw e;}
                    }catch(Exception e){cb.reject(code(e),message(e));}
                }
                public void failed(int c,String m){cb.reject(c,m);}
            });
        }
        public void onActivityResumed(Activity a){if(a==activity.get()&&starting!=null&&!permissionPending)main.post(this::beginRecording);}
        public void onActivityPaused(Activity a){if(a==activity.get()){
            if(recorder!=null)abortRecording("Recording cancelled when app left foreground",true);
            if(player!=null&&!prepared){clearPlayer();emit("error","code",5,"message","Audio load cancelled when app left foreground");}else pausePlayback();
        }}
        public void onActivityStopped(Activity a){if(a==activity.get()&&starting!=null)abortRecording("Recording request interrupted by background",false);}
        public void onActivityDestroyed(Activity a){if(a==activity.get()){abortRecording("Recording Activity destroyed",true);clearPlayer();}}
        public void onActivityCreated(Activity a,Bundle b){}public void onActivityStarted(Activity a){}public void onActivitySaveInstanceState(Activity a,Bundle b){}
    }
}
