package dev.lakeport.runtime.plugin;

import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.os.Handler;
import android.os.Looper;
import java.lang.ref.WeakReference;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.Map;

/** V1 app-host context: only a genuinely resumed Activity can start an operation.
 * Native callers may register/cancel from any thread. Terminal callbacks run on
 * Android's main executor. Scope revocation is not rollback of an OS operation.
 * Request codes never wrap/reuse in one process, preventing stale-result aliasing. */
public final class LakeportActivityContext {
    public interface ActivityResult {
        void completed(int resultCode, Intent data);
        void failed(int code, String message);
    }
    public interface PermissionResult {
        void completed(String[] permissions, int[] grantResults);
        void failed(int code, String message);
    }
    public interface IntentObserver { void received(Intent intent); }
    private static final Object LOCK = new Object();
    private static final Handler MAIN = new Handler(Looper.getMainLooper());
    private static WeakReference<Activity> foreground = new WeakReference<>(null);
    private static Intent launchIntent;
    private static int nextCode = 0x6000;
    private static final int MAX_PENDING = 64;
    private static final Map<Integer, Pending> pending = new LinkedHashMap<>();
    private static final Map<Object, IntentListener> listeners = new LinkedHashMap<>();
    private LakeportActivityContext() {}

    private static final class Pending {
        final int id;
        final LakeportOwnerScope owner;
        final WeakReference<Activity> activity;
        final ActivityResult result;
        final PermissionResult permission;
        final String[] permissions;
        volatile LakeportOwnerScope.Registration registration;
        Pending(int id, LakeportOwnerScope owner, Activity activity, ActivityResult result,
                PermissionResult permission, String[] permissions) {
            this.id = id; this.owner = owner; this.activity = new WeakReference<>(activity);
            this.result = result; this.permission = permission; this.permissions = permissions;
        }
        void fail(int code, String message) {
            MAIN.post(() -> {
                if (result != null) result.failed(code, message);
                else permission.failed(code, message);
            });
        }
    }
    private static final class IntentListener {
        final LakeportOwnerScope owner;
        final IntentObserver observer;
        volatile LakeportOwnerScope.Registration registration;
        IntentListener(LakeportOwnerScope owner, IntentObserver observer) { this.owner = owner; this.observer = observer; }
    }
    public static Activity currentForegroundActivity() {
        synchronized (LOCK) {
            Activity activity = foreground.get();
            return activity == null || activity.isFinishing() || activity.isDestroyed() ? null : activity;
        }
    }
    public static void onCreated(Activity activity, Intent intent) {
        synchronized (LOCK) { launchIntent = intent == null ? null : new Intent(intent); }
    }
    public static void onResumed(Activity activity) { synchronized (LOCK) { foreground = new WeakReference<>(activity); } }
    public static void onPaused(Activity activity) {
        synchronized (LOCK) { if (foreground.get() == activity) foreground.clear(); }
    }
    public static void onDestroyed(Activity activity) {
        onPaused(activity);
        ArrayList<Pending> cancelled = new ArrayList<>();
        synchronized (LOCK) {
            for (Pending operation : pending.values()) if (operation.activity.get() == activity) cancelled.add(operation);
        }
        for (Pending operation : cancelled) cancel(operation.owner, operation.id);
    }
    public static Intent launchIntent() { synchronized (LOCK) { return launchIntent == null ? null : new Intent(launchIntent); } }

    private static Pending admit(LakeportOwnerScope owner, ActivityResult result,
            PermissionResult permission, String[] permissions) {
        if (owner == null || (result == null && permission == null)) throw new IllegalArgumentException("Owner and callback required");
        Pending operation;
        synchronized (LOCK) {
            Activity activity = currentForegroundActivity();
            operation = new Pending(-1, owner, activity, result, permission, permissions);
            if (owner.isClosed()) { operation.fail(LakeportPluginErrorCode.CANCELLED, "Owner is revoked"); return null; }
            if (activity == null) { operation.fail(LakeportPluginErrorCode.UNAVAILABLE, "No resumed Activity"); return null; }
            if (pending.size() >= MAX_PENDING || nextCode > 0x7ffe) {
                operation.fail(LakeportPluginErrorCode.UNAVAILABLE, "Activity request capacity exhausted"); return null;
            }
            operation = new Pending(nextCode++, owner, activity, result, permission, permissions);
            pending.put(operation.id, operation);
        }
        final Pending admitted = operation;
        operation.registration = owner.register(() -> cancel(owner, admitted.id));
        synchronized (LOCK) {
            // Destruction/revocation may remove the request while register executes.
            if (pending.get(operation.id) != operation) operation.registration.finish();
        }
        return operation;
    }
    private static Pending take(LakeportOwnerScope owner, int id) {
        synchronized (LOCK) {
            Pending operation = pending.get(id);
            if (operation == null || (owner != null && operation.owner != owner)) return null;
            pending.remove(id); return operation;
        }
    }
    public static boolean cancel(LakeportOwnerScope owner, int id) {
        if (owner == null) return false;
        Pending operation = take(owner, id);
        if (operation == null) return false;
        if (operation.registration != null) operation.registration.finish();
        operation.fail(LakeportPluginErrorCode.CANCELLED, "Activity request cancelled"); return true;
    }
    private static boolean launchable(Pending operation) {
        synchronized (LOCK) {
            return pending.get(operation.id) == operation && !operation.owner.isClosed()
                    && currentForegroundActivity() == operation.activity.get();
        }
    }
    private static void launchFailure(Pending operation, int code, String message) {
        Pending removed = take(operation.owner, operation.id);
        if (removed == null) return;
        boolean admitted = removed.registration != null && removed.registration.finish();
        removed.fail(admitted ? code : LakeportPluginErrorCode.CANCELLED,
                admitted ? message : "Owner is revoked");
    }
    @SuppressWarnings("deprecation")
    public static int startActivityForResult(LakeportOwnerScope owner, Intent intent, ActivityResult callback) {
        if (intent == null) throw new IllegalArgumentException("Intent required");
        Pending operation = admit(owner, callback, null, null);
        if (operation == null) return -1;
        Intent copy = new Intent(intent);
        MAIN.post(() -> {
            if (!launchable(operation)) { launchFailure(operation, LakeportPluginErrorCode.UNAVAILABLE, "Activity is no longer resumed"); return; }
            try { operation.activity.get().startActivityForResult(copy, operation.id); }
            catch (android.content.ActivityNotFoundException error) { launchFailure(operation, LakeportPluginErrorCode.UNAVAILABLE, "No Activity accepts this request"); }
            catch (SecurityException error) { launchFailure(operation, LakeportPluginErrorCode.PERMISSION_DENIED, "Activity launch denied"); }
            catch (RuntimeException error) { launchFailure(operation, LakeportPluginErrorCode.RUNTIME_ERROR, "Activity launch failed"); }
        });
        return operation.id;
    }
    @SuppressWarnings("deprecation")
    private static boolean declared(Activity activity, String[] requested) throws PackageManager.NameNotFoundException {
        PackageInfo info = activity.getPackageManager().getPackageInfo(activity.getPackageName(), PackageManager.GET_PERMISSIONS);
        if (info.requestedPermissions == null) return false;
        return Arrays.asList(info.requestedPermissions).containsAll(Arrays.asList(requested));
    }
    public static int requestPermissions(LakeportOwnerScope owner, String[] requested, PermissionResult callback) {
        if (requested == null || requested.length == 0 || requested.length > 32) throw new IllegalArgumentException("Permission request bounds");
        String[] copy = requested.clone();
        for (String permission : copy) if (permission == null || permission.isEmpty()) throw new IllegalArgumentException("Permission required");
        Pending operation = admit(owner, null, callback, copy);
        if (operation == null) return -1;
        MAIN.post(() -> {
            if (!launchable(operation)) { launchFailure(operation, LakeportPluginErrorCode.UNAVAILABLE, "Activity is no longer resumed"); return; }
            try {
                if (!declared(operation.activity.get(), copy)) {
                    launchFailure(operation, LakeportPluginErrorCode.PERMISSION_DENIED, "Required permission missing from app manifest"); return;
                }
                operation.activity.get().requestPermissions(copy, operation.id);
            } catch (SecurityException error) { launchFailure(operation, LakeportPluginErrorCode.PERMISSION_DENIED, "Permission request denied"); }
            catch (Exception error) { launchFailure(operation, LakeportPluginErrorCode.RUNTIME_ERROR, "Permission request failed"); }
        });
        return operation.id;
    }
    public static boolean onActivityResult(Activity activity, int id, int resultCode, Intent data) {
        Pending operation;
        synchronized (LOCK) {
            operation = pending.get(id);
            if (operation == null || operation.activity.get() != activity || operation.result == null) return false;
            pending.remove(id);
        }
        if (!operation.registration.finish()) { operation.fail(LakeportPluginErrorCode.CANCELLED, "Owner is revoked"); return true; }
        Intent copy = data == null ? null : new Intent(data);
        MAIN.post(() -> operation.result.completed(resultCode, copy)); return true;
    }
    public static boolean onRequestPermissionsResult(Activity activity, int id, String[] names, int[] results) {
        Pending operation;
        synchronized (LOCK) {
            operation = pending.get(id);
            if (operation == null || operation.activity.get() != activity || operation.permission == null) return false;
            pending.remove(id);
        }
        if (!operation.registration.finish()) { operation.fail(LakeportPluginErrorCode.CANCELLED, "Owner is revoked"); return true; }
        if (names == null || results == null || !Arrays.equals(names, operation.permissions) || names.length != results.length) {
            operation.fail(LakeportPluginErrorCode.CANCELLED, "Permission result interrupted or mismatched"); return true;
        }
        String[] nameCopy = names.clone(); int[] resultCopy = results.clone();
        MAIN.post(() -> operation.permission.completed(nameCopy, resultCopy)); return true;
    }
    public static AutoCloseable observeNewIntents(LakeportOwnerScope owner, IntentObserver observer) {
        if (owner == null || observer == null) throw new IllegalArgumentException("Owner and observer required");
        Object key = new Object(); IntentListener listener = new IntentListener(owner, observer);
        synchronized (LOCK) {
            if (listeners.size() >= 32) throw new IllegalStateException("Intent observer capacity exhausted");
            listeners.put(key, listener);
        }
        listener.registration = owner.register(() -> { synchronized (LOCK) { listeners.remove(key); } });
        return () -> { synchronized (LOCK) { listeners.remove(key); } listener.registration.close(); };
    }
    public static void onNewIntent(Intent intent) {
        if (intent == null) return;
        ArrayList<IntentListener> copy;
        synchronized (LOCK) { copy = new ArrayList<>(listeners.values()); }
        for (IntentListener listener : copy) MAIN.post(() -> {
            synchronized (LOCK) {
                if (!listeners.containsValue(listener) || listener.owner.isClosed()) return;
            }
            listener.observer.received(new Intent(intent));
        });
    }
}
