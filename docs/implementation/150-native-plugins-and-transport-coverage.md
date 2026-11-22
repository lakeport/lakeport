# Native plugins and transport coverage

2026-11-15. Recovery of the interrupted transport/media/plugin implementation.
This ledger records implementation boundaries, not a production release gate.

## Extension contract

Lakeport now has two extension surfaces: typed native method/event calls through
`LakeportEffects.Plugin`, and registered platform views through `<native-view>`.
Native code travels with a Lake dependency and its `[lakeport.plugin]` manifest.
The application still executes compiled Lean; platform glue implements the
effect or view. A plugin is trusted executable code, not a sandboxed package.

The intended coverage target is access to every API that the target OS permits.
That requires per-platform adapters; it cannot make a hardware-only feature
available on a device without that hardware, or bypass OS entitlements. Missing
implementations return structured errors. Apps can render explicit fallback
children for unregistered native views.

The manifest currently describes web ES modules, Java sources/classes and Android
permissions, Swift sources/registration expressions/frameworks, Linux C sources
and linker inputs, and Windows C++ sources and linker inputs. This is source
autolinking through the existing Lake dependency graph, not an npm registry or
automatic integration with Maven/AAR, CocoaPods or Swift Package Manager.
Those dependency formats, resource bundles, entitlements and manifest merging
remain additional packaging work.

## Next implementation gates

1. Finish native dependency packaging (Android Maven/AAR and Apple SDK resource,
   entitlement and package inputs), with locked provenance and missing-dependency
   failures. Use the real Android on-device AI adapter as a consumer.
2. Extend the shared HTTP contract for binary bodies/responses, multipart,
   progress and bounded streaming. Compile all consumers, deploy frontend support
   first, and test unsupported-version admission before enabling new commands.
3. Deliver lifecycle plugins for reachability, deep links, notifications and
   background transfer. Test denied permissions, suspended/resumed apps,
   cancellation and uncertain remote writes on real platform runtimes.
4. Deliver media and advanced transport adapters (capture/playback, WebRTC,
   WebTransport/Connect where available, BLE/IPC), with explicit per-platform
   availability and native-view accessibility/input tests.
5. Maintain codec/SVG fixtures by OS and library version, then run end-to-end
   six-platform application exercises. Passing a unit fixture or compiling an
   adapter is insufficient for a production support claim.

## What exists and what remains

| Capability | Current implementation | Remaining gate |
| --- | --- | --- |
| HTTP verbs and headers | `httpRequest`, seven methods, request/response headers and text body | Not full `fetch` parity: binary bodies/responses, multipart helpers, progress, portable timeout and redirect/cookie policies |
| Incremental HTTP/SSE | `httpStream`, ordered text chunks/SSE blocks, terminal result, cancellation | Complete EventSource reconnect/ID/retry semantics, backpressure and large-response limits |
| WebSockets | Text and explicit base64 binary frames | Per-platform fragmentation, resource/backpressure and network-failure corpus; no WebRTC implication |
| Native methods/events | Typed Lean descriptors, host registries, structured errors, subscriptions | Version/capability negotiation, permission policy and generated cross-language schemas; arbitrary native code remains trusted |
| Native UI embedding | Registered views with JSON props and explicit fallback children | Per-widget focus, accessibility, input, disposal and interop testing; this is not a proof of every native widget |
| Raster images | First-class `<img>`, platform decoder paths, remote/cache and animation work | Codec availability depends on OS/libraries. No universal AVIF/HEIF/WebP/APNG claim without each target's fixture results |
| Inline SVG | Expanded shapes, groups, gradients, clipping and arc paths | A supported subset, not complete SVG: filters, masks, text, animation and external references need separate coverage |
| On-device AI | Native plugin example with availability checks; see its README | Real supported-device generation evidence; Android SDK integration. Framework presence alone is not AI availability |
| WebRTC, WebTransport, gRPC/Connect | Extension surface available | No shipped, verified adapters in this change |
| Push, reachability, background transfers, BLE/IPC | Extension surface available | No shipped, verified adapters in this change; mobile lifecycle/permission/entitlement work required |
| Camera/microphone, audio/video playback, Canvas/WebView | Can be implemented with native view/module adapters | No comprehensive six-platform implementation or conformance claim in this change |

These remaining rows retain the user's requested scope. They are not implicitly
completed by introducing a plugin interface. In particular, cancellation means
local response suppression and best-effort transport cancellation; it does not
prove a remote write never happened.

## Comparison with other frameworks

React Native explicitly separates non-UI native modules from native components,
and supports community libraries plus custom implementations. Lakeport now has
corresponding architectural surfaces, but not equivalent package ecosystem,
code generation or production coverage. Source: [React Native native platform](https://reactnative.dev/docs/native-platform), checked 2026-11-15.

NSH's module index lists native modules/components, images, Canvas, WebView, Video,
mobile/desktop APIs and `fetch`/`FormData` globals. That documented breadth is
wider than Lakeport's currently verified adapters. This is a documentation
comparison, not a cross-framework execution benchmark. Source:
[NSH modules](https://nsh.dev/modules/), checked 2026-11-15.

Capacitor packages native API bridges as reusable plugins, including app-local
plugins. Lakeport's manifest/dependency approach serves that purpose for Lean
apps, but does not consume Capacitor plugins unchanged. Source:
[Capacitor plugin creation](https://capacitorjs.com/docs/plugins/creating-plugins), checked 2026-11-15.

There is no meaningful percentage-complete claim without an enumerated API,
platform/version and behavior denominator. The table above is the current gap
register; each shipped adapter needs positive, unavailable, denied, malformed,
cancelled and disposed-owner cases before gaining a supported status.

## Proof and runtime boundary

The Lean laws cover codecs, error-tag roundtrips, request-ID allocation and typed
response settlement. They do not prove that a native host conforms to those
codecs, an OS operation succeeds, an AI response is correct, or the application
cannot crash. Native conformance tests complement the proofs. Existing LP2 ABI
and shim receipts remain unchanged; new effect constructors use the existing
payload plane. Older installed consumers still require explicit capability
negotiation before new commands are enabled, under the frontend-first release
strategy.

## Verification

Recovery evidence is retained in [`evidence/wave2-recovery-20261115`](../../evidence/wave2-recovery-20261115).

- Web: 49 passed, 4 skipped, 0 failed across transport/media/plugin, HMR,
  SSG/SVG, router/motion and browser AI capability suites. API doubles and a
  synthetic LP2 module are used; this is not real-browser AI inference evidence.
  Added failure cases for rejected reader cleanup and old plugin invocation
  results after HMR reset. See `web-tests-final.log`.
- Android: 490 runtime/JNI checks plus 16 compiled Lean TaskBoard checks passed;
  strict Java compilation, DEX generation and API-level check passed. Host JVM
  checks are not emulator interaction evidence. See `android-tests.log` and
  the associated JSON receipts.
- Linux: 204 layout checks, strict production compilation, WebSocket and Wave 2
  runtime suites passed. The new renderer pixel fixtures use fixed geometry and
  test LP2 stubs; they do not establish Lean/host runtime refinement.
- Windows: native WebSocket and HTTP/SSE/cancellation/plugin tests executed on
  `windows-dev`; a full workspace-board executable built and rendered headlessly.
  Interactive input, TLS, and exhaustive WIC/SVG parity remain open.
  See `desktop-report.txt`, its source hashes and `windows-app-receipt.json`.
- AI adapter: Lean check passed for 20 modules; macOS compilation and unavailable
  model rejection executed, iOS simulator arm64 typecheck passed, Android adapter
  compilation and unavailable rejection passed. Eligible-device generation is
  unverified and Android inference is not implemented. The native record is
  explicitly reconstructed from captured tool history, not presented as a raw
  log. See `ai-native-verification-record.txt` and the plugin README.
- Harbor Chat consumer: check passed for 41 modules with existing reachability
  warnings (6 unused declarations and 11 orphaned theorems). No error-free or
  all-theorems-runtime-reachable claim follows. See `chat-check.log`.
- CSS gallery consumer: check passed for 39 modules after updating its exhaustive
  matches, with reachability warnings (2 unused declarations and 7 orphaned
  theorems). See `gallery-check.log`.
- Package integration: actual CLI Linux and macOS builds consumed the AI package
  plus a native registration probe, launched headlessly and produced the expected
  registration marker. A deliberate Linux plugin compile error caused a nonzero
  build with the original compiler diagnostic. macOS now uses the full AppKit
  builder instead of silently falling back to a preview host. Its receipt records
  actual Swift `Onone` optimization, including when release is requested; no
  optimized Swift release claim is made.
- CLI plugin regressions exercise dependency diamonds, scoped local packages,
  duplicate-ID rejection, manifest paths, actual dynamic imports from staged
  sibling web modules/assets and symlink rejection. Relative imports must remain
  within the declared public web directory; this is not npm bundling.
- Full CLI suite: 23 of 24 groups passed, including external-package and negative
  compilation checks. The live MCP integration group failed its 240-second
  dev-server readiness timeout while its compiler process waited on the shared
  Lean build lock held by another build. This run does not verify live MCP
  integration; no lock was bypassed or competing build terminated. See
  `cli-tests.log` and `test_compiler.json` in the recovery evidence directory.

The pre-existing Stage 3b heap criterion remains **FAILED**: live heap at 160
toggles does not equal that at 40 toggles (179,552 versus 155,088 bytes in the
recorded receipt). The verifier successfully checks that receipt; a passing
verification suite does not turn the failed criterion into a pass. No production
readiness or universal runtime-conformance gate is closed by this recovery.

Package build logs, registration markers, executable receipts and source hashes
are retained in [plugin-packaging-20261115](../../evidence/plugin-packaging-20261115/verification.json).

The interrupted Linux test originally used nonexistent APIs and never compiled;
its recovery corrected those fixtures against production interfaces. The gallery
consumer also failed exhaustiveness after the effect algebra grew; its response
and command-echo handlers now explicitly cover the added constructors without
fabricating successful native execution.
