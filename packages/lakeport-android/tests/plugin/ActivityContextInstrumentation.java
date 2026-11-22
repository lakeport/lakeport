package dev.lakeport.contextprobe;

import android.app.Activity;
import android.app.Instrumentation;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.os.Looper;
import dev.lakeport.runtime.plugin.LakeportActivityContext;
import dev.lakeport.runtime.plugin.LakeportOwnerScope;
import dev.lakeport.runtime.plugin.LakeportPluginErrorCode;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

/** Actual Android OS callback execution. No camera/permission-dialog/media success claim. */
public final class ActivityContextInstrumentation extends Instrumentation {
    @Override public void onCreate(Bundle arguments) { super.onCreate(arguments); start(); }
    private static void check(boolean condition, String label) { if (!condition) throw new AssertionError(label); }
    private static void await(CountDownLatch done) throws Exception { check(done.await(10, TimeUnit.SECONDS), "callback timeout"); }
    @Override public void onStart() {
        Bundle result = new Bundle();
        try {
            ActivityContextProbeActivity.resumed.clear();
            Intent launch = new Intent(getTargetContext(), ActivityContextProbeActivity.class).setData(Uri.parse("lakeport://context/launch"));
            launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            ActivityContextProbeActivity host = (ActivityContextProbeActivity) startActivitySync(launch);
            check(ActivityContextProbeActivity.resumed.poll(10, TimeUnit.SECONDS) == host, "real resumed callback");
            check(LakeportActivityContext.currentForegroundActivity() == host, "foreground identity");
            check("lakeport://context/launch".equals(LakeportActivityContext.launchIntent().getDataString()), "cold launch retention");
            LakeportOwnerScope owner = new LakeportOwnerScope();
            CountDownLatch activityDone = new CountDownLatch(1);
            AtomicInteger resultValue = new AtomicInteger(-1), terminals = new AtomicInteger();
            int id = LakeportActivityContext.startActivityForResult(owner,
                    new Intent(host, ActivityContextResultActivity.class), new LakeportActivityContext.ActivityResult() {
                public void completed(int code, Intent data) {
                    check(Looper.myLooper() == Looper.getMainLooper(), "result executor");
                    if (code == Activity.RESULT_OK && data != null) resultValue.set(data.getIntExtra("probe", -1));
                    terminals.incrementAndGet(); activityDone.countDown();
                }
                public void failed(int code, String message) { terminals.incrementAndGet(); activityDone.countDown(); }
            });
            check(id >= 0x6000, "reserved request identity"); await(activityDone);
            check(terminals.get() == 1 && resultValue.get() == 42, "actual OS activity result");
            check(!LakeportActivityContext.onActivityResult(host, id, Activity.RESULT_OK, new Intent()), "duplicate result rejected");
            if (LakeportActivityContext.currentForegroundActivity() != host)
                check(ActivityContextProbeActivity.resumed.poll(10, TimeUnit.SECONDS) == host, "return resume");
            check(owner.epoch != null && !owner.epoch.equals(new LakeportOwnerScope().epoch), "native epoch generation");
            CountDownLatch grantedDone = new CountDownLatch(1); AtomicInteger granted = new AtomicInteger(-1);
            LakeportActivityContext.requestPermissions(owner, new String[]{"android.permission.INTERNET"}, new LakeportActivityContext.PermissionResult() {
                public void completed(String[] names, int[] grants) {
                    check(Looper.myLooper() == Looper.getMainLooper(), "permission executor");
                    if (grants.length == 1) granted.set(grants[0]); grantedDone.countDown();
                }
                public void failed(int code, String message) { grantedDone.countDown(); }
            });
            await(grantedDone); check(granted.get() == android.content.pm.PackageManager.PERMISSION_GRANTED, "actual OS granted permission callback");
            CountDownLatch deniedDone = new CountDownLatch(1); AtomicInteger denied = new AtomicInteger(-1);
            LakeportActivityContext.requestPermissions(owner, new String[]{"android.permission.CAMERA"}, new LakeportActivityContext.PermissionResult() {
                public void completed(String[] names, int[] grants) { deniedDone.countDown(); }
                public void failed(int code, String message) { denied.set(code); deniedDone.countDown(); }
            });
            await(deniedDone); check(denied.get() == LakeportPluginErrorCode.PERMISSION_DENIED, "undeclared permission rejects before OS prompt");
            CountDownLatch unavailableDone = new CountDownLatch(1); AtomicInteger unavailable = new AtomicInteger(-1);
            LakeportActivityContext.startActivityForResult(owner, new Intent("dev.lakeport.NO_SUCH_ACTIVITY"), new LakeportActivityContext.ActivityResult() {
                public void completed(int code, Intent data) { unavailableDone.countDown(); }
                public void failed(int code, String message) { unavailable.set(code); unavailableDone.countDown(); }
            });
            await(unavailableDone); check(unavailable.get() == LakeportPluginErrorCode.UNAVAILABLE, "actual ActivityNotFound failure");
            CountDownLatch urlDone = new CountDownLatch(1); AtomicInteger urls = new AtomicInteger();
            AutoCloseable observation = LakeportActivityContext.observeNewIntents(owner, intent -> {
                check(Looper.myLooper() == Looper.getMainLooper(), "intent executor");
                if ("lakeport://context/new".equals(intent.getDataString())) { urls.incrementAndGet(); urlDone.countDown(); }
            });
            getTargetContext().startActivity(new Intent(getTargetContext(), ActivityContextProbeActivity.class)
                    .setData(Uri.parse("lakeport://context/new")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP));
            await(urlDone); observation.close(); observation.close(); owner.close();
            check(urls.get() == 1, "actual newIntent forwarding");
            CountDownLatch revokedDone = new CountDownLatch(1); AtomicInteger revoked = new AtomicInteger(-1);
            LakeportActivityContext.startActivityForResult(owner, new Intent(host, ActivityContextResultActivity.class), new LakeportActivityContext.ActivityResult() {
                public void completed(int code, Intent data) { revokedDone.countDown(); }
                public void failed(int code, String message) { revoked.set(code); revokedDone.countDown(); }
            });
            await(revokedDone); check(revoked.get() == LakeportPluginErrorCode.CANCELLED, "closed owner admission");
            result.putString("result", "PASS actual Android activity result/permission result/newIntent, manifest gate, unavailable/revoked/duplicate outcomes");
            finish(Activity.RESULT_OK, result);
        } catch (Throwable error) {
            result.putString("result", "FAILED " + error.getClass().getSimpleName() + ": " + error.getMessage());
            finish(Activity.RESULT_CANCELED, result);
        }
    }
}
