package dev.lakeport.plugins.media;
import android.app.*;
import android.content.Intent;
import android.os.Bundle;
import android.widget.TextView;
import java.util.concurrent.CountDownLatch;

/** Actual Activity/Fragment lifecycle; external media intents are counted and
 * deliberately blocked. This negative probe makes no capture-success claim. */
@SuppressWarnings("deprecation")
public final class AttachmentPickerProbeActivity extends Activity {
    static volatile AttachmentPickerProbeActivity current;
    static volatile CountDownLatch resumed;
    static int launches;
    public void onCreate(Bundle state){super.onCreate(state);TextView label=new TextView(this);label.setText("Picker owner / recreation guard probe");setContentView(label);}
    public void onResume(){super.onResume();current=this;CountDownLatch latch=resumed;if(latch!=null)latch.countDown();}
    public void startActivityFromFragment(Fragment fragment,Intent intent,int requestCode,Bundle options){launches++;}
}
