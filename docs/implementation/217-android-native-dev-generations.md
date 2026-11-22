# Android native development generations — active work

2026-11-18. The cross-platform goal remains active. This document records the
Android source implementation and evidence separately from device gates.

`lakeport dev . --platform android` now builds a development JNI host and a
separate generation module for each configured package ABI (currently the
packager defaults: x86_64 and arm64-v8a). The module exports only
`lp_dev_module_api` (module ABI2), with localized application, instance and
statically linked Android Lean runtime symbols. No Lean pointer or allocator
ownership crosses the byte-only API. The initialized libraries stay mapped until
process exit, with a 64-attempt and 128 MiB cumulative file-byte bound; each
module must be at most 32 MiB. These bounds do not measure all native heap/TLS
allocations. A refused candidate never triggers restart.
The host loader uses the common RTLD_NOW|RTLD_LOCAL implementation. Production JNI
builds reject `openModule`, and a release APK cannot enable dev module packaging.

The JNI routes dynamically loaded instances through never-reused high-bit IDs.
Dynamic generations are confined to the original development owner thread,
which serializes all module calls. Foreign-thread calls refuse rather than
touching that runtime. A mutex protects route metadata; it does not make the
underlying Lean runtime safe for concurrent use/disposal.
Released routes become tombstones. Built-in handles remain ordinary ABI handles,
with the high-bit range reserved and refused rather than aliased.

`LakeportSession.prepareHotReplacement` checkpoints the old canonical domain,
initializes/restores a fresh runtime instance with reload+1, and runs ordinary
initialize/ack decoding into a private mirror. Candidate commands are refused
before storage, scheduling, HTTP, plugins or device effects can execute. A
PreparedReplacement records the old and candidate transport tokens: an event
between preparation and commit makes that candidate stale. The owning main
thread builds a private renderer/frame, then commits and switches the Activity's
session and renderer. Old listener callbacks are detached and the old session is
terminal before effects are shut down. Detached handlers cannot dispatch into
the new session. No prior event or command is replayed.

The Activity attaches its candidate renderer invisibly, buffers document/window
callbacks, hydrates and synchronously measures/layouts it, then checks failures
before committing. Failure tears down
the candidate while the old renderer/session remains visible. Native plugin
views are conservatively refused; focus/selection/scroll transfer across behavior
generations is still a gate. CSS-only changes retain the existing session and
require the accepted behavior hash. Styles for a refused behavior publication
are rejected. SDK/Java/renderer changes require rebuilding the initial host;
this implementation replaces compiled Lean application generations.

Development transport uses a fresh P-256 key per server session. The private key
stays outside the served build directory; the initial dev APK embeds its DER
public key. Strict signed ASCII manifests bind platform, ABI, sequence, kind,
module/style/base-generation hashes and a full package receipt hash. The client
checks the signature before downloading code, checks every digest, refuses
redirects/origin changes, copies into app-private content-addressed read-only
files and never rewrites mapped libraries. Stop invalidates queued delivery.
The Activity also rejects publication sequences already observed across URL
reconnections during its lifetime. These signatures authenticate local compiler
authority; they do not independently prove runtime correctness or sandbox code.
The build pipeline remains responsible for checking actual Lean proofs.

A new development server session has a new public key and requires installing
its initial dev host once. After connecting `lakeport://hmr?url=<dev-origin>`, app
source/CSS edits publish signed candidates without reinstalling/relaunching the
Activity. The server does not report build success as device admission; the
Activity logs admission/refusal. Private signing keys are never served.

## Evidence

`NativeHotReplacementTest` loads real compiled Lean +1, +2 and incompatible-codec
counter modules through production JNI, Java session and owning C frame APIs in
one host JVM. It passes retained3→5, incompatible restore refusal, failed frame
retention, intervening-event stale cut, old Java callback and raw Lean epoch
refusal, candidate C CSS and no command/timer replay. Fonts are explicitly a
synthetic host test provider, not Android widget measurements. Logs are under
`/home/ubuntu/.cache/lakeport/tasks/cross-hmr/`:

- `android-jni-hmr-final.log` and `android-signed-transport-fixed.log`: actual
  compiled Lean generation/session/frame regression passes.
- `NativeDevTransportTest` passes pinned-signer, ABI, canonical framing,
  signature/content substitution, immutable-path collision, replay suppression,
  retry after transfer failure and stopped-delivery tests. Its inert artifact
  fixtures are transport tests, not native behavior evidence.
- `android-production-complete-tests.log`: existing production JNI/session,
  shared engine, transports and Android API24 dex checks pass. Later source
  deltas still need the final source check.

The first real target attempt (`android-native-dev.log`) failed because both
shared configured libStd_android.a files had been deleted. Fresh owned archives
were rebuilt from all 494 hash-verified original host-width Std C emissions per
ABI, with source hashes matched to the active Lean source tree and pinned NDK24
compilers. No Wasm rewriting or empty archive substitutes participate.
`android-std/receipt.json` binds source, compiler commands, object and archive
hashes. The private configuration is being validated before shared path repair.

Device loading, actual Activity state retention/style/proof recovery, arm64
execution and final source/release guards remain unrun until their recorded
checks pass. The local Android15 emulator is available through the device tools;
no Mac/bare-metal access has been made. Apple execution/signing stays deferred.

## Platform evidence and restrictions

Bionic documents that RTLD_LOCAL works from API23 onward, that SONAME/path handling
changed there, and that current apps cannot link arbitrary private platform
libraries. Lakeport's minSdk24 loader must use immutable unique module paths and
only approved NDK dependencies. The package path validates generation exports, machine/width, NDK-only
dependencies and 16 KiB LOAD alignment and records them in the module receipt;
device loading/execution still needs validation. [Android linker changes](https://android.googlesource.com/platform/bionic/+/HEAD/android-changes-for-ndk-developers.md).

Android recommends trusted internal locations and integrity checks before dynamic
loading and warns that many remote-code patterns violate Play policy. This is an
explicit development host capability, not a release updater. [Android dynamic
code loading guidance](https://developer.android.com/privacy-and-security/risks/dynamic-code-loading).
The Android14 DEX/JAR/APK loading restrictions discuss making files read-only
before writing through an already-open descriptor; our native artifact store
uses that defensive pattern without claiming this page certifies arbitrary ELF
loading on every device. [Android14 behavior changes](https://developer.android.com/about/versions/14/behavior-changes-14#safer-dynamic-code-loading).

Open gates include stronger proof/receipt closure admission, cross-version
migration relations, reconciliation of pending/unknown external effect outcomes,
native-view/interaction retention, process-fatal native fault containment,
reclamation, and the remaining Windows/Apple implementations. A session that has
issued an effect currently refuses behavior replacement pending reconciliation;
it does not discard/replay that operation or restart to conceal the limitation.

## Final recorded continuation checks

The full CLI source build passes in `cli-full-android-fixed.log`; the preceding
`cli-full-android-final.log` retains a JsonNumber elaboration failure, repaired
before the passing build. Current compiled CLI SHA256 is
`ebc0fabeb00d711dff77b82723e691d56e5803a9bb5da1cca413cad38e73d1d1`.

Run the reusable target/publication regression on a **disposable starter**:

```
python3 packages/lakeport-cli/tests/android_native_dev.test.py /absolute/path/to/disposable-starter
```

It passes in `android-final-command-test.log`, with full evidence at
`/home/ubuntu/.cache/lakeport/tasks/android-native-dev-xy6aa4wc`. Both real NDK ABI
modules are stripped to about 3.6/3.7 MiB before signing. The test extracts the
public key from the initial APK, uses the production Java client/verifier to
fetch/check/store both real Android ELF artifacts and receipts, verifies actual
source CSS publication, breaks the universal Lean increment proof, checks that
neither signed last-good publication nor host APK changes, fixes source+proof to
+2, and validates/downloads the new native generations. The owned server exits
zero; source/CSS fixtures are restored. Android ELF is never executed on the Linux
JVM. Build/publication success is not device admission or retained Activity state.
The earlier `android-final-publication.log` retains a test-driver ordering error:
the dependent Java download helper was invoked before compilation finished. The
reusable regression compiles all helpers to completion before starting its server.

`android-owner-final-harness.log` passes actual Linux-ELF Lean modules through the
production JNI/session/C-frame path, including foreign-owner checkpoint refusal.
`android-owner-production-tests.log` passes the full existing production fixture
suite, explicit ProductionLoaderRefusalTest and Android API24 check. The final
recovered target APK consumed the Activity source containing synchronous private
measure/layout (hash 61a92ad904237151f8bab291113206388251642172b78c82101ca5e6ee77b130).
A subsequent developer-log classification change distinguishes a post-admission
host fault from pre-admission refusal; latest Java source compile is recorded in
`android-final-java-compile.log`. Device execution remains unrun for both versions.

Actual device installation was refused by the device tool:
`DEVICE_IN_USE: emulator-5554 is owned by session t3-5a932d87800ebd2c075630eb`.
Its suggested bound `device status` command also refused, stating that host claim
inspection is unavailable through that command. Device actions stopped; that
session was not reused or closed. No adb/UI or SSH workaround was attempted.
This is an unrun Activity/native-loader gate, not an Android feasibility failure.

Fresh Android Std archives are now merged into shared `.lakeport/toolchain.json`;
`toolchain-before-android-std-repair.json` and
`android-std/shared-config-repair.json` preserve the old configuration and repair
hashes. Web Std remains unchanged and active. All these paths are protected.

CSS C-frame preflight failure is tested, but full Android widget rollback is an
additional gate: the existing renderer's CSS-only relayout mutates widgets after
C frame construction, so a later widget/plugin exception is not established to
restore the old UI. This was coordinated with the CSS owner; HMR has not edited
that renderer/style engine. Behavior candidates use an independent renderer,
while CSS-only widget exceptions still need an owning staged-adoption interface.
No command/effect/native-view/interaction or process-fault gate is closed by this
counter and publication evidence.

2026-11-18 update: the Activity gate above is now closed for x86_64. A task-owned
Android 15 emulator ran retained-state `+1→+2` replacement, CSS adoption,
proof-failure retention, and incompatible-decoder refusal and recovery, all in one
process. The run also found a renderer bug where a text node absorbed taps, and
fixed it. See [256](256-android-device-hmr-and-text-pointer-fix.md). The earlier
`DEVICE_IN_USE` refusal of the shared emulator remains historical.
