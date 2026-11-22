package dev.lakeport.plugins.media;

import android.Manifest;
import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.hardware.*;
import android.location.*;
import android.net.*;
import android.os.*;
import dev.lakeport.runtime.plugin.*;
import org.json.*;
import java.util.*;

/** OS-backed adapter. Subscriptions retain native resources until owner cancellation. */
@SuppressWarnings("deprecation")
public final class MediaDevicePlugin implements LakeportPlugin {
    public String pluginId() { return "dev.lakeport.media-device"; }
    public void registerViews(LakeportPluginRegistry registry) {
        registry.registerView("dev.lakeport.media.video", new LakeportNativeViewFactory(){
            public android.view.View createView(Context c,dev.lakeport.runtime.plugin.NativeProperties props){return new MediaVideoView(c,props,attachments,attachments.mediaViews);}
            public void updateView(android.view.View view,dev.lakeport.runtime.plugin.NativeProperties props){((MediaVideoView)view).update(props);}
            public void disposeView(android.view.View view){((MediaVideoView)view).closeMediaView();}
        });
        registry.registerView("dev.lakeport.media.canvas", new LakeportNativeViewFactory() {
            public android.view.View createView(Context c, dev.lakeport.runtime.plugin.NativeProperties props) { return new MediaCanvasView(c, props); }
            public void updateView(android.view.View view, dev.lakeport.runtime.plugin.NativeProperties props) { ((MediaCanvasView) view).update(props); }
        });
        registry.registerView("dev.lakeport.media.webview", new LakeportNativeViewFactory() {
            public android.view.View createView(Context c, dev.lakeport.runtime.plugin.NativeProperties props) { return MediaWebView.create(c, props); }
            public void updateView(android.view.View view, dev.lakeport.runtime.plugin.NativeProperties props) { MediaWebView.update((android.webkit.WebView) view, props); }
            public void disposeView(android.view.View view) { MediaWebView.dispose((android.webkit.WebView) view); }
        });
        registry.registerView("dev.lakeport.media.attachment-host", new LakeportNativeViewFactory() {
            public android.view.View createView(Context c, dev.lakeport.runtime.plugin.NativeProperties props) {
                MediaPresentationContext.install(c);
                return new android.view.View(c);
            }
            public void updateView(android.view.View view, dev.lakeport.runtime.plugin.NativeProperties props) {}
        });
    }
    private final AttachmentBridge attachments=new AttachmentBridge();
    private final MediaAudio audio=new MediaAudio(attachments);
    private final Handler main = new Handler(Looper.getMainLooper());
    private static JSONObject args(String raw) throws JSONException {
        if (raw == null || !raw.trim().startsWith("{")) throw new JSONException("Expected JSON object");
        return new JSONObject(raw);
    }
    static String json(Object... pairs) {
        JSONObject p = new JSONObject();
        try { for(int i=0;i<pairs.length;i+=2) p.put((String)pairs[i],pairs[i+1]); }
        catch(JSONException e) { throw new IllegalArgumentException(e); }
        return p.toString();
    }
    public void invoke(Context context, String method, String raw, LakeportPluginCallback cb) {
        if(method.startsWith("audio.")){audio.invoke(context,method,raw,cb);return;}
        if(method.startsWith("attachment.")){attachments.invoke(context,method,raw,cb);return;}
        if(method.startsWith("canvas.")){MediaCanvasView.invoke(method,raw,cb);return;}
        if(method.startsWith("webview.")){MediaWebView.invoke(context,method,raw,cb);return;}
        if(method.startsWith("camera.")||method.startsWith("picker.")){MediaCameraPicker.invoke(context,method,raw,cb);return;}
        main.post(() -> {
            try {
                JSONObject p = args(raw);
                if (context == null) { cb.reject(4,"Android context unavailable"); return; }
                switch(method) {
                case "media.capabilities.v1":
                    cb.resolve(json("version",1,"views",new JSONArray(Arrays.asList("dev.lakeport.media.video","dev.lakeport.media.canvas","dev.lakeport.media.webview")),"ownerStream","media.owner.v1"));break;
                case "v1.capabilities":
                    cb.resolve(json("version",1,"methods",new JSONArray(Arrays.asList("v1.capabilities","v1.device","v1.permission","v1.vibrate")),
                        "streams",new JSONArray(Arrays.asList("v1.network","v1.motion","v1.location")))); break;
                case "v1.device":
                    cb.resolve(json("platform","android","model",Build.MODEL,"osVersion",Build.VERSION.RELEASE,
                        "language",Locale.getDefault().toLanguageTag()));break;
                case "v1.permission": {
                    String kind=p.getString("kind");
                    if (!p.has("request") || p.getBoolean("request")) { cb.reject(1,"Permission requests require activity-result hook; query with request:false");break; }
                    String perm;
                    switch(kind) {
                    case "camera":perm=Manifest.permission.CAMERA;break;
                    case "microphone":perm=Manifest.permission.RECORD_AUDIO;break;
                    case "geolocation":perm=Manifest.permission.ACCESS_FINE_LOCATION;break;
                    default:cb.reject(3,"Unknown permission kind");return;
                    }
                    // A denied query cannot distinguish never-prompted/permanent denial without Activity history.
                    cb.resolve(json("state",context.checkSelfPermission(perm)==PackageManager.PERMISSION_GRANTED?"granted":"denied"));break;
                }
                case "v1.vibrate": {
                    Object value=p.get("duration");
                    if (!(value instanceof Integer) || (Integer)value<0 || (Integer)value>10000) {cb.reject(3,"duration must be integer 0..10000 ms");break;}
                    Vibrator v=(Vibrator)context.getSystemService(Context.VIBRATOR_SERVICE);
                    if(v==null || !v.hasVibrator()) {cb.reject(4,"No vibrator hardware");break;}
                    if((Integer)value==0) v.cancel();
                    else if(Build.VERSION.SDK_INT>=26) v.vibrate(VibrationEffect.createOneShot((Integer)value,VibrationEffect.DEFAULT_AMPLITUDE));
                    else v.vibrate(((Integer)value).longValue());
                    cb.resolve("{}");break;
                }
                default:cb.reject(1,"Unknown versioned method "+method);
                }
            } catch(SecurityException e) { cb.reject(2,e.toString()); }
              catch(JSONException|IllegalArgumentException e) { cb.reject(3,e.toString()); }
              catch(RuntimeException e) { cb.reject(6,e.toString()); }
        });
    }
    private final class Scope {
        boolean closed;
        final List<Runnable> cleanup=new ArrayList<>();
        final LakeportPluginEventSink sink;
        Scope(LakeportPluginEventSink sink){this.sink=sink;}
        synchronized void emit(String p){if(!closed)sink.emit(p);}
        synchronized void fail(int code,String message){if(!closed){closed=true;sink.error(code,message);}dispose();}
        synchronized void close(){closed=true;dispose();}
        synchronized boolean isClosed(){return closed;}
        void dispose(){main.post(()->{for(Runnable r:new ArrayList<>(cleanup))r.run();cleanup.clear();});}
    }
    public Runnable subscribe(Context context,String event,String raw,LakeportPluginEventSink sink){
        if(event.equals("audio.owner.v1"))return audio.subscribe(context,raw,sink);
        if(event.equals("media.owner.v1"))return attachments.subscribeMedia(context,sink);
        if(event.equals("attachment.owner.v1"))return attachments.subscribe(context,sink);
        if(event.equals("webview.messages.v1"))return MediaWebView.subscribe(raw,sink);
        Scope s=new Scope(sink);
        main.post(()->{
            if(s.isClosed())return;
            try {
                JSONObject p=args(raw);
                if(context==null){s.fail(4,"Android context unavailable");return;}
                switch(event){
                case "v1.network": {
                    if(Build.VERSION.SDK_INT<24){s.fail(4,"Default network callback requires API 24");break;}
                    ConnectivityManager cm=(ConnectivityManager)context.getSystemService(Context.CONNECTIVITY_SERVICE);
                    if(cm==null){s.fail(4,"Connectivity service unavailable");break;}
                    ConnectivityManager.NetworkCallback callback=new ConnectivityManager.NetworkCallback(){
                        public void onCapabilitiesChanged(Network n,NetworkCapabilities c){
                            s.emit(json("connected",c.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET),
                                "validated",c.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED),
                                "connectionType",c.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)?"wifi":c.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)?"cellular":c.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)?"ethernet":"unknown"));
                        }
                        public void onLost(Network n){s.emit(json("connected",false,"validated",false,"connectionType","none"));}
                    };
                    cm.registerDefaultNetworkCallback(callback);
                    s.cleanup.add(()->cm.unregisterNetworkCallback(callback));
                    Network n=cm.getActiveNetwork(); NetworkCapabilities c=n==null?null:cm.getNetworkCapabilities(n);
                    if(c==null)s.emit(json("connected",false,"validated",false,"connectionType","none"));
                    else callback.onCapabilitiesChanged(n,c);
                    break;
                }
                case "v1.motion": {
                    SensorManager sm=(SensorManager)context.getSystemService(Context.SENSOR_SERVICE);
                    Sensor sensor=sm==null?null:sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER);
                    if(sensor==null){s.fail(4,"Accelerometer hardware unavailable");break;}
                    SensorEventListener listener=new SensorEventListener(){
                        public void onAccuracyChanged(Sensor sensor,int accuracy){}
                        public void onSensorChanged(SensorEvent e){s.emit(json("x",e.values[0],"y",e.values[1],"z",e.values[2],"timestampNs",e.timestamp,"units","m/s2","includesGravity",true));}
                    };
                    if(!sm.registerListener(listener,sensor,SensorManager.SENSOR_DELAY_NORMAL)){s.fail(4,"Sensor registration failed");break;}
                    s.cleanup.add(()->sm.unregisterListener(listener));break;
                }
                case "v1.location": {
                    if(!(p.opt("highAccuracy") instanceof Boolean)){s.fail(3,"highAccuracy boolean required");break;}
                    LocationManager lm=(LocationManager)context.getSystemService(Context.LOCATION_SERVICE);
                    boolean fine=p.getBoolean("highAccuracy");
                    String permission=fine?Manifest.permission.ACCESS_FINE_LOCATION:Manifest.permission.ACCESS_COARSE_LOCATION;
                    if(context.checkSelfPermission(permission)!=PackageManager.PERMISSION_GRANTED){s.fail(2,"Location permission not granted; request from Activity first");break;}
                    String provider=fine?LocationManager.GPS_PROVIDER:LocationManager.NETWORK_PROVIDER;
                    if(lm==null||!lm.isProviderEnabled(provider)){s.fail(4,"Requested location provider unavailable");break;}
                    LocationListener listener=new LocationListener(){
                        public void onLocationChanged(Location l){s.emit(json("latitude",l.getLatitude(),"longitude",l.getLongitude(),"accuracy",l.getAccuracy(),"timestamp",l.getTime()));}
                        public void onProviderDisabled(String p){s.fail(4,"Location provider disabled");}
                        public void onProviderEnabled(String p){}
                        public void onStatusChanged(String p,int status,Bundle extras){}
                    };
                    lm.requestLocationUpdates(provider,1000,0,listener,Looper.getMainLooper());
                    s.cleanup.add(()->lm.removeUpdates(listener));break;
                }
                default:s.fail(1,"Unknown versioned stream "+event);
                }
            } catch(SecurityException e){s.fail(2,e.toString());}
              catch(JSONException|IllegalArgumentException e){s.fail(3,e.toString());}
              catch(RuntimeException e){s.fail(6,e.toString());}
        });
        return s::close;
    }
}
