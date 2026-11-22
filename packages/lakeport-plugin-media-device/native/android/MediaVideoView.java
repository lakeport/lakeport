package dev.lakeport.plugins.media;
import android.content.Context;
import android.content.res.AssetFileDescriptor;
import android.graphics.*;
import android.media.*;
import android.net.Uri;
import android.os.*;
import android.view.*;
import android.widget.*;
import org.json.*;
import java.io.*;
import java.net.URI;

/** Actual MediaPlayer + TextureView; no raw app path, fake readiness or JS player. */
final class MediaVideoView extends FrameLayout implements MediaViewHub.OwnedView,TextureView.SurfaceTextureListener,MediaController.MediaPlayerControl {
    private final TextureView texture;
    private final MediaController controls;
    private final AttachmentBridge bridge;
    private final MediaViewHub hub;
    private final Handler main=new Handler(Looper.getMainLooper());
    private MediaPlayer player;
    private Surface surface;
    private String owner="",id="",source="",seekId="",fit="contain";
    private boolean closed,prepared,paused=true,repeat,showControls,muted;
    private int rate=1000,volume=1000,interval=250,epoch,pendingSeek=-1,buffered;
    private String pendingSeekId="";
    private final Runnable progress=new Runnable(){public void run(){
        if(closed||player==null||!prepared)return;
        try{emit("progress","currentMs",player.getCurrentPosition(),"durationMs",player.getDuration());}
        catch(IllegalStateException e){fail(6,"Video position unavailable");return;}
        main.postDelayed(this,interval);
    }};
    MediaVideoView(Context context,dev.lakeport.runtime.plugin.NativeProperties props,AttachmentBridge bridge,MediaViewHub hub){
        super(context);this.bridge=bridge;this.hub=hub;
        texture=new TextureView(context);texture.setSurfaceTextureListener(this);
        addView(texture,new LayoutParams(LayoutParams.MATCH_PARENT,LayoutParams.MATCH_PARENT));
        controls=new MediaController(context);controls.setMediaPlayer(this);controls.setAnchorView(this);
        setClickable(true);setOnClickListener(v->{if(showControls&&prepared)controls.show();});
        update(props);
    }
    private void emit(String kind,Object... fields){if(!closed)hub.emit(owner,id,kind,fields);}
    private void fail(int code,String message){clearPlayer();setContentDescription(message);emit("error","code",code,"message",message);}
    private static boolean bool(dev.lakeport.runtime.plugin.NativeProperties p,String key,boolean fallback)throws JSONException{
        Object value=p.opt(key);if(value==null)return fallback;if(!(value instanceof Boolean))throw new IllegalArgumentException("Boolean "+key+" required");return (Boolean)value;
    }
    private static int integer(dev.lakeport.runtime.plugin.NativeProperties p,String key,int fallback,int min,int max)throws JSONException{
        Object value=p.opt(key);if(value==null)return fallback;
        if(!(value instanceof Number)||value instanceof Double||value instanceof Float)throw new IllegalArgumentException("Integer "+key+" required");
        java.math.BigInteger exact=(java.math.BigInteger)value;if(exact.compareTo(java.math.BigInteger.valueOf(min))<0||exact.compareTo(java.math.BigInteger.valueOf(max))>0)throw new IllegalArgumentException(key+" out of range");long n=exact.longValue();if(n<min||n>max)throw new IllegalArgumentException(key+" out of range");return (int)n;
    }
    private String resolve(dev.lakeport.runtime.plugin.NativeProperties p)throws Exception{
        if(p.has("handle"))return "owned:"+bridge.mediaFile(getContext(),owner,p.getString("handle")).getAbsolutePath();
        String src=p.getString("src");if(src.length()>8192)throw new IllegalArgumentException("Source too long");
        if(src.startsWith("asset:/")){
            String path=src.substring(7);
            if(path.isEmpty()||path.startsWith("/")||path.indexOf('\\')>=0)throw new IllegalArgumentException("Invalid asset");
            for(String part:path.split("/"))if(part.equals("..")||part.equals("."))throw new IllegalArgumentException("Invalid asset");
            return src;
        }
        URI url=new URI(src);if(!("http".equals(url.getScheme())||"https".equals(url.getScheme()))||url.getHost()==null||url.getUserInfo()!=null)throw new IllegalArgumentException("HTTP(S), bundle asset or owner handle required");
        return src;
    }
    void update(dev.lakeport.runtime.plugin.NativeProperties raw){
        if(closed)return;
        try{
            dev.lakeport.runtime.plugin.NativeProperties p=raw;String nextOwner=p.getString("owner"),nextId=p.getString("id");
            if(nextId.isEmpty()||nextId.length()>64||(!owner.isEmpty()&&(!owner.equals(nextOwner)||!id.equals(nextId))))throw new IllegalArgumentException("Immutable owner and view ID required");
            owner=nextOwner;id=nextId;if(!hub.attach(owner,id,this)){fail(5,"Media owner revoked or view ID already mounted");return;}
            paused=bool(p,"paused",true);repeat=bool(p,"repeat",false);muted=bool(p,"muted",false);showControls=bool(p,"controls",false);
            volume=integer(p,"volumePermille",1000,0,1000);rate=integer(p,"ratePermille",1000,0,4000);interval=integer(p,"progressMs",250,50,5000);
            fit=p.optString("fit","contain");if(!fit.equals("contain")&&!fit.equals("cover")&&!fit.equals("fill"))throw new IllegalArgumentException("Invalid fit");
            String next=resolve(p);if(!next.equals(source)||player==null){clearPlayer();source=next;open();}
            if(p.has("seekId")){
                String token=p.getString("seekId");if(token.length()>128)throw new IllegalArgumentException("seekId too long");
                if(!token.equals(seekId)){pendingSeek=integer(p,"seekMillis",0,0,86400000);pendingSeekId=token;seekId=token;if(prepared)seekPending();}
            }
            apply();transform();
        }catch(SecurityException e){fail(2,"Video access denied");}
        catch(IllegalArgumentException|JSONException e){fail(3,e.getMessage());}
        catch(Exception e){fail(4,"Video source unavailable");}
    }
    private void open()throws IOException{
        MediaPlayer next=new MediaPlayer();player=next;int current=++epoch;
        next.setOnPreparedListener(p->{if(closed||current!=epoch||player!=p)return;prepared=true;
            emit("load","durationMs",p.getDuration(),"width",p.getVideoWidth(),"height",p.getVideoHeight());
            try{apply();transform();seekPending();main.removeCallbacks(progress);main.post(progress);}
            catch(RuntimeException e){fail(6,"Video playback setup failed");}});
        next.setOnVideoSizeChangedListener((p,w,h)->{if(!closed&&current==epoch)transform();});
        next.setOnBufferingUpdateListener((p,percent)->{if(!closed&&current==epoch)buffered=percent;});
        next.setOnCompletionListener(p->{if(!closed&&current==epoch){emit("end");if(repeat){p.seekTo(0);if(!paused&&rate>0)p.start();}}});
        next.setOnSeekCompleteListener(p->{if(!closed&&current==epoch)emit("seeked","finished",true,"seekId",pendingSeekId);});
        next.setOnErrorListener((p,what,extra)->{if(!closed&&current==epoch)fail(6,"Native video error "+what+":"+extra);return true;});
        next.setOnInfoListener((p,what,extra)->{if(!closed&&current==epoch){
            if(what==MediaPlayer.MEDIA_INFO_VIDEO_RENDERING_START)emit("renderingStart");
            else if(what==MediaPlayer.MEDIA_INFO_BUFFERING_START)emit("waiting");
            else if(what==MediaPlayer.MEDIA_INFO_BUFFERING_END)emit("buffered");}return false;});
        if(surface!=null)next.setSurface(surface);
        if(source.startsWith("asset:/")){
            try(AssetFileDescriptor asset=getContext().getAssets().openFd(source.substring(7))){next.setDataSource(asset.getFileDescriptor(),asset.getStartOffset(),asset.getLength());}
        }else if(source.startsWith("owned:"))next.setDataSource(source.substring(6));
        else next.setDataSource(getContext(),Uri.parse(source));
        emit("loadStart");next.prepareAsync();
    }
    private void apply(){
        if(!prepared||player==null)return;
        player.setVolume(muted?0:volume/1000f,muted?0:volume/1000f);
        if(rate>0)player.setPlaybackParams(new PlaybackParams().setSpeed(rate/1000f));
        if(paused||rate==0||surface==null||getWindowVisibility()!=VISIBLE){player.pause();emit("paused");}
        else{player.start();emit("playing");}
        if(!showControls)controls.hide();
    }
    private void seekPending(){if(player!=null&&prepared&&pendingSeek>=0){int target=pendingSeek;pendingSeek=-1;player.seekTo(target);}}
    private void transform(){
        if(player==null||!prepared||getWidth()==0||getHeight()==0)return;
        int w=player.getVideoWidth(),h=player.getVideoHeight();if(w==0||h==0)return;
        float ratio=(float)w/h/((float)getWidth()/getHeight());float sx=1,sy=1;
        if(fit.equals("contain")){if(ratio>1)sy=1/ratio;else sx=ratio;}
        if(fit.equals("cover")){if(ratio>1)sx=ratio;else sy=1/ratio;}
        Matrix matrix=new Matrix();matrix.setScale(sx,sy,getWidth()/2f,getHeight()/2f);texture.setTransform(matrix);
    }
    @Override protected void onSizeChanged(int w,int h,int oldw,int oldh){super.onSizeChanged(w,h,oldw,oldh);transform();}
    @Override protected void onWindowVisibilityChanged(int visibility){super.onWindowVisibilityChanged(visibility);if(player!=null&&prepared)apply();}
    public void onSurfaceTextureAvailable(SurfaceTexture s,int w,int h){surface=new Surface(s);if(player!=null){player.setSurface(surface);apply();}}
    public void onSurfaceTextureSizeChanged(SurfaceTexture s,int w,int h){transform();}
    public boolean onSurfaceTextureDestroyed(SurfaceTexture s){if(player!=null){if(prepared)player.pause();player.setSurface(null);}if(surface!=null)surface.release();surface=null;return true;}
    public void onSurfaceTextureUpdated(SurfaceTexture s){}
    private void clearPlayer(){epoch++;prepared=false;pendingSeek=-1;buffered=0;main.removeCallbacks(progress);controls.hide();
        MediaPlayer old=player;player=null;if(old!=null){old.setOnPreparedListener(null);old.setOnCompletionListener(null);old.setOnSeekCompleteListener(null);old.setOnInfoListener(null);old.setOnErrorListener(null);old.setOnVideoSizeChangedListener(null);old.setOnBufferingUpdateListener(null);old.release();}}
    public void closeMediaView(){if(closed)return;closed=true;clearPlayer();hub.detach(owner,id,this);if(surface!=null){surface.release();surface=null;}texture.setSurfaceTextureListener(null);}
    public void start(){paused=false;apply();}
    public void pause(){paused=true;apply();}
    public int getDuration(){return prepared&&player!=null?player.getDuration():0;}
    public int getCurrentPosition(){return prepared&&player!=null?player.getCurrentPosition():0;}
    public void seekTo(int position){if(prepared&&player!=null)player.seekTo(Math.max(0,position));}
    public boolean isPlaying(){return prepared&&player!=null&&player.isPlaying();}
    public int getBufferPercentage(){return buffered;}
    public boolean canPause(){return true;}
    public boolean canSeekBackward(){return prepared;}
    public boolean canSeekForward(){return prepared;}
    public int getAudioSessionId(){return player==null?0:player.getAudioSessionId();}
}
