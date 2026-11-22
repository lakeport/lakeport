# Native generation modules — active implementation

2026-11-17. The cross-platform HMR goal remains ACTIVE. Linux headless replacement and the persistent dev command now pass the real
regressions below. Other native integrations and wider safety gates remain open.

## Implemented and executed

The shared native module API is `lakeport-host/native/dev/runtime_module.h`.
It is versioned (module ABI 2), checks ABI/schema/native pointer width, and exposes only byte
buffers and runtime handles. No Lean context, closure or allocator ownership is
passed through the host. Unix loading uses RTLD_NOW|RTLD_LOCAL; Windows loader
source uses LoadLibraryExW with restricted dependency search, not yet compiled.

Linux development builds create `<app>.lpdev.so` and a hashed module receipt.
Generated application/root/instance-runtime symbols are localized by an ELF
version script plus Bsymbolic. Only `lp_dev_module_api` is exported. Undefined
standard Lean functions resolve against the pinned distribution's shared Lean
runtime; this is explicitly shared standard runtime code, not independent Lean
runtime namespaces. The host executable's built-in Lean symbols are not dynamic
exports. The native regression loads an incompatible generation before a valid
one, distinguishing private app decoder globals as well as changed behavior.

`linux/dev_hmr.inc` stages a candidate separately: canonical checkpoint bytes,
new Lean pending context with fresh reload epoch, ordinary Lean initialize/ack,
full reply decoding and mirror admission, matching LPCSS parse and native frame
construction. Only then does the UI-thread host replace its runtime table,
handle, protocol counters, mirror, frame and stylesheet. Prior handles are
disposed/released through their original API table. No historical event or
command is replayed. Candidate refusal retains the old app. Quiescence currently
conservatively refuses any HTTP/socket manager, queued effects, timers, native
view instances or held frame read; this needs refinement for long-lived apps.
Native-view candidates are currently refused before widget creation.

The manual development-only host option `--dev-module <absolute-path>` performs
adoption in a resident process. `--expect-text` and `--expect-stale-epoch` provide
ordered headless assertions. Production host builds reject native module loading.
`NativeDev.lean` now gives each server a private disk-backed session. The running
executable is copied away from build outputs; module/style files are immutable
and hash-bound; current.json is published by rename only after a successful build.
The native watcher restricts paths to that session and verifies hashes before
admission. CSS-only changes require the accepted code hash. Source proof failures
publish nothing. The host is never relaunched after an edit. Closing it stops the
server; server cleanup stops/reaps its child exactly once.

On a display-equipped Linux machine run `lakeport dev . --platform linux`. For an
explicit headless native session use `LAKEPORT_DEV_HEADLESS=1`; development-only
JSON-lines input drives clicks and snapshots without a UI server or JavaScript
application behavior. Without a display, normal GUI launch refuses with a clear
diagnostic rather than silently selecting headless mode. Artifact-only tooling
can explicitly set LAKEPORT_DEV_NO_LAUNCH=1.

`node packages/lakeport-cli/tests/native_dev_session.test.mjs <disposable-starter>`
now passes with one PID throughout. It checks real source-driven +1→+2 compiled
Lean replacement, retained state, input while a proof fails, recovery, stale
epochs and incompatible decoders. It samples actual Cairo pixels for white,
#123456 and #abcdef across CSS swaps, and refuses CSS for unaccepted code, bad
module hashes and malformed/duplicate-key manifests. Quit exits zero. Log:
`/home/ubuntu/.cache/lakeport/tasks/cross-hmr/native-dev-session-final.log`.
The preceding log retains a duplicate-child-wait failure, subsequently repaired.

Executed command:

```
node packages/lakeport-cli/tests/native_hmr.test.mjs <disposable-starter>
```

This builds checked native generations and runs ONE original native executable:
click to 1, refuse incompatible decoder and retain 1, click to 2, load separately
compiled +2 code and retain 2, refuse old-epoch raw frame, click to 4. A broken
universal increment proof is rejected and the prior module hash is unchanged.
Actual native frame/layout startup is executed; no GTK window or physical input
is certified. Log: `/home/ubuntu/.cache/lakeport/tasks/cross-hmr/native-hmr.log`.
The independent same-code native reload/epoch smoke also passed.

## Loader/runtime tradeoff and limits

The first attempt to link the stock static leanrt into a module failed with
R_X86_64_TPOFF32: its runtime objects deliberately use local-exec TLS. Source
`runtime/CMakeLists.txt` explains the distinct runtime variants. This is a real
link failure, not proof that native hot replacement is impossible. The installed
PIC `libleanshared.so` initialization smoke passes and module linking now uses it.
It is large (about 221 MiB on disk) and contains more code than a minimal runtime.
This is a development dependency/divergence to inventory and test, not a new
production dependency or a WebAssembly/JavaScript/server substitution.

The runtime SHA is
`efef27df56f2197139afe12f1a2b63913a05f1aba81ce88824c44100431ed8c4`,
already part of the toolchain pins. Each emitted module receipt binds that path
and hash plus the actual module bytes. Initialized libraries remain mapped until
host exit: safe allocator/TLS/global reclamation has NOT been established.
At 64 attempted initialized generations, further admission refuses while the
current app stays running. No silent restart or unbounded-memory claim is made.

Native code constructors and the C ABI are trusted, not sandboxed. Module API
validation does not authenticate arbitrary native libraries. Automatic artifact
publication must bind checked builds to immutable module/style paths and hashes
before watcher loading. Arbitrary process-fatal native faults are not contained
by in-process loading. Full supervisor refinement/receipt admission, robust
migration/reconciliation contracts, focus/native-view retention and reclamation
remain gates. This experiment establishes concrete runtime behavior for the
counter edit class, not all native HMR guarantees.

Android native module routing, staged session/Activity source, authenticated
publication and both ABI builds are now implemented; see
[217](217-android-native-dev-generations.md) for executed JVM/target/publication
evidence and the still-unrun Activity/device gate. Windows host/DLL/controller
implementation and actual resident execution now pass; see
[250](250-windows-native-dev-generations.md). Apple source migration remains
unfinished. Apple execution/signing remain deferred by
Russell: no Mac or bare-metal access.

## Persistent-session test and current scope

`native-dev-session-final.log` is the passing complete resident-session run;
`native-dev-session.log` retains the preceding failed shutdown check. POSIX
`tryWait` consumes the child status; the parent now records that ownership
transfer and removes the reaped child before final cleanup. Stop-flag shutdown
instead kills and waits only for a still-running owned child.

The native dev module ABI is 2: `output_status` and `min_public_cap` complete the
transport surface needed by JNI and the other native clients. Version plus exact
struct-size checks reject earlier module layouts. All ordinary runtime/wire
versions remain ABI5/schema3. The common header also compiles as C++ with C linkage.

The private Linux build directory avoids overwriting a mapped executable. Each
closure archive also lives in that individual build's tmp directory rather than
replacing a shared fixed archive; existing archives and evidence were not moved
or removed. The initial executable copy is hash-checked. Code and stylesheet
publications have immutable hashes/paths under the unique server session, and
only the manifest pointer is replaced. The watcher checks canonical containment,
file hashes, schema, sequence and CSS base-code identity. It suppresses repeated
malformed-manifest diagnostics by content hash without admitting them.

These are compiler/OS-user-trusted local development artifacts, not signed remote
updates or a native-code sandbox. Per-property proof receipt closure admission and
cross-version migration relation proofs still need the stronger connection called
for by the architecture; a save/load round trip and a passing counter experiment
do not establish those universally. Initialized native modules still have the
64-attempt retention limit. Quiescence/native-view restrictions remain explicit.

Current executable evidence: web compiled Wasm mutation/epoch and CSS/SSE harnesses;
Linux real native manual API2 replacement and full headless resident dev session;
Android stylesheet transport JVM regression only. The new Windows module loader
source has no native Windows build receipt yet. Android behavior/JNI routing and
current Apple host schema migration remain in progress. Apple runtime/signing and
physical device gates remain unrun under Russell's deferred access instruction.
The all-target goal is not complete.

### Current refresh (2026-11-18)

The earlier Windows unknown/source-only statements above are historical.
Doc250 records actual Windows DLL behavior replacement and the persistent dev
command with stable native PID, retained state, proof failure/recovery, CSS
pixels, stale/incompatible/hash refusal, shutdown and SDK-change refusal.
Linux has a fresh complete resident pass on the promoted CSS81f31c9c/e08a11a9
snapshot. Android both-ABI target/authenticated-publication refresh passes;
Activity/device admission is still unrun. Apple implementation and broader
migration/effect/interaction guarantees keep the cross-platform goal active.
