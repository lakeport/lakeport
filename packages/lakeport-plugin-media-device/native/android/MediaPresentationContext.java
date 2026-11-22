package dev.lakeport.plugins.media;
import android.app.*;
import android.content.Context;
import android.os.Bundle;
import java.lang.ref.WeakReference;

/** Installed by mounted media host view before resume; never retains an Activity. */
public final class MediaPresentationContext implements Application.ActivityLifecycleCallbacks {
    private static final MediaPresentationContext INSTANCE=new MediaPresentationContext();
    private static WeakReference<Activity> foreground=new WeakReference<>(null);
    private static Application installed;
    private MediaPresentationContext(){}
    public static synchronized void install(Context context){
        Context app=context.getApplicationContext();
        if(installed==null && app instanceof Application){installed=(Application)app;installed.registerActivityLifecycleCallbacks(INSTANCE);}
    }
    public static synchronized Activity currentForegroundActivity(){
        Activity a=foreground.get();
        return a==null||a.isFinishing()||a.isDestroyed()?null:a;
    }
    public void onActivityResumed(Activity a){synchronized(MediaPresentationContext.class){foreground=new WeakReference<>(a);}}
    public void onActivityPaused(Activity a){synchronized(MediaPresentationContext.class){if(foreground.get()==a)foreground.clear();}}
    public void onActivityDestroyed(Activity a){onActivityPaused(a);}
    public void onActivityCreated(Activity a,Bundle b){}
    public void onActivityStarted(Activity a){}
    public void onActivityStopped(Activity a){}
    public void onActivitySaveInstanceState(Activity a,Bundle b){}
}
