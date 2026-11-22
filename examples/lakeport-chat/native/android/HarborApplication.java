package dev.lakeport.harbor.account;

import android.app.Application;
import dev.lakeport.plugins.media.MediaPresentationContext;

/** Register resumed-Activity observation before the first Activity is created. */
public final class HarborApplication extends Application {
    @Override public void onCreate() {
        super.onCreate();
        MediaPresentationContext.install(this);
    }
}
