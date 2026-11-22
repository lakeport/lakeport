# Apple native transport migration — in progress

2026-11-18. The new per-instance C bridge and Swift transport execute real Lean
modules on the Linux development machine. They are not yet wired through the
legacy Apple session/renderer/packager. Apple HMR is unfinished; no Apple runtime,
Mach-O, signature, simulator or device pass is claimed. Russell's Mac deferral
remains in force and no Mac or bare-metal access was attempted.

`native_instance.c` uses the common module ABI2 table and actual ABI5/schema3
runtime. Instance capabilities never reuse an ID. A single semantic owner thread
enters Lean; foreign callers fail without entering it. The bridge copies packets
under token/status checks, copies checkpoint bytes with host-owned allocation,
and transfers no Lean objects or runtime allocator ownership into Swift.
Initialized module images remain mapped until exit. Loading has a 64-attempt,
32 MiB per-file and 128 MiB cumulative file-byte budget; these are not a total heap
or address-space bound. Production compilation contains no module loader.

`NativeRuntimeClient.swift` is the replacement transport, isolated to MainActor.
It validates exact ABI/schema/width/minimum values, reserves instance buffers,
grows capacity explicitly, returns owned Data packets and exposes checked
checkpoint/restore. Close revokes the capability. Deferred destructor cleanup
uses a never-reused ID on the main queue. The legacy ABI4 singleton and old Swift
semantic/style engines are not used by its standalone tests. Their product
migration still needs completion; this is not a compatibility adapter casting
old layouts into new ones.

The test fixture uses the current shared C request codec and canonical mirror.
Application decisions run in the real starter's compiled Lean modules. No JS,
server execution, Wasm development substrate or synthetic Lean root is selected.

Evidence lives under `/home/ubuntu/.cache/lakeport/tasks/cross-hmr/apple`:

- `bridge-reusable-runner-final.log` and `apple-byte-bridge-I6INVWlT`: strict C
  development and production builds; actual +1 to +2 code, retained 3 to 5,
  incompatible decoder refusal with continued old interaction, exact stale-epoch
  refusal, stale token/ID refusal, foreign-thread refusal and production loader
  rejection.
- `swift-client-test/run.log`: actual executable Swift/C/Lean transport in Swift 5
  language mode with strict concurrency and warnings as errors. Retained3 to5,
  incompatible decoder refusal, copied-packet retention, closed-client and old
  epoch refusal. `build.log` retains the initial test autoclosure compile error;
  `build-fixed.log` is the repaired build.
- `swift-client-runner6-fixed.log`: the same reusable executable check in Swift 6
  language mode. The preceding runner6 log retains a deprecated diagnostic-string
  initializer failure; the source now uses bounded UTF8 decoding.
- `bridge-sanitized-no-lsan-run.log`: ASan/UBSan access checks pass with leak
  detection disabled. **LeakSanitizer fails** with 128 bytes in 12 GMP allocations.
  `bridge-baseline-run.log` reproduces the exact same result with only real-root
  open/init/close and no HMR or C codec traffic. This is not a clean leak gate,
  and the baseline does not establish the allocations' ultimate cause.

A private official Swift 6.0.3 Ubuntu 24.04 compiler was fetched for these host
checks. Its archive signature verifies against Swift's published 6.x release key
`52BB7E3DE28A71BE22EC05FFEF80A866B47A981F`; its SHA256 is
`33e923609f6d89ee455af0a017ae4941ce16878c4940882cbf6a1656de294e8b`.
The existing Lean toolchain was not modified. Swift documents this archive and
signature-verification mechanism in its [Ubuntu release list](https://www.swift.org/install/linux/ubuntu/24_04/)
and [tarball instructions](https://www.swift.org/install/linux/tarball/).

Reusable host commands, with three real compiled Linux starter modules:

```
bash packages/lakeport-ios/Tests/Standalone/run_native_instance_bridge.sh /absolute/v1.so /absolute/v2.so /absolute/incompatible.so
SWIFTC=/absolute/swiftc SWIFT_LANGUAGE_VERSION=6 bash packages/lakeport-ios/Tests/Standalone/run_native_runtime_client.sh /absolute/v1.so /absolute/v2.so /absolute/incompatible.so
```

Apple's [dynamic-loader documentation](https://developer.apple.com/library/archive/documentation/DeveloperTools/Conceptual/DynamicLibraries/100-Articles/DynamicLibraryUsageGuidelines.html)
establishes runtime loading mechanisms, not Lakeport conformance. macOS hardened
library validation requires Apple-signed or same-Team-ID libraries by default;
the [entitlement documentation](https://developer.apple.com/documentation/BundleResources/Entitlements/com.apple.security.cs.disable-library-validation)
is macOS-specific. This work adds no signing bypass or entitlement exception.
[InjectionNext's primary source](https://github.com/johnno1962/InjectionNext)
documents development-device injection and explicit signing-identity setup. That
supports investigating a signed native route rather than declaring device HMR
impossible; it does not verify Lakeport's link, isolation, signing or loading.

The canonical C model and Swift transactional session are now implemented and
execute together against actual Lean modules. `native_model.c` uses the shared
C codec, mirror, CSS/layout engine and owning frame API. `NativeRuntimeSession`
stages a separate runtime/model/frame/presentation, compares the checkpoint cut
again at admission, and publishes new event capabilities before retiring old
resources. Stylesheet and viewport changes use private frame candidates without
resetting the Lean context. Commands have bounded generation-owned response
ports; candidates with commands or outstanding effects explicitly refuse
replacement pending a reconciliation contract.

`apple/swift-native-session-VPPyxQ6E/receipt.json` records a strict Swift 6
executable pass with current C sources, real Pango and real Lean modules: state6
retained then new behavior8; private CSS adoption; incompatible, measurement,
presentation and stale candidate refusal; old/private events and cleanup reentry
refused; old frame leases survive retirement. Captured live source drift is zero.
The capture includes the promoted canonical attribute header. The presentation
fixture models resource preparation/publication; it is not UIKit/AppKit. Real
effect-producing Lean command streams are not yet tested by this executable.

The separate `apple/command-stream/swift-native-session-zLDOPJQE` run now
executes a real command-producing Lean app. It verifies ordered streaming
responses through the actual Lean named-message decoder, refusal while effects
remain pending, state retention after streams complete, duplicate and retired
response refusal, synchronous command-release reentry rejection, multiple command
batches, cancellation and bounded queue backpressure/retry without losing or
replaying a response. A pure preflight through the actual C request encoder
refuses responses whose encoded envelope exceeds input capacity before accepting
them into the queue, preserving their effect ports for a valid retry. Permanent
input-budget refusal is distinct from transient queue backpressure. Queue
acceptance is not an application semantic acknowledgement. A main-loop fixture
drives deferred MainActor delivery.
This is host execution of the session, not Apple command integrations.

An empty Unit encoding found a separate transitive compiler-cache ownership bug;
the initial Swift session stress crashed. Those failed logs remain preserved.
After the cache repair, `empty-checkpoint/cache-fix/swift-native-session-sCWIdUwt`
passes twelve executions with actual rebuilt Lean modules, empty save/restore,
changed native view, incompatible candidate recovery and retired event rejection.
See [the cache repair receipt](253-transitive-native-cache-identity.md). A single
passing run of the original cached modules is not treated as recovery evidence.

```
SWIFTC=/absolute/swiftc bash packages/lakeport-ios/Tests/Standalone/run_native_runtime_session.sh /absolute/v1.so /absolute/v2.so /absolute/incompatible.so /absolute/white.lpcss /absolute/blue.lpcss /absolute/font-directory
```

Next source gates are UIKit/AppKit adoption,
replacing the legacy root/codec/engine path, immutable authenticated delivery,
Mach-O export/dependency/TLS audits and signed native generation packaging.
Same-version roundtrip laws do not yet prove a cross-version migration relation.
Pending effects, native-view/interaction reconciliation, reclamation and native
fault containment also remain open. Apple execution gates remain explicitly
unrun under Russell's authorization boundary.
