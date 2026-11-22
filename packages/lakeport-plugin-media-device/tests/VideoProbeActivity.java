package dev.lakeport.plugins.media;
import android.app.Activity;
import android.os.Bundle;
import android.widget.FrameLayout;
/** A real window/surface for native decoder instrumentation; never Harbor's UID. */
public final class VideoProbeActivity extends Activity {
    FrameLayout root;
    public void onCreate(Bundle b){super.onCreate(b);root=new FrameLayout(this);setContentView(root);}
}
