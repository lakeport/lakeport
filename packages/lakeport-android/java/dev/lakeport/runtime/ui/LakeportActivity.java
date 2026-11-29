package dev.lakeport.runtime.ui;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.res.Configuration;
import android.graphics.Insets;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.view.KeyEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.TextView;
import android.window.OnBackInvokedCallback;
import android.window.OnBackInvokedDispatcher;

import dev.lakeport.runtime.LakeportSession;
import dev.lakeport.runtime.Lp2Client;
import dev.lakeport.runtime.Wire2;
import dev.lakeport.runtime.css.CssColor;
import dev.lakeport.runtime.css.ViewportContext;
import dev.lakeport.runtime.plugin.LakeportPluginRegistry;
import dev.lakeport.runtime.plugin.LakeportActivityContext;
import dev.lakeport.runtime.session.HmrClient;
import dev.lakeport.runtime.session.HostEffects;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.List;

/**
 * Generic Lakeport activity: loads {@code assets/lakeport-app.json} + {@code assets/bundle.lpcss}, starts the
 * compiled root through {@code liblakeport_lp2.so}, and hands the session to {@link LakeportAndroidRenderer}.
 * Contains no application knowledge; any Lakeport root + stylesheet runs unmodified.
 *
 * <p>Order matters on Android 15: {@code setContentView(root)} runs before any insets / insets-controller call
 * ({@code PhoneWindow.mDecor} is null until then). Each activity owns its session and runtime handle;
 * destroying it cancels its effects and releases that handle. Configuration changes (size, rotation, dark mode,
 * density, font scale) are handled in place and re-evaluate {@code @media} without touching session state.
 * Failure is closed: a plain message, no stand-in UI, no remote or script fallback.
 */
public class LakeportActivity extends Activity implements LakeportAndroidRenderer.Host {
    static final String GENERIC_FAILURE = "This app stopped. Please close it and open it again.";
    private android.hardware.input.InputManager mediaInputManager;
    private final android.hardware.input.InputManager.InputDeviceListener mediaInputListener =
            new android.hardware.input.InputManager.InputDeviceListener() {
                public void onInputDeviceAdded(int id) { refreshMediaEnvironment(); }
                public void onInputDeviceRemoved(int id) { refreshMediaEnvironment(); }
                public void onInputDeviceChanged(int id) { refreshMediaEnvironment(); }
            };
    private final android.database.ContentObserver mediaPreferenceObserver =
            new android.database.ContentObserver(new Handler(Looper.getMainLooper())) {
                @Override public void onChange(boolean selfChange) { refreshMediaEnvironment(); }
            };
    private void refreshMediaEnvironment() {
        if (renderer != null) {
            try { renderer.environment(AndroidMediaEnvironment.snapshot(this)); }
            catch (RuntimeException failure) { failed("render:" + failure); }
        }
    }

    private LakeportSession session;
    private String startFailure;
    private byte[] stylesheet;
    private Wire2.Epoch epoch;
    private String configuredHmrUrl;
    private volatile View activeHapticView;
    private final Handler main = new Handler(Looper.getMainLooper());

    private FrameLayout frame;
    private LakeportAndroidRenderer renderer;
    private TextView message;
    private Object backCallback;
    private HmrClient hmrClient;
    private dev.lakeport.runtime.session.NativeDevClient nativeDevClient;
    private byte[] nativeDevKey;
    private String acceptedModuleSha = "";
    private long lastModulePublication;
    private long lastStylesPublication;
    private dev.lakeport.runtime.session.NativeDevClient.Artifact deferredNativeArtifact;
    private final Runnable deferredNativeRetry = () -> {
        dev.lakeport.runtime.session.NativeDevClient.Artifact pending = deferredNativeArtifact;
        if (pending == null || session == null || renderer == null || session.terminal != null) {
            deferredNativeArtifact = null;
            return;
        }
        if (renderer.hasActiveInputDeferral()) {
            main.postDelayed(this.deferredNativeRetry, 60L);
            return;
        }
        deferredNativeArtifact = null;
        admitNativeCandidate(pending);
    };
    private int background = 1;
    private CharSequence configuredAppTitle;

    /** SharedPreferences commit of the acknowledged save revision (named 1 is sent only after commit() == true). */
    static final class PrefsStorage implements LakeportSession.StorageHook {
        private final SharedPreferences prefs;

        PrefsStorage(Context c, String name) { prefs = c.getSharedPreferences(name, Context.MODE_PRIVATE); }

        @Override
        public boolean commitRevision(long revision) { return prefs.edit().putLong("saved.revision", revision).commit(); }
    }

    /** Android HostEffects platform adapter (KV SharedPreferences, ClipboardManager, Haptics). */
    final class AndroidEffectPlatform implements HostEffects.Platform {
        private final Context appCtx;
        private final SharedPreferences kvPrefs;

        AndroidEffectPlatform(Context c) {
            this.appCtx = c.getApplicationContext();
            this.kvPrefs = this.appCtx.getSharedPreferences("lakeport_kv", Context.MODE_PRIVATE);
        }

        @Override
        public Object appContext() {
            return appCtx;
        }

        @Override
        public String kvGet(String key) {
            return key == null ? null : kvPrefs.getString(key, null);
        }

        @Override
        public void kvSet(String key, String value) {
            if (key != null && value != null) {
                if (!kvPrefs.edit().putString(key, value).commit())
                    throw new HostEffects.PlatformFailure(4, "SharedPreferences commit failed");
            }
        }

        @Override
        public void kvDelete(String key) {
            if (key != null) {
                if (!kvPrefs.edit().remove(key).commit())
                    throw new HostEffects.PlatformFailure(4, "SharedPreferences commit failed");
            }
        }

        @Override
        public void clipboardWrite(String text) {
            ClipboardManager cm = (ClipboardManager) appCtx.getSystemService(Context.CLIPBOARD_SERVICE);
            if (cm == null) throw new HostEffects.PlatformFailure(1, "clipboard unavailable");
            {
                cm.setPrimaryClip(ClipData.newPlainText("lakeport", text == null ? "" : text));
            }
        }

        @Override
        public void haptics(int style) {
            View v = activeHapticView;
            int fb = style <= HostEffects.HAPTIC_LIGHT
                    ? HapticFeedbackConstants.KEYBOARD_TAP
                    : style == HostEffects.HAPTIC_MEDIUM
                            ? HapticFeedbackConstants.VIRTUAL_KEY
                            : HapticFeedbackConstants.LONG_PRESS;
            if (v != null && v.performHapticFeedback(fb)) return;
            vibrateCompat(appCtx, style);
        }
    }

    @SuppressWarnings("deprecation")
    static void vibrateCompat(Context c, int style) {
        Vibrator vib = (Vibrator) c.getSystemService(Context.VIBRATOR_SERVICE);
        if (vib == null || !vib.hasVibrator())
            throw new HostEffects.PlatformFailure(1, "haptic unavailable");
        long ms = style <= HostEffects.HAPTIC_LIGHT ? 12L : style == HostEffects.HAPTIC_MEDIUM ? 24L : 40L;
        if (Build.VERSION.SDK_INT >= 26) {
            int amp = style <= HostEffects.HAPTIC_LIGHT ? 80 : style == HostEffects.HAPTIC_MEDIUM ? 160 : 255;
            vib.vibrate(VibrationEffect.createOneShot(ms, amp));
        } else {
            vib.vibrate(ms);
        }
    }

    @Override
    protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        LakeportActivityContext.onCreated(this, getIntent());
        frame = new FrameLayout(this);
        frame.setBackgroundColor(0xffffffff);
        message = new TextView(this);
        message.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16);
        message.setTextColor(0xff1b1f24);
        message.setGravity(Gravity.CENTER);
        int pad = Math.round(32 * getResources().getDisplayMetrics().density);
        message.setPadding(pad, pad, pad, pad);
        message.setVisibility(View.GONE);
        frame.addView(message, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        setContentView(frame); // first: the decor view must exist before insets / getInsetsController (Android 15)
        applyInsets(frame);

        configuredAppTitle = getTitle();
        if (stylesheet == null && startFailure == null) loadAssets();
        if (session == null && startFailure == null) startSession();
        if (session == null) {
            failed(startFailure);
            return;
        }
        Configuration c = getResources().getConfiguration();
        float density = getResources().getDisplayMetrics().density;
        ViewportContext vp = AndroidMediaEnvironment.snapshot(this);
        renderer = new LakeportAndroidRenderer(this, session, stylesheet, vp, this);
        activeHapticView = renderer.view();
        session.setListener(renderer);
        frame.addView(renderer.view(), 0, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        try {
            renderer.hydrate();
            boolean navigated = handleIntent(getIntent());
            if (!navigated && session != null && session.terminal == null) {
                String defaultUrl = renderer.currentUrl();
                if (defaultUrl != null) {
                    session.navigate(defaultUrl.isEmpty() ? "/" : defaultUrl);
                }
            }
        } catch (RuntimeException e) {
            failed("render:" + e);
            return;
        }
        ensureConfiguredHmr();
        if (session.terminal != null) failed(session.terminal);
        registerBack();
        mediaInputManager = (android.hardware.input.InputManager) getSystemService(Context.INPUT_SERVICE);
        if (mediaInputManager != null) mediaInputManager.registerInputDeviceListener(mediaInputListener, new Handler(Looper.getMainLooper()));
        getContentResolver().registerContentObserver(android.provider.Settings.Global.getUriFor(
                android.provider.Settings.Global.ANIMATOR_DURATION_SCALE), false, mediaPreferenceObserver);
    }

    @Override
    protected void onResume() {
        super.onResume();
        LakeportActivityContext.onResumed(this);
        refreshMediaEnvironment();
    }

    @Override
    protected void onPause() {
        LakeportActivityContext.onPaused(this);
        super.onPause();
    }

    @SuppressWarnings("deprecation")
    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        LakeportActivityContext.onActivityResult(this, requestCode, resultCode, data);
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        LakeportActivityContext.onRequestPermissionsResult(this, requestCode, permissions, grantResults);
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        LakeportActivityContext.onNewIntent(intent);
        handleIntent(intent);
    }

    private boolean handleIntent(Intent intent) {
        if (intent == null || session == null || session.terminal != null) return false;
        if (!Intent.ACTION_VIEW.equals(intent.getAction())) return false;
        Uri u = intent.getData();
        if (u == null) return false;
        if ("lakeport".equalsIgnoreCase(u.getScheme()) && "hmr".equalsIgnoreCase(u.getHost())) {
            String hmrTarget = u.getQueryParameter("url");
            if (hmrTarget != null && !hmrTarget.trim().isEmpty()) {
                configuredHmrUrl = hmrTarget.trim();
                startHmr(configuredHmrUrl);
            }
            return false;
        }
        String path = u.getEncodedPath();
        String host = u.getHost();
        String url;
        if (host != null && !host.isEmpty()) {
            url = "/" + host + (path != null ? path : "");
        } else {
            url = (path != null && !path.isEmpty()) ? path : "/";
        }
        String q = u.getEncodedQuery();
        if (q != null && !q.isEmpty()) url = url + "?" + q;
        String fragment = u.getEncodedFragment();
        if (fragment != null) url = url + "#" + fragment;
        try {
            session.navigate(url);
            return true;
        } catch (RuntimeException e) {
            failed("navigate:" + e);
            return true;
        }
    }

    private static boolean isSystemHardwareKey(int keyCode) {
        switch (keyCode) {
            case KeyEvent.KEYCODE_BACK:
            case KeyEvent.KEYCODE_HOME:
            case KeyEvent.KEYCODE_VOLUME_UP:
            case KeyEvent.KEYCODE_VOLUME_DOWN:
            case KeyEvent.KEYCODE_VOLUME_MUTE:
            case KeyEvent.KEYCODE_POWER:
            case KeyEvent.KEYCODE_APP_SWITCH:
            case KeyEvent.KEYCODE_CAMERA:
            case KeyEvent.KEYCODE_MENU:
            case KeyEvent.KEYCODE_HEADSETHOOK:
                return true;
            default:
                return false;
        }
    }

    @Override
    public boolean dispatchKeyEvent(KeyEvent event) {
        if (super.dispatchKeyEvent(event)) return true;
        if (event == null || renderer == null || session == null || session.terminal != null) return false;
        int action = event.getAction();
        if (action != KeyEvent.ACTION_DOWN && action != KeyEvent.ACTION_UP) return false;
        if (isSystemHardwareKey(event.getKeyCode())) return false;
        View focused = getCurrentFocus();
        if (focused instanceof EditText) return false;
        if (focused instanceof TextView && ((TextView) focused).getKeyListener() != null) return false;
        return renderer.dispatchFallbackKeyEvent(event);
    }

    private void ensureConfiguredHmr() {
        if (hmrClient == null && nativeDevClient == null && configuredHmrUrl != null && !configuredHmrUrl.isEmpty()) {
            startHmr(configuredHmrUrl);
        }
    }

    private void startHmr(String url) {
        stopHmr();
        if (url == null || url.trim().isEmpty()) return;
        if (nativeDevKey != null) {
            String abi = null;
            for (String supported : Build.SUPPORTED_ABIS)
                if (supported.equals("arm64-v8a") || supported.equals("x86_64")) { abi = supported; break; }
            if (abi == null) { android.util.Log.w("Lakeport", "No supported native dev ABI"); return; }
            try {
                nativeDevClient = new dev.lakeport.runtime.session.NativeDevClient(url.trim(),abi,nativeDevKey,
                    new java.io.File(getCodeCacheDir(),"lakeport-native-dev"),main::post,
                    new dev.lakeport.runtime.session.NativeDevClient.Listener() {
                        @Override public void candidate(dev.lakeport.runtime.session.NativeDevClient.Artifact artifact) {
                            admitNativeCandidate(artifact);
                        }
                        @Override public void rejected(String reason) { android.util.Log.w("Lakeport", "Native HMR refused: " + reason); }
                    });
                nativeDevClient.start();
            } catch (RuntimeException refusal) { android.util.Log.w("Lakeport", "Native HMR bootstrap refused", refusal); }
            return;
        }
        HmrClient.DelayedDispatcher hmrDispatcher = new HmrClient.DelayedDispatcher() {
            @Override public void post(Runnable action) { main.post(action); }
            @Override public void postDelayed(Runnable action, long delayMs) { main.postDelayed(action, delayMs); }
        };
        hmrClient = new HmrClient(url.trim(), hmrDispatcher, sheet -> {
            try {
                if (renderer != null) renderer.updateStylesheet(sheet);
                stylesheet = sheet.clone();
                android.util.Log.i("Lakeport", "HMR stylesheet admitted bytes=" + sheet.length);
            } catch (dev.lakeport.runtime.NativeStyleFrame.BuildException rejected) {
                // Failed candidate publication keeps the installed frame and stylesheet.
                android.util.Log.w("Lakeport", "HMR stylesheet candidate rejected", rejected);
            } catch (RuntimeException failure) {
                // updateStylesheet rolls back atomically; keep installed app alive on stylesheet candidate failure.
                android.util.Log.w("Lakeport", "HMR stylesheet candidate rolled back", failure);
            }
        })
                .setComposingStateProvider(() -> renderer != null && renderer.hasActiveInputDeferral())
                .setEffectLifecycleHook(new HmrClient.EffectLifecycleHook() {
                    @Override public void cancelEffects() {
                        if (session != null && session.terminal == null) {
                            String blocker = session.hotReplacementEffectBlocker();
                            if (blocker != null) {
                                android.util.Log.w("Lakeport", "HMR effect quiescence notice: " + blocker);
                            }
                        }
                    }
                    @Override public void rebindEffects() {
                        if (renderer != null && session != null && session.terminal == null) {
                            renderer.hydrate();
                        }
                    }
                })
                .setCodeReloadListener(ev -> {
                    android.util.Log.i("Lakeport", "HMR code reload event kind=" + ev.kind
                            + " seq=" + ev.sequence + (ev.sha256 != null ? " sha=" + ev.sha256 : ""));
                });
        hmrClient.start();
    }

    private void deferNativeArtifact(dev.lakeport.runtime.session.NativeDevClient.Artifact artifact, String reason) {
        if (deferredNativeArtifact != null && deferredNativeArtifact.sequence >= artifact.sequence) {
            return;
        }
        if (deferredNativeArtifact != null) {
            android.util.Log.i("Lakeport", "Native HMR deferred candidate seq=" + deferredNativeArtifact.sequence
                    + " superseded by seq=" + artifact.sequence);
        }
        deferredNativeArtifact = artifact;
        android.util.Log.i("Lakeport", "Native HMR deferred seq=" + artifact.sequence + " (" + reason + ")");
        main.removeCallbacks(deferredNativeRetry);
        main.postDelayed(deferredNativeRetry, 60L);
    }

    private void admitNativeCandidate(dev.lakeport.runtime.session.NativeDevClient.Artifact artifact) {
        if (session == null || renderer == null || session.terminal != null) return;
        boolean behaviorAdmitted = false;
        try {
            if (artifact.kind.equals("styles")) {
                if (artifact.sequence <= lastStylesPublication) return;
                lastStylesPublication = artifact.sequence;
                if (!artifact.baseModuleSha256.equals(acceptedModuleSha))
                    throw new IllegalStateException("stylesheet belongs to an unadmitted behavior generation");
                renderer.updateStylesheet(artifact.styles);
                stylesheet = artifact.styles.clone();
                android.util.Log.i("Lakeport", "Native HMR styles admitted seq=" + artifact.sequence
                        + " baseSha=" + artifact.baseModuleSha256);
                return;
            }
            if (artifact.sequence <= lastModulePublication) return;
            if (deferredNativeArtifact != null) {
                if (artifact.sequence <= deferredNativeArtifact.sequence) return;
                android.util.Log.i("Lakeport", "Native HMR deferred candidate seq=" + deferredNativeArtifact.sequence
                        + " superseded by seq=" + artifact.sequence);
                deferredNativeArtifact = null;
                main.removeCallbacks(deferredNativeRetry);
            }
            if (renderer.hasActiveInputDeferral()) {
                deferNativeArtifact(artifact, "active IME composition or uncommitted input draft");
                return;
            }
            final class StagedHost implements LakeportAndroidRenderer.Host {
                boolean admitted; String failure; Integer documentColor;
                boolean hasPendingTitle; String pendingTitle;
                @Override public void failed(String detail) {
                    if (admitted) LakeportActivity.this.failed(detail); else failure = detail;
                }
                @Override public void documentBackground(int argb) {
                    if (admitted) LakeportActivity.this.documentBackground(argb); else documentColor = argb;
                }
                @Override public void onTitleChanged(String title) {
                    if (admitted) LakeportActivity.this.onTitleChanged(title);
                    else { pendingTitle = title; hasPendingTitle = true; }
                }
            }
            LakeportAndroidRenderer nextRenderer = null;
            try (LakeportSession.PreparedReplacement prepared = session.prepareHotReplacement(
                    Lp2Client.fromModule(artifact.module.getAbsolutePath()), true)) {
                StagedHost host = new StagedHost();
                nextRenderer = new LakeportAndroidRenderer(this,prepared.candidate,artifact.styles,renderer.viewport(),host,renderer.pluginRegistry());
                // Attach invisibly before admission: allocation/attachment/render failures
                // leave the visible renderer and old semantic session untouched.
                nextRenderer.view().setVisibility(View.INVISIBLE);
                frame.addView(nextRenderer.view(),0,new FrameLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,ViewGroup.LayoutParams.MATCH_PARENT));
                nextRenderer.hydrate();
                int width = renderer.view().getWidth(), height = renderer.view().getHeight();
                if (width <= 0 || height <= 0) throw new IllegalStateException("candidate requires a measured host surface");
                nextRenderer.view().measure(View.MeasureSpec.makeMeasureSpec(width,View.MeasureSpec.EXACTLY),
                        View.MeasureSpec.makeMeasureSpec(height,View.MeasureSpec.EXACTLY));
                nextRenderer.view().layout(0,0,width,height);
                if (host.failure != null || prepared.candidate.terminal != null)
                    throw new IllegalStateException("candidate renderer refused: " + host.failure);
                if (deferredNativeArtifact != null && deferredNativeArtifact.sequence > artifact.sequence) {
                    android.util.Log.i("Lakeport", "Native HMR staged candidate seq=" + artifact.sequence
                            + " superseded before commit by seq=" + deferredNativeArtifact.sequence);
                    return;
                }
                if (renderer.hasActiveInputDeferral()) {
                    deferNativeArtifact(artifact, "active IME composition or uncommitted input draft at cutover");
                    return;
                }
                LakeportAndroidRenderer previous = renderer;
                LakeportAndroidRenderer.InteractiveSnapshot interactiveSnap = previous.captureInteractiveState();
                lastModulePublication = artifact.sequence;
                session = prepared.commit();
                behaviorAdmitted = true;
                renderer = nextRenderer; nextRenderer = null;
                session.setListener(renderer); epoch = session.hostEpoch;
                stylesheet = artifact.styles.clone(); acceptedModuleSha = artifact.moduleSha256;
                activeHapticView = renderer.view(); host.admitted = true;
                renderer.view().setVisibility(View.VISIBLE);
                renderer.restoreInteractiveState(interactiveSnap);
                previous.view().setVisibility(View.GONE);
                frame.removeView(previous.view()); previous.tearDown();
                if (host.documentColor != null) documentBackground(host.documentColor);
                if (host.hasPendingTitle) onTitleChanged(host.pendingTitle);
                android.util.Log.i("Lakeport", "Native HMR admitted reload=" + epoch.reload + " sha=" + acceptedModuleSha);
            } finally {
                if (nextRenderer != null) { frame.removeView(nextRenderer.view()); nextRenderer.tearDown(); }
            }
        } catch (RuntimeException | LinkageError refusal) {
            if (behaviorAdmitted) {
                android.util.Log.e("Lakeport", "Native HMR host failure after admission", refusal);
                failed("render:" + refusal);
            } else if (artifact.kind.equals("styles")) {
                android.util.Log.w("Lakeport", "Native stylesheet candidate error; behavior session unchanged", refusal);
            } else {
                lastModulePublication = Math.max(lastModulePublication, artifact.sequence);
                android.util.Log.w("Lakeport", "Native HMR candidate refused; keeping installed app", refusal);
            }
        }
    }

    private void stopHmr() {
        deferredNativeArtifact = null;
        main.removeCallbacks(deferredNativeRetry);
        if (nativeDevClient != null) { nativeDevClient.close(); nativeDevClient = null; }
        if (hmrClient != null) {
            hmrClient.stop();
            hmrClient = null;
        }
    }

    static boolean isDark(Configuration c) { return (c.uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES; }

    static byte[] readAsset(Context c, String name) throws IOException {
        InputStream in = c.getAssets().open(name);
        try {
            ByteArrayOutputStream o = new ByteArrayOutputStream();
            byte[] b = new byte[16384];
            for (int n; (n = in.read(b)) > 0; ) o.write(b, 0, n);
            return o.toByteArray();
        } finally {
            in.close();
        }
    }

    private void loadAssets() {
        try {
            JSONObject cfg = new JSONObject(new String(readAsset(this, "lakeport-app.json"), "UTF-8"));
            String appTitle = cfg.optString("title", "").trim();
            if (!appTitle.isEmpty()) {
                configuredAppTitle = appTitle;
                setTitle(configuredAppTitle);
            }
            JSONArray e = cfg.getJSONArray("hostEpoch");
            epoch = new Wire2.Epoch(e.getLong(0), e.getLong(1), e.getLong(2));
            String hmr = cfg.optString("hmrUrl", "").trim();
            configuredHmrUrl = hmr.isEmpty() ? null : hmr;
            JSONArray pluginsJson = cfg.optJSONArray("pluginClasses");
            if (pluginsJson != null && pluginsJson.length() > 0) {
                List<String> pluginClasses = new ArrayList<String>(pluginsJson.length());
                for (int i = 0; i < pluginsJson.length(); i++) {
                    String cn = pluginsJson.optString(i, "").trim();
                    if (!cn.isEmpty()) pluginClasses.add(cn);
                }
                LakeportPluginRegistry.getInstance().loadConfiguredPlugins(pluginClasses);
            }
            stylesheet = readAsset(this, cfg.optString("stylesheet", "bundle.lpcss"));
            // Only development APKs contain this bootstrap asset. A network URL
            // cannot replace its trust key or enable the production C loader.
            try { nativeDevKey = readAsset(this,"lakeport-dev-public.der"); }
            catch (java.io.IOException absent) { nativeDevKey = null; }
        } catch (Exception x) {
            // A missing or malformed bundle is a packaging error: fail closed, never render unstyled stand-ins.
            startFailure = "This app could not be loaded on this device.";
        }
    }

    private void startSession() {
        Lp2Client client;
        try {
            client = new Lp2Client();
        } catch (RuntimeException | LinkageError e) {
            startFailure = "This app could not be loaded on this device.";
            return;
        }
        String storage = "lakeport." + getPackageName();
        LakeportSession s = new LakeportSession(client, epoch, (r, delayMs) -> main.postDelayed(r, delayMs),
                new PrefsStorage(getApplicationContext(), storage));
        s.setEffectPlatform(new AndroidEffectPlatform(getApplicationContext()));
        LakeportSession.Result r;
        try {
            r = s.start();
        } catch (RuntimeException e) {
            s.dispose("start-failed");
            startFailure = GENERIC_FAILURE;
            return;
        }
        if (!r.installed() || s.terminal != null) {
            s.dispose("start-failed");
            startFailure = GENERIC_FAILURE;
            return;
        }
        session = s;
    }

    /* ------------------------------------------------------------------ Host */

    @Override
    public void failed(String detail) {
        stopHmr();
        if (session != null && session.terminal == null) session.dispose("host-failure");
        if (renderer != null) renderer.view().setVisibility(View.GONE);
        message.setText(detail != null && !detail.contains(":") ? detail : GENERIC_FAILURE);
        message.setVisibility(View.VISIBLE);
        frame.setBackgroundColor(0xffffffff);
    }

    @Override
    public void documentBackground(int argb) {
        int bg = (argb >>> 24) == 0 ? 0xffffffff : (argb | 0xff000000);
        if (bg == background) return;
        background = bg;
        frame.setBackgroundColor(bg);
        systemBars(CssColor.luminance(bg) > 0.5);
    }

    @Override
    public void onTitleChanged(String title) {
        if (title != null && !title.isEmpty()) {
            setTitle(title);
        } else if (configuredAppTitle != null) {
            setTitle(configuredAppTitle);
        }
    }

    /* ------------------------------------------------------------------ window */

    @SuppressWarnings("deprecation") // setDecorFitsSystemWindows on API 30-34; systemWindowInsets on API 24-29
    private void applyInsets(View root) {
        if (Build.VERSION.SDK_INT >= 30) {
            root.setOnApplyWindowInsetsListener((v, insets) -> {
                if (Build.VERSION.SDK_INT < 30) return insets; // never true here; keeps every API-30 call in a guarded method
                Insets i = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.ime() | WindowInsets.Type.displayCutout());
                v.setPadding(i.left, i.top, i.right, i.bottom);
                return WindowInsets.CONSUMED;
            });
            if (Build.VERSION.SDK_INT < 35) getWindow().setDecorFitsSystemWindows(false);
        } else {
            // API 24-29: systemWindowInsets include status bar, navigation bar, and soft keyboard (IME) height.
            root.setFitsSystemWindows(true);
            root.setOnApplyWindowInsetsListener((v, insets) -> {
                v.setPadding(
                        insets.getSystemWindowInsetLeft(),
                        insets.getSystemWindowInsetTop(),
                        insets.getSystemWindowInsetRight(),
                        insets.getSystemWindowInsetBottom());
                return insets.consumeSystemWindowInsets();
            });
            root.requestApplyInsets();
        }
    }

    @SuppressWarnings("deprecation") // light status bar via system UI flags on API 23-29
    private void systemBars(boolean light) {
        if (Build.VERSION.SDK_INT >= 30) {
            WindowInsetsController c = getWindow().getInsetsController();
            if (c != null) {
                int mask = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                c.setSystemBarsAppearance(light ? mask : 0, mask);
            }
        } else if (Build.VERSION.SDK_INT >= 23) {
            View d = getWindow().getDecorView();
            int f = d.getSystemUiVisibility();
            d.setSystemUiVisibility(light ? f | View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR : f & ~View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR);
        }
    }

    private void handleBack() {
        if (renderer != null && session != null && session.terminal == null && renderer.canGoBack()) {
            try {
                session.back();
                return;
            } catch (RuntimeException e) {
                failed("back:" + e);
                return;
            }
        }
        // Root launcher activity default (Android 12+): go to the background, keep the session.
        if (isTaskRoot()) moveTaskToBack(true);
        else finish();
    }

    private void registerBack() {
        if (Build.VERSION.SDK_INT >= 33) {
            OnBackInvokedCallback cb = this::handleBack;
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT, cb);
            backCallback = cb;
        }
    }

    @SuppressWarnings("deprecation")
    @Override
    public void onBackPressed() {
        handleBack();
    }

    @Override
    public void onConfigurationChanged(Configuration c) {
        super.onConfigurationChanged(c);
        refreshMediaEnvironment();
    }

    @Override
    protected void onDestroy() {
        LakeportActivityContext.onDestroyed(this);
        if (mediaInputManager != null) mediaInputManager.unregisterInputDeviceListener(mediaInputListener);
        getContentResolver().unregisterContentObserver(mediaPreferenceObserver);
        stopHmr();
        if (renderer != null && activeHapticView == renderer.view()) activeHapticView = null;
        if (Build.VERSION.SDK_INT >= 33 && backCallback != null)
            getOnBackInvokedDispatcher().unregisterOnBackInvokedCallback((OnBackInvokedCallback) backCallback);
        if (renderer != null) renderer.tearDown();
        if (session != null) session.setListener(null);
        if (session != null) session.dispose("activity-destroyed");
        session = null;
        main.removeCallbacksAndMessages(null);
        super.onDestroy();
    }
}
