package dev.lakeport.harbor.account;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Context;
import android.text.InputType;
import android.widget.EditText;
import dev.lakeport.runtime.plugin.LakeportActivityContext;
import dev.lakeport.runtime.plugin.LakeportPlugin;
import dev.lakeport.runtime.plugin.LakeportPluginCallback;
import dev.lakeport.runtime.plugin.LakeportPluginErrorCode;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.atomic.AtomicBoolean;

public final class HarborAccountPlugin implements LakeportPlugin {
    private final AtomicBoolean prompting = new AtomicBoolean(false);
    @Override public String pluginId() { return "dev.lakeport.harbor.account"; }
    @Override public void invoke(Context context, String method, String payload, LakeportPluginCallback callback) {
        if ("capabilities.v1".equals(method)) { callback.resolve("secure.v1"); return; }
        if (method.startsWith("iap.")) {
            callback.reject(LakeportPluginErrorCode.UNAVAILABLE, "Google Play sandbox billing is not configured for this app"); return;
        }
        final String account;
        try {
            URI uri = new URI(payload);
            if (!"https".equals(uri.getScheme()) || uri.getHost() == null || uri.getUserInfo() != null ||
                    uri.getQuery() != null || uri.getFragment() != null || payload.length() > 512 ||
                    !(uri.getPath().isEmpty() || "/".equals(uri.getPath()))) throw new IllegalArgumentException();
            account = "https://" + uri.getHost().toLowerCase(java.util.Locale.ROOT) + (uri.getPort() < 0 ? "" : ":" + uri.getPort());
        } catch (Exception error) { callback.reject(LakeportPluginErrorCode.INVALID_ARGS, "Credential requires an HTTPS endpoint origin"); return; }
        HarborSecureStore store = new HarborSecureStore(context);
        try {
            if ("credential.status.v1".equals(method)) { callback.resolve(store.read(account) == null ? "absent" : "stored"); return; }
            if ("credential.delete.v1".equals(method)) { store.remove(account); callback.resolve("absent"); return; }
            if (!"credential.edit.v1".equals(method)) { callback.reject(LakeportPluginErrorCode.NOT_IMPLEMENTED, "Unknown account method version"); return; }
            Activity activity = LakeportActivityContext.currentForegroundActivity();
            if (activity == null || activity.isFinishing() || activity.isDestroyed()) {
                callback.reject(LakeportPluginErrorCode.UNAVAILABLE, "No foreground credential presentation context"); return;
            }
            if (!prompting.compareAndSet(false, true)) { callback.reject(LakeportPluginErrorCode.UNAVAILABLE, "Credential prompt already open"); return; }
            activity.runOnUiThread(() -> {
                if (LakeportActivityContext.currentForegroundActivity() != activity || activity.isFinishing() || activity.isDestroyed()) {
                    prompting.set(false);
                    callback.reject(LakeportPluginErrorCode.UNAVAILABLE, "Credential presentation lost its foreground Activity"); return;
                }
                AtomicBoolean terminal = new AtomicBoolean(false);
                EditText input = new EditText(activity);
                input.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
                input.setHint("Access token");
                AlertDialog dialog = new AlertDialog.Builder(activity).setTitle("Store endpoint credential").setMessage(account)
                        .setView(input).setPositiveButton("Save", (d, which) -> {
                            if (!terminal.compareAndSet(false, true)) return;
                            try { store.put(account, input.getText().toString().getBytes(StandardCharsets.UTF_8)); callback.resolve("stored"); }
                            catch (Exception error) { callback.reject(LakeportPluginErrorCode.UNAVAILABLE, "Credential could not be saved"); }
                            finally { input.setText(""); prompting.set(false); }
                        }).setNegativeButton("Cancel", (d, which) -> {
                            if (terminal.compareAndSet(false, true)) callback.reject(LakeportPluginErrorCode.CANCELLED, "Credential entry cancelled");
                        }).create();
                dialog.setOnDismissListener(d -> {
                    input.setText(""); prompting.set(false);
                    if (terminal.compareAndSet(false, true)) callback.reject(LakeportPluginErrorCode.CANCELLED, "Credential entry dismissed");
                });
                try { dialog.show(); }
                catch (RuntimeException error) { prompting.set(false); if (terminal.compareAndSet(false, true)) callback.reject(LakeportPluginErrorCode.UNAVAILABLE, "Credential presentation failed"); }
            });
        } catch (Exception error) { callback.reject(LakeportPluginErrorCode.UNAVAILABLE, "Platform credential store is locked or unavailable"); }
    }
}
