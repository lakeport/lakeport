package dev.lakeport.contextprobe;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.LinkedBlockingQueue;
import dev.lakeport.runtime.plugin.LakeportActivityContext;

public final class ActivityContextProbeActivity extends Activity {
    public static final BlockingQueue<ActivityContextProbeActivity> resumed = new LinkedBlockingQueue<>();
    @Override public void onCreate(Bundle saved) {
        super.onCreate(saved);
        LakeportActivityContext.onCreated(this, getIntent());
        android.widget.TextView label = new android.widget.TextView(this);
        label.setText("Lakeport native activity context test runner"); setContentView(label);
    }
    @Override public void onResume() { super.onResume(); LakeportActivityContext.onResumed(this); resumed.offer(this); }
    @Override public void onPause() { LakeportActivityContext.onPaused(this); super.onPause(); }
    @Override public void onDestroy() { LakeportActivityContext.onDestroyed(this); super.onDestroy(); }
    @Override public void onNewIntent(Intent intent) { super.onNewIntent(intent); setIntent(intent); LakeportActivityContext.onNewIntent(intent); }
    @SuppressWarnings("deprecation")
    @Override public void onActivityResult(int code, int result, Intent data) { super.onActivityResult(code, result, data); LakeportActivityContext.onActivityResult(this, code, result, data); }
    @Override public void onRequestPermissionsResult(int code, String[] names, int[] grants) { super.onRequestPermissionsResult(code, names, grants); LakeportActivityContext.onRequestPermissionsResult(this, code, names, grants); }
}
