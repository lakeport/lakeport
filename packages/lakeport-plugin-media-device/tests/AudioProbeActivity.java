package dev.lakeport.plugins.media;
import android.app.Activity;
import android.os.Bundle;
import android.widget.TextView;
import dev.lakeport.runtime.plugin.LakeportActivityContext;

/** Own-UID native probe host; forwards the production core context hooks. */
public final class AudioProbeActivity extends Activity {
    public void onCreate(Bundle state){super.onCreate(state);LakeportActivityContext.onCreated(this,getIntent());TextView text=new TextView(this);text.setText("Native local audio playback / private file probe");setContentView(text);}
    public void onResume(){super.onResume();LakeportActivityContext.onResumed(this);}
    public void onPause(){LakeportActivityContext.onPaused(this);super.onPause();}
    public void onDestroy(){LakeportActivityContext.onDestroyed(this);super.onDestroy();}
}
