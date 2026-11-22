package dev.lakeport.contextprobe;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;

public final class ActivityContextResultActivity extends Activity {
    @Override public void onCreate(Bundle saved) {
        super.onCreate(saved);
        setResult(RESULT_OK, new Intent().putExtra("probe", 42)); finish();
    }
}
