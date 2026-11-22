package dev.lakeport.plugins.deviceplatform;

import android.Manifest;
import android.app.Activity;
import android.app.KeyguardManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.ContextWrapper;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.hardware.biometrics.BiometricManager;
import android.hardware.biometrics.BiometricPrompt;
import android.location.Location;
import android.location.LocationListener;
import android.location.LocationManager;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.CancellationSignal;
import android.os.Handler;
import android.os.Looper;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.provider.Settings;
import dev.lakeport.runtime.plugin.LakeportPlugin;
import dev.lakeport.runtime.plugin.LakeportPluginCallback;
import dev.lakeport.runtime.plugin.LakeportPluginEventSink;
import java.lang.ref.WeakReference;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.Executor;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import org.json.JSONObject;

/**
 * Essential Mobile & Desktop Platform Capabilities — Android Adapter ({@code dev.lakeport.device-platform}).
 * Min SDK 24 compatible; uses runtime API checks for BiometricPrompt (API 28+), BiometricManager (API 29+),
 * BiometricManager.Authenticators (API 30+), VibrationEffect (API 26+), and NotificationChannel (API 26+).
 */
@SuppressWarnings("deprecation")
public final class DevicePlatformPlugin implements LakeportPlugin {
    private static final Handler MAIN = new Handler(Looper.getMainLooper());
    private static final Executor MAIN_EXECUTOR = MAIN::post;
    private static volatile String initialDeepLinkUrl = null;
    private static final CopyOnWriteArrayList<LakeportPluginEventSink> DEEP_LINK_SUBS = new CopyOnWriteArrayList<>();
    private static final CopyOnWriteArrayList<LakeportPluginEventSink> NOTIF_SUBS = new CopyOnWriteArrayList<>();

    private static final AtomicReference<WeakReference<Activity>> HOST_ACTIVITY = new AtomicReference<>(null);
    private static final AtomicInteger NEXT_PERMISSION_REQ_CODE = new AtomicInteger(42000);
    private static final ConcurrentHashMap<Integer, PendingPermissionRequest> PENDING_PERMISSIONS =
        new ConcurrentHashMap<>();
    private static final AtomicReference<CancellationSignal> ACTIVE_BIOMETRIC_CANCEL = new AtomicReference<>(null);

    private static final class PendingPermissionRequest {
        final String kind;
        final String permission;
        final WeakReference<Activity> activityRef;
        final LakeportPluginCallback callback;

        PendingPermissionRequest(String kind, String permission, Activity activity, LakeportPluginCallback callback) {
            this.kind = kind;
            this.permission = permission;
            this.activityRef = new WeakReference<>(activity);
            this.callback = callback;
        }
    }

    @Override
    public String pluginId() {
        return "dev.lakeport.device-platform";
    }

    /** Optional host Activity registration so permissions/biometrics work even when invoked with ApplicationContext. */
    public static void attachHostActivity(Activity activity) {
        if (activity != null) {
            HOST_ACTIVITY.set(new WeakReference<>(activity));
        }
    }

    /** Detach host Activity on teardown to avoid retaining finished activities. */
    public static void detachHostActivity(Activity activity) {
        WeakReference<Activity> cur = HOST_ACTIVITY.get();
        if (cur != null && (activity == null || cur.get() == activity)) {
            HOST_ACTIVITY.compareAndSet(cur, null);
        }
    }

    /** Cancel any in-flight BiometricPrompt dialog cleanly (e.g. on Activity pause/destroy). */
    public static void cancelActiveBiometricPrompt() {
        CancellationSignal sig = ACTIVE_BIOMETRIC_CANCEL.getAndSet(null);
        if (sig != null && !sig.isCanceled()) {
            sig.cancel();
        }
    }

    /**
     * Host Activity hook for {@code Activity.onRequestPermissionsResult(requestCode, permissions, grantResults)}.
     * Returns {@code true} if the requestCode belonged to {@code DevicePlatformPlugin} and was dispatched.
     */
    public static boolean onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        return onRequestPermissionsResult(null, requestCode, permissions, grantResults);
    }

    /**
     * Host Activity hook with explicit {@link Activity} reference for accurate
     * {@code shouldShowRequestPermissionRationale} evaluation.
     */
    public static boolean onRequestPermissionsResult(
        Activity hostActivity,
        int requestCode,
        String[] permissions,
        int[] grantResults
    ) {
        PendingPermissionRequest req = PENDING_PERMISSIONS.remove(requestCode);
        if (req == null) return false;
        try {
            boolean granted = false;
            if (permissions != null && grantResults != null) {
                for (int i = 0; i < permissions.length && i < grantResults.length; i++) {
                    if (req.permission.equals(permissions[i])) {
                        granted = (grantResults[i] == PackageManager.PERMISSION_GRANTED);
                        break;
                    }
                }
            }
            Activity act = hostActivity != null ? hostActivity : req.activityRef.get();
            boolean rationale = !granted && act != null && !act.isFinishing() &&
                act.shouldShowRequestPermissionRationale(req.permission);
            JSONObject out = new JSONObject();
            out.put("kind", req.kind);
            if (granted) {
                out.put("status", "granted");
                out.put("canAskAgain", false);
                out.put("shouldShowRationale", false);
            } else {
                // On Android, after a user denies a permission, !rationale indicates "Don't ask again" / permanently denied.
                out.put("status", rationale ? "denied" : "permanentlyDenied");
                out.put("canAskAgain", rationale);
                out.put("shouldShowRationale", rationale);
            }
            req.callback.resolve(out.toString());
        } catch (Exception e) {
            req.callback.reject(6, String.valueOf(e.getMessage()));
        }
        return true;
    }

    /** Reject and clear all pending runtime permission callbacks (e.g. if host Activity is destroyed). */
    public static void cancelPendingPermissions() {
        for (Integer code : PENDING_PERMISSIONS.keySet()) {
            PendingPermissionRequest req = PENDING_PERMISSIONS.remove(code);
            if (req != null) {
                req.callback.reject(4, "Permission request cancelled: host Activity detached");
            }
        }
    }

    private static Activity resolveActivity(Context context) {
        Context cur = context;
        while (cur instanceof ContextWrapper) {
            if (cur instanceof Activity) {
                Activity a = (Activity) cur;
                if (!a.isFinishing() && !a.isDestroyed()) return a;
                break;
            }
            cur = ((ContextWrapper) cur).getBaseContext();
        }
        WeakReference<Activity> ref = HOST_ACTIVITY.get();
        if (ref != null) {
            Activity a = ref.get();
            if (a != null && !a.isFinishing() && !a.isDestroyed()) return a;
        }
        return null;
    }

    /** Host Activity hook for incoming App Links / Deep Link Intents. */
    public static void deliverDeepLink(String url, String source) {
        if (url == null || url.isEmpty()) return;
        if (initialDeepLinkUrl == null) initialDeepLinkUrl = url;
        try {
            JSONObject ev = new JSONObject();
            ev.put("url", url);
            ev.put("source", source != null ? source : "android.intent");
            ev.put("timestampMs", System.currentTimeMillis());
            String wire = ev.toString();
            for (LakeportPluginEventSink sink : DEEP_LINK_SUBS) sink.emit(wire);
        } catch (Exception ignored) {}
    }

    public static boolean validExternalUrl(String url) {
        if (url == null || url.isEmpty() || url.length() > 4096) return false;
        String low = url.toLowerCase();
        if (low.startsWith("javascript:") || low.startsWith("data:") || low.startsWith("file:") || low.startsWith("vbscript:")) {
            return false;
        }
        return low.startsWith("https://") || low.startsWith("http://") || low.startsWith("mailto:") || low.startsWith("tel:");
    }

    private static String androidPermissionFor(String kind) {
        if ("camera".equals(kind)) return Manifest.permission.CAMERA;
        if ("microphone".equals(kind)) return Manifest.permission.RECORD_AUDIO;
        if ("locationWhenInUse".equals(kind)) return Manifest.permission.ACCESS_FINE_LOCATION;
        if ("locationAlways".equals(kind)) return Build.VERSION.SDK_INT >= 29
            ? Manifest.permission.ACCESS_BACKGROUND_LOCATION : Manifest.permission.ACCESS_FINE_LOCATION;
        if ("notifications".equals(kind)) return Build.VERSION.SDK_INT >= 33
            ? Manifest.permission.POST_NOTIFICATIONS : null;
        if ("photos".equals(kind)) return Build.VERSION.SDK_INT >= 33
            ? Manifest.permission.READ_MEDIA_IMAGES : Manifest.permission.READ_EXTERNAL_STORAGE;
        return null;
    }

    @Override
    public void invoke(Context context, String method, String raw, LakeportPluginCallback cb) {
        try {
            if (context == null) { cb.reject(4, "Android context unavailable"); return; }
            JSONObject p = (raw == null || raw.trim().isEmpty()) ? new JSONObject() : new JSONObject(raw);

            // ---- Permissions ----
            if ("permissions.check.v1".equals(method)) {
                String kind = p.optString("kind", "");
                String perm = androidPermissionFor(kind);
                JSONObject out = new JSONObject();
                out.put("kind", kind);
                if (perm == null) {
                    if ("notifications".equals(kind) && Build.VERSION.SDK_INT < 33) {
                        out.put("status", "granted");
                        out.put("canAskAgain", false);
                        out.put("shouldShowRationale", false);
                    } else {
                        out.put("status", "unavailable");
                        out.put("canAskAgain", false);
                        out.put("shouldShowRationale", false);
                    }
                    cb.resolve(out.toString());
                    return;
                }
                boolean granted = context.checkSelfPermission(perm) == PackageManager.PERMISSION_GRANTED;
                Activity act = resolveActivity(context);
                boolean rationale = act != null && act.shouldShowRequestPermissionRationale(perm);
                out.put("status", granted ? "granted" : "denied");
                out.put("canAskAgain", !granted);
                out.put("shouldShowRationale", rationale);
                cb.resolve(out.toString());
                return;
            }
            if ("permissions.request.v1".equals(method)) {
                String kind = p.optString("kind", "");
                String perm = androidPermissionFor(kind);
                JSONObject out = new JSONObject();
                out.put("kind", kind);
                if (perm == null) {
                    if ("notifications".equals(kind) && Build.VERSION.SDK_INT < 33) {
                        out.put("status", "granted");
                        out.put("canAskAgain", false);
                        out.put("shouldShowRationale", false);
                    } else {
                        out.put("status", "unavailable");
                        out.put("canAskAgain", false);
                        out.put("shouldShowRationale", false);
                    }
                    cb.resolve(out.toString());
                    return;
                }
                if (context.checkSelfPermission(perm) == PackageManager.PERMISSION_GRANTED) {
                    out.put("status", "granted");
                    out.put("canAskAgain", false);
                    out.put("shouldShowRationale", false);
                    cb.resolve(out.toString());
                    return;
                }
                Activity act = resolveActivity(context);
                if (act == null) {
                    cb.reject(4, "Foreground Activity required to request runtime permission: " + kind);
                    return;
                }
                int reqCode = NEXT_PERMISSION_REQ_CODE.getAndIncrement();
                PendingPermissionRequest pending = new PendingPermissionRequest(kind, perm, act, cb);
                PENDING_PERMISSIONS.put(reqCode, pending);
                MAIN.post(() -> {
                    try {
                        if (act.isFinishing() || act.isDestroyed()) {
                            if (PENDING_PERMISSIONS.remove(reqCode, pending)) {
                                cb.reject(4, "Host Activity finished before permission prompt could display");
                            }
                            return;
                        }
                        act.requestPermissions(new String[] { perm }, reqCode);
                    } catch (Exception e) {
                        if (PENDING_PERMISSIONS.remove(reqCode, pending)) {
                            cb.reject(6, String.valueOf(e.getMessage()));
                        }
                    }
                });
                return;
            }
            if ("permissions.rationale.v1".equals(method)) {
                String perm = androidPermissionFor(p.optString("kind", ""));
                Activity act = resolveActivity(context);
                boolean rationale = perm != null && act != null && act.shouldShowRequestPermissionRationale(perm);
                cb.resolve(new JSONObject().put("shouldShowRationale", rationale).toString());
                return;
            }
            if ("permissions.openSettings.v1".equals(method)) {
                Intent i = new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.fromParts("package", context.getPackageName(), null));
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                context.startActivity(i);
                cb.resolve(new JSONObject().put("opened", true).toString());
                return;
            }

            // ---- Biometrics ----
            if ("biometrics.capabilities.v1".equals(method)) {
                boolean available = false;
                boolean enrolled = false;
                String biometryType = "none";
                if (Build.VERSION.SDK_INT >= 29) {
                    BiometricManager bm = context.getSystemService(BiometricManager.class);
                    if (bm != null) {
                        int can = Build.VERSION.SDK_INT >= 30
                            ? bm.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_WEAK)
                            : bm.canAuthenticate();
                        available = (can == BiometricManager.BIOMETRIC_SUCCESS || can == BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED);
                        enrolled = (can == BiometricManager.BIOMETRIC_SUCCESS);
                        if (enrolled) biometryType = "fingerprint";
                    }
                } else if (Build.VERSION.SDK_INT >= 28) {
                    PackageManager pm = context.getPackageManager();
                    available = pm != null && pm.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT);
                    enrolled = available;
                    if (enrolled) biometryType = "fingerprint";
                }
                KeyguardManager km = (KeyguardManager) context.getSystemService(Context.KEYGUARD_SERVICE);
                boolean devCred = km != null && km.isDeviceSecure();
                JSONObject out = new JSONObject();
                out.put("available", available || (Build.VERSION.SDK_INT >= 29 && devCred));
                out.put("enrolled", enrolled);
                out.put("biometryType", biometryType);
                out.put("deviceCredentialFallback", Build.VERSION.SDK_INT >= 29 && devCred);
                out.put("backend", Build.VERSION.SDK_INT >= 28 ? "AndroidBiometricPrompt" : "AndroidLegacyUnsupported");
                cb.resolve(out.toString());
                return;
            }
            if ("biometrics.authenticate.v1".equals(method)) {
                String reason = p.optString("reason", "");
                if (reason.isEmpty()) { cb.reject(3, "reason required"); return; }
                if (Build.VERSION.SDK_INT < 28) {
                    cb.reject(4, "Framework BiometricPrompt requires Android API 28+ (current API " + Build.VERSION.SDK_INT + ")");
                    return;
                }
                Activity act = resolveActivity(context);
                if (act == null) {
                    cb.reject(4, "Foreground Activity required to display Android BiometricPrompt");
                    return;
                }
                boolean allowDeviceCred = p.optBoolean("allowDeviceCredential", true);
                String cancelLabel = p.optString("cancelLabel", "Cancel");
                if (cancelLabel.isEmpty()) cancelLabel = "Cancel";
                String title = p.optString("title", "Authenticate");
                if (title.isEmpty()) title = "Authenticate";
                String subtitle = p.optString("subtitle", "");

                final String fCancelLabel = cancelLabel;
                final String fTitle = title;
                final String fSubtitle = subtitle;
                MAIN.post(() -> {
                    try {
                        if (act.isFinishing() || act.isDestroyed()) {
                            cb.reject(4, "Host Activity finished before BiometricPrompt could display");
                            return;
                        }
                        AtomicBoolean settled = new AtomicBoolean(false);
                        CancellationSignal cancelSignal = new CancellationSignal();
                        CancellationSignal prev = ACTIVE_BIOMETRIC_CANCEL.getAndSet(cancelSignal);
                        if (prev != null && !prev.isCanceled()) {
                            prev.cancel();
                        }
                        Executor exec = act.getMainExecutor() != null ? act.getMainExecutor() : MAIN_EXECUTOR;

                        BiometricPrompt.Builder builder = new BiometricPrompt.Builder(act)
                            .setTitle(fTitle)
                            .setDescription(reason);
                        if (!fSubtitle.isEmpty()) {
                            builder.setSubtitle(fSubtitle);
                        }
                        if (Build.VERSION.SDK_INT >= 30 && allowDeviceCred) {
                            builder.setAllowedAuthenticators(
                                BiometricManager.Authenticators.BIOMETRIC_STRONG
                                | BiometricManager.Authenticators.BIOMETRIC_WEAK
                                | BiometricManager.Authenticators.DEVICE_CREDENTIAL
                            );
                        } else if (Build.VERSION.SDK_INT == 29 && allowDeviceCred) {
                            builder.setDeviceCredentialAllowed(true);
                        } else {
                            builder.setNegativeButton(fCancelLabel, exec, (dialog, which) -> {
                                ACTIVE_BIOMETRIC_CANCEL.compareAndSet(cancelSignal, null);
                                if (settled.compareAndSet(false, true)) {
                                    try {
                                        JSONObject out = new JSONObject();
                                        out.put("authenticated", false);
                                        out.put("usedDeviceCredential", false);
                                        out.put("biometryType", "none");
                                        out.put("error", "cancelled");
                                        cb.resolve(out.toString());
                                    } catch (Exception e) {
                                        cb.reject(6, String.valueOf(e.getMessage()));
                                    }
                                }
                            });
                        }

                        BiometricPrompt prompt = builder.build();
                        prompt.authenticate(cancelSignal, exec, new BiometricPrompt.AuthenticationCallback() {
                            @Override
                            public void onAuthenticationSucceeded(BiometricPrompt.AuthenticationResult result) {
                                ACTIVE_BIOMETRIC_CANCEL.compareAndSet(cancelSignal, null);
                                if (!settled.compareAndSet(false, true)) return;
                                try {
                                    boolean usedCred = false;
                                    if (Build.VERSION.SDK_INT >= 30 && result != null) {
                                        usedCred = result.getAuthenticationType()
                                            == BiometricPrompt.AUTHENTICATION_RESULT_TYPE_DEVICE_CREDENTIAL;
                                    }
                                    JSONObject out = new JSONObject();
                                    out.put("authenticated", true);
                                    out.put("usedDeviceCredential", usedCred);
                                    out.put("biometryType", usedCred ? "none" : "fingerprint");
                                    cb.resolve(out.toString());
                                } catch (Exception e) {
                                    cb.reject(6, String.valueOf(e.getMessage()));
                                }
                            }

                            @Override
                            public void onAuthenticationError(int errorCode, CharSequence errString) {
                                ACTIVE_BIOMETRIC_CANCEL.compareAndSet(cancelSignal, null);
                                if (!settled.compareAndSet(false, true)) return;
                                try {
                                    String msg = errString != null ? errString.toString() : ("biometric error " + errorCode);
                                    if (errorCode == BiometricPrompt.BIOMETRIC_ERROR_NO_BIOMETRICS
                                        || errorCode == BiometricPrompt.BIOMETRIC_ERROR_HW_NOT_PRESENT
                                        || errorCode == BiometricPrompt.BIOMETRIC_ERROR_HW_UNAVAILABLE
                                        || errorCode == BiometricPrompt.BIOMETRIC_ERROR_NO_DEVICE_CREDENTIAL) {
                                        cb.reject(4, msg);
                                        return;
                                    }
                                    JSONObject out = new JSONObject();
                                    out.put("authenticated", false);
                                    out.put("usedDeviceCredential", false);
                                    out.put("biometryType", "none");
                                    out.put("error", msg);
                                    cb.resolve(out.toString());
                                } catch (Exception e) {
                                    cb.reject(6, String.valueOf(e.getMessage()));
                                }
                            }

                            @Override
                            public void onAuthenticationFailed() {
                                // BiometricPrompt stays open for retry until succeeded or terminal error.
                            }
                        });
                    } catch (Exception e) {
                        cb.reject(6, String.valueOf(e.getMessage()));
                    }
                });
                return;
            }

            // ---- Geolocation ----
            if ("geolocation.capabilities.v1".equals(method)) {
                LocationManager lm = (LocationManager) context.getSystemService(Context.LOCATION_SERVICE);
                boolean gps = lm != null && lm.isProviderEnabled(LocationManager.GPS_PROVIDER);
                boolean net = lm != null && lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER);
                JSONObject out = new JSONObject();
                out.put("available", gps || net);
                out.put("highAccuracySupported", gps);
                out.put("backgroundSupported", true);
                out.put("backend", "AndroidLocationManager");
                cb.resolve(out.toString());
                return;
            }
            if ("geolocation.currentPosition.v1".equals(method)) {
                boolean high = p.optBoolean("highAccuracy", false);
                String perm = high ? Manifest.permission.ACCESS_FINE_LOCATION : Manifest.permission.ACCESS_COARSE_LOCATION;
                if (context.checkSelfPermission(perm) != PackageManager.PERMISSION_GRANTED) {
                    cb.reject(2, "Location permission not granted"); return;
                }
                LocationManager lm = (LocationManager) context.getSystemService(Context.LOCATION_SERVICE);
                if (lm == null) { cb.reject(4, "LocationManager unavailable"); return; }
                String provider = high ? LocationManager.GPS_PROVIDER : LocationManager.NETWORK_PROVIDER;
                Location last = lm.getLastKnownLocation(provider);
                if (last != null) {
                    JSONObject out = new JSONObject();
                    out.put("latitude", last.getLatitude());
                    out.put("longitude", last.getLongitude());
                    out.put("accuracyMeters", last.getAccuracy());
                    out.put("altitudeMeters", last.getAltitude());
                    out.put("timestampMs", last.getTime());
                    cb.resolve(out.toString());
                    return;
                }
                cb.reject(4, "No cached location fix available; use geolocation.watch.v1 for active fix");
                return;
            }

            // ---- Haptics ----
            if ("haptics.capabilities.v1".equals(method)) {
                Vibrator v = (Vibrator) context.getSystemService(Context.VIBRATOR_SERVICE);
                boolean has = v != null && v.hasVibrator();
                JSONObject out = new JSONObject();
                out.put("available", has);
                out.put("impactSupported", has);
                out.put("notificationSupported", has);
                out.put("selectionSupported", has);
                out.put("vibrateSupported", has);
                out.put("backend", Build.VERSION.SDK_INT >= 26 ? "AndroidVibrationEffect" : "AndroidVibrator");
                cb.resolve(out.toString());
                return;
            }
            if (method.startsWith("haptics.")) {
                Vibrator v = (Vibrator) context.getSystemService(Context.VIBRATOR_SERVICE);
                if (v == null || !v.hasVibrator()) { cb.reject(4, "No vibrator hardware"); return; }
                int ms = 20;
                if ("haptics.vibrate.v1".equals(method)) {
                    ms = p.optInt("durationMs", 0);
                    if (ms < 0 || ms > 5000) { cb.reject(3, "durationMs must be 0..5000"); return; }
                } else if ("haptics.selection.v1".equals(method)) {
                    ms = 10;
                } else if ("haptics.impact.v1".equals(method)) {
                    String st = p.optString("style", "medium");
                    ms = "light".equals(st) ? 10 : ("heavy".equals(st) ? 35 : 20);
                }
                if (ms == 0) v.cancel();
                else if (Build.VERSION.SDK_INT >= 26) v.vibrate(VibrationEffect.createOneShot(ms, VibrationEffect.DEFAULT_AMPLITUDE));
                else v.vibrate(ms);
                cb.resolve("1");
                return;
            }

            // ---- Clipboard ----
            if ("clipboard.capabilities.v1".equals(method)) {
                ClipboardManager cm = (ClipboardManager) context.getSystemService(Context.CLIPBOARD_SERVICE);
                boolean ok = cm != null;
                JSONObject out = new JSONObject();
                out.put("available", ok);
                out.put("readText", ok);
                out.put("writeText", ok);
                out.put("readImage", false);
                out.put("writeImage", false);
                out.put("backend", "AndroidClipboardManager");
                cb.resolve(out.toString());
                return;
            }
            if ("clipboard.read.v1".equals(method)) {
                MAIN.post(() -> {
                    try {
                        ClipboardManager cm = (ClipboardManager) context.getSystemService(Context.CLIPBOARD_SERVICE);
                        if (cm == null) { cb.reject(4, "ClipboardManager unavailable"); return; }
                        ClipData cd = cm.getPrimaryClip();
                        String txt = (cd != null && cd.getItemCount() > 0 && cd.getItemAt(0).getText() != null)
                            ? cd.getItemAt(0).getText().toString() : "";
                        cb.resolve(new JSONObject().put("mime", "text/plain").put("text", txt).toString());
                    } catch (Exception e) { cb.reject(6, String.valueOf(e.getMessage())); }
                });
                return;
            }
            if ("clipboard.write.v1".equals(method)) {
                String txt = p.optString("text", "");
                MAIN.post(() -> {
                    try {
                        ClipboardManager cm = (ClipboardManager) context.getSystemService(Context.CLIPBOARD_SERVICE);
                        if (cm == null) { cb.reject(4, "ClipboardManager unavailable"); return; }
                        cm.setPrimaryClip(ClipData.newPlainText("lakeport", txt));
                        cb.resolve("1");
                    } catch (Exception e) { cb.reject(6, String.valueOf(e.getMessage())); }
                });
                return;
            }

            // ---- Share ----
            if ("share.capabilities.v1".equals(method)) {
                JSONObject out = new JSONObject();
                out.put("available", true);
                out.put("shareText", true);
                out.put("shareUrl", true);
                out.put("shareFiles", true);
                out.put("backend", "AndroidIntentSend");
                cb.resolve(out.toString());
                return;
            }
            if ("share.present.v1".equals(method)) {
                String text = p.optString("text", "");
                String url = p.optString("url", "");
                String body = (!text.isEmpty() && !url.isEmpty()) ? (text + "\n" + url) : (!text.isEmpty() ? text : url);
                Intent send = new Intent(Intent.ACTION_SEND);
                send.setType("text/plain");
                send.putExtra(Intent.EXTRA_TEXT, body);
                if (p.has("title")) send.putExtra(Intent.EXTRA_SUBJECT, p.optString("title"));
                Intent chooser = Intent.createChooser(send, p.optString("title", "Share"));
                chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                context.startActivity(chooser);
                cb.resolve(new JSONObject().put("completed", true).put("activityType", "android.intent.action.SEND").toString());
                return;
            }

            // ---- Deep Links ----
            if ("deeplinks.initialUrl.v1".equals(method)) {
                JSONObject out = new JSONObject();
                out.put("url", initialDeepLinkUrl != null ? initialDeepLinkUrl : JSONObject.NULL);
                cb.resolve(out.toString());
                return;
            }
            if ("deeplinks.openExternal.v1".equals(method)) {
                String url = p.optString("url", "");
                if (!validExternalUrl(url)) { cb.reject(3, "disallowed or invalid external URL scheme"); return; }
                Intent i = new Intent(Intent.ACTION_VIEW, Uri.parse(url));
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                context.startActivity(i);
                cb.resolve(new JSONObject().put("opened", true).toString());
                return;
            }

            // ---- Notifications ----
            if ("notifications.capabilities.v1".equals(method)) {
                NotificationManager nm = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
                boolean avail = nm != null;
                boolean granted = Build.VERSION.SDK_INT < 33 ||
                    context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED;
                JSONObject out = new JSONObject();
                out.put("localAvailable", avail);
                out.put("pushAvailable", false);
                out.put("permissionStatus", granted ? "granted" : "denied");
                out.put("backend", "AndroidNotificationManager");
                out.put("note", "Local notifications via NotificationManager; FCM push requires Firebase SDK");
                cb.resolve(out.toString());
                return;
            }
            if ("notifications.scheduleLocal.v1".equals(method)) {
                String id = p.optString("id", "");
                String title = p.optString("title", "");
                String body = p.optString("body", "");
                String ch = p.optString("channelId", "default");
                if (id.isEmpty() || title.isEmpty()) { cb.reject(3, "id and title required"); return; }
                NotificationManager nm = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
                if (nm == null) { cb.reject(4, "NotificationManager unavailable"); return; }
                Notification.Builder b;
                if (Build.VERSION.SDK_INT >= 26) {
                    nm.createNotificationChannel(new NotificationChannel(ch, ch, NotificationManager.IMPORTANCE_DEFAULT));
                    b = new Notification.Builder(context, ch);
                } else {
                    b = new Notification.Builder(context);
                }
                b.setContentTitle(title).setContentText(body).setSmallIcon(android.R.drawable.ic_dialog_info);
                nm.notify(id.hashCode(), b.build());
                cb.resolve("1");
                return;
            }
            if ("notifications.cancelLocal.v1".equals(method)) {
                NotificationManager nm = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
                if (nm != null) nm.cancel(p.optString("id", "").hashCode());
                cb.resolve("1");
                return;
            }
            if ("notifications.cancelAllLocal.v1".equals(method)) {
                NotificationManager nm = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
                if (nm != null) nm.cancelAll();
                cb.resolve("1");
                return;
            }
            if ("notifications.registerPush.v1".equals(method)) {
                cb.reject(4, "FCM push token registration requires FirebaseMessaging integration in host app");
                return;
            }

            cb.reject(1, "Unknown device-platform method: " + method);
        } catch (Exception e) {
            cb.reject(6, String.valueOf(e.getMessage()));
        }
    }

    @Override
    public Runnable subscribe(Context context, String event, String raw, LakeportPluginEventSink sink) {
        if ("deeplinks.events.v1".equals(event)) {
            DEEP_LINK_SUBS.add(sink);
            return () -> DEEP_LINK_SUBS.remove(sink);
        }
        if ("notifications.events.v1".equals(event)) {
            NOTIF_SUBS.add(sink);
            return () -> NOTIF_SUBS.remove(sink);
        }
        if ("geolocation.watch.v1".equals(event)) {
            if (context == null) { sink.error(4, "Android context unavailable"); return () -> {}; }
            boolean high = false;
            try { high = new JSONObject(raw).optBoolean("highAccuracy", false); } catch (Exception ignored) {}
            String perm = high ? Manifest.permission.ACCESS_FINE_LOCATION : Manifest.permission.ACCESS_COARSE_LOCATION;
            if (context.checkSelfPermission(perm) != PackageManager.PERMISSION_GRANTED) {
                sink.error(2, "Location permission not granted");
                return () -> {};
            }
            LocationManager lm = (LocationManager) context.getSystemService(Context.LOCATION_SERVICE);
            String provider = high ? LocationManager.GPS_PROVIDER : LocationManager.NETWORK_PROVIDER;
            if (lm == null || !lm.isProviderEnabled(provider)) {
                sink.error(4, "Location provider unavailable");
                return () -> {};
            }
            LocationListener listener = new LocationListener() {
                @Override public void onLocationChanged(Location l) {
                    try {
                        JSONObject out = new JSONObject();
                        out.put("latitude", l.getLatitude());
                        out.put("longitude", l.getLongitude());
                        out.put("accuracyMeters", l.getAccuracy());
                        out.put("altitudeMeters", l.getAltitude());
                        out.put("timestampMs", l.getTime());
                        sink.emit(out.toString());
                    } catch (Exception ignored) {}
                }
                @Override public void onStatusChanged(String p, int s, Bundle e) {}
                @Override public void onProviderEnabled(String p) {}
                @Override public void onProviderDisabled(String p) { sink.error(4, "Location provider disabled"); }
            };
            MAIN.post(() -> lm.requestLocationUpdates(provider, 1000L, 0f, listener, Looper.getMainLooper()));
            return () -> MAIN.post(() -> lm.removeUpdates(listener));
        }
        sink.error(1, "Unknown device-platform stream: " + event);
        return () -> {};
    }
}
