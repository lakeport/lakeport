# Audit integration status — 2026-11-23

This is an acceptance register for the follow-up work, not a release certificate.
Its integration snapshot includes audit branch `c5c7c77c`; individual receipts retain their own earlier source and artifact pins. The last checked local and remote
`main` was `1259b51668296708ab2c8be0f09c4f2062257e2e`; the original audit baseline
remains `850eee9506a25189d43d5612b544fc4492fbc21b`.

The [baseline inventory and roadmap](263-completion-register-and-plan.md) remains
the full scope. An accepted component receipt does not establish that every
consumer was rebuilt, that an installed client was upgraded, or that a physical
device behaves like a simulator. No production deployment or package publication
has been performed by this follow-up.

## Evidence and promotion

| Work | What the receipts establish | Remaining acceptance gate |
| --- | --- | --- |
| Startup failure settlement and CI foundation, promoted through `main` `81f92169` | [Independent startup/CI review](review-startup-and-ci-gates.md) records executable loader failures, cancellation, real Chromium checks, and local workflow-script checks. [CI docs hygiene](ci-docs-hygiene-gate.md) adds negative link/fragment/baseline fixtures. | Hosted runner execution and publication behavior must be checked on each promoted revision. Local shell evaluation is not GitHub Actions runtime parity. Firefox/Safari are separate gates. |
| Runtime atomics, codec pinning, retirement — audit branch | [Runtime repair](264-runtime-codec-thread-safety-evidence.md) and [integration challenge](266-runtime-renderer-integration-validation.md) cover Linux sanitizer/thread tests, Windows console tests at their named revision, and fresh compiled-Lean Wasm codec execution. | Call-duration pinning does not lease returned raw pointers. Callers must serialize mutation/disposal while using borrowed buffers. Later C repairs need corresponding Windows/Apple/Android consumer verification. |
| Keyed placement — audit branch | [Optimization](265-keyed-placement-optimization.md) and [integration validation](266-runtime-renderer-integration-validation.md) bind actual Lean placement definitions, validator/refinement theorems, native benchmarks, and a freshly linked Wasm browser fixture. | The planner is not universally proved optimal; the executed validator admits a correct candidate or uses the proved Lean reference path. DOM/OS behavior is outside the logical forest theorem. [Web acceptance](web-publication-ssg-browser-acceptance.md) adds anchored fallback moves, fresh workspace-board/SSG and Chromium/Firefox checks. Unsupported composition moves terminate the session; runtime host exceptions can leave partial DOM. Independent publication review and Safari/physical IME remain gates. |
| Compiler scheduling — audit branch, independent acceptance pending | The scheduling tranche records pure budget/DAG theorems, a rebuilt CLI, failure/slow-sibling settling and lock checks, native/web build checks, and transitive-cache HMR checks. | The [CLI repair](cli-scheduling-integration.md) now records compiled-environment proof admission before stamps/cache/linking, unsafe-proof refusals and subprocess isolation of imported Lean regions. The [independent CLI acceptance review](cli-acceptance-audit-review.md) confirms and repairs private companion and generated-C cache tamper gaps, split-module header discovery and cyclic axiom traversal. Parent strictly validates its observed v2 build receipt against this integration branch by exact CLI-input-closure reuse and exact JS/C asset matching. The receipt still binds the previous 220-module SDK manifest; The [final CLI gate run](cli-final-acceptance-gates.md) replaces the manual header scanner with Lean’s official parser after 15 valid-file counterexamples, passes 39 parser cases and all deferred final-binary admission/build checks, and has an observed receipt revalidated on this integration tree. The new renderer SDK and 48 other framework filters remain separate gates. The CLI evidence filename is now [unnumbered](cli-scheduling-integration.md); strict docs links, fragments and duplicate-prefix checks pass without expanding the historical baseline. |
| Apple hybrid host — audit branch | [Independent Apple review](apple-hybrid-input-conformance.md) records 68 unit checks, 51 AppKit checks, and live iOS Simulator input checks. Fresh Swift/C host outputs use hash-verified retained Lean C and archives; seven app transition proofs retain their stated logical scope. | The [shared layout repair](shared-input-error-layout-repair.md) passes 71 deterministic C checks on Linux and macOS, existing Linux layout checks and Apple unit/typechecks. The [Apple closeout](apple-input-error-acceptance-closeout.md) now reproduces the original generated C byte-for-byte, passes 74 unit and 59 AppKit checks, and verifies non-overlapping error rows, wrapping, clear/snap-back and hit-testing on live iPhone 17 Simulator. It explicitly uses the archived 219-module SDK component; updated renderer Apple archives still require rebuilding. Physical ARM64, hardware CJK IME, provisioning, and interactive VoiceOver speech/gestures remain unrun. AX node presence is not screen-reader usability. |
| Linux GTK host — unaccepted audit candidate | [Compiled-Lean GTK component closeout](linux-compiled-gtk-conformance-closeout.md) records eight in-process and nine external X11/AT-SPI checks against the archived 219-module SDK, plus five plain/sanitized regression suites. The candidate repairs mounted-input detection, password paint/label leaks, readonly editing, teardown and accessibility roles. | GTK 4.14.5 still exposes password plaintext through AT-SPI `Text.GetText`; an upstream origin does not close the framework confidentiality gate. Parent source review also found incorrect canonical heading-tag ordinal handling. Independent repair/acceptance and a full rerun after the final focus guard remain required. This receipt does not cover the current 221-module renderer. |
| Windows host — unaccepted audit branch | [Windows review](windows-native-conformance.md) rejects promotion of the original uncompiled tranche and records repairs to compile/staging, UIA, HMR, password and provenance defects. Local Python/Bash negative checks passed. | A later execution tranche now passes 140 compiled-Lean Session 0 checks, all 11 Windows kernel-checked fixture theorems, real COFF-member inspection and MSVC plain/ASan suites. Its new dedicated-worker/TLS-slot reserve and bounded pinned-DLL policy require independent review before promotion; Session 0 does not prove hardware swapchain, physical IME or spoken screen-reader behavior. Process counts do not prove attribution to a particular monitor. |
| Android input/effects/HMR — audit branch | [Android lifecycle evidence](android-hmr-lifecycle-evidence.md) records 2,024 host checks, eight widget checks, a 120-swap synthetic JNI soak and a live compiled-Lean Counter module/style reload in one emulator PID. | The [independent Android review](android-hmr-independent-review.md) closes live behavior-change and incompatible-restore refusal gates in one emulator process, repairs JNI NULL-buffer guards, pending-write delivery admission, IME completion and native-view prop rollback, and tests the shared error-row geometry. Nine of ten widget tests pass; the gradient test fails identically on the earlier baseline. Native-view adoption remains an explicit refusal. Physical IME, hardware plugins and TalkBack usability remain unrun. The [focused canvas regression repair](android-canvas-raster-regression.md) now passes both opaque/translucent native-Skia fixtures using the C-selected canvas source; this does not rewrite the earlier nine-pass/one-error widget receipt or establish physical-device behavior. |
| Installer transactions — promoted through main `1259b516` | [Installer repair](installer-transaction-repair.md) records actual POSIX/PowerShell scripts against synthetic archives, malformed-package refusals, rollback hashes and fault injection. Parent independently reproduced the old partial-install defect and its new refusal. | [Independent review](installer-transaction-review.md) exercised an actual Linux package and rollback, plus native macOS loader fixtures and true WinPS/pwsh fixture suites. [PR #2](https://github.com/lakeport/lakeport/pull/2) merged after all nine checks in [run 45078266520](https://github.com/lakeport/lakeport/actions/runs/45078266520) passed, including 21 Linux and 21 Apple Silicon Unix fixture tests and ten tests under each Windows PowerShell engine. Actual packaged macOS/Windows/ARM64 CLI checks remain unrun. Same-authority checksums establish integrity, not independently authenticated publisher identity. Windows junction transactions and first legacy migrations are journaled multi-step operations. |
| Benchmark tooling and fixture readiness — audit branch | [Harness protocol](benchmark-harness-and-measurement-protocol.md) and [capture hardening](benchmark-provenance-capture-hardening.md) test protocol fixtures, negative admission, actual structured child-process capture, source closure binding and immutable CLI snapshots. | Protocol-fixture timings are not Lakeport timings. [Fixture readiness](benchmark-fixture-readiness.md) now records a real Lean fixture build and ten axiom-audited subjects, plus non-final single cold/warm build smokes. The cold smoke included compile-lock contention and manual diagnostic provenance; final validation correctly rejects it. Source-bound observed current CLI capture, interactive HMR and at least 100 samples per edit class remain required. |
| Full proof replay — partial | [Proof replay](lean-proof-audit-replay.md) records 322 modules across 19 of 30 packages and 3,930 non-helper theorem subjects. The [continuation](lean-proof-audit-continuation.md) reconciles the scheduler (59 declared public theorems) and earlier renderer bundles, each passing six kernels with v2 transitive-source bindings. Parent verified both receipts before the indexed base-diff change. | Eleven packages and live initializer canaries remain deferred. The new indexed renderer changes the renderer source closure, so its older receipt is historical and needs a delta replay. Some larger packages hit checker stack/heartbeat limits. Local sandbox setup failed and required-sandbox mode refuses execution. Static theorem counts and parser checks are not kernel replay or C/Wasm/OS conformance. |

## Priorities and measurable gates

Effort labels are planning estimates: **S** is a bounded component repair, **M**
spans a subsystem and its consumers, and **L** spans hosts or deployment boundaries.
They are not elapsed-time promises. Baselines precede performance budgets.

| Priority / work | User impact and effort | Dependencies, risk and acceptance |
| --- | --- | --- |
| P0: proof admission and compiler failure settling | Prevent proof-erased or stale unchecked artifacts from reaching linking/activation; M. | Review exact compiled `.olean` subjects and transitive axiom closure, including cache hits. Reject `sorry`, imported forbidden axioms and forbidden compiler-trust proofs without rejecting harmless comments/strings. Preserve the previous generation after a failed edit; all launched siblings settle before compile locks are released. Productive valid-app witnesses prevent an admission policy that merely rejects everything. |
| P0: host input and lifecycle conformance | Avoid lost drafts, plaintext password leakage, broken readonly behavior and stale callbacks; M–L. | Finish shared error-row geometry, Android effect/IME admission, Windows compilation and browser fallback composition work. Check state, focus, selection, scroll, native-view identity and pending effects on successful, refused and superseded updates. Record synthetic events, simulator and physical input separately. |
| P0: artifact provenance and installer acceptance | Avoid mixed binary/library generations and claims based on stale archives; M. | Bind source/dependency/toolchain inputs and actual final output digests. Tampered logs, binaries, archives, mismatched receipts and partial install packages must fail closed. Exercise upgrade, interrupted migration, recovery and rollback with actual package layout. Preserve foreign files and unrelated processes. |
| P1: actual cold/warm and edit-to-present measurements | Establish where developer time is spent; M. | Follow the [measurement matrix](263-completion-register-and-plan.md#5-baseline-p50p95-edit-to-present-measurement-plan-compile--hmr-latency). Run isolated cold and warm policies without deleting shared caches. Collect at least 100 CSS, view, Lean and target-specific edits with raw samples and phase availability. A double-rAF proxy is not physical scanout; synthetic composition is not hardware IME. Report failures, censored samples, polling granularity and clock uncertainty. |
| P1: cache correctness and automatic work reduction | Reduce redundant compilation/runtime work without app edits; M–L. | The [research register](../research/15-compiler-runtime-wasm-performance.md) separates hypotheses from measurements. The [initializer-cache source review](initializer-cache-review-boundary.md) identifies separate symbol-graph completeness, compiler/header identity and cached-stub checks not established by proof-admission receipts. Challenge initializer side effects/order/failure against the no-tree-shake reference, header/compiler/environment invalidation and corrupt outputs before enabling more reuse. Profile native style rebuilding, projection copying and remaining quadratic renderer work. Require semantic refinement or explicit trusted differential evidence for each optimization. |
| P1: split-Wasm execution | Potentially reduce startup bytes and main-thread work; L, unmeasured. | Current `boot.mjs` has no split-manifest/chunk loading path. `WebBuild.lean` converts manifest errors to null, and individual `WebAssembly.compile` checks do not establish joint instantiation. Implement strict typed manifest admission, digest/import/memory/table/epoch checks, asynchronous settlement and actual compiled-Lean split execution before claiming a startup win. Explicit required splitting must expose failures. No JS or remote semantic fallback. |
| P1: distribution intent and compatibility | Make optimized development artifacts distinguishable from verified distribution artifacts; L. | CLI `--release` currently denotes optimization. APK debug-key verification and Apple ad-hoc signing do not establish production authority. A separate distribution decision must bind final bytes, target and verified signer/provisioning evidence through trusted host verifiers. Exercise the [frontend-first old/new contract matrix](../release-strategy.md), withdrawal, reconnect and rollback. Do not turn an optimized benchmark into an implicit publication request. |
| P2: platform/tooling breadth and cleanup | Make supported paths discoverable and unsupported capabilities explicit; M–L. | Extend CI with actual host/runtime execution where feasible. Inventory hardware adapters and explicit unsupported paths. Keep the [current framework comparison](../research/current-framework-comparison.md) pinned and separate framework gaps from ecosystem breadth. Resolve new doc-ID collisions; never baseline them away. Delete only obsolete owned, unleased artifacts after preserving required receipts. |

The demonstrated automatic placement improvement is narrower than an application
frame-rate improvement: fewer admitted `place` operations and faster measured
native Lean diff workloads do not establish end-to-end UI latency. The [indexed base-diff optimization](renderer-indexed-initial-diff-optimization.md) now proves exact operation/result equality to the earlier emitter using `placeFast`, including malformed-input fallback, and reports 39 native before/after workload cases with 20 measured iterations each. Its independent proof delta and compiled-Wasm/host acceptance remain pending. Initial planning and base construction improve to O(N log N) on valid inputs; placement validation still scans the forest for each move, so the complete emitter has no whole-program O(N log N) guarantee. Compilation and HMR have
their own critical paths and correctness gates; neither inherits the placement
benchmark's speedup.

The [fresh web re-acceptance](web-wasm-browser-hmr-reacceptance.md) records 146 Node checks, nine router checks, Chrome startup/keyed-reorder/native-IME SSE checks and Firefox checks against the corrected JS assets. It repairs an HMR refusal after accepted preserve-value input edits. Its real compiled-Lean seven-class HMR smoke uses two samples and diagnostic manual provenance; final validation rejects it. Those artifacts use the prior 220-module renderer closure and do not contain the new indexed base-diff optimization.

## Managed runtime bootstrap remains a separate gate

The [managed setup reproductions](managed-runtime-bootstrap-findings.md) show that the actual CLI still plans the old release route and accepts a checksum-valid incomplete runtime archive as installed, replacing prior owned-prefix state. This is separate from the merged shell/PowerShell installer repair. The [managed runtime candidate](managed-runtime-bootstrap-repair.md) now adds a shared bundle-v2 contract, strict release routing/checksums/layout, portable SDK packaging and staged activation. It is integrated for review only: final refactored-source compilation, proof replay, fault-injected crash recovery and isolated fresh-project check/build remain pending. Parent review found recovery/journal and compile-lock gaps; fresh-machine setup is not yet accepted.

## Storage compatibility finding and repair under review

At audit revision `223a8068`, the web SQLite adapter lost integer precision in both directions.
`packages/lakeport-plugin-storage/src/LakeportStorage/Sqlite.lean:23` exposes a
Lean `Int`, while `native/web/storage.mjs:235` converts returned `bigint` values
with `Number(v)` and the request handlers parse JSON numbers. A parent protocol
canary passed decimal `9007199254740993` into the actual query handler and returned
that same value as a driver `bigint`; both directions produced `9007199254740992`.
This is adapter-conversion evidence with an injected driver, not a real SQLite
execution or Lean proof. Repair requires a shared exact integer wire contract,
explicit SQLite integer bounds, all-consumer compatibility checks and refusal of
unsupported values before execution.

At `native/web/storage.mjs:269`, capability reporting also infers persistence and
WAL from the presence of `navigator.storage.getDirectory`, and declares
`asyncWorker: true` without checking the injected driver's execution strategy.
An open-only canary driver plus an OPFS accessor that throws was reported as a
persistent WAL backend. Those declarations require conservative admission and
real provider tests; the absence of a bundled provider remains a separate gap.

Commit `7660a342` (audit integration `eef40976`) adds checked Lean codecs and
admission, a V2 signed-64-bit decimal format, host guards and conservative
capability reporting. Parent replay of the original protocol canary now refuses
unsafe V1 input before any driver query, and carries `9007199254740993` exactly
as a V2 BigInt parameter and decimal-string response. This is actual adapter code
with a synthetic contract driver, not real browser SQLite execution. The tranche
also records package-local kernel/axiom checks and a real Linux SQLite roundtrip.
The [independent storage repair](storage-sqlite-independent-review-and-repair.md) now preserves native V1 int64 compatibility, audits 55 Lean theorems, commits durable tests, and executes Linux/Apple/Windows SQLite plus official SQLite-Wasm in Node. Android JVM codec tests pass, while device SQLite and browser OPFS remain unrun. Parent repaired the runner to check finite ancestor cgroup limits, refuse canonical shared-memory scratch, require both compile locks without waiting, require leanchecker, and reject empty cross-decode runs. Five lightweight negative groups pass; a live admission check correctly refused below 16 GiB. The historical engine results do not establish that the original runner enforced raw cgroup headroom.

## Resource and trust boundary

Local heavy jobs require both host `MemAvailable` and cgroup headroom of at least
16 GiB. At 22:14:24 UTC, cgroup headroom was 15.55 GiB despite 41.56 GiB host
availability, so all active delegates were directed to stop launching new local
heavy jobs, settle current work and release idle owned processes. The historical
OOM-kill count remained 11 with zero newly observed kills. Remote Windows/macOS
guards apply independently. No VM resources or bare-metal host settings were changed.

Parent bounded cache management is separate from compiler semantics. An `8G`
agent-cgroup reclaim request at 22:54:20 UTC increased observed raw headroom
from about 13 to 21 GiB and increased swap by about 0.89 GiB. A later `4G`
request at 2026-11-23 00:05:07 UTC accompanied observed headroom growth from
17.37 to 24.75 GiB, with about 0.55 MiB additional swap. These before/after
observations include concurrent agent activity; they are not isolated measurements
of reclaimed file bytes. Neither request changed cgroup limits, global swappiness,
VM resources or project files. OOM kills remained 11. Concurrent build timings
remain non-final and cannot establish controlled performance improvements.

Lean kernel statements cover their actual definitions and assumptions. Runtime
conformance additionally trusts compilation, the selected artifacts, FFI glue,
host APIs and the OS. Sanitizers, browser checks, source hashes and independent
checkers each reduce specific uncertainty; none alone establishes every layer.

## Indexed renderer execution admission

The 23 November execution wave compiled `BaseIndex` and verified the borrowed `FastPlacement` artifact, then stopped under the raw 16 GiB cgroup guard as shared file cache grew. No coherent 221-module SDK, current renderer six-kernel replay, or rebuilt Wasm acceptance result exists yet. The parent preserved the partial artifacts and witness patch, and issued one bounded 8 GiB reclaim request to its own agents cgroup: observed raw headroom rose from 14.95 to 23.46 GiB, swap stayed unchanged, and the OOM-kill counter stayed at 11. Concurrent activity contributes to these deltas; no limits, VM resources, global settings or source files changed. Shared-host performance measurements remain non-final.

## Next integration dependencies

The current renderer execution task owns the guarded local compiler wave. Its coherent 221-module SDK and fresh proof/Wasm receipts are required before combining the final managed-setup source with a new observed CLI build and isolated fresh-project build test. Windows TLS/worker admission and managed-setup transaction recovery have separate independent reviews. Linux secure accessibility still needs a host repair and live rerun; the recorded password leak prevents promotion. Remaining cache-differential, split-loader, final performance matrix, capability/device, distribution-intent and protected authoring-pilot gates remain in scope. Existing historical component evidence is preserved without relabeling it as the new SDK.
