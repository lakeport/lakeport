# Native package foundations

2026-11-15. Current scope: secure storage and IAP in real Harbor Chat flows,
plus only the native packaging/configuration those consumers require.
Android secure-store app acceptance passed (save/cancel/relaunch/resume/delete);
Apple positive flow and real sandbox IAP remain incomplete with explicit blockers.
See the final verification and acceptance sections below.

Implementation owner: package-foundations workstream, shared root.
Own CLI PluginConfig/parser/packagers and app-native account integration.
Media/device (151) and transport (152) retain adapter/runtime ownership.
No host runtime edits without narrow coordination. Frozen LP2 stays unchanged.

Useful in-flight foundation work retained: locked native input schema and staging,
Android Java classpath/resource inputs and Apple resources/configuration.
Broad dependency ecosystem rollout is deferred by Russell's correction. Existing source-only builds remain supported.
Required unsupported inputs fail closed. Native packages and build tools remain
trusted executable glue. Hash checks establish input identity, not SDK correctness.

Context proposal sent to transport: invocation owner+generation+ID, registered
idempotent cancellation cleanup on owning executor, stale completion rejection.
Binary handles need owner generation, bounded pull/read and explicit release.
These are proposals, not implemented host support.

Validation and residual gates will be appended with actual receipts. Existing
heap-growth criterion remains FAILED; prior whole CLI 23/24 with MCP timeout is
not an all-green baseline. No SDK execution claim follows from compilation.

## Russell scope correction — active acceptance

Prioritize real chat app secure storage and sandbox IAP, plus the minimum native
configuration needed for media/device/transport. Catalogue is reference only.
No broad package rollout, codegen/scaffolding or AI-first acceptance. Preserve
useful in-flight locked-input work without making package count a success metric.
Claiming chat credential/settings UI sections (AppState extension, settingsCard,
plugin response routing and reserved button IDs); media/device retains composer,
attachments, FS/draft persistence, push navigation and animation sections.
Secure entry must stay native: do not put credentials in Lean event/effect logs.
Store purchase state must reconcile verified platform transactions; unavailable,
user-cancelled and uncertain outcomes remain visible. App Store sandbox service
and signing prerequisites are distinct from local StoreKit testing.

## Implemented consumer and evidence (not final acceptance)

Harbor Chat now has app-owned native account adapters and Settings controls.
Native secure entry avoids exposing secrets to generic event/effect logs. Apple
uses Security Keychain; Android uses AndroidKeyStore AES-GCM and private sealed
records. Endpoint origins partition credentials. No plaintext web fallback.
The existing anonymous demo backend does not consume credentials: provider/auth
contract configuration was requested and remains an external input.

Android production storage executed under the actual installed chat UID on the
API35 emulator: randomized-value write/read, invalid identity/size rejection,
separate-process persistence, replacement and repeated deletion passed. See
`android-keystore-native.log`; no values printed. Settings UI acceptance remains
separate. Apple actual Keychain SSH probe failed -25308 (interaction disallowed),
retained in `keychain-native.log`. Apple adapter typechecking passed; this is not
Keychain app execution or IAP evidence.

App-owned StoreKit handling exists for configured products, verified purchase,
cancel/pending outcomes, explicit restore and current-entitlement reconciliation.
Production charges are not enabled; consumables reject before purchase. No store
products/provider are configured, no store transaction has executed, and no IAP
success/cancel/restore/restart gate is closed. Google Play Billing remains absent.
Do not substitute a mock entitlement or invented demo business model.

`Domain/AccountState.lean` is imported by App.lp; its actual status reducer has
productive saved, stale-response, pending-clearing and cancellation laws. The
first standalone check used an incomplete search path and failed; the unified
build subsequently checked the module successfully. Native behavior remains
trusted and separately tested.

The in-flight CLI work compiles and four project regression groups passed. It
supports verified **local** JAR/AAR inputs with explicit declared closure checks,
not automatic Maven resolution/POM inference. AAR manifests require a reviewed
complete application manifest. Full merging, Kotlin, SPM/framework packaging and
other broad foundation work are deferred by Russell's correction. iOS merges
nonempty prompt descriptions and locked assets before signing. Only the camera
usage description needed by the current media flow was added, using the exact
application-approved wording. No unrelated permission descriptions were inferred.

## Snapshot coordination

First unified iOS snapshot compiled the real account reducer and media/transport
modules, then moved to Mac native build. Its source manifest is preserved as
`ios-source-snapshot.json`; subsequent HTTP stale-response, push and media
transfer UI fixes belong to the next snapshot. The old packager staged this
running build under `/tmp/lakeport-ios-build-lakeport-chat`. Do not move a running
job or rewrite historical receipts. The next-build source now resolves VM home
and uses a unique `.cache/lakeport/tasks/ios-build-*` directory with local TMPDIR,
recorded as `remote_stage`; CLI rebuild verification is in progress.

## Actual first iOS app exercise and tool blocker

Initial compiled-Lean iOS app built successfully (504.4s), installed on iPhone17Pro
6457..., and opened through its device tool. Settings dispatched the real native
credential method; the HTTP endpoint was correctly rejected and the actual app
rendered `Use an HTTPS endpoint origin without a path`. Initial account controls
overflowed at phone width; corrected next-snapshot account-action rows to stack.

Entering a test HTTPS origin through agent-device then failed `main thread
execution timed out` (diagnostic mwibn775-9e1b9155). Followed its screenshot and
coordinate-interaction advice once; retry failed `runner is still finishing a
previous command` (mwibohax-ea53af43). Per device policy, stopped iOS interaction;
no SSH/UI workaround used. Positive iOS credential persistence/delete/cancel and
IAP UI are **incomplete**, not passes. This matches the independently observed
17e media runner limitation. Next Apple prompt code uses the mounted app-owned
AttachmentBridge presentationProvider rather than guessing an application scene.

Android builds exposed concurrent manifest/source capture and later App syntax
issues; retained failed build logs. No stale artifact is counted as Android
Settings/media success. Latest stable combined Android build is in progress.

The next combined Android APK compiled Lean and strict Java but correctly failed
its minSdk24 API gate: transport used java.util.Base64 APIs introduced at26.
This is retained in `chat-android-build-validated.log`; transport owner is fixing
actual compatibility without raising the app minimum or bypassing the checker.
The resulting failed-gate APK is not an accepted Android app artifact.

Latest combined iOS snapshot built successfully in401.3s, using the real compiled
Lean root and unique VM task directory. Exact executable SHA256:
963720e6445d5949321e4e961e745d9a1d4c62cff9219e6d10129303cb10bc59.
Receipt and source manifest are `latest-ios-app-receipt.json` and
`latest-ios-source-snapshot.json`. It includes push/media/transport/account source
changes, but was not installed or UI-tested after the runner blocker. Compilation
is not APNs, Keychain or store runtime acceptance.

Early Android presentation now has an app-owned `HarborApplication.onCreate`
initializer, installed through validated `androidApplicationClass` configuration.
It registers Activity observation before the first Activity; there is no guessed
resumed state and no shared host edit. Missing local compiled Application classes
and conflicting declarations reject. A new negative test caught a mixed CLI
build (updated tests with earlier parser snapshot); that failed run is retained
and a frozen-source rebuild is running. No manifest-validation pass is claimed
from the failed run.

The secure-store native probe is emulator evidence, not hardware-backed keystore
or biometric-authentication evidence. Credential provider/authentication and real
sandbox product IDs were requested; neither is configured in this workspace.
Apple sandbox transaction/restore/cancellation and Google Play Billing remain
external integration gates; native API presence/typechecking is not a purchase.

## Secure storage acceptance — real Android app flow

The actual compiled-Lean Harbor Chat Settings flow passed on API35 emulator5554:
native secure dialog, Cancel with no success, generated-value Save, Check after a
full app relaunch, Check after background/resume, Delete, and Check absent after
a second relaunch. Restore purchases honestly reported unavailable. Test input
was generated locally and piped into the native password field; no value entered
Lean payloads or logs. Fixture was deleted and the original endpoint restored.
This is secure-storage app integration, not authenticated login to the current
anonymous demo backend and not hardware-backed/biometric evidence.

Real testing found a **concrete Settings hit-test defect**: the endpoint was
visible but `hittable:false, covered`; touching it admitted the backdrop and
closed Settings. The app CSS now explicitly puts backdrop at0 and card at1.
The test variant recompiled only bundle.lpcss, preserving byte-identical DEX and
native libraries from the accepted API24-gated APK, realigning/re-signing with
the existing debug identity to retain data. Field then became hittable and the
single advised debug fill retry succeeded. Exact variant receipt and observed
UI snapshots are retained. This does not diagnose the separate iOS composer
watchdog. Final normal Android build including source CSS and picker intent fix
is running at the media owner's request; no duplicate package build.

The frozen CLI project tests now pass, including invalid Application-class names.
The mixed-build negative-test failure remains retained. The final app source
check passed70 modules with existing reachability warnings (6unused, 1proof-anchored,
11orphaned theorems). A tiny additional endpoint-scoped display guard is proved
and checked so a prior endpoint's status cannot badge the newly edited endpoint;
it postdates the UI-test artifact and is not silently attributed to it.

Final machine-readable status: `evidence/native-package-foundations-20261115/verification.json`.
All incomplete/failed Apple, IAP, authentication, physical-device, heap-growth and
whole-CLI gates remain explicit. Native code and platform/service behavior stay
trusted boundaries; the Lean status proofs do not establish them.

At media's explicit request, one next normal Android build was launched with its
real-intent picker fix, source overlay CSS and the checked account endpoint guard.
It failed before packaging in independently modified LakeportJson.Swar at371/409
(local `limU` rewrite proof). Retained `chat-android-build-picker-overlay.log`;
parent notified for source-owner stabilization. No sourcepack bypass, unchecked
Lean activation or simultaneous retry was used. The prior accepted artifact and
secure-storage UI observations remain distinct and valid for their exact inputs.

## Credential provider decision — Russell

Russell selected Cloudflare Access for Harbor Chat. This supersedes the earlier
unknown-provider note; the protected hostname/Access application and callback
registration are still missing from repository configuration. Asked for the
hostname; no service/API-token secrets requested in chat. Live authentication
remains disabled until actual configuration and end-to-end testing exist.

Current official Access docs support managed OAuth for native private-use callback
URIs and OAuth discovery on the protected app origin. Use a normal external
browser authorization flow with PKCE and keep resulting opaque user tokens in
Keychain/AndroidKeyStore; do not embed a shared service-token secret or expose
tokens to Lean state/logs. A stored test fixture is not a signed-in identity.
Backend ownership was coordinated with the existing backend workstream. Native
Access browser/token exchange is not claimed implemented by the generic secure
store demonstration. App-specific identity mapping also remains an application
contract, not an invented paid-feature or account model.

References checked2026-11-15:
- https://developers.cloudflare.com/cloudflare-one/access-controls/applications/http-apps/managed-oauth/
- https://developers.cloudflare.com/workers/configuration/cloudflare-access/
- https://developers.cloudflare.com/cloudflare-one/access-controls/applications/http-apps/authorization-cookie/validating-json/

Russell confirmed the Cloudflare Access application is **not created**. Keep live
sign-in disabled; no protected hostname or callback registration is invented.
No real Access authentication or deployment is claimed. The validated Android
native secure-store flow is retained independently of that future service setup.

## Native context hooks — implemented, scoped adoption pending

The coordinated native APIs are in [native-plugin-context.md](../native-plugin-context.md).
Swift and Java `LakeportOwnerScope` provide fresh native epochs, atomic cleanup
registration versus permanent revocation, and one terminal completion versus
cancellation. Cleanup executes outside the lock; native contexts dispatch to main.
Real concurrent JVM and macOS executions passed 1000 registration/revocation and
1000 completion/revocation races per platform, plus idempotence. Java additionally
checks that a throwing cleanup does not skip other callbacks.

`LakeportActivityContext` now receives observed resume/pause/destroy, activity
results, permission results and new intents from the generic Activity, preserving
superclass callbacks and the existing URL router. It never guesses a foreground
Activity from Context. Owner-bound requests have non-reused reserved identities,
bounded pending capacity, manifest permission checks and one local outcome.
An actual Android OS probe passed real result delivery, the already granted normal
INTERNET permission callback, new-intent forwarding, undeclared CAMERA refusal,
ActivityNotFound failure, revoked admission and duplicate-result rejection. This
is a separate probe UID; no camera prompt/grant or Harbor media success is inferred.
All core Android Java compiled strictly and its context DEX passed the API24 gate.

`LakeportApplicationContext` binds the explicitly mounted ViewController weakly
and forwards optional launch/open URL and foreground/background events from the
existing AppShell. Router and app-owned push callbacks remain intact. Custom scene
delegates have explicit forwarding methods; the legacy shell does not fabricate
scene callbacks. Native observers have bounded replay with epoch/sequence identity
and explicit overflow. Full iOS SDK + shell and the credential consumer typecheck;
Apple live lifecycle/presentation acceptance remains blocked by the stopped device
runner, not converted into a runtime pass.

The credential adapters now consume the core presentation contexts, removing their
dependency on the media presentation helper. This source update postdates the
accepted secure-storage UI artifact. The old app's persistence/deletion results
remain valid for its exact snapshot; the updated consumer requires a new app build.
There is no automatic owner lifetime for existing unscoped pluginInvoke calls.
Media and transport must bind scopes to real subscription/view disposal; transport
will negotiate a new scoped version, preserving its existing UUID stream semantics.

The additive `native-resource-v1.json` specifies opaque owner-scoped descriptors,
MIME, nullable stream length, bounded read/chunk/release/private-persistence payloads
without exposing paths or pointers. JSON shape is not runtime authorization or a
new advertised capability. One pending read, terminal error/end, stale rejection,
quotas and physical disposal require each actual native backend's enforcement.
Schema fixtures cover legitimate MIME and CR/LF/NUL rejection, identity and bounds.

Apple native input requirements now reject missing explicit usage keys/background
modes. Android verifies plugin permissions in the actual linked manifest, including
a complete reviewed manifest. The CLI project fixtures check satisfied/missing
Apple requirements and actual aapt2-linked permission presence/absence. No unrelated
prompt string, background mode or entitlement is added to Harbor Chat.

Exact sources, logs, limits and residual gates are recorded separately in
`evidence/native-package-foundations-20261115/context-verification.json`; earlier
accepted receipts and failed attempts are preserved. That context-only receipt
predates the combined build below. StoreKit sandbox purchase/restore/cancel, Apple
secure-store UI, live Access login and previous heap/whole-CLI failures remain open.

## Combined Android snapshot — build passed, current UI pending

After JSON's single owner confirmed repairs/frozen hashes and media/transport
released their capture holds, the normal combined APK build passed in 179.0s.
All 72 modules compiled, including App, AttachmentMessage, the stale/current HTTP
laws and repaired JSON. Both native ABIs and the full APK API24 gate passed.
The gate reports 1170 framework references, 28 guarded above-minimum references
admitted by its checks, and no problems. No SDK minimum was raised.

Exact APK SHA256:
`bc93158ed498f6cd37489ef74c0985936e89b6823b3f9116ab9219fe9a57ba87`.
The source snapshot, archive, package receipt and post-build integrity result are
bound by `evidence/native-package-foundations-20261115/combined-android-build-verification.json`.
All generated artifacts are under the task cache. The initial source-copy launch
stopped before compilation because a relative effects dependency was absent;
its failure is retained. Canonical links to the frozen workspace SDK resolved
that capture issue; source inputs and gates were preserved.

Media received the same signed artifact for its owned emulator session. Current
photo/draft/transfer UI and the updated account context smoke test are still
pending; compilation does not establish those behaviors. Earlier actual Android
secure-store UI results remain tied to their previous accepted artifact. No Apple
build or UI retry was started during this Android-only capture.

The media owner subsequently reported actual positive flows on this accepted
APK: DocumentsUI selected the 27741-byte PNG, Harbor rendered its native preview,
draft text/photo saved and restored after process relaunch, and the app uploaded
then downloaded through the local service with decoded-byte equality displayed.
These are the media owner's observations, not inferred from this build receipt.
Cancel/denial/oversize checks and the updated credential-context smoke check are
still pending at this handoff. Private filesystem inspection via `run-as` was
refused because the package is not debuggable; no bypass was attempted. A
service-side hash is being requested independently rather than claiming private
file inspection. Media's separate compiled App.press test and AppKit disposal
test are independent evidence, not Android UI results.

## Updated context consumer — actual Android account smoke passed

The installed public APK SHA was independently checked against the combined
artifact above. Its actual credential flow passed native dialog Cancel, random
fixture Save, process relaunch/Check stored, Delete, and a second process
relaunch/Check absent. This exercises the shared Activity context in the real
compiled-Lean app. The generated value entered only the native secure field via
stdin; it is absent from Lean payloads and evidence. The fixture was deleted.
Restore purchases rendered `Platform capability unavailable; no success reported`.
That is unavailable handling, not a sandbox purchase or restored entitlement.

The test namespace was `https://credential-context.invalid`; it was never applied
as a live backend. The original `http://127.0.0.1:18789` endpoint was restored and
Apply+Connect confirmed Live/Outbox clear. Only this thread's device session was
closed with shutdown false before handback; the camera denial state was preserved.
Three tool argument/ref errors were each recovered once per their hints; they
are recorded as tooling recoveries, not app failures or omitted successes.
Exact observations/hashes are in
`evidence/native-package-foundations-20261115/combined-android-account-ui-verification.json`.

The media owner also reported actual negative chooser Cancel, Camera Don't Allow
with permission-denied status, and 55900-byte PNG rejection at the 32KiB bound;
network-unavailable and endpoint-edit capability invalidation were observed before
restoring the service. Independent service hash and a second LP1 client receipt
corroborated the earlier attachment flow. These remain media/transport-owned
runtime evidence. Later scoped transport v2 and renderer disposal hardening are
outside this accepted APK; no new consumer artifact includes them yet.

## 2026-11-16 Android process-death guard snapshot

At media's request, one new normal combined Android build passed in 164.2s:
74 Lean modules, both native ABIs and the full API24 gate (1187 framework refs,
28 guarded higher-API references admitted, no problems). It uses the released
CLI `cc4e9307…` and includes picker source
`1ac3121cd69ac2a4d6b1b4d8f9dbebb77eb8ff62a3ba1aee2fc29720116dbf13`,
the callbackless restored-Fragment guard for the real one-time-permission/process
death case. Later renderer hardening and scoped v2 Android sources are included.
The full production package trees retain Video.lean and video-view.mjs; only
Android was built. No source or CLI changes were made for this build.

New APK SHA256:
`f3d302db49d3ad444e8651fb35cf31663e6e82ca61345cd7e85cbb88d6c6e2ea`.
The 104 captured app/plugin files and 121 separately retained SDK sources matched
their hashes through the build. Media owns installation and process-death testing
on 5554; this build does not establish that runtime acceptance or scoped-stream OS
behavior. Earlier `bc931…` artifact/UI receipts remain unchanged.

Evidence is `evidence/native-package-foundations-20261116/android-process-death-build-verification.json`
with the source capture and generic package receipt. The capture carries complete
Java hashes; the generic package receipt currently carries the Java count and
truncated command strings rather than individual Java hashes. Initial receipt
preparation incorrectly expected those hashes in the generic receipt; the final
verification explicitly binds the separate capture, manifest declaration, DEX
compile class, and APK instead. No build failure or unchecked source substitution
was hidden by that correction.

Media subsequently completed actual runtime acceptance on `f3d302…`: real Android
Only This Time permission expiry killed Harbor while the external camera was open;
finishing Camera restarted Harbor without an unintended library chooser or false
Photo Ready. The saved camera JPEG draft survived data-preserving APK upgrade and
process death and restored with visible preview. Normal camera Back cancelled;
normal Camera Done produced Photo Ready after actual read/persistence. Emulator
camera fidelity, orphan collection and general background coverage remain limited.

The media receipt is `evidence/media-camera-lifecycle-20261116/fixed-app-verification.json`.
Foundations verified its capture/APK hash binding and recorded the handoff in
`evidence/native-package-foundations-20261116/android-process-death-peer-acceptance.json`.
Media closed only its owned session without shutdown. Final state is fresh general
with backend not negotiated, stored local endpoint retained, camera permission
DENIED and the saved draft retained; no Live or new account-flow claim is made.
Foundations did not reopen or drive the device for this receipt verification.

## Windows STL dependency — narrow packager/runtime support

Transport's installed-MSVC probes passed, but the actual packager's MSVC-object /
GNU-link combination failed on `liblibcpmt.a`. The existing link contract had
deliberately supported only host code without MSVC STL. The new route compiles
host/plugin objects with dynamic MSVC runtime selection and links its import
libraries plus the existing GNU UCRT compatibility archives. Lean's runtime,
closure, Std, C plugin ABI and transport source remain unchanged. The host's old
malloc-backed operator compatibility definitions are gated off for this route.

The packager now audits the recursive import graph, copies required VC DLLs from
the versioned installed redistributable directory beside the app, and records
source hashes and link-library hashes. Unknown non-system dependencies and missing
VC files reject; no NODEFAULTLIB or global installation is used. DesktopPackager
verifies/copies the audited DLLs to the final distribution. Non-system count 3
and unresolved count 0 distinguish bundled dependencies from failed resolution.
The missing-C fallback no longer wraps the internally locking CLI in ancestor
flock, and new Windows app stages use unique task-cache directories.

Actual Clang/GNU native scoped HTTP/admission/expiry tests, a C-compiled Lean
524291-byte network consumer, and the normal CLI existing workspace-board with
frozen production transport passed. Loaded-module inspection showed app-local VC
DLLs and one shared UCRT. Missing-runtime and actual linked undeclared-DLL fixtures
rejected. Final normal CLI package/hash verification passed in 88.6s and its native
headless renderer produced a frame. The interactive SSH smoke opened an invisible
window with zero painted frames: that GUI gate remains FAILED and is retained.
Full interactive transport app flow and universal mixed-C++ ABI safety are not
claimed. Details and CRT ownership/deployment boundaries are in
`packages/lakeport-desktop/windows/runtime/LINK.md`, exact evidence in
`evidence/windows-package-runtime-20261116/verification.json`.

## Foreground voice-note consumer snapshot

One normal combined Android build captured the held current App/media audio
sources and complete frozen transport source-v2 mirror. It passed 78 modules,
both native ABIs and the full API24 gate in 167.2s. APK SHA256
`4fbb50a2e36a5fca03375280c280da73d701ef9758116ca3db62d688a46fa032`.
Source/SDK/CLI hashes matched through the build; the exact microphone usage string
is included, with no background mode/service change. Media owns actual Harbor
denial/record-result/M4A import/play/save/restart tests on its device session.
Emulator encoder or fixture playback does not establish physical microphone or
audible-output acceptance. `evidence/native-package-foundations-20261116/audio-android-build-verification.json`
binds this separate artifact; prior account/media APKs and receipts remain intact.

On `4fbb…`, media observed real microphone denial and picker cancellation pass,
but DocumentsUI disabled the valid M4A fixture under the exact audio/mp4 filter.
That import gate failed despite native fixture tests. At the owner's request,
one normal follow-up build used the identical frozen snapshot with only
MediaAudio.java `ed330655…`: the chooser hint changes to audio/*, while native
MP4/audio-only/single-AAC, 32KiB and 8s validation stays unchanged. All other
captured sources and SDK/CLI hashes matched. The build passed 78 modules, both
ABIs and API24 in 185.4s; APK SHA256
`8d977001aa4d986d97b1595b388779c0c6d78ddc7dcd5189123b4d89001b9fb8`.
Media received it for actual import/play/save/restart testing. Compilation does
not close that UI gate, OS recording, physical microphone or audible output.
`evidence/native-package-foundations-20261116/audio-picker-android-build-verification.json`
binds the one-file delta to its parent capture; previous evidence is unchanged.

Media subsequently completed actual `8d977…` M4A import (5513 bytes/1464ms),
native playback-ended, private save and process-relaunch restore. Non-AAC/MP3 and
12s M4A inputs rejected while retaining the selected note. The owner separately
records emulator OS recording descriptors/lifecycle on `4fbb…` and pause/resume
completion plus playback background-pause on `8d977…`; these do not establish
physical microphone signal or audible output. App private-byte inspection was
refused for the non-debuggable package, with no bypass or claimed Harbor hash.
The UI receipt has no 32KiB oversize-import case yet; native probe byte restoration
stays separate from app metadata observations.

Foundations checked the APK/source binding and all 122 evidence hashes from
`evidence/media-audio-20261116/android-app-verification.json`, recording the handoff
in `evidence/native-package-foundations-20261116/audio-peer-acceptance.json` without
device interaction. Media closed its owned session without shutdown, restored
microphone permission DENIED, and left the saved playback fixture restored. No
chat Send/account edits occurred. Media's next Apple audio helper/accessor/routing
and own manifest additions are reserved; foundations has no Apple job or source
capture active, and iOS UI remains stopped under the earlier tool policy.

## Modular WebSocket runtime staging

After transport published the stable `legacy-websockets.mjs` helper, foundations
appended exactly one entry to Build.runtimeFiles and rebuilt the CLI successfully
under the existing locks. Removing that entry reproduces the prior accepted Build
source hash. Boot, Toolchain, closure selection, frozen runtime byte copies, ABI
and caps were unchanged through the rebuild. CLI SHA256
`625bec6799d624e9d89f0986bcd288439381d095f4b60982b11fc4ea598566db`;
helper SHA256 `cb858eadd056cdf4edd2312da4ccda157a2428fd5dc7b64e6f7c553fda12dfd5`.
Transport received stager release before its narrow Boot wiring publication;
no consumer/browser success is inferred from this build. Exact verification is
`evidence/web-ws-stager-20261116/verification.json`.

## Desktop effect request span prerequisite

Agreed internal request length fields and a checked clone helper now preserve
LPDT string bytes through the Linux/Windows host queue copies. Only shared
lp2_wire_native.h/.c and the two queue-copy sections changed; no frozen wire,
Lean API, caps or WS adapter/dispatch edits were made. Focused Linux C/C++
ASan/UBSan and actual Windows native C/C++ checks passed independent embedded-NUL,
UTF-8/BOM and empty fixtures, all 18 decoder allocation-failure points, queue
allocation/growth/overflow and ownership/reset cases. The response encoder was
compared byte-identically against an archived accepted source and left untouched.

`evidence/native-effect-spans-20261116/verification.json` pins this prerequisite
release. The x64 struct is now 56 bytes; every native C/C++ user must rebuild
together. Old standalone/package receipts remain old-struct history. Transport
retains WS span/admission/dispatch and the reserved response-span follow-up;
end-to-end NUL send/receive and other char-pointer adapters remain open. Full
desktop consumer captures await that coordinated integration, not these focused
minimal-host queue fixtures alone.

## Windows buffered HTTP header staging

After transport published `native_http_buffered_win.h` (`6e6e9e4e…`),
foundations appended that single filename to the Windows script's explicit SDK
staging list. Removing the entry reproduces the prior script byte-for-byte.
`bash -n` passed, and the exact production copy loop staged all declared files,
including a hash-identical header. The script is consumed from disk; no CLI
rebuild was needed. `evidence/windows-http-header-stager-20261116/verification.json`
records the source and staging checks. Fresh native consumers remain transport's
next gate because the HTTP event layout changed; this staging check establishes
no compile, link or runtime acceptance.

Transport subsequently rebuilt both native consumers through the normal CLI:
Linux Harbor and Windows Workspace Board passed with no recorded shared-input
changes. Foundations checked both executable hashes/sizes against their package
receipts and confirmed the Windows capture includes the released staging script
`3a3a2902…`. The Windows executable is 7,091,712 bytes. Read-only verification is
`evidence/windows-http-header-stager-20261116/consumer-acceptance.json`; no duplicate
build was run. These receipts close the fresh-consumer build gate for the new
internal HTTP event layout. GTK networking acceptance remains separate, and full
parity, heap, push backpressure and Windows interactive GUI remain open.

The later HTTP span closure also records actual GTK Harbor behavior on that exact
Linux binary: empty private KV, typed endpoint and Apply to Live, a closed endpoint
to Offline, recovery to Live, then a different-process restart restoring Live and
an empty outbox. Foundations verified the GTK receipt's artifact hashes and binary
binding in `evidence/windows-http-header-stager-20261116/gtk-closure-acceptance.json`.
The owning app/Xvfb were closed. No Send, Retry, upload or account action was
exercised; Windows headless frame acceptance does not close interactive GUI.
Heap remains failed and full parity incomplete. Transport's next reservation is
bounded legacy HTTP producer queues/resource admission only, starting task-local;
foundations has no overlapping capture or edit active.

Transport's subsequent HTTP flow/resource phase bounded pending events/payloads,
live workers and non-evicting cancellation history, then rebuilt both normal CLI
consumers with unchanged shared pins. Its fresh Linux `a1d6d683…` GTK consumer
passed typed endpoint/Live, closed endpoint/Offline, recovery and distinct-process
restart with the endpoint restored and outbox clear. Foundations checked all 42
GTK artifact hashes in
`evidence/windows-http-header-stager-20261116/resource-flow-closure-acceptance.json`;
the owning closure is `evidence/transport-http-resources-20261116/closure.json`.
The first restart observer timed out before Settings appeared; a separate later
observation passed. Slow startup/typing remain recorded without a latency claim.
No Send, Retry, upload, account or media actions were exercised. Native resource
pressure tests remain separate from this UI flow; heap and Windows interactive
GUI remain failed/open, and headers/framing/deadline/full parity remain open.
All holds are released. The next transport reservation covers only HTTP
buffer/file allocation bounds at existing wire budgets; foundations has no
overlapping work active.

## Common HTTP framing helper staging

After transport published `linux/native_http_framing.h` (`62b952bb…`),
foundations appended only that filename to the Windows script's common-Linux
staging loop. The Windows-specific list and host wiring were untouched. Removing
the entry reproduces the preceding script byte-for-byte. `bash -n` and execution
of the exact production copy loop passed, including the staged header hash.
Script SHA256 is `a4ec75f5ca34f72a3276930febe5ab4528dca29f0ddf04d60e4561fc4dcebfba`.
`evidence/windows-http-framing-stager-20261116/verification.json` records these
checks. No CLI rebuild was required; adapter wiring and subsequent consumer
acceptance remain transport-owned and are not inferred from staging.

## HTTP request codec helper staging

Foundations added only `native_http_request_codec.h` to the existing common-Linux
Windows staging list after transport published hash `1ac86051…`. Removing that
single token reproduces the preceding script byte-for-byte. Syntax and the exact
production copy loop passed, staging nine common files with a hash-identical new
header. `evidence/windows-http-request-codec-stager-20261116/verification.json`
records the checks. No CLI rebuild, host wiring or generic codec edit was made.
Transport owns subsequent integration and consumer checks; staging establishes
no allocation, network, app or whole-heap acceptance.
