package dev.lakeport.plugins.media;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.provider.MediaStore;
import dev.lakeport.runtime.plugin.LakeportPluginCallback;
import org.json.JSONObject;

/**
 * Camera Capture & Multi-File / Photo Picker — Android Adapter ({@code dev.lakeport.media-device}).
 * Probes real {@link PackageManager#FEATURE_CAMERA_ANY} hardware and dispatches via {@link MediaPresentationContext}.
 */
public final class MediaCameraPicker {
    private MediaCameraPicker() {}

    public static void invoke(Context context, String method, String raw, LakeportPluginCallback cb) {
        try {
            if (context == null) {
                cb.reject(4, "Android context unavailable");
                return;
            }
            JSONObject p = (raw == null || raw.trim().isEmpty()) ? new JSONObject() : new JSONObject(raw);
            if ("camera.capabilities.v1".equals(method)) {
                PackageManager pm = context.getPackageManager();
                boolean hasCam = pm != null && pm.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY);
                JSONObject out = new JSONObject();
                out.put("cameraCapture", hasCam);
                out.put("photoPicker", true);
                out.put("filePicker", true);
                out.put("multiSelect", true);
                out.put("backend", "AndroidMediaStore+OpenDocument");
                out.put("note", hasCam
                    ? "Camera feature present; capture/picker dispatch via Activity result hook"
                    : "No camera hardware reported by PackageManager");
                cb.resolve(out.toString());
                return;
            }
            if ("camera.capturePhoto.v1".equals(method)) {
                PackageManager pm = context.getPackageManager();
                if (pm == null || !pm.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY)) {
                    cb.reject(4, "Camera hardware unavailable");
                    return;
                }
                Intent intent = new Intent(MediaStore.ACTION_IMAGE_CAPTURE);
                if (intent.resolveActivity(pm) == null) {
                    cb.reject(4, "No camera handler Activity installed");
                    return;
                }
                Activity act = (context instanceof Activity) ? (Activity) context : null;
                if (act == null) {
                    cb.reject(4, "camera.capturePhoto.v1 requires an active Activity host for startActivityForResult");
                    return;
                }
                cb.reject(1, "Use attachment.capturePhoto.v1 with attachment-host Activity result bridge");
                return;
            }
            if ("picker.pickFiles.v1".equals(method)) {
                Activity act = (context instanceof Activity) ? (Activity) context : null;
                if (act == null) {
                    cb.reject(4, "picker.pickFiles.v1 requires an active Activity host for ACTION_OPEN_DOCUMENT");
                    return;
                }
                cb.reject(1, "Use attachment.pick.v1 with attachment-host Activity result bridge");
                return;
            }
            cb.reject(1, "Unknown camera/picker method: " + method);
        } catch (Exception e) {
            cb.reject(6, String.valueOf(e.getMessage()));
        }
    }
}
