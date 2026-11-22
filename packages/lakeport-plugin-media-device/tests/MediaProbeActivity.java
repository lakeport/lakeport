package dev.lakeport.media.probe;
import android.app.Activity;
import android.os.*;
import android.widget.TextView;
import dev.lakeport.plugins.media.MediaDevicePlugin;
import dev.lakeport.runtime.plugin.*;
import org.json.*;
import java.io.*;

/** Actual emulator host probe; no Lean/refinement or physical-hardware claim. */
public final class MediaProbeActivity extends Activity {
    final StringBuilder log=new StringBuilder();
    TextView text;
    final Handler h=new Handler(Looper.getMainLooper());
    void record(String s){log.append(s).append('\n');text.setText(log.toString());
        try(FileOutputStream f=openFileOutput("report.txt",0)){f.write(log.toString().getBytes(java.nio.charset.StandardCharsets.UTF_8));}
        catch(IOException e){throw new RuntimeException(e);}}
    void require(boolean yes,String msg){if(!yes){record("FAIL "+msg);throw new AssertionError(msg);}record("PASS "+msg);}
    public void onCreate(Bundle b){super.onCreate(b);text=new TextView(this);text.setTextSize(16);setContentView(text);
        MediaDevicePlugin p=new MediaDevicePlugin();
        p.invoke(this,"v1.device","{}",new LakeportPluginCallback(){
            public void resolve(String data){record("device "+data);require(data.contains("android"),"native device info");}
            public void reject(int c,String m){require(false,m);}});
        p.invoke(this,"v1.device","[]",new LakeportPluginCallback(){
            public void resolve(String data){require(false,"invalid accepted");}
            public void reject(int c,String m){require(c==3,"malformed JSON rejection");}});
        p.invoke(this,"v1.permission","{\"kind\":\"camera\",\"request\":false}",new LakeportPluginCallback(){
            public void resolve(String data){require(data.contains("denied"),"camera initially denied");}
            public void reject(int c,String m){require(false,m);}});
        p.subscribe(this,"v1.location","{\"highAccuracy\":true}",new LakeportPluginEventSink(){
            public void emit(String data){require(false,"unpermitted location success");}
            public void error(int c,String m){require(c==2,"location denied before provider access");}});
        final int[] paths={0}; final boolean[] cancelled={false};
        Runnable network=p.subscribe(this,"v1.network","{}",new LakeportPluginEventSink(){
            public void emit(String data){require(!cancelled[0],"no post-cancel network callback");paths[0]++;record("native path "+data);}
            public void error(int c,String m){require(false,"network "+m);}});
        final int[] motion={0};
        Runnable sensor=p.subscribe(this,"v1.motion","{}",new LakeportPluginEventSink(){
            public void emit(String data){motion[0]++;}
            public void error(int c,String m){record("sensor unavailable "+c+" "+m);}});
        h.postDelayed(()->{network.run();network.run();cancelled[0]=true;sensor.run();
            require(paths[0]>0,"real ConnectivityManager callback");
            require(motion[0]>0,"emulated accelerometer callback");
            h.postDelayed(()->record("COMPLETE emulator checks; physical capture/BLE/background remain open"),500);
        },2000);
    }
}
