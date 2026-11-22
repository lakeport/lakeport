# Media/device parity workstream

2026-11-15; active implementation, owned by media/device thread. This is the
shared-file coordination note before edits. Own new package
`packages/lakeport-plugin-media-device/` and this note. Do not edit shared plugin
registries, LP2, CLI packaging, or general manifest schema without coordination.
Parent owns package catalog; foundations (154) owns general packaging; transport thread owns HTTP,
background transfer, WebRTC/WebTransport/Connect and generic IPC. BLE scanning,
GATT and device lifecycle belong here; no generic socket changes are planned.

Use existing typed PluginMethod/PluginStream and native view registries, frozen
LP2 payload plane, versioned plugin method names and capability negotiation.
Missing new methods on old hosts must reject, never synthesize success. Native
code is trusted glue; Lean codec/admission proofs do not verify OS effects.


## Active scope restored by Russell (2026-11-15)

The ORIGINAL full media/device parity scope is active. Russell clarified that the
intervening common-library shortlist applied to the new package effort, not to
cancelling or deferring this media/device workstream. Any earlier narrowing here
is superseded. The behavior matrix below is an active gap ledger, with no universal
or percentage claim. Camera/photo library, microphone/audio/video, native media
views, codecs/SVG, WebView/Canvas, location/sensors/haptics, permissions/lifecycle/
deep links, notifications/reachability/BLE and related background behavior remain
in scope across the six target families. Packaging groundwork stays coordinated
with foundations; transport boundaries remain in152.

Preserve and continue real Harbor Chat vertical flows: photo selection/preview,
local draft/attachment persistence, upload/download, actual push and app navigation
motion. These are runtime acceptance consumers, not the scope ceiling. Test success,
denied/cancelled/unavailable/error and restart/background behavior. Compiler or
API-double evidence alone never closes native/app conformance. Secure storage and
sandbox IAP implementation belongs to foundations (154).

App-file ownership before edits: media owns new Domain/MediaAttachments.lean,
App.lp composer/media UI helpers, AppState media fields and media effect branches,
and an appended media-only app.css section. Transport owns new
Domain/AttachmentTransfer.lean; App.lp transfer insertion needs handshake with
media. Foundations owns credential/settings UI sections only. ChatState.lean and
its existing invariant proofs will remain untouched by media: attachment state is
separate AppState state. Existing package additions retain their narrow evidence and remain part of the
restored full parity scope; they are not presented as real-app acceptance.

Proposed initial payload shared with transport: name/mime/base64 (decoded bytes
<=8MiB), local preview URI plus durable local id internal to media. Private FS
operations reject traversal, symlinks, oversize/corrupt files. No remote attachment
success until backend advertises the versioned capability. Physical camera and
push-service credentials/provisioning may remain external verification blockers;
picker/FS and native app interaction must still execute where available.

## Reference baseline and behavioral acceptance

Official references checked 2026-11-15: Capacitor v8 (new camera APIs since8.1.0)
https://capacitorjs.com/docs/apis; RN current native modules/components
https://reactnative.dev/docs/native-platform; NSH v0.5.1
https://nsh.dev/modules/. RN core does not ship the community media/BLE ecosystem.
Comparison requires individual methods and behavior, not a universal percentage.
Each row needs success, denied/restricted, malformed, cancellation, owner disposal,
background/foreground and unavailable-device fixtures where relevant.

Columns W/I/A/M/L/D mean web/iOS/Android/macOS/Linux/Windows. `G` is unfinished;
`E` means existing host subset, with no complete parity claim. No `G` is an OS
unsupported claim. Update rows only with bound source/build/runtime receipts.

| API behavior denominator | W | I | A | M | L | D |
| --- | --- | --- | --- | --- | --- | --- |
| Camera takePhoto/chooseFromGallery plus legacy getPhoto/pickImages: capture/pick, quality/metadata/orientation/cancellation; limited library/permissions | G | G | G | G | G | G |
| Microphone permission, record/pause/resume/stop, file format, interruptions, audio session cleanup | G | G | G | G | G | G |
| Audio load/play/pause/seek/rate/volume/end/error, disposal, focus/interruption/background policy | G | G | G | G | G | G |
| NSH Video: source, controls, fit, playback state/seek/duration/events, native view disposal | G | G | G | G | G | G |
| NSH WebView: navigation/history/reload, script/messages, origin restrictions, errors, disposal | G | G | G | G | G | G |
| NSH Canvas: paths/transforms/text/images/clipping, pixel readback, resize/input | G | G | G | G | G | G |
| RN Image/NSH Image: JPEG/PNG/GIF/WebP/AVIF/HEIF/APNG fixtures; SVG gradients/clips/arcs, masks/filters/text/external refs | E | E | E | E | E | E |
| Geolocation getCurrentPosition/watchPosition/clearWatch; accuracy/timeout/age, permission and background limits | G | G | G | G | G | G |
| Motion acceleration/rotation/orientation listeners; units/rate/permission/removal | G | G | G | G | G | G |
| Haptics impact/notification/vibrate/selection start/change/end and invalid styles | G | G | G | G | G | G |
| App state/pause/resume, launch URL/open URL/back/restored result and listener disposal | G | G | G | G | G | G |
| Local notifications schedule/cancel/pending/delivered/actions/channels/permissions and cold launch | G | G | G | G | G | G |
| Push register/unregister/token/error/received/action, entitlement and background delivery | G | G | G | G | G | G |
| Network getStatus/change; connection type vs internet reachability, listener removal | G | G | G | G | G | G |
| Device info/battery/language/identifier privacy and lifecycle | G | G | G | G | G | G |
| BLE permission/scan/stop/connect/disconnect/discovery/read/write/notify/MTU, adapter loss/background | G | G | G | G | G | G |

## Packaging handoff for parent

Apple camera/mic/location require explicit Info.plist usage descriptions; push
requires signed entitlements and APNs provisioning; background audio/location/BLE
require explicit background modes. Android needs declared permissions, runtime
permission/activity-result forwarding and lifecycle hooks. These must fail closed
when missing. Do not infer permission from a linked framework. Resource bundles,
Maven/Swift packages and generated cross-language schemas remain parent's scope.

## Verification and retained failures

Linked macos-vm reachable; existing SSH succeeds, Xcode 26.6 (17F113). No host
access used. Simulator interaction must use device tools. Disk has 103 GiB free;
task/TMPDIR root `/home/ubuntu/.cache/lakeport/tasks/media-device-20261115`.
No compile lock replaced or bypassed. Historical heap growth remains FAILED.
Last whole CLI is 23/24: MCP readiness timed out under compiler lock contention.
No production/all-green claim follows from this workstream.

## Bounded Harbor attachment implementation (in progress)

The initial app ceiling is **32,768 decoded bytes**, constrained by the existing
65,536-byte effect codec. Native reads on the app bridge are at most 24,576 bytes;
the internal FS primitive permits 65,536 bytes but is not directly exposed at that
size over LPDT. Transport owns the shared AttachmentsV1 contract and real service.
No effect limit or frozen ABI was raised. A large original image is rejected.
The camera control explicitly offers a **160px JPEG thumbnail**, so downscaling
is user-selected. Library selection preserves picker-returned bytes; current representation is requested
to avoid OS transcoding where possible. Original Photo-library asset identity is
not established without a device byte receipt.

Host-owned random handles are revoked with the owning plugin subscription.
Live data has a 16MiB per-owner quota. Persistence returns a new opaque UUID;
restoration creates a fresh live handle in the new session. Draft text and its
persistent attachment id are atomically written to the app-private attachment
root. No remote/app-supplied paths are accepted. One read per owner may be pending.
Full-size camera upload/chunked transport remains unfinished, not OS unsupported.

Current evidence is under
`/home/ubuntu/.cache/lakeport/tasks/media-device-20261115`:

- `store.log`: actual macOS filesystem bounded-byte equality, quota, cross-owner
  and revoked-owner rejection, persistence/new-store draft restore, idempotent
  release, traversal and symlink rejection. This is not app UI acceptance.
- `attachments-typecheck.log`: macOS and iOS simulator arm64 typechecks exited 0.
- `apple.log`: actual macOS path callback, device data, cancellation-before-setup,
  and AVAudioPlayer PCM decode; audible playback remains unverified.
- `web.log`: six API-double tests passed. No real browser capture claim.
- `android-build.log`: actual APK compilation/install succeeded; native probe on
  Android15 emulator ran real ConnectivityManager and emulated accelerometer,
  denied camera query/location admission and disposal cases. This probe is not
  the Harbor Chat media acceptance app.
- `lean.log`: compiled native Lean admission fixture passed at the earlier JSON
  import snapshot; later runtime-JSON app modules compiled in foundations'
  shared iOS build, which then failed App offside formatting. Those formatting
  issues were corrected by foundations and the actual app build is in progress.

Device reservations: media owns iPhone17e on macos-vm (`9DB68F25-E924-4093-8BEE-
B20493AA16A3`) and Android agent-api35; foundations owns iPhone17Pro. A real
27,741-byte PNG from app assets is seeded into17e Photos for actual picker testing.
A library fixture is not physical camera evidence. Camera hardware, real remote
push/APNs provisioning/service delivery and full background/restart app tests
remain open. No push credentials/configuration were found in chat sources.

General host permission/view/binary foundations remain coordinated with their
owner rather than duplicated in adapters. The full media/device behavior ledger
remains active; app flows provide concrete acceptance without replacing it. Current UI has selection, preview, save/restore draft, upload
capability check/upload/cancel. Download/import/byte comparison and lifecycle
capability reset are next after the shared build snapshot is stable. Existing
failed heap growth criterion and CLI MCP timeout are unchanged.

## Actual application checkpoint and remaining gates

Initial unified iOS app built in504.4s, executable SHA256
`68cdcbddae9af81521b090000f6c464ee543d271c04ba7e1966441fc19cb7e82`.
The immutable receipt/source snapshot is retained by foundations at
`evidence/native-package-foundations-20261115/initial-ios-app-receipt.json` and
`ios-source-snapshot.json`. The app installed and opened on iPhone17e/iOS26.5.
Device-tool interaction opened Photos, selected the seeded PNG, returned to the
compiled-Lean app, displayed image `attachment-27741.png`, and reached
**Photo ready. Save draft or upload.** This is actual picker/preview evidence;
the image was seeded from a real app asset, not captured by a physical camera.
The observation record here is reconstructed from the captured device-tool turn,
not a fabricated raw device log or an on-device byte-hash receipt.

Further iOS interaction stopped under the device policy: input returned
`main thread execution timed out`; the hint-directed screenshot/coordinate retry
returned `runner is still finishing a previous command`. The screenshot showed
the keyboard and only the first typed character. Save/restart/upload/download UI
acceptance therefore remains **INCOMPLETE**. No SSH driving or alternative session
was used. Own diagnostic records are at
`~/.agent-device/remote-diagnostics/t3-54543d0a86d31ec9470dab34/requests/`.

| Concrete acceptance | Evidence/status |
| --- | --- |
| Native library photo -> app preview | Passed on initial iOS artifact above |
| Native private FS exact bounded reads, quota/revoke/cross-owner/reopen | macOS `store.log` passed |
| Android native FS including separate OS process restoration | `android-store.log` PID13654 and `android-store-restart.log` PID13716 passed in probe UID; not Harbor UI |
| Actual compiled Lean media reducer productive/denied/oversize/cancel/stale/cleanup decisions | `reducer.log` passed; generated app C and native executable hashes in `reducer/artifact-sha256.txt` |
| Real backend upload/download byte identity and restart | Transport-owned service/native compiled client receipts; not device UI |
| Harbor save draft -> kill/relaunch -> restore photo/text | UI incomplete after runner failure |
| Harbor upload/download -> exact byte comparison -> keep locally | Source implemented; UI incomplete |
| Physical camera, denied camera permission, cancel picker, oversize photo UI | Not yet exercised; simulator camera cannot substitute for hardware evidence |
| Push permission/APNs callbacks -> notification tap -> app router | Native source implemented; actual delivery not verified |
| Preview animation in actual flow | Explicit opt-in CSS source implemented; visual timing not verified |

The latest combined iOS snapshot also built (foundations reports401.3s), including
push, download/import/byte comparison, capability reset, preview motion and account
changes. Receipt and source snapshot:
`evidence/native-package-foundations-20261115/latest-ios-app-receipt.json` and
`latest-ios-source-snapshot.json`. It has not been installed/interacted with here.
The corrected remote stage and TMPDIR are under `~/.cache/lakeport/tasks`.

Real Android native instrumentation caught and fixed an actual storage bug:
canonicalize the trusted Context files root before rejecting symlink children,
because Android's normal app-root alias is not a malicious attachment symlink.
All Java package sources pass `-Xlint:all -Werror`; API24 app packaging encountered
a separate transport Base64 API26 gate, which its owner is repairing without
raising minSdk or bypassing the checker. No successful latest Android APK/UI is
claimed yet. App-specific early Activity observer installation belongs to
foundations; it must precede first Activity resume.

Push has optional shared shell callbacks with no swizzling; app-owned routing
accepts only constrained `lakeport://g/...` or `lakeport://dm/...` paths, then the
existing compiled-Lean router validates route identities. Launch/tap callbacks are
retained until subscribed (maximum16), and disposed listeners stop receiving.
The queue test passed (`push-events.log`), and native plugin typecheck passed
(`push-typecheck.log`). Neither is remote push delivery. APNs provider/signing
configuration is not present; it was requested by project/profile name through
an asynchronous question, without asking for secrets in chat. The VM reports
x86_64/macOS26.7.2; its genuine remote-APNs simulator eligibility remains unverified.
Apple documents hardware prerequisites for simulator APNs in its
[Xcode release notes](https://developer.apple.com/documentation/xcode-release-notes/xcode-14-release-notes).
Simulator notification injection, if later used, must stay labeled plumbing only.

All prior heap-growth and whole-CLI MCP failures remain unchanged. No full-scope,
production-ready, universal or percentage-complete claim follows.

### Latest build/device handoff status

Foundations reports the combined Android APK now passed the full API24 gate after
the transport correction. Account testing owns emulator5554 next. Media closed
its own idle Device session `t3-6ab59cd86028a245491baad5` without shutdown to
release the device; it will not reopen until account handoff. Android photo/
draft/upload UI acceptance remains pending. Native Android storage tests ran in
distinct OS processes (PIDs13654/13716), restoring the same30001 bytes and text;
this is stronger than a new-store instance but still not Harbor UI acceptance.

Latest compiled iOS executable SHA256:
`963720e6445d5949321e4e961e745d9a1d4c62cff9219e6d10129303cb10bc59`.
Its remote stage is `/Users/russell/.cache/lakeport/tasks/ios-build-lakeport-chat-1098963123`.
It remains uninstalled/uninteracted with by media due the retained runner blocker.
Task `verification.json` now records both initial tested and latest compiled
artifacts separately. No parent worker/SSH forward or shared compile was stopped.

### Coordinated UIKit keyboard candidate

Foundations explicitly reserved the two ViewController keyboard geometry sections
for media. The native renderer bottom now anchors to UIKeyboardLayoutGuide, and
the CSS viewport uses the same docked-keyboard visible bounds. This is a candidate
fix for screenshot-observed composer occlusion, not a proved watchdog repair.
Geometry tests execute a verbatim extracted production helper bound by source
hash; hidden/unlaidout, portrait/landscape, nonoverlap and full-cover cases passed.
The full iOS SDK source with the changed controller typechecked for arm64/iOS17;
there is one pre-existing unused `fontPt` warning in the unchanged renderer.
No iOS interaction was resumed. Apple picker now explicitly requests `.current`
representation to avoid transcoding where possible; this is not a promise of
original Photo-library asset bytes. Installed SDK PHPicker.h documents that limit.

These source changes postdate the latest accepted app binary. Their distinct
receipt is `~/.cache/lakeport/tasks/media-device-20261115/verification-keyboard.json`.
The earlier receipt and copied generated-C/binary evidence remain intact. Removed
only obsolete owned APK class/dex/unsigned intermediates after preserving final
probe APK and its hash. No shared caches, toolchains, locks or peer sessions moved.

Foundations' real Android account test separately confirmed the dialog backdrop
covered the endpoint field; explicit backdrop z0/card z1 made the field hittable
and its text fill succeeded. This is evidence of an app-level overlay issue,
not evidence that the distinct iOS composer watchdog has been fixed.

Historical app integration gap (closed for the tested local Android flow below):
Upload previously stored an object while Send sent only text. The implemented
association now adds an old-client-compatible named plaintext URL through the
existing proved send/outbox after confirmed upload. Standalone object upload
still does not establish a delivered chat attachment message.

### Native-view disposal ownership reservation (before edits)

Russell/foundations explicitly assigned media the optional native-view disposal
hook and its concrete tests. Reserved narrow sections:

- `packages/lakeport-ios/Sources/LakeportIOS/Session/LakeportPluginRegistry.swift`:
  source-compatible register overload and mount lifetime token capturing factory.
- `packages/lakeport-ios/Sources/LakeportIOS/UI/LakeportIOSRenderer.swift`:
  native mount/update/replacement, true removal/reset/tearDown/deinit and terminal
  session notification; no layout-engine/view-protocol changes.
- `packages/lakeport-android/java/dev/lakeport/runtime/plugin/LakeportNativeViewFactory.java`:
  default no-op disposeView method.
- `packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java`:
  captured factory lifetime and actual removal/reset/session terminal paths.
- Authorized additional one-line Activity.onDestroy renderer tearDown before listener
  detachment; other Activity/context broker sections stay foundations-owned.
- `packages/lakeport-cli/web-runtime/dom-renderer.mjs`: optional dispose alias,
  captured cleanup, exactly-once removal/reset/type/factory replacement behavior.
- `packages/lakeport-cli/web-runtime/boot.mjs`: session/terminal cleanup and actual
  Wasm HMR activation native-instance cleanup, preserving ordinary CSS/layout moves.

Retain old Swift registration calls, Android factory implementers and web unmount
callbacks. Disposal is once per released native instance (including virtualized
instance destruction), never a mere detach/reparent or style/props update. A
rematerialized instance acquires its own lifetime. Abrupt OS process death is not
an executed cleanup callback guarantee. LP2 and Types.lean are unchanged.

### Granular denominator and reference correction

The source-backed per-platform matrix is now
`packages/lakeport-plugin-media-device/parity.json`. It records each operation
family and a status for all six targets; no row is considered fully conformant
from a source/typecheck/API-double result. Capacitor's current Camera page adds
new capture/gallery/video/editing APIs since8.1.0 while retaining deprecated
getPhoto/pickImages compatibility. Both are in scope. NSH reference pages currently
show different version labels (WebView0.5.1, Video0.5.0, Canvas0.4.0; index0.5.1);
these are recorded rather than asserting a pinned comparator binary.

Android Attach photo exposed a real false-negative resolver preflight. The fix
executes the OS intent and handles the actual exception, following the official
[Android package visibility guidance](https://developer.android.com/training/package-visibility/use-cases).
Fresh full app packaging first hit concurrent JSON proof errors; foundations owns
those syntactic repairs without resetting shared source or bypassing locks.

### Native video and disposal validation

The reserved disposal hooks are implemented. Swift mounts capture the creating
factory's update/dispose functions; Android has source-compatible default
`disposeView(View)` plus terminal `tearDown`; web captures `dispose` or legacy
`unmount`. Actual removal, factory replacement, terminal session disposal and
accepted Wasm HMR release native instances once. Mere layout reparent does not.
Actual NSView/FileHandle and Android renderer/FileInputStream tests passed;
the Android removal fixture explicitly mutates the mirror and is not a refinement
proof. Web disposal/HMR regressions passed31 tests. Desktop macOS renderer adoption
is still unfinished; a Swift registry test does not close that renderer gate.

New package-owned Apple `MediaViewHub` and `MediaVideoView` use an owner event
subscription and actual AVPlayer/AVPlayerView(Controller). The real macOS H264
fixture passed load/progress/end, pause/seek, mute/volume, malformed rate/path
rejection and cancellation cleanup with no late events. iOS arm64 typecheck
passed; rendered pixels, audible output and iOS playback remain unverified.
Receipts/logs are under `~/.cache/lakeport/tasks/media-device-20261115`.

Media reserves new package-owned Android `MediaViewHub.java`,
`MediaVideoView.java`, video instrumentation, and narrow registration/owner-hook
sections of its own `MediaDevicePlugin`/`AttachmentBridge` for the equivalent real
MediaPlayer path. No general Activity/context broker section is reserved here.
Native view properties are versioned by the negotiated media capability; opaque
attachment handles remain owner-bound and no raw filesystem path is admitted.

Transport released App source editing for isolated `Domain/AttachmentMessage`
and narrow send association wiring. Native consumer capture/build remains held
until transport explicitly releases it; no new app build will race that capture.

Transport has now released that capture hold. The compiled isolated
AttachmentMessage tests pass confirmed same-file association, safe filename,
attachment-only/text bodies and once-per-receipt rejection. Admission proofs cover
missing origin consent, stale endpoint and unknown upload outcome. The App send
wiring still needs a full app build and actual two-client receipt/download; no
message ACK follows from those helper tests. Existing proved outbox retry retains
the stored body/identity and does not call link preparation again.

The actual Android video instrumentation passed real H264 decoding into a window
TextureView, sampled decoded frame colors, load/progress/rendering/end,
pause/seek, malformed rate/path and missing asset rejection, cancellation and no
late events. It uses its own UID, not Harbor. Background audio/session policy,
PiP, full format/codec corpus and app navigation remain open.

Additional coordinated disposal reservation: narrow native-view factory mount,
removal/culling/session/deinit cleanup in
`packages/lakeport-desktop/macos/LakeportMacRenderer.swift`. Foundations was sent
the exact path/sections; layout, codec, transport and general context stay intact.

### Accepted Android consumer flow and current boundaries

The normal combined APK passed frontend/kernel compilation and the full API24
static gate (`problems:[]`); its SHA256 is
`bc93158ed498f6cd37489ef74c0985936e89b6823b3f9116ab9219fe9a57ba87`.
It was installed as a data-preserving update. Actual Harbor UI on emulator5554:

- Opened the OS image chooser, selected the real27741-byte seeded PNG, rendered
  the native preview and settled after private persistence. Pointer selection in
  DocumentsUI did not activate the item; native keyboard focus/Enter did.
- Saved `Media parity restart fixture` and the photo, relaunched the app process,
  then restored both. Opening/returning from the OS chooser also exercised the
  host Activity pause/resume path; this is not a background capture guarantee.
- Negotiated18789, uploaded, downloaded and displayed actual decoded-byte
  equality. The service independently verified the exact seeded SHA256
  `f50e34bcf51f6dc5a2ce67d7c9a34ed05d0755533c047e2dc682348cfc8d85b0`.
- After explicit local-test origin consent, sent an attachment-only named URL.
  Navigation had cleared the earlier draft caption; no caption delivery is
  asserted. An independent existing-LP1 client as Maya read the one stored MSG
  (compiler-internals, seq112, client/id `c-walter-1044`) and followed its observed
  URL to the identical bytes. This is a protocol client, not a second GUI device.
- Settings showed Live/Outbox clear. Actual empty-outbox Retry completed, then a
  causally subsequent read-only verifier found the entire MSG row unchanged and
  count1. This does not exercise duplicate wire SEND or expose an ACK frame.
- Real chooser Cancel rendered `Selection cancelled`; the actual OS camera
  Don't allow rendered `Camera permission denied`; selecting the real55900-byte
  app-icon PNG rendered the explicit32KiB limit failure. No silent resizing.
- Editing the origin removed stale attachment controls before Apply. A closed
  test port18790 produced a native network failure with no ready capability;
  restored18789 and confirmed Live before handing back the emulator.

Independent receipts are
`evidence/transport-pull-stream-20261115/android-app-object-receipt.json`,
`android-app-message-recipient-receipt.json` and
`android-app-message-after-confirmed-retry-receipt.json` in that directory.
Use their generated timestamps; earlier human timestamp transcriptions were
corrected. Verifiers made no message writes. The app is not debuggable;
`run-as` private filesystem inspection refused and was not bypassed.

App.press/ChatState native-C tests from this accepted frozen compilation also
passed actual enqueue/body/identity, repeated Send, retry preservation, endpoint
and reconnect invalidation, and rejected-send receipt retention. These are
executed-decision tests, distinct from OS tests and kernel admission proofs.

An agent-device recording captures opt-in preview motion. Its pixel-region frame
analysis is evidence of the exercised transition, not a frame-rate/timing or full
animation conformance claim. Native AppKit renderer lifetime tests now pass real
FileHandle cleanup on replacement/removal/session disposal, retained instances on
layout reparent/visibility, and no terminal remount. Explicit mirror fixtures and
no-dispatch session container do not establish LP2 refinement.

Narrow additional hardening stays within reserved renderer sections: callbacks
may synchronously tear down a renderer. Do not create/remount afterward; if a
factory tears down during creation, dispose its returned instance immediately.
Android/iOS guards added after the accepted APK; that artifact remains distinct.
Reentrant native tests/typechecks are in progress; no fresh artifact claim.

Full original parity remains open: large/full camera media, microphone recording,
complete video/audio-session behavior, WebView/Canvas, remaining formats/SVG,
background location/sensors/BLE, real remote notifications, and unimplemented
target backends stay explicit in the granular matrix. iOS interaction remains
stopped under the retained runner failure; APNs/provider configuration and real
hardware acceptance have not been replaced by simulator injection.

Next reserved package-only web section: the existing single
`native/web/media-device.mjs` gains the same Harbor selected-photo/opaque handle,
bounded read and private draft commands using real browser File/IndexedDB APIs.
Browser origin is the storage security principal (same-origin apps are not
isolated by URL path). Native camera capture is not promised by a file-input hint.
Use the existing compiled Lean app reducer; no JavaScript business-logic fallback.
Tests must distinguish real browser APIs from API doubles and full Wasm app flows.

### Browser consumer and exact Wasm blocker (2026-11-16)

Browser File/Blob/image/IndexedDB tests passed real27741-byte file selection,
bounded reads, cross-owner rejection, one pending read, persistence and a fresh
browser-process restore with identical bytes/hash, idempotent release, invalid
and oversized data rejection,64 live-handle limit, real Chromium quota-policy
failure/recovery, and revocation during native storage admission/picker work.
Origin-private storage is not per-path application isolation. OS dialog Cancel,
other engines, eviction and general storage durability remain separate gates.

The actual compiled Lean Wasm Harbor consumer exposed an adapter defect that the
API-only tests had missed: SDK subscriptions use `streams`; the adapter had only
`events`. Corrected the adapter's SDK table (retaining its old alias), rebuilt
normally with the same Wasm business artifact, and retained the failing run.
Actual app photo selection/read/private persist/preview, draft save, browser-
process restart/restore now pass. No JavaScript business-logic fallback is used.

Test-served synthetic document responses caused a genuine Chromium local-network
admission refusal for WS. A real loopback static HTTP fixture serving the exact
artifact fixed that test-origin provenance issue without disabling browser
security. Actual worker caps/bootstrap200, real WebSocket Live and attachment
negotiation then passed. Record the actual frontend origin/port separately from
the worker endpoint18789; neither is a deployment or remote-recipient result.

Upload still FAILED before any PUT. Exact Wasm SHA256
`b9fbf9ec79da4b635cea96cd0a9b4c7f9f09c871646084119b616f225a0f8112`
threw `RangeError: Maximum call stack size exceeded`; its client wrapper normalized
that exception to `LP2_E_RETIRED`. This alone is not an LP2 protocol defect or a
transport/backend failure. Heap length was32MiB; no heap-growth criterion passed.

Task-local wrapper instrumentation began before init/mount, captured ordered raw
input bytes/caps and full ABI results, and caught/rethrew the original native-call
exception before the normal lifecycle observer. Frozen18-function ABI has no
`last_error` export; none was invented. Original artifact/runtime remain intact.
Separate first-process and terminal-process traces, wrapper/harness hashes and
diffs are in `~/.cache/lakeport/tasks/media-device-20261115/core-lp2-trace`.

Parent replayed the original Wasm and wrapper offline: all81 calls matched status,
lifecycle and every public/held byte through terminal order80. That final request
was72 bytes with requested caps524288/262144; native dispatch never returned -7.
The exception stack repeats Wasm function2495 at0x18c9da. Parent owns source
diagnosis/codec handoff; media owns the live harness and will validate a separate
candidate. Original replay is
`~/.cache/lakeport/tasks/lp2-upload-investigation-20261116/original-replay.json`.
Web upload/download/message acceptance remains failed until that candidate passes;
native Android's accepted app flow is not downgraded or conflated with it.

While the causal Binary candidate is pending, package-owned typed
`src/LakeportMediaDevice/Video.lean` and browser video work may proceed in the
workspace. These are explicitly excluded from the existing frozen consumer
snapshot; the causal upload build changes only the validated Binary source.

#### Binary-only causal candidate (2026-11-16)

The one normal CLI build completed in57.3s with44 object-cache hits and1 miss.
Only frozen `LakeportTransport/Binary.lean` changed from the streams-fixed
original, to validated SHA256
`890920576664d737bd2ff43bfecc02f9bc9d841904592ff1acf20428820c5a81`.
Candidate Wasm is
`e47284ce5097953d615536f064964fe4d09dfe469c4b1c1564096abeca31ffe6`;
factory `2cb718047f153b8439aa13bafe8a954d6e6de1eb9fb1c98894745146806de8ab`
and all original dist/runtime files are byte-identical. No caps, flags, LP2 or
newer media/scoped-transport changes entered this artifact. Both original dist
and Binary-only dist are preserved under the existing task's `web-consumer`.

**The candidate still fails actual browser Upload before any PUT.** The real
HTTP fixture origin was `http://127.0.0.1:39171`; bootstrap/capability responses
were200 and WebSocket connected. Selection, preview, private draft persistence
and process restart/restore completed before the failure. The terminal fault
remained `Trap/dispatch: Maximum call stack size exceeded`, heap33554432bytes.
Parent replay matched the old81-call trace and mapped the new repeated function
to core `WirePack.escSeg`, after Binary decoding. Parent owns that next narrow
core optimization and inverse decoding coverage; media holds consumer rebuilds.
Standalone codec Wasm success is not app upload success. See durable
`evidence/media-browser-causal-20261116` and parent doc155. No new recipient,
download or message-delivery claim follows from this failed candidate.

#### Browser video decoder and disposal fixture (separate workspace sources)

Package-owned `Video.lean` now supplies typed capabilities, source/props admission,
JSON encoding and event decoding over the existing native-view/plugin surfaces.
Its rejection theorems kernel-check and a compiled native decision/codec test
passes. This contract does not prove native authorization, URL parsing, decoder
correctness or presentation. It is excluded from both causal upload artifacts.

The new modular `native/web/video-view.mjs` implements an actual HTML video view
with the same owner stream, milliseconds/permille properties and default pause.
Real Chromium158 plus the canonical DOM renderer decoded the existing160x90 H264
fixture and sampled colored frame pixels. Load/progress/renderingStart/end,
pause/seek to actual200ms, mute/volume/rate/fit/controls, invalid properties and
actual404 source failure passed. Layout reparent retained the exact video
element. Real owner revoke, renderer code-generation release/remount and actual
node removal cleared source/decoder/timer/listeners and suppressed later events;
repeat cleanup remained harmless. This is a renderer fixture with explicit
operations, not a compiled-LP2 Harbor video or audible-output claim. Browser
background playback, PiP, full codecs and app-owned video UX remain gaps.

Initial seek fixture runs failed because the fixture HTTP response omitted
length/range support and the reported seek position stayed0. The corrected real
HTTP fixture supplies actual206 byte ranges; the test requires actual200ms and
does not accept a seeked event alone. Failed logs remain in the owned task.
Final receipt: `browser-video-final/receipt.json`; compiled contract log:
`video-contract/runtime3.log`, under the existing media task. These current
workspace sources are not overlaid into the frozen causal upload consumer.

#### Binary plus WirePack candidate: third preserved app failure

The next normal CLI build passed in73.6s (44hits/1miss), with only released
Binary `89092057…` and Types `c9456a32…` differing from the streams-fixed original.
Wasm is `5db975c8696d2840040a0cc15a7bd0a7fabe61c32e5a5a83938ab65a5d00016b`;
factory, original wrapper and all original dist/runtime files remain identical.
Both previous artifacts and `dist-binary-wirepack` are retained.

Actual browser origin `http://127.0.0.1:37571` again selected/saved/restored the
photo and connected to the real worker, but Upload **still trapped before PUT**.
The fault is Maximum call stack size exceeded with unchanged33554432byte heap.
Parent exact81-call replay reproduces it in a third function, mapped to
`Wire2/Pack.lean`'s recursive byte-to-word packing. This code belongs to the
builtin closure, outside the app45-module graph and the earlier SDK source
fingerprint. Parent owns the proved optimization and a separately auditable
closure/archive release route. Media will not represent a closure change as a
source-only overlay or rebuild before that handoff. Durable failure/build/source
receipts are in `evidence/media-browser-causal-20261116/wirepack-*`.

Media reserves narrow `native/android/AttachmentPicker.java` restoration and
late-permission admission guards, plus isolated Android probe tests. Actual
one-time camera permission expiry killed Harbor during OS capture; a restored
fragment with lost callback/mode wrongly launched the library chooser. This
is an observed adapter defect, not a camera success or device-tool blocker.
No App, host context, renderer, manifest or core Wire2 edits are needed for this
repair; it is excluded from all frozen causal web consumers.

#### Pack closure candidate: replay and real browser flow passed

The next artifact explicitly adds the parent-released CLI Toolchain/Build route
and versioned builtin closure to the existing Binary+Types fixes. It does not
claim a source-only delta: CLI SHA `cc4e9307…`, closure SHA `a04f86f5…`, Pack source
`0b458ded…`, all5 link libraries, original Stage3b archive and release manifest are
recorded in `pack-source-capture.json`. Independent archive parsing verified178
members in identical order with only `LakeportWeb.Wire2.Pack.o` changed. Original
Stage3b remains untouched. The normal CLI build passed46.5s with45hits/0misses.

Wasm is `f877a900e8512e8152cc9d4637f30f3406dc37fccabf434c984d87bb9d7863b1`;
factory remains `2cb718047f153b8439aa13bafe8a954d6e6de1eb9fb1c98894745146806de8ab`
and wrapper/runtime bytes remain unchanged. Parent's exact old81-call replay now
matches the first80 calls and installs the final Upload frame successfully,
without a trap. This gate is distinct from network execution.

The actual compiled-Wasm Harbor browser harness **passed** on Chromium158.0.8127.18
at real HTTP origin `http://127.0.0.1:34809`. It selected/read/previewed the27741byte
PNG, saved the private draft, closed/restarted the browser process and restored
the same text/photo. Actual host/server negotiation, PUT201 and GET200 succeeded
for `bc806b9b-1425-465b-ba76-92482ab02eaa`; the app displayed exact downloaded byte
identity. The file SHA256 is
`f50e34bcf51f6dc5a2ce67d7c9a34ed05d0755533c047e2dc682348cfc8d85b0`.
Actual Send queued the named plaintext link through compiled App/outbox. The
test also passed real oversized-file rejection, app cancellation of the pending
picker, explicit unfinished browser camera error and opt-in animation style
configuration. The session ended with no terminal fault and no page errors.
The7 refused dispatches remain in the receipt; they are not erased or described
as universal protocol success. Independent second-client persistence/download
verification is requested separately; enqueue is not message ACK or delivery.

All3 failed artifacts remain preserved alongside `dist-pack-candidate`. Durable
source/build/browser receipts: `evidence/media-browser-causal-20261116/pack-*`.
No remote deployment, OS file-dialog Cancel, general browser-engine, physical
capture, heap-growth or full-parity gate is closed by this flow. Newer video and
Android picker restoration sources remain excluded from this causal artifact.

#### Actual Android camera thumbnail and lifecycle repair (separate artifact)

The unchanged accepted Android APK `bc93158e…` opened the actual OS camera from
Harbor's explicit160px-thumbnail action. With a While-using-the-app grant it
returned `camera-thumbnail-160px.jpg`, rendered the emulator checkerboard feed in
the native app and reached Photo ready after the real read/private-persist flow.
Save draft, process relaunch and Restore then showed Saved photo restored with
the same thumbnail. This is actual emulated-camera/OS intent execution, not a
physical sensor or full-resolution capture claim. Service byte comparison is
tracked separately from this initial capture/restore observation.

The earlier Only-this-time attempt expired after60s in the external OS camera:
the retained ActivityManager log explicitly shows permission expiry, process kill,
restart and the erroneous library launch. The repair now rejects restored
callback-less fragments even when Android supplies null saved state, stores the
selection mode in Fragment arguments, cancels once on Activity destruction and
ignores late permission/result callbacks after cancellation. Package source
`AttachmentPicker.java` SHA is
`1ac3121cd69ac2a4d6b1b4d8f9dbebb77eb8ff62a3ba1aee2fc29720116dbf13`.
All current coreSDK+media Java sources compile with strict `-Xlint:all -Werror`.

A real Android Activity/Fragment probe reproduced the old failure and passed the
fixed source, including actual Activity.recreate and late callback guards. That
negative probe deliberately blocks external intent launch and does not fabricate
capture success. Its first unguarded assertion crashed only the probe process;
the harness was corrected to record assertions on the instrumentation thread.
The original crash and final old-FAIL/new-PASS logs are preserved under
`evidence/media-camera-lifecycle-20261116`. The public Harbor APK predates the
repair; foundations is asked to coordinate one new combined artifact before an
app-level process-death repair claim. No camera restoration fix is inferred from
the successful short capture on the older APK.

The old accepted app's restored thumbnail also uploaded/downloaded through the
actual local worker with the app's exact-byte indicator. Independent GET observed
JPEG2505bytes,120x160, SHA256
`3d29d05dbbfe474ab318b22e94424ebf919cb8a648e76b823a107786136e0ff6`,
durable ID `25e2bc70-ac03-489f-ad45-72e0820a6018`. ID correlation is by the next
worker PUT order plus successful Upload UI, not a nonexistent UI ID display.
No camera message was sent. See `transport-camera-app-20261116/verification.json`.

Foundations then built one new normal combined Android APK, SHA256
`f3d302db49d3ad444e8651fb35cf31663e6e82ca61345cd7e85cbb88d6c6e2ea`,
with the full API24 gate passed. The separate source capture binds picker1ac3121c;
the generic package receipt alone does not provide per-Java hashes. The joined
build verification records frozen source stability and compilation.

**Actual rebuilt-app regression passed.** Android granted Only-this-time at
01:32:43.924, expired it at01:33:45.554 and killed process30080 at01:33:45.686 while
the external OS camera was open. Camera completion restarted Harbor as31109 at
01:36:10.598. The app showed initial media state with no false ready result, and
no library/OPEN_DOCUMENT launch occurred. The old saved JPEG then restored after
both APK upgrade and process death, with its preview observed. Normal Camera Back
returned Selection cancelled; normal Camera Done returned Photo ready after real
read/persist. These event times come from retained machine logs, not transcription
of tool completion times. The interrupted capture is discarded, not resumed.

The fixture camera permission was restored to denied via the bound device tool,
then Harbor relaunched. Only this thread's idle5554 session was closed with
shutdown:false and handed back. No credentials or chat messages were modified in
this camera test. Final evidence:
`evidence/media-camera-lifecycle-20261116/fixed-app-verification.json`.
Physical camera fidelity, original full-size capture and broader lifecycle
restoration remain open; persistent orphan collection remains unfinished.

The independent browser recipient check also passed:
`evidence/transport-browser-app-20261116/verification.json` records Maya's LP1v2
read of exactly one general MSG, seq113/client_msg_id `c-walter-1052`, with body
`Compiled Wasm media draft fixture\nwalter.png: http://127.0.0.1:18789/api/attachments/v1/bc806b9b-1425-465b-ba76-92482ab02eaa`.
Following that observed URL returned the exact27741byte PNG/hash. Read-only D1
auditing found no reused-ID/conflicting-body collision. This closes this local
second-protocol-client persistence/download gate, not personal sender ACK, second
GUI or remote-origin delivery.

#### Recording/playback workstream reservation (2026-11-16)

Next implementation owns package `Audio.lean`, modular native recording/playback
helpers, and a separate Harbor local voice-note reducer/card. Proposed app press
IDs120–132 and a `voice` state field are reserved here, subject to the explicit
App-file handshake with foundations. Existing credential/settings sections80–89
and photo/transport contracts remain independent. No shared host/core/CLI edits
are reserved or needed. Android uses the stabilized Activity permission broker;
all native resources bind to actual audio-owner subscription disposal.

The first concrete consumer records an explicit short mono AAC/M4A voice note,
at most32768bytes/8000ms after native validation, with pause/resume/stop/cancel,
owned playback and private save/restore. Foreground loss cancels incomplete
capture and pauses playback; no background-recording/service capability is
advertised. This does not expand the image-only attachment service or32KiB wire
contract. Audio upload/message delivery needs separate versioned frontend/server
admission and is not part of this local-note gate. Emulator encoded samples are
not evidence of a physical microphone signal or audible output. Denied, early
stop, missing hardware, native encoder errors and process restart remain explicit
acceptance gates; no recordings will be synthesized to close them.

The package's existing `lakefile.toml` androidJava declaration will append only
the owned `MediaAudio.java` helper, and its root Lean module imports the owned
`Audio.lean` contract. No general manifest/parser/schema changes are needed.
Android's official MediaRecorder guide explicitly calls for real-device recording
tests; any emulator-produced encoded file is not a physical microphone gate.

Audio APK4fbb50a2 normal build passed bothABIs/API24; real Harbor UI microphone
denial and system-picker cancellation passed. Actual DocumentsUI disabled the
5513byte AAC/M4A playback fixture under the exact audio/mp4 Intent filter (it
labels that file MP3 audio). Reserving a narrow MediaAudio.java picker filter
repair to offer audio candidates, retaining actual container/AAC/size/duration
validation before admission. This is an observed import failure, not an accepted
app playback gate; original APK/logs remain distinct from the next candidate.

**Scoped Android local voice-note app acceptance (2026-11-16).** The next normal
APK8d977001 (bothABIs/fullAPI24) differs from4fbb50a2 only by the audio picker
filter/comment. Real Harbor UI imported the generated5513byte/1464ms AAC fixture,
played to native ended, saved privately and restored after process restart.
MP3 and12sM4A selection rejected visibly without replacing the selected note.
The generated tone is exclusively a playback fixture, never microphone evidence.

Actual OS MediaRecorder MIC recording through the first app also completed:
23497bytes/7424ms auto-stop,16590bytes/5184ms manual stop; pause, discard and
foreground-loss cancellation were observed. Saved23450bytes/7424ms restored after
APK upgrade and new process. The updated app's pause/resume recording completed
23662bytes/7543ms; playing that note then Home/return reported playback paused at
1447ms. These are emulator encoded-file/control observations. Physical microphone
signal quality and audible output remain OPEN per Android's real-device guidance.
No silent/generated recording fallback or audio upload/backend change exists.

An attempted private byte inspection was refused because the public APK is not
debuggable. No privileged workaround was used and no Harbor file hash/exact-byte
claim is made from its displayed metadata. The separate actual-native ownUID probe
proves exact generated fixture bytes across different processes. Lean Audio and
VoiceNote reducers compiled with nativeC execution of negotiation/admission,
pending/late/cancel/denied and descriptor decisions; OS effects remain trusted.

`evidence/media-audio-20261116/android-app-verification.json` binds app/build/source
hashes and122 retained logs/screenshots/fixtures, including the initial MIME import
failure and tool diagnostics. One Stop lookup occurred after auto-stop and did not
execute; later separate manual Stop passed. A search fill needed the exact emitted
snapshot pin and its advised retry succeeded. Only our idle5554 session was closed
shutdown:false; microphone permission restored denied; saved playback fixture
restored. No credentials or chat messages changed. Apple new local-note backend,
physical capture/audible output, all formats and background recording remain gaps;
this is not full media parity or a universal audio claim. Existing heap-growth,
whole-CLI23/24 and MCP readiness failures are unchanged.

Apple audio reservation: own new native/apple/MediaAudio.swift, narrow owned
AttachmentBridge internal storage accessor, MediaDevicePlugin audio.* dispatch
and audio.owner.v1 routing, package iosSwift/macosSwift append. No shared host,
contexts/schema/CLI or App changes. Implement AVAudioRecorder/AVAudioPlayer,
foreground/interruption cleanup, private save/restore and real system file pick.
Native macOS fixture and both AppleSDK typechecks are separate from iOS app UI,
which remains stopped after the documented watchdog recovery failure. VM/Xcode
availability rechecked successfully; no Linux/missingXcode blocker is claimed.

Apple local-note implementation is now modular `native/apple/MediaAudio.swift`
(class `LocalVoiceAudio`, preserving the legacy private delegate of a different
name). Package Apple source lists append this file; dispatch and private-store
access are owned package edits only. AVAudioRecorder/AVAudioPlayer, asynchronous
real track validation, active-host/permission admission, scope cancellation,
foreground/interruption policy and private persistence are implemented. File
picker uses UIKit's copy picker or AppKit's panel plus coordinated bounded reads.
An empty/missing microphone usage description rejects before an OS request.

Actual native macOS5513byteAAC decode/private save + exact-byte restore in two
processes passed. MP3/overduration/oversize/malformed/foreign/boolean/range/config
and revoked-owner guards execute. iOS and macOS full current SDK plus actual
plugin sources typecheck passed (warnings retained). Native fixture foreground
predicate and isolated actual storage are explicit harness bindings, not an app
foreground/OS-picker proof. The iOS app UI remains stopped under prior recovery
restriction. Existing Apple app artifacts do not contain this new module.

The VM is a concrete audio-hardware blocker: system_profiler lists no devices;
CoreAudio queries return successful status with default input0 and output0
(unknown). Actual AVAudioPlayer preparation refused. New macOS playback capability
is false in that condition, direct play rejects unavailable and emits no false
playing event. No Apple microphone/playback/audibility success is claimed. The
native test branches on that real CoreAudio result and prints BLOCKED playback;
its other PASS results do not close playback. VM resources were not changed.

Preserved initial Apple failures identified a legacy class-name collision,
unloaded synchronous AVAsset tracks, and AVFoundation-11828/OSStatus-12847 for
extensionless opaque files. Current code loads tracks asynchronously and creates
an internal temporary m4a hardlink for inspection, forbids external media
references and removes the alias after success/error. No raw path crosses the
plugin boundary, no wire/cap/LP2/CLI/context changes were made. Evidence starts at
`evidence/media-audio-20261116/apple/verification.json`; final source/usage-guard
rerun is recorded separately. macOS microphone Info.plist usage-description
packaging remains a concrete requirement for foundations before a Mac consumer
recording build; its absence rejects honestly rather than asking the OS.

Foundations subsequently added only
`macos.infoPlist.NSMicrophoneUsageDescription` to `native/inputs.json`, exact value
`Record a short voice note for your Harbor Chat draft.` The prior packaging
requirement is now configured for a future consumer build; this postdates Android
8d977 capture and does not rewrite its receipts. No background modes, Mac consumer
build, hardware/device resource changes or Apple UI acceptance followed from it.

Final Apple empty-description guard/source SHA
`ded1de461b79a231a99d9021a556a4ea8587b063c8652b74f26fc67fc113cd85`
passed both full SDK typechecks and native decode/privateFS/negative reruns,
processes30580/30583. `apple/v2/verification.json` is the current receipt; prior
verification remains preserved. All56 captured production Swift source hashes
still match the workspace. No active native compile or source capture is held.

Subsequent transport publication (2026-11-16) changes the current workspace's
`Session/NativeWebSockets.swift` to SHA256
`b208087597c3578fd57d9037384b3a940ce81953c3c76dfe8fd950abe084b8ad`.
The completed audio SDK snapshot retains
`a46c87e93f39f4ad4314f0a7aa5a38477a24f96f074de57679c9dcf728d35d8f`;
both hashes were independently checked. The preceding56-source match statement
describes the completed capture time, not the workspace after this publication.
No accepted audio source, artifact or receipt is relabeled with the new socket
source. Future combined Apple captures must identify that additional delta.

`transport-websocket-integrity-20261116/verification-apple-web.json` records39
actual macOS URLSession cases plus slot/TLS fixtures and an iOS17 SDK check,
without iOS UI acceptance. Its configured30s ping/10s timeout is distinct from
the shorter injected heartbeat test; default-duration execution remains pending
in that receipt. The web helper `legacy-websockets.mjs` publication is separate
from boot integration: no new boot consumer capture until foundations explicitly
stages the helper and rebuilds/releases the CLI. Current audio/plugin contracts,
worker and audio-upload admission remain unchanged. No media capture hold is
active, so transport's isolated socket work can proceed.

Web hold subsequently released (2026-11-16): foundations CLI625bec67 stages the
helper; current helperfa17ff55, bootd7735e2b, lpst0d35a932 and unchanged canonical
wire2 mirror5358fe20 were independently checked against
`evidence/transport-websocket-integrity-20261116/verification-web-integration.json`.
This satisfies the preceding stager prerequisite for a future coordinated
consumer capture; none was started by media in this handoff. The owner receipt
records43 Chromium TCP cases through the actual JS effect codec, including BOM
and budgets, plus38 host tests. It does not provide a new compiled-Lean app gate.
Web limits are64000UTF8 text bytes/48000 decoded binary bytes before the existing
64000-byte encoder cap, distinct from native65000/48750. The earliercb858 standalone
helper receipt remains historical. Accepted audio artifacts/SDK snapshots retain
their original sources; audio upload, plugin contracts and worker are unchanged.
Transport reports no active capture/compile and next Windows work task-local.

Transport's subsequent native send publication (2026-11-16) pins Apple
`NativeWebSockets.swift` to0c2426fb and Android `session/HostEffects.java`
toa543e888. Media independently checked those workspace source hashes; the
reported native send/framing/TLS/deadline/disposal tests and API24 gate belong to
transport, not new media app acceptance. No media consumer capture/hold is active.
The frozen audio SDKs retain their original socket implementations, including
Applea46c87e9; future combined builds must identify the additional native socket
delta. No audio/plugin/App contract or accepted receipt is changed by this
handoff. Linux writer sanitizer verification remains pending per its owner.

Transport returned emulator5554 after its actual Android consumer flow; only its
own app/device session was closed, shutdown:false. No media session was opened
during that handoff. Current installed consumer is0e928672 (exact APK hash and
normal build/API24/signer provenance in
`evidence/transport-android-ws-app-20261116/verification.json`), copied from the
accepted8d977 App/media/plugin snapshot with the additional native SDK socket
delta. Historical audio8d977 artifacts and receipts remain distinct.

The transport receipt records Live/drop/reconnect/closed-endpoint recovery,
background/foreground with the same PID, and a new PID after explicit relaunch
recovering saved18789/Live/Outbox clear. After both update and restart, Restore
saved voice note again showed5513bytes/1464ms; microphone permission remained
denied. This adds metadata/data-continuity evidence, not new playback, recording,
private-file byte identity or owner-disposal callback acceptance. No audio
play/record/save/delete, data clear/uninstall or new message/object action was
performed. Existing reverse18789/worker were retained; no media build or capture
hold follows from this handback.

#### Remote-push account/provisioning coordination (2026-11-16)

Russell authorized setting up Apple/Android projects and asked that the dot-worker
agents be consulted for available authentication. The dot-worker owner agent was
contacted for nonsecret Apple team/App ID/profile and Firebase/Google project
metadata and the supported authenticated route. Do not infer account authority
from unrelated credentials, copy tokens into chat, bypass the protected worker or
access bare metal. Credentials, if needed, use the secure request tool/reference.
Harbor's existing bundle/application identity is dev.lakeport.harborchat on both
platforms; no project/team/profile name is yet verified or selected. This is
provisioning discovery, not remote-push delivery acceptance. Existing denied,
Apple UI stopped and unsigned/APNs gates remain until actual evidence changes.

Dot-worker discovery supplied verified Apple teamFGXHYHH9MC (RUSSELL EDWARD
BLOXWICH), dedicated macOS signing keychain with Apple Development5LTUX3MNF3 and
other identities. The earlier zero-identities observation was only the default
keychain search, not proof that the dedicated keychain lacked identities. Harbor
has no profile yet; the existing ASC API credential is Gratin-app-scoped and must
not be broadened/reused for Harbor provisioning. No existing FCM project was
identified by that discovery. Agent-vault Apple/Google browser authentication is
available through admitted Sherman tasks; direct T3 link/sandbox bypass is excluded.

At18:19Z the Codex quota/policy renewal gate still waits for19:38Z. A direct
same-origin GET to the protected local hub returned401; no authentication bypass
was attempted. The hub owner was asked to admit one durable, quota-gated Harbor
provisioning task, preserving the existing team/app identity, isolated Firebase
project, least-privilege FCM/APNs credentials and private0600 handoff. This request
is not yet task admission or resource-creation evidence. No paid upgrades,
production deployment, unrelated key rotation or device-delivery claim is implied.

One non-recurring follow-up is registered for2026-11-16T19:43:00Z, after the
reported19:38 quota reset and normal five-minute policy renewal. It must first
reconcile the existing owner admission/task, avoiding duplicate resources, then
use only the legitimate Sherman route. It creates no recurring retry or policy
exception. Firebase lakeport-harbor-chat-push and profile Harbor Chat iOS
Development Push are proposed targets, not asserted existing resources. Admission
and creation remain unconfirmed; current nonsecret status is preserved in task
push-provisioning/discovery-status-v2.json. No client/signing/secret/ABI file was
changed for this scheduling handoff.

The home-dash control owner then admitted exactly one durable Sherman task:
5147a706-4e97-42b5-9836-dc5ae9826a80, idempotency key
harbor-chat-remote-push-setup-20261116-v1, outbox
ec76ca84-8acc-46d8-917b-56617b1a293f. Reported state queued/version1/attempts0;
creation18:26:38.622Z. The hub/Sherman owns execution after legitimate policy/quota
renewal. Media will not admit another task, provision in parallel, directly
mutate the ledger or bypass Access. The existing single19:43Z follow-up was
updated to query that task through its control owner and coordinate private
handoff only. Artifacts remain0600 under0700 worker custody or keychain/vault;
only nonsecret readback metadata may return. Admission is not resource creation,
configuration readback, native token acquisition or actual remote-push evidence.

Bounded19:49Z canonical readback from the home-dash control owner establishes the
actual provisioning blocker after quota reset: task5147a706 remains queued,
version1/attempts0/evidence0; its original dispatch outbox remains pending/unowned.
Runtime verification is false, status unavailable/Worker verification required.
The installed policy receipt expired2026-11-12T05:11:45.339Z. Post-reset renewals
return pending with zero new model turns because a prior root-owned
`/var/lib/dot-runtime-policy-renewal/active.json` latch prevents collect from
reaching the native probe. Timer retries/quota reset alone do not reconcile it.
This supersedes the earlier expectation that quota reset would suffice.

Remote-push provisioning is externally blocked on the worker owner/operator's
safe probe-unit/cgroup and protected-state reconciliation or authorized clean
policy reacceptance. Media has not cleared the latch, bypassed verification,
accessed worker root/bare metal or admitted a replacement task. Hub/Sherman retain
single execution ownership. The owner reports zero provider mutations and no
private artifacts yet; no APNs/FCM setup or delivery gate is closed. No further
polling loops, schedules, credential requests or client/signing edits were started.
Nonsecret readback: task push-provisioning/readback-20261116T1949Z.json.
