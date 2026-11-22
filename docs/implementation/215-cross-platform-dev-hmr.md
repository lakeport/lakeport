# Cross-platform development and checkpoint replacement

Native progress: [216](216-native-generation-modules.md) records passing real
Linux resident-process behavior replacement with retained state and stale-epoch
refusal. Automatic native dev watching and other host integrations remain open.

2026-11-17. Implementation work in progress; native compiled behavior replacement
is **not complete**. No native relaunch is counted as HMR. Apple execution is
deferred by Russell; no Mac or bare-metal access was used.

## Executed path and API

`lakeport dev . --platform web|linux|windows|android|macos|ios` selects the build
pipeline. Web defaults to SPA development. Linux/Windows/Android build their
native artifacts. macOS/iOS prepare checked native source only, without invoking
remote packaging. A non-web server announces this limitation. These servers do
not install or launch an application. Native behavior events are explicitly
`native-candidate`, not `wasm` or admitted behavior. CSS compilation uses the
selected target and copies both bundle.css and bundle.lpcss; no CSS-engine changes
are part of this work.

Applications can add three declarations in `[lakeport]`:

```toml
hmrSave = "Hmr.save"
hmrLoad = "Hmr.load"
hmrLaw = "Hmr.law"
```

For application domain D, their types are `D → ByteArray`, `ByteArray → Option D`
and `∀ d, load (save d) = some d`. The generated root elaborates that exact law.
The loader must validate its own schema and any refined domain invariants; the
round-trip theorem alone is NOT a relation between different code versions or a
proof of a natural-language migration requirement. Changed schemas can explicitly
accept old data with a separately proved migration, or refuse. Missing hooks
refuse replacement; there is no implicit reset or event replay.

The generated root exports `lakeport_checkpoint` over the canonical domain and
`lakeport_restore` constructing a pending session with the NEW spec/graph and the
decoded domain. It never transfers a closure, host handle, replica, callback,
request sequence or Lean pointer between runtimes. A successful replacement advances
the Lean admission reload epoch; old-epoch frames are refused by Lean itself. The shared native/Wasm C runtime
exposes optional `lp_hmr_save(handle)` and `lp_hmr_restore(handle,length,reload)` hooks.
Save copies bytes into that instance's input buffer, bounded by its capacity;
restore is allowed only after init and before its first dispatch. Older ABI-5
modules remain loadable; absent extension functions refuse HMR.

Web instantiates the replacement, takes a synchronous checkpoint cut, initializes
and restores the candidate, performs ordinary Lean initialization and host decode,
and preflights the resulting mount before retiring the previous client. It
revokes old timers, HTTP readers, subscriptions, sockets and deferred effect
replies at publication. Historical commands are never replayed. Nonquiescent effects refuse replacement
until the application reconciles them; cancellation is not treated as a completed write. Concurrent late
instantiations and candidates arriving after disposal are refused. Old detached
DOM-node handlers are rejected by renderer node identity. The real mutation
regression checks that behavior as well as state retention.

Non-CSS web candidates use separate `__lakeport_generations/<n>` directories;
announced modules are not overwritten by later builds. Behavior events carry the
module and stylesheet URL. CSS belonging to a behavior candidate is requested
only after successful behavior admission. Stylesheet loading remains asynchronous;
a CSS network failure is not an atomic DOM/style transaction. CSS-only edits use
the independent existing stylesheet swap path. Server build counts are candidate
counts, not proof of client admission.

The starter includes a deliberately simple unary Nat checkpoint example with a
proved round trip. Runtime input capacity bounds its usable size (65536 bytes);
large states refuse HMR rather than truncating. This is an illustrative codec,
not the recommended encoding for application-sized state.

## Native host investigation and implementation boundary

The Linux C host calls the shared per-instance runtime directly, owns a persistent
mirror, and handles effects in native glue. Windows has the corresponding C host
and WinHTTP effects; Apple hosts use LakeportSession and Swift renderers; Android
uses JNI and LakeportSession. Android and Apple HmrClient classes are stylesheet
clients. This work fixes canonical SSE endpoint derivation/fallback and invalidates
queued stylesheet deliveries on stop or superseding fetch. It does not turn them
into behavior loaders. Shared C checkpoint exports are now available to native
loaders, but those loaders and transactional renderer adoption remain to be wired.

A viable native compiled replacement must load each generation with isolated
module globals and runtime allocation ownership, retain code until all objects
and callbacks are released, and cross generations through bytes only. A plain
`dlopen` beside the executable's Lean symbols does not establish that isolation.
Linux `dlmopen` namespaces can support a bounded experiment, but namespace/TLS
limits and Lean/libuv shutdown need measurements. Windows needs uniquely named
DLLs and an explicit exported vtable; never replace a mapped DLL in place.
Android needs debug-only, authenticated, app-private artifacts with compatible
ABI/dependencies and a JNI vtable; no production network loader is selected.
Native Wasm could unify isolation through fresh linear memories but adds an
interpreter/AOT dependency, native FFI/codec bridge and resource/startup costs.
It is not selected or silently substituted here. Tethered/server execution and
application-JavaScript behavior are not fallback routes.

Primary sources checked 2026-11-17:

- [React Native Fast Refresh](https://reactnative.dev/docs/fast-refresh): state
  preservation is conditional on edit/component compatibility; effects may rerun.
  That mechanism motivates persistent hosts but is not a Lean loader.
- [Linux dynamic loading](https://man7.org/linux/man-pages/man3/dlopen.3.html):
  dlmopen link-map namespaces differ from RTLD_LOCAL. This is loader feasibility,
  not evidence of isolated Lakeport runtimes.
- [Microsoft runtime linking](https://learn.microsoft.com/en-us/windows/win32/dlls/about-dynamic-link-libraries):
  LoadLibrary/GetProcAddress support runtime linking, not state migration.
- [Android dynamic code loading](https://developer.android.com/privacy-and-security/risks/dynamic-code-loading):
  storage/integrity/security restrictions and Play policy are separate from
  development execution feasibility.
- [Apple library validation](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.cs.disable-library-validation):
  hardened macOS library admission must be designed with signing; no entitlement
  has been changed here.
- [Apple App Review 2.5.2](https://developer.apple.com/app-store/review/guidelines/):
  production distribution restrictions are not a blanket disproof of signed local
  development loading. Simulator/device signing, executable-page policy and actual
  native loading remain unrun. No Apple access is authorized for this task.

## Remaining safety and platform gates

The C/JS adapters, compiler, linker, runtime and OS are trusted. The round-trip
law does not prove their conformance. Candidate init/decode/migration failures
retain the old client; arbitrary DOM exceptions after successful preflight still
need rollback/fault-injection evidence. Focus, selection, scroll and native-view
identity retention are not certified. Outstanding irreversible effects can have
unknown physical outcomes after cancellation: no exactly-once or compensation
claim is made. Application state that tracks such operations needs an explicit
migration/reconciliation contract. Host callback rejection does not complete that
application-level protocol. Full Lean supervisor correspondence and per-property
receipt-closure admission still need an explicit connection to this runtime path.

Native behavior adoption, real Linux/Windows/Android application replacement,
mobile device input, Apple behavior, signing and shutdown remain open. CLI target
selection or a passing mock does not close these gates.

## Commands and evidence

Use `packages/lakeport-cli/build.sh` to build the CLI, with disk-backed TMPDIR.
`node packages/lakeport-cli/tests/hmr_checkpoint.test.mjs <starter-dir>` performs
real Wasm build mutations; use a disposable starter (it restores source contents
but deliberately leaves versioned evidence directories).
`node packages/lakeport-cli/tests/dev_platform.test.mjs <starter-dir>` exercises
real dev HTTP/LPCSS output and an actual CSS mutation over SSE.
`bash packages/lakeport-cli/tests/run_web_fixture_units.sh packages/lakeport-cli/tests/hmr_effects.test.mjs`
runs actual C/Wasm codec fixtures plus the host effects tests.

Task evidence is `/home/ubuntu/.cache/lakeport/tasks/cross-hmr`. See REPORT.txt
for executed outcomes, failures and resource provenance. No npm publishing,
commits, website changes or host/VM resource changes were performed.
