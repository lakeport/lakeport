# Cross-Plugin Fail-Closed Capability Audit Matrix

This document records the empirical capability, native-adapter coverage, and fail-closed refusal audit across all five first-party Lakeport plugins (`packages/lakeport-plugin-*`) and all six Lakeport target platforms (`Web`, `iOS`, `macOS`, `Android`, `Linux`, `Windows`).

Every row below is verified against the plugin `lakefile.toml` manifests and native adapter sources, and continuously enforced by [`tools/ci/check_plugin_capabilities.py`](../../tools/ci/check_plugin_capabilities.py) (tested by [`tools/ci/test_plugin_capabilities.py`](../../tools/ci/test_plugin_capabilities.py)).

## Fail-Closed Plugin Contract

All Lakeport plugins must uphold four invariants across every declared platform adapter:

1. **Manifest-to-source integrity**: Every adapter path declared under `[lakeport.plugin]` (`webModule`, `iosSwift`, `macosSwift`, `androidJava`, `linuxC`, `windowsCpp`, and optional `nativeInputs`) must exist within the plugin package.
2. **Explicit capability probing**: Every declared platform exposes machine-readable capability or availability queries (`*.capabilities.v*`, `v1.capabilities`, or `availability`) reporting actual runtime readiness and provenance — never assuming OS SDK presence implies hardware or runtime availability.
3. **Deterministic `UNAVAILABLE` refusal**: Invoking an unavailable capability must reject with plugin error code `4` (`LAKEPORT_PLUGIN_ERR_UNAVAILABLE` / `LakeportPluginErrorCode.UNAVAILABLE` / `.unavailable` / `code: 4`) rather than returning fabricated success payloads.
4. **Zero silent mock or storage fallbacks**: Production native adapters must never synthesize mock responses, swallow unavailability errors into `true`/`"1"`, or silently substitute `localStorage` / `sessionStorage` / `IndexedDB` for SQLite or OS credential stores.

## Top-Level Platform Coverage Matrix

| Plugin ID | Package | Web | iOS | macOS | Android | Linux | Windows | Native Inputs |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `dev.lakeport.device-platform` | [`lakeport-plugin-device-platform`](../../packages/lakeport-plugin-device-platform/lakefile.toml) | Declared (6 probes) | Declared (6 probes) | Declared (6 probes) | Declared (6 probes) | Declared (6 probes) | Declared (6 probes) | [`inputs.json`](../../packages/lakeport-plugin-device-platform/native/inputs.json) |
| `dev.lakeport.media-device` | [`lakeport-plugin-media-device`](../../packages/lakeport-plugin-media-device/lakefile.toml) | Declared (6 probes) | Declared (6 probes) | Declared (6 probes) | Declared (6 probes) | Declared (6 probes) | Declared (5 probes) | [`inputs.json`](../../packages/lakeport-plugin-media-device/native/inputs.json) |
| `dev.lakeport.on-device-ai` | [`lakeport-plugin-on-device-ai`](../../packages/lakeport-plugin-on-device-ai/lakefile.toml) | Declared (`availability`) | Declared (`availability`) | Declared (`availability`) | Declared (`availability`) | **GAP (not declared)** | **GAP (not declared)** | None |
| `dev.lakeport.storage` | [`lakeport-plugin-storage`](../../packages/lakeport-plugin-storage/lakefile.toml) | Declared (3 probes) | Declared (3 probes) | Declared (3 probes) | Declared (3 probes) | Declared (3 probes) | Declared (3 probes) | None |
| `dev.lakeport.transport` | [`lakeport-plugin-transport`](../../packages/lakeport-plugin-transport/lakefile.toml) | Declared (5 probes)* | Declared (5 probes) | Declared (5 probes) | Declared (5 probes) | Declared (5 probes) | Declared (5 probes) | None |

\* See the [`dev.lakeport.transport` Web persistence caveat](#explicit-platform-gaps-and-audit-caveats) regarding `localStorage` in [`transfer-v2.mjs`](../../packages/lakeport-plugin-transport/native/web/transfer-v2.mjs).

## Per-Plugin Capability & Refusal Details

### 1. `dev.lakeport.storage`

- **Capability probes**: `secure.capabilities.v1`, `sqlite.capabilities.v1`, `sqlite.capabilities.v2`
- **Fail-closed behavior by platform**:
  - **Web** ([`storage.mjs`](../../packages/lakeport-plugin-storage/native/web/storage.mjs)): Secure KV uses `SubtleCrypto(AES-256-GCM)` + `IndexedDB` and explicitly discloses `securityLevel: "webSubtleCryptoIndexedDB"`, `hardwareBacked: false` (or `unavailable` + code `4` if either API is absent). SQLite requires explicit registration of `__lakeportSqliteWasm` (contract v2, `capabilityProvenance: "driver_declared"`); when absent, fails closed with code `4` and never falls back to `localStorage` or `IndexedDB`.
  - **iOS / macOS** ([`StoragePlugin.swift`](../../packages/lakeport-plugin-storage/native/apple/StoragePlugin.swift)): Apple Keychain (`securityLevel: "hardwareBackedKeychain"`, `hardwareBacked: true`) and system `libsqlite3` (`capabilityProvenance: "native_linked_sqlite3"`, exact `int64` on v1/v2).
  - **Android** ([`StoragePlugin.java`](../../packages/lakeport-plugin-storage/native/android/StoragePlugin.java)): Keystore-backed `EncryptedSharedPreferences` (`securityLevel: "encryptedPrefsKeystore"`, fails closed to `"unavailable"` when unavailable) and native Android SQLite (`capabilityProvenance: "native_android_sqlite"`).
  - **Linux** ([`storage_linux.c`](../../packages/lakeport-plugin-storage/native/linux/storage_linux.c)): Probes D-Bus Secret Service (`osCredentialStore`, `hardwareBacked: false`), returning `available: false, securityLevel: "unavailable"` in headless sessions. Dynamically loads `libsqlite3.so.0` (fallback `libsqlite3.so`) and fails closed with `LAKEPORT_PLUGIN_ERR_UNAVAILABLE` if missing.
  - **Windows** ([`storage_win.cpp`](../../packages/lakeport-plugin-storage/native/windows/storage_win.cpp)): Uses DPAPI `CryptProtectData` + Windows Credential Manager (`osCredentialStore`, `hardwareBacked: false`). Dynamically loads Windows inbox `winsqlite3.dll`, failing closed with `LAKEPORT_PLUGIN_ERR_UNAVAILABLE` if absent.

### 2. `dev.lakeport.transport`

- **Capability probes**: `capabilities.v1`, `capabilities.stream.v1`, `capabilities.scoped.stream.v2`, `capabilities.transfer.v2`, `ws.capabilities.v2`
- **Fail-closed behavior by platform**:
  - **Web** ([`transport.mjs`](../../packages/lakeport-plugin-transport/native/web/transport.mjs), [`pull-stream.mjs`](../../packages/lakeport-plugin-transport/native/web/pull-stream.mjs), [`scoped-stream.mjs`](../../packages/lakeport-plugin-transport/native/web/scoped-stream.mjs), [`transfer-v2.mjs`](../../packages/lakeport-plugin-transport/native/web/transfer-v2.mjs), [`ws-v2.mjs`](../../packages/lakeport-plugin-transport/native/web/ws-v2.mjs)): Returns empty capability strings and rejects with code `4` if `fetch` or `WebSocket` is absent. Enforces request/response size budgets and explicit header/cookie scoping.
  - **iOS / macOS** ([`TransportPlugin.swift`](../../packages/lakeport-plugin-transport/native/apple/TransportPlugin.swift) + v2 Swift modules): Uses `URLSession` with strict pull/scoped stream ownership and RFC 6455 WebSocket v2; no ambient credential/header fallback.
  - **Android** ([`TransportPlugin.java`](../../packages/lakeport-plugin-transport/native/android/TransportPlugin.java), [`TransportHttp.java`](../../packages/lakeport-plugin-transport/native/android/TransportHttp.java), [`TransportTransferV2.java`](../../packages/lakeport-plugin-transport/native/android/TransportTransferV2.java), [`TransportWebSocketV2.java`](../../packages/lakeport-plugin-transport/native/android/TransportWebSocketV2.java)): Honestly advertises `http-binary-get-head-post-put-delete-options.v1` (omitting `PATCH` due to `HttpURLConnection` limits) and rejects `PATCH` or mutation redirects with code `4`.
  - **Linux** ([`transport_http.c`](../../packages/lakeport-plugin-transport/native/linux/transport_http.c), [`transport_pull.c`](../../packages/lakeport-plugin-transport/native/linux/transport_pull.c), [`transport_transfer_v2.c`](../../packages/lakeport-plugin-transport/native/linux/transport_transfer_v2.c)): Requires TLS-enabled, thread-safe system `libcurl >= 7.85` (and GIO TLS/TCP for WebSocket v2); rejects with `LAKEPORT_PLUGIN_ERR_UNAVAILABLE` when unavailable.
  - **Windows** ([`transport_http.cpp`](../../packages/lakeport-plugin-transport/native/windows/transport_http.cpp), [`transport_transfer_v2.hpp`](../../packages/lakeport-plugin-transport/native/windows/transport_transfer_v2.hpp)): Uses WinHTTP (including WinHTTP WebSocket for `ws.capabilities.v2`); rejects closed sockets or unavailable workers with `LAKEPORT_PLUGIN_ERR_UNAVAILABLE`.

### 3. `dev.lakeport.device-platform`

- **Capability probes**: `biometrics.capabilities.v1`, `geolocation.capabilities.v1`, `haptics.capabilities.v1`, `clipboard.capabilities.v1`, `share.capabilities.v1`, `notifications.capabilities.v1`
- **Fail-closed behavior by platform**:
  - **Web** ([`device-platform.mjs`](../../packages/lakeport-plugin-device-platform/native/web/device-platform.mjs)): Probes `WebAuthnPlatform`, `navigator.geolocation`, `navigator.vibrate`, `WebAsyncClipboard`, `navigator.share`, and `Notification`; every unavailable API reports `backend: "unavailable"` in capability queries and rejects invocations with code `4`.
  - **iOS / macOS** ([`DevicePlatformPlugin.swift`](../../packages/lakeport-plugin-device-platform/native/apple/DevicePlatformPlugin.swift)): Uses `LocalAuthentication`, `CoreLocation`, `UIKit`/`AppKit`, and `UNUserNotificationCenter`. Unbundled processes, missing `UIViewController`/`NSWindow`, or unentitled APNs registration fail closed with `.unavailable`.
  - **Android** ([`DevicePlatformPlugin.java`](../../packages/lakeport-plugin-device-platform/native/android/DevicePlatformPlugin.java)): Uses `BiometricPrompt`, `LocationManager`, `Vibrator`, `ClipboardManager`, `Intent.ACTION_SEND`, and Android notification channels; missing `Context` or system services reject with code `4`.
  - **Linux** ([`device_platform_linux.c`](../../packages/lakeport-plugin-device-platform/native/linux/device_platform_linux.c)): Probes Polkit, GeoClue2, `wl-copy`/`xclip`/`xsel`, `xdg-open`, and `libnotify`/`gdbus`. Haptics (`available: false`) and push notifications reject with `LAKEPORT_PLUGIN_ERR_UNAVAILABLE`; headless sessions without D-Bus/GUI fail closed on interactive capabilities.
  - **Windows** ([`device_platform_win.cpp`](../../packages/lakeport-plugin-device-platform/native/windows/device_platform_win.cpp)): Probes WinBio/Windows Hello, Win32 clipboard, WinRT `DataTransferManager`, and Windows Toast. Haptics (`available: false`), non-interactive sessions without a foreground HWND, and unpackaged processes lacking an AppUserModelID fail closed with `LAKEPORT_PLUGIN_ERR_UNAVAILABLE`.

### 4. `dev.lakeport.media-device`

- **Capability probes**: `v1.capabilities`, `media.capabilities.v1`, `canvas.capabilities.v1`, `webview.capabilities.v1`, `camera.capabilities.v1`, plus `audio.capabilities.v1` (iOS, macOS, Android, Linux) and `attachment.capabilities.v1` (Web)
- **Fail-closed behavior by platform**:
  - **Web** ([`media-device.mjs`](../../packages/lakeport-plugin-media-device/native/web/media-device.mjs), [`video-view.mjs`](../../packages/lakeport-plugin-media-device/native/web/video-view.mjs), [`canvas-view.mjs`](../../packages/lakeport-plugin-media-device/native/web/canvas-view.mjs), [`camera-picker.mjs`](../../packages/lakeport-plugin-media-device/native/web/camera-picker.mjs), [`webview-view.mjs`](../../packages/lakeport-plugin-media-device/native/web/webview-view.mjs)): Rejects with code `4` when `document`, `getUserMedia`, HTML video/audio, or browser `File`/`IndexedDB` attachment storage APIs are unavailable.
  - **iOS / macOS** ([`MediaDevicePlugin.swift`](../../packages/lakeport-plugin-media-device/native/apple/MediaDevicePlugin.swift) + Apple media modules): Uses `AVFoundation`, `AVKit`, `WebKit`, `PhotosUI`, and `CoreLocation`; missing hardware, permissions, or presentation contexts reject with `.unavailable`.
  - **Android** ([`MediaDevicePlugin.java`](../../packages/lakeport-plugin-media-device/native/android/MediaDevicePlugin.java) + Android media modules): Uses `MediaPlayer`/`TextureView`, `Camera`/`AttachmentPicker`, `AudioRecord`, and `WebView`; missing presentation context or hardware fails closed with code `4`.
  - **Linux** ([`media_device_linux.c`](../../packages/lakeport-plugin-media-device/native/linux/media_device_linux.c)): Dynamically probes `libcairo.so.2`, WebKitGTK, `/dev/video0` (V4L2), GTK4 file dialogs, and PipeWire/PulseAudio/ALSA; rejects with `LAKEPORT_PLUGIN_ERR_UNAVAILABLE` whenever libraries, devices, or GUI display sessions are absent.
  - **Windows** ([`media_device_win.cpp`](../../packages/lakeport-plugin-media-device/native/windows/media_device_win.cpp)): Probes GDI+ canvas, WebView2 controller, Windows camera devices, and `IFileOpenDialog`; rejects headless/unmounted calls with `LAKEPORT_PLUGIN_ERR_UNAVAILABLE`. Does not declare `audio.capabilities.v1`.

### 5. `dev.lakeport.on-device-ai`

- **Capability probe**: `availability`
- **Fail-closed behavior by platform**:
  - **Web** ([`on-device-ai.mjs`](../../packages/lakeport-plugin-on-device-ai/native/web/on-device-ai.mjs)): Checks `globalThis.LanguageModel` and requires `await LanguageModel.availability() === 'available'` plus `session.prompt`. Downloadable/downloading models are rejected with code `4` (never triggers hidden downloads or remote/heuristic fallbacks).
  - **iOS / macOS** ([`OnDeviceAiPlugin.swift`](../../packages/lakeport-plugin-on-device-ai/native/apple/OnDeviceAiPlugin.swift)): Requires `#available(macOS 26, iOS 26, *)` and `SystemLanguageModel.default.availability == .available`; older OS versions or unavailable models return unavailable in `availability` and reject `summarize`/`rewrite` with `.unavailable`.
  - **Android** ([`OnDeviceAiPlugin.java`](../../packages/lakeport-plugin-on-device-ai/native/android/OnDeviceAiPlugin.java)): Explicitly reports unavailable (`"Android on-device AI unavailable: ML Kit GenAI adapter is not linked"`) and rejects inference calls with `UNAVAILABLE` (AICore installation alone is never treated as executable model readiness).
  - **Linux / Windows**: **Not declared** in [`packages/lakeport-plugin-on-device-ai/lakefile.toml`](../../packages/lakeport-plugin-on-device-ai/lakefile.toml). Calls to `dev.lakeport.on-device-ai` on Linux or Windows hosts fail closed at the host plugin registry level (`NOT_IMPLEMENTED` / unregistered plugin).

## Explicit Platform Gaps and Audit Caveats

The audit surfaces four honest gaps/caveats that must remain visible until resolved:

1. **`dev.lakeport.on-device-ai` has no Linux or Windows native adapters**: `linuxC` and `windowsCpp` are intentionally undeclared in [`packages/lakeport-plugin-on-device-ai/lakefile.toml`](../../packages/lakeport-plugin-on-device-ai/lakefile.toml).
2. **`dev.lakeport.on-device-ai` on Android is fail-closed stub-free unavailable**: Until an ML Kit GenAI runtime bridge is linked, Android always returns `unavailable` and rejects inference requests rather than simulating completions.
3. **`dev.lakeport.media-device` on Windows omits `audio.capabilities.v1`**: Unlike iOS, macOS, Android, and Linux, [`media_device_win.cpp`](../../packages/lakeport-plugin-media-device/native/windows/media_device_win.cpp) currently exposes `v1`, `media`, `canvas`, `webview`, and `camera` capability probes without a dedicated `audio.capabilities.v1` probe.
4. **`dev.lakeport.transport` Web persistent CookieJar `localStorage` caveat**: [`packages/lakeport-plugin-transport/native/web/transfer-v2.mjs`](../../packages/lakeport-plugin-transport/native/web/transfer-v2.mjs) persists `persistent: true` CookieJars to `globalThis.localStorage` when available, and silently degrades to an in-memory `Map` when `localStorage` is absent (for example in headless Node or restricted storage contexts). [`tools/ci/check_plugin_capabilities.py`](../../tools/ci/check_plugin_capabilities.py) emits `web-storage-persistence-caveat` warnings on those lines so future transport hardening can either fail closed when `persistent: true` cannot persist or expose persistence provenance explicitly.

## CI Enforcement

Run the automated checker and its unit tests locally or in CI:

```bash
python3 tools/ci/check_plugin_capabilities.py
python3 tools/ci/check_plugin_capabilities.py --json
python3 -m unittest -v tools/ci/test_plugin_capabilities.py
```

The checker exits non-zero on any missing manifest adapter file, path traversal, missing capability probe, missing fail-closed `UNAVAILABLE` (code `4`) refusal path, forbidden mock/stub response generator, silent catch-return-success block, or forbidden `localStorage`/`sessionStorage` fallback in `storage`, `device-platform`, `media-device`, or `on-device-ai` production adapters. Pass `--strict-warnings` to also fail on `web-storage-persistence-caveat` warnings.
