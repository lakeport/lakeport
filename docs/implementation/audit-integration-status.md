# Audit integration status — 2026-11-24

This is an acceptance register for the follow-up work, not a release certificate.
Historical checkpoints include audit branch `3b103ac8`; individual receipts retain their own source and artifact pins. The current library-proof snapshot is based on checked remote
`main` `ec6a273197e9cfaa3921732f7e8ea5cbdc7898fc`; the original audit baseline
remains `850eee9506a25189d43d5612b544fc4492fbc21b`.

The [baseline inventory and roadmap](263-completion-register-and-plan.md) remains
the full scope. An accepted component receipt does not establish that every
consumer was rebuilt, that an installed client was upgraded, or that a physical
device behaves like a simulator. No production deployment or package publication
has been performed by this follow-up.

## Current local checkpoint

The [current library matrix](current-framework-library-proof-matrix.md) now covers all 831 classified library modules: 24 of 29 library-bearing packages pass six kernels, and five retain explicit checker limits. Desktop has no library targets. Standalone harnesses, two example-bound modules and runtime/physical-device gates are separate.

The [current Linux CLI/HMR acceptance](current-linux-cli-hmr-acceptance.md) supersedes the earlier native-emission and positive-HMR queue entries. The [verified eager split startup](verified-eager-split-startup-acceptance.md), [Firefox checks](firefox-verified-split-startup-acceptance.md) and [corrected startup-cost measurements](split-factory-compression-and-startup-cost.md) supersede the historical production split-execution gap. They do not establish progressive loading or a general startup speedup.

## Historical component checkpoint

This page retains historical checkpoints and their original receipt identities.
The following table preserves an earlier component checkpoint. Later sections and
the current checkpoint above supersede its closed queue entries without changing
the original receipt identities.

| Work | Latest completed evidence | Open gate |
| --- | --- | --- |
| Renderer Operations | The [insertion/detach core acceptance](renderer-operations-detach-core-acceptance.md) passes strict compilation/regressions, 462 subjects in six kernels, a coherent 221-module SDK and all 20 native plus 20 linked 1 MiB Wasm workloads. Actual 10,000-node moves/deletion-prepend and direct detach now pass. | Current Web, Linux and Windows component consumers are recorded below, as are fresh CLI/initializer admission and independent replay. Current repaired-SDK Apple acceptance and final delivery/performance remain open. Remaining recursive helpers have no unbounded stack guarantee. |
| Initializer semantic admission | The [production IO component](initializer-production-io-acceptance.md) strictly compiles all CLI consumers and executes physical association, metadata, cache-tamper, target and input-pin controls. The [fresh CLI and semantic corpus](initializer-fresh-cli-and-semantic-corpus-acceptance.md) records a source-bound observed CLI receipt, 14 native plus 14 real-Wasm production differentials and matching emitted C/object bytes from a C-compiled driver using the retained CLI objects. | Fresh-binary setup/recovery, current Web/Linux/Windows component consumers and independent initializer replay are recorded below. User Lean initializer applications, unsupported link-mode controls, current Apple and final delivery remain separate. The rejected historical combined binary remains unadmitted. |
| Managed setup | The [staged functional acceptance](setup-staged-functional-acceptance.md) binds CLI `5fe47e2c`, 33 proof subjects, 14 recovery faults, 22 malformed-bundle cases, current-221 packaging, eleven archive attacks, installation/readiness/lock cases, isolated init/check and a resumed successful 3,018,482-byte Wasm build. Actual Node codec tests pass on that Wasm. | This is recorded stage composition, not a green monolithic replay or fresh internet toolchain/Tailwind installation. Initializer analysis took 389.265 seconds before retaining the reference; the [reference preflight component](initializer-reference-preflight-acceptance.md) now strictly compiles and preserves all 28 productive corpus C/object outputs. Fresh CLI `caba6ed9` now passes strict observed provenance, 14 recovery faults and the same installed-project build: initializer time 389.265 → 0.365 seconds, identical Wasm, actual Node codec PASS. These are warm single-run observations; current multi-app/browser/host integration remains pending. Current app/browser/cross-host and final performance/delivery gates remain separate. |
| Current Web consumers | The [current Web acceptance](current-web-cli-sdk-acceptance.md) records three new Wasm consumers, 160 Node checks, router 9/9, Chrome startup 8/8/keyed 7/7/HMR 2/2, Firefox 4/4, production-app linked loop/callgraph checks, and three-route CLI SSG with strict split-file/receipt parity. | Named O3 keyed codegen remains unestablished. The [split execution probe](current-split-runtime-execution-gap.md) confirms production startup uses the monolithic file; experimental eager joint modules match five route transcripts, while missing-secondary initialization fails. Production split execution, current Apple, final statistics and main/delivery integration remain separate; current Linux and Windows component acceptance is recorded below. |
| Compiler coordination | The [lock IO acceptance](compiler-lock-io-acceptance.md) strictly compiles the shared runner and executes contention, exception-release, missing-tool and disk-path refusal tests. Both canonical locks now use nonblocking acquisition; missing tools cannot run an unlocked callback. | The fresh CLI and production observer integration are recorded above; final end-to-end contention/build regressions remain separate. |
| Initializer physical observer IO | The [observer acceptance](initializer-observer-io-acceptance.md) strictly compiles the current module and passes fourteen real native/Wasm association, effectful-classification and refusal cases. Actual recipe/dependency/tool observations are retained; verified duplicate retirement enabled fresh admission after the historical resource halt. | Production integration and bounded differentials are recorded above. This observer receipt alone does not mint planner admission; other targets and full consumer integration remain separate. |
| Initializer object metadata | The [metadata inspector acceptance](initializer-object-metadata-acceptance.md) passes all 442 current SDK objects, thirteen fixture-object cases, malformed-input controls and three actual guard proofs. Real ELF/Wasm constructor metadata and a renamed typed ELF constructor are refused. | Object decoding is not fully proved; six-kernel replay, receipt/production integration, other targets and full CLI admission remain open. |
| Linux password lifecycle and IME/HMR | The [compiled lifecycle wave](linux-password-lifecycle-ime-hmr-acceptance.md) retains its sanitizer/HMR evidence. The [current repaired-SDK consumer](current-linux-sdk-consumer-acceptance.md) now passes fresh GTK host/shared-C compilation, headless startup, all eight in-process checks and live X11/AT-SPI2 conformance with the insertion/detach SDK. | Generated fixture C is explicitly reused; current CLI native emission, current-SDK positive HMR, physical IME and spoken Orca remain separate gates. Windows current-SDK component acceptance is recorded below; Apple remains open. |

## Verified eager split startup — 24 November

The [final local acceptance](verified-eager-split-startup-acceptance.md) binds
observed CLI `856b937a` to source `9a1a4a68`, exact runtime inputs and the current
221-module SDK. Four-route split SSG, two actual Node tests and eleven Chromium
checks pass, including the unchanged emitted page with shipped runtime files and
zero monolithic Wasm requests. Old/new CLI/frontend compatibility and automatic
ordinary startup pass real compiled-Lean counter checks. The factory and complete
initialization closure are hash-pinned; both partitions install eagerly.

PR 9 merged as `9d7a408c`, with the exact tested tree. The subsequent
[Firefox acceptance](firefox-verified-split-startup-acceptance.md) passes 8/8
real Gecko checks, including stalled-secondary cancellation before navigation.

This supersedes the historical production-execution gap above for explicit split
requests. It does not establish progressive loading, general semantic equivalence,
other-browser/host acceptance, latency gains or final delivery. The same note
records resource halts, intermediate identities, skipped optional probes and the
7.5 GiB obsolete compiler-output retirement without rewriting old receipts.

## Split startup measurement and factory compression — 24 November

The [source-bound compression repair and cost comparison](split-factory-compression-and-startup-cost.md)
records strict Lean compilation, observed CLI `cdb7833d`, exact gzip/Brotli bytes,
fresh SSG, Node 2/2, Chromium 11/11, Firefox 8/8 and 100 samples per mode/cache
cohort (400 navigations) before and after the producer repair. Compression now
precedes immutable alias creation, saving 115,810 factory response-body bytes.
The corrected eager split remains slower/larger in this one-app loopback setup;
no automatic progressive activation or performance gain is admitted. Independent
progressive boundaries, activation proofs and multi-app/device performance remain
open. Existing historical source/binary receipts keep their own identities.

## Current Linux CLI and live HMR — 24 November

The [current Linux acceptance](current-linux-cli-hmr-acceptance.md) now freshly
emits four compiled-Lean variants using observed CLI `cdb7833d` and the repaired
221-module SDK. All six live GTK HMR checks pass, including incompatible refusal,
newest-only cutover, state/focus/selection preservation, synthetic IME deferral
and new compiled +5/+2 behavior. A separate full `build linux`, ELF smoke and
headless render pass; all four Gen1 C units match the live HMR fixture exactly.
About 977 MiB of exact private SDK duplicates were retired with restoration hashes.

The Apple VM is reachable with Xcode installed, but a new read-only admission
check reports 13.92 GiB conservative available RAM below the 16 GiB floor. No
remote compilation or device mutation was attempted. Physical IME/screen readers,
Apple acceptance and final release/performance remain separate open gates.

## Current Windows and hosted integration checkpoint

The [current repaired-SDK Windows component](current-windows-sdk-consumer-acceptance.md)
passes a fresh 221-member AMD64 COFF cache and compiled-Lean host suites: 141
conformance, 21 wrong-runtime, 17 Unicode/reuse and 291 negative checks, plus
11 Windows-kernel axiom subjects. All nine hosted CI jobs passed at `3b92cffe`,
including Windows x64/macOS ARM64 CLI builds and hosted storage. PR 7 merged at
`0db984c6`; PR 8 subsequently merged the locally accepted required-split repair at
`2e37827d`. Their later hosted jobs were refused before startup by GitHub's
account payment/spending-limit gate; this is not a current hosted CI pass.
The named initializer replay is recorded below. Apple current repaired-SDK
acceptance, production split loading and final delivery/performance remain open.
A subsequent archive-retention transfer continued after a failed disk precheck;
the linked acceptance note records this resource-policy violation and verified
remote retention/local duplicate cleanup separately from passing compiler runs.

## Required split and current Linux CLI checkpoint — 24 November

The [required-split acceptance](required-split-admission-component.md) records
observed coherent Linux CLI `eefe5409`, exact retained-manifest/input binding,
seven interpreter/native emitter cases, the real Binaryen framework check,
actual application eager/split artifact generation, propagated explicit and
configured split-tool failures, and the no-split override. The merged tree
matches tested head `93ccc8ad`; strict receipt verification passes on merged
main by exact input closure reuse. `--version` now reports `native` rather than
mislabeling Windows PE as ELF. Native Windows execution remains attached to its
[earlier component](native-windows-current-cli-acceptance.md), not this new binary.
Production startup still uses the monolithic module. Artifact splitting does not
close progressive split execution, joint instantiation, independent replay of
the new three guard terms, or new cross-host CLI rebuild gates.

The superseded Linux CLI compiler cache is retained as a verified local compressed
archive, with every member's SHA-256 and original path in
`initializer-reference-cli-20261123/superseded-build-relocation.json`. Restore it
before replaying historical compiler stages. The current coherent build cache is
`split-required-admission-20261124/cli-capture-v1/build`. Completed disposable
application/Emscripten test caches were retired with hashes in
`task-cache-cleanup-20261124/completed-split-tests-retirement.json`; sources,
generated C, Wasm outputs, logs and receipts remain. Historical receipt bytes
were not rewritten. No package publication or deployment occurred.

## Initializer independent replay checkpoint — 24 November

The [independent initializer replay](initializer-independent-kernel-replay.md)
passes all 201 inspected non-helper subjects across seven production modules in
six kernels, with four transitive repository source dependencies. The retained
37 MB export and bundle pass transitive-source/export re-verification. Two prior
disk-guard halts remain recorded; the final stage reused the verified export and
ran all six checkers. Required sandbox verification still fails closed on this
host. Verified owned cleanup/remote relocation recovered local space without
rewriting historical receipts; restoration journals are required before old replay.
This closes the named initializer logical replay gate, not C/compiler/IO trust,
production split loading, current Apple host or final delivery/performance gates.

## Split-loader research follow-up

The [hash-pinned eager candidate](split-wasm-verified-loader-candidate.md) passes
40 controlled cases and a guarded actual Windows/Node compiled-Lean differential:
all 17 mapped slots are patched before initialization, five message/tree transcripts
match the monolithic reference, and missing/corrupt secondary responses fail without
fallback. It is test-only and eagerly loads both partitions. Shipped runtime/CLI
asset bytes and production page loading are unchanged; progressive loading,
shared Lean validation/proofs, browser/HMR and performance admission remain open.

## Larger renderer sample capture

The [Windows Node comparison](renderer-compare-windows-100.md) retains 100 paired
observations for each of 22 workloads (4,400 timings), with exact workload/checksum
admission, full raw samples and empirical p50/p95. The reused source-bound Wasm
and pre/post Node executable hashes are retained. Fixed prior-first order, one
warmup, one process and uncontrolled JIT/GC/host effects keep this diagnostic;
final application/build/statistical non-regression admission remains open.

## Authorized resource retirement and local follow-up

Russell confirmed the Lakeport HMR emulator was obsolete. T3 device shutdown and
retirement of only its task-owned writable state/snapshots and exact registration
recovered about 3.25 GiB; private recreation configuration, shared Android SDK/system
images and parent test evidence remain. Other devices were untouched. With a small
output reserve, the [split candidate](split-wasm-verified-loader-candidate.md)
then passed its actual five-route/failure gate locally on Linux Node 22.23.4 as
well as Windows Node 24.22.2. It remains test-only, eager and unproved for general
production activation; no production runtime bytes changed.

## Current CLI bounded regression follow-up

The [current-binary filter acceptance](current-cli-bounded-filter-acceptance.md)
passes 39 cases across eleven exact filters: bounded CSS/LPCS/TSX, utility,
project/pipeline, native-input fixtures, real Binaryen emission and plain plus
ASan/UBSan native CLI I/O using observed CLI `caba6ed9`, with strict receipt/input/runtime/retained
manifest verification. This replaces older-binary-only coverage for those cases;
it is not a new unfiltered framework pass. A subsequent actual-Lean Linux Node
replay also passes the split candidate's reader-cancellation revision. The same
note records lossless remote retention/restoration of ten historical proof
exports; historical receipt paths are unchanged, but those exports require
restoration before replay. Current Operations and initializer inputs remain local.

## Historical component evidence and promotion boundaries

| Work | What the receipts establish | Remaining acceptance gate |
| --- | --- | --- |
| Startup failure settlement and CI foundation, promoted through `main` `81f92169` | [Independent startup/CI review](review-startup-and-ci-gates.md) records executable loader failures, cancellation, real Chromium checks, and local workflow-script checks. [CI docs hygiene](ci-docs-hygiene-gate.md) adds negative link/fragment/baseline fixtures. | Hosted runner execution and publication behavior must be checked on each promoted revision. Local shell evaluation is not GitHub Actions runtime parity. Firefox/Safari are separate gates. |
| Runtime atomics, codec pinning, retirement — audit branch | [Runtime repair](264-runtime-codec-thread-safety-evidence.md) and [integration challenge](266-runtime-renderer-integration-validation.md) cover Linux sanitizer/thread tests, Windows console tests at their named revision, and fresh compiled-Lean Wasm codec execution. | Call-duration pinning does not lease returned raw pointers. Callers must serialize mutation/disposal while using borrowed buffers. Later C repairs need corresponding Windows/Apple/Android consumer verification. |
| Keyed placement — audit branch | [Optimization](265-keyed-placement-optimization.md) and [integration validation](266-runtime-renderer-integration-validation.md) bind actual Lean placement definitions, validator/refinement theorems, native benchmarks, and a freshly linked Wasm browser fixture. | The planner is not universally proved optimal; the executed validator admits a correct candidate or uses the proved Lean reference path. DOM/OS behavior is outside the logical forest theorem. [Web acceptance](web-publication-ssg-browser-acceptance.md) adds anchored fallback moves, fresh workspace-board/SSG and Chromium/Firefox checks. Unsupported composition moves terminate the session; runtime host exceptions can leave partial DOM. Independent publication review and Safari/physical IME remain gates. |
| Compiler scheduling — component acceptance passed, combined build pending | The [final CLI gate run](cli-final-acceptance-gates.md) uses Lean’s official header parser after 15 valid-file counterexamples, passes 39 differential parser cases and all seven targeted final-binary admission/build gates. The [independent CLI review](cli-acceptance-audit-review.md) repairs private-companion/generated-C cache tampering and cyclic axiom traversal. | The observed CLI receipt binds its original source/input closure and previous 220-module SDK manifest. It does not cover the later managed-setup changes in this checkout. A combined CLI rebuild and observed receipt under the current SDK remain required. A parent follow-up passes 36 additional bounded unit cases on the original binary (38/50 cases including its earlier two filters); 12 remain unrun on that binary. The later 221-module Wasm checks separately bind the borrowed CLI and new SDK components. |
| Initializer caches and pruning — historical recipe rejected pending reconciliation | The [independent source/lightweight review](initializer-cache-independent-review.md) identifies target-inference, initializer-phase/order/symbol, cache/artifact binding, publication and harness gaps in the prepared patch. Six lightweight counterexamples and thirteen fixture groups are recorded; no compiler was launched by that review. Parent repair of the lexical/ownership checker now passes 24 fixture groups and rejects seven demonstrated source/scope bypasses, without closing a semantic or compiled gate. | The existing combined CLI owner has the findings. Reconcile them against its actual candidate, preserve supported observable initializer behavior, bind retained test objects to the observed build, isolate runtime cache IO, and execute real Linux/Wasm enabled-versus-disabled differentials. A boundary divergence or an extracted AWK check cannot substitute for actual Lean-planner equivalence. |
| Managed runtime setup — rejected candidate awaiting compiled repair | The [independent review](managed-runtime-bootstrap-independent-review.md) confirms recovery/lock/config/readiness defects in the initial candidate and empirically rejects malformed archive formats and shared-memory path escapes. Tested packager repairs are integrated; proposed Lean transaction/admission repairs remain preserved as unapplied patches. | Compile and kernel-check the repaired Setup source, including the [additional recovery-retry correction](managed-runtime-recovery-retry-review.md), run recovery/fault-injection tests, and complete isolated fresh-project init → check → web build with the coherent SDK. Earlier pre-refactor Tests 1–5 do not establish the final source. Neither same-authority checksums nor unsigned local receipts establish independent publisher authenticity. |
| Apple hybrid host — current-221 archives verified; closeout pending | The [current Apple receipt](apple-current221-sdk-acceptance.md) records fresh macOS/iOS Simulator framework archives, 74 unit and 57 AppKit checks, and post-link indexed-renderer attribution with explicitly reused fixture C and pinned runtime libraries. Parent directly verifies all 442 Mach-O object hashes against compilation receipts and original 121 Apple / 77 shared source hashes. The first live current-221 portrait is recorded. The [retention checkpoint](apple-current221-artifact-retention-closeout.md) hardens the standalone verifier/runner (disk-spooled owned-pgid watchdog, targeted Darwin `ps -g` RSS tracking, streaming `otool -tV` verification, strict new `--out`, pinned digests; 20/20 unit tests PASS on Linux and `macos-vm`) and cleanly shuts down the leftover owned `iPhone 17` simulator via T3 device tools. | Four added verifier challenges exposed false passes and are repaired; twenty historical lightweight groups pass on Linux and `macos-vm`; parent failure-path repairs and single-attempt cleanup now pass twenty-four groups on both Linux and Darwin. The follow-up remote conformance run halted fail-closed before creating output (`macos-vm` conservative free RAM `15.84 GiB` / `66% < 16.00 GiB` floor due to unowned simulators and builds). Once `macos-vm` clears `>= 16.00 GiB`, fresh execution must retain executables, maps, nm and raw disassembly for offline replay and complete live iOS Steps 1–6 via a bound device session. Physical ARM64, production signing, hardware CJK IME and spoken VoiceOver remain unrun. |
| Linux GTK host — recorded redaction pass; lifecycle acceptance withheld | The [recorded password acceptance](linux-gtk-password-accessibility-acceptance.md) replaces raw GtkText with a zero-child redacting surface and records live plain/sanitized AT-SPI probes, five host regressions, 219/221 compiled-Lean conformance and actual-Lean HMR. Parent checks the documented source/output/receipt/screenshot hashes and strict proof logs. | The [independent source review](linux-gtk-password-surface-independent-review.md) finds a conditional teardown callback lifetime hazard, stale asynchronous paste, caret-color and input-state defects. Its SHA-bound C/test correction remains unapplied and uncompiled. Runner stderr/source-inventory and event-payload checks are tightened; eleven lightweight groups pass, not a new C/runtime gate. Run the Linux compile/sanitizer/live wave after the combined CLI reservation, including native-input preedit/HMR and actual GCC user-header dependency capture, before broad promotion. A conservative source-snapshot/dependency verifier is now wired into the three runners (five fixture groups pass), but its real compiler capture is unrun. Physical Orca/IBus/Fcitx/compositor gates remain unrun. |
| Windows host — current-221 component accepted on audit branch | The [loader identity repair](windows-hmr-loader-identity-repair.md) reproduces and closes matching-shape TLS callback, dynamic TLS constructor, wrong preloaded runtime and inspect/load replacement flaws. Both 177- and current-221 SDK runs pass 141 compiled-Lean Session 0 checks, 21 wrong-runtime, 17 Unicode/reuse, 291 negative checks and eleven fixture axiom audits; normal retired DLLs genuinely unmap/delete. MSVC plain/ASan and 120-swap soaks pass. Parent verifies ten source hashes, raw completion markers and recorded 221-COFF/axiom receipts, plus six lightweight negative groups. | The callback verifier is a pinned-toolchain structural classifier, not a native DLL sandbox. This SDK precedes the prepared renderer tail repair. Physical DXGI/DPI/CJK IME and Narrator/NVDA remain unrun; Session 0 TextPattern remains limited. The [configuration-refusal runner hardening](windows-config-refusal-runner-hardening.md) passes six Linux controlled-fixture groups with owned-copy isolation, a positive PNG witness and bounded process lifetimes; fresh-chat Windows execution remains unrun. |
| Android input/effects/HMR — audit branch | [Android lifecycle evidence](android-hmr-lifecycle-evidence.md) records 2,024 host checks, eight widget checks, a 120-swap synthetic JNI soak and a live compiled-Lean Counter module/style reload in one emulator PID. | The [independent Android review](android-hmr-independent-review.md) closes live behavior-change and incompatible-restore refusal gates in one emulator process, repairs JNI NULL-buffer guards, pending-write delivery admission, IME completion and native-view prop rollback, and tests the shared error-row geometry. Nine of ten widget tests pass; the gradient test fails identically on the earlier baseline. Native-view adoption remains an explicit refusal. Physical IME, hardware plugins and TalkBack usability remain unrun. The [focused canvas regression repair](android-canvas-raster-regression.md) now passes both opaque/translucent native-Skia fixtures using the C-selected canvas source; this does not rewrite the earlier nine-pass/one-error widget receipt or establish physical-device behavior. |
| Installer transactions — promoted through main `1259b516` | [Installer repair](installer-transaction-repair.md) records actual POSIX/PowerShell scripts against synthetic archives, malformed-package refusals, rollback hashes and fault injection. Parent independently reproduced the old partial-install defect and its new refusal. | [Independent review](installer-transaction-review.md) exercised an actual Linux package and rollback, plus native macOS loader fixtures and true WinPS/pwsh fixture suites. [PR #2](https://github.com/lakeport/lakeport/pull/2) merged after all nine checks in [run 45078266520](https://github.com/lakeport/lakeport/actions/runs/45078266520) passed, including 21 Linux and 21 Apple Silicon Unix fixture tests and ten tests under each Windows PowerShell engine. Actual packaged macOS/Windows/ARM64 CLI checks remain unrun. Same-authority checksums establish integrity, not independently authenticated publisher identity. Windows junction transactions and first legacy migrations are journaled multi-step operations. |
| npm pack coordination — promoted through main `b9569bc6` | [npm delivery and lock boundary](npm-offline-delivery-and-locks.md) records canonical compile-lock order, disk-backed scratch and four recording-compiler/real-lock refusal fixtures. [PR #3](https://github.com/lakeport/lakeport/pull/3) merged after all nine checks in [run 45089936154](https://github.com/lakeport/lakeport/actions/runs/45089936154) passed; its npm safety step was verified completed/success. The checked PR tree equals the merge tree. | This promotes four npm pack/fixture/CI/documentation files only. The separate actual offline npm smoke used a reused binary; current managed SDK setup, non-Linux package execution, signing and publication are not established by these fixtures. The main checkout fast-forward preserved all 61 unrelated tracked file hashes, status entries and binary diff exactly. No npm publication or deployment occurred. |
| Benchmark tooling and fixture readiness — audit branch | [Harness protocol](benchmark-harness-and-measurement-protocol.md) and [capture hardening](benchmark-provenance-capture-hardening.md) test protocol fixtures, negative admission, actual structured child-process capture, source closure binding and immutable CLI snapshots. | Protocol-fixture timings are not Lakeport timings. [Fixture readiness](benchmark-fixture-readiness.md) now records a real Lean fixture build and ten axiom-audited subjects, plus non-final single cold/warm build smokes. The cold smoke included compile-lock contention and manual diagnostic provenance; final validation correctly rejects it. Source-bound observed current CLI capture, interactive HMR and at least 100 samples per edit class remain required. |
| Full proof replay — partial | [Historical replay](lean-proof-audit-replay.md) records 322 modules across 19 of 30 packages and 3,930 non-helper theorem subjects. The [continuation](lean-proof-audit-continuation.md) reconciles the scheduler. The [current delta](renderer-indexed-base-diff-replay-and-sdk-acceptance.md) passes six kernels for 243 renderer target declarations and 110 storage non-helper theorems, with transitive-source/export receipts verified against the integrated checkout. | The older renderer receipt remains historical; the new delta supplies its replacement for the indexed sources. Ten other previously deferred packages, standalone harnesses and live initializer canaries remain incomplete. The [command-status repair](proof-audit-command-admission.md) now rejects unknown/empty requests and returns non-zero for failed requested checks; its fifteen lightweight groups do not add logical replay coverage. Some larger packages hit checker stack/heartbeat limits. Required-sandbox execution fails closed on this host. These logical checks do not verify C/Wasm/OS conformance. |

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
native Lean diff workloads do not establish end-to-end UI latency. The [indexed base-diff optimization](renderer-indexed-initial-diff-optimization.md) now proves exact operation/result equality to the earlier emitter using `placeFast`, including malformed-input fallback, and reports 39 native before/after workload cases with 20 measured iterations each. The [current renderer replay and SDK acceptance](renderer-indexed-base-diff-replay-and-sdk-acceptance.md) now verifies 243 target declarations through six independent kernels, a coherent 221-module closure, new Wasm apps and Node/SSG/Chrome/Firefox checks. The subsequent [tail-recursive repair](renderer-tailrec-baseindex-acceptance.md) closes the reproduced 10,000-sibling property-update failure and supplies a fresh source-bound 221-module closure. The subsequent [Operations core acceptance](renderer-operations-detach-core-acceptance.md) closes the reproduced insertion and detach stack failures and passes all seven full flat cases at 10,000 siblings under an actually linked 1 MiB stack. Current application/browser and cross-host re-acceptance against that newest closure remain pending; larger full-forest cases and other recursive helpers are not covered by the BaseIndex-only 50,000-node pass. Initial planning and base construction improve to O(N log N) on valid inputs; placement validation still scans the forest for each move, so the complete emitter has no whole-program O(N log N) guarantee. Compilation and HMR have
their own critical paths and correctness gates; neither inherits the placement
benchmark's speedup.

The [fresh web re-acceptance](web-wasm-browser-hmr-reacceptance.md) records 146 Node checks, nine router checks, Chrome startup/keyed-reorder/native-IME SSE checks and Firefox checks against the corrected JS assets. It repairs an HMR refusal after accepted preserve-value input edits. Its real compiled-Lean seven-class HMR smoke uses two samples and diagnostic manual provenance; final validation rejects it. Those original artifacts use the prior 220-module renderer closure. The later [221-module acceptance](renderer-indexed-base-diff-replay-and-sdk-acceptance.md) rebuilt the apps and reran the Node and browser suites with the indexed renderer; its borrowed CLI and prior build receipt retain their separate component identities. The two-sample HMR timing run remains non-final.

## Managed runtime bootstrap remains a separate gate

The [managed setup reproductions](managed-runtime-bootstrap-findings.md) show that the actual CLI still plans the old release route and accepts a checksum-valid incomplete runtime archive as installed, replacing prior owned-prefix state. This is separate from the merged shell/PowerShell installer repair. The [managed runtime candidate](managed-runtime-bootstrap-repair.md) now adds a shared bundle-v2 contract, strict release routing/checksums/layout, portable SDK packaging and staged activation. It is integrated for review only: final refactored-source compilation, proof replay, fault-injected crash recovery and isolated fresh-project check/build remain pending. The [independent setup review](managed-runtime-bootstrap-independent-review.md) confirms recovery/journal, compile-lock, archive-format and readiness-coherence gaps. Its tested packager repair is integrated; Lean/contract/test repairs remain unapplied patches pending the next compiler wave. Parent added exact closure-member equality and focused timeout cleanup tests, while the full SDK package rerun was censored at its original 60-second deadline. Fresh-machine setup is not yet accepted.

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

The 23 November execution wave compiled `BaseIndex` and verified the borrowed `FastPlacement` artifact, then stopped under the raw 16 GiB cgroup guard as shared file cache grew. That halted wave produced no coherent 221-module SDK, current renderer six-kernel replay or rebuilt Wasm acceptance result. The parent preserved the partial artifacts and witness patch, and issued one bounded 8 GiB reclaim request to its own agents cgroup: observed raw headroom rose from 14.95 to 23.46 GiB, swap stayed unchanged, and the OOM-kill counter stayed at 11. Concurrent activity contributes to these deltas; no limits, VM resources, global settings or source files changed. Shared-host performance measurements remain non-final.

## Next integration dependencies

The renderer and Linux password acceptance waves have completed and released their compile locks. The combined managed-setup and initializer-cache CLI wave now has the exclusive local compiler reservation, including a new observed build receipt, kernel checks, recovery faults and isolated fresh-project build. Windows loader-identity repair is integrated after parent source/receipt review. Apple archives pass direct object-hash inspection, but strengthened post-link replay and interrupted live steps still require a fresh remote closeout with retained artifacts. A [source-only tail-recursive renderer repair](renderer-tail-recursive-base-index-prep.md) and guarded diagnostic stress runner are prepared for the reproduced 1 MiB Wasm stack overflow; the [independent recipe review](renderer-tailrec-independent-source-review.md) identifies a reference-helper reduction concern and stress/provenance defects, with a SHA-bound unapplied companion correction; changing those Lean sources will require a fresh proof delta and SDK rebuild before their consumers can claim acceptance. Remaining split-loader, final performance matrix, capability/device, distribution-intent and protected authoring-pilot gates remain in scope. Historical component evidence retains its original identity.

## Successful renderer resume and next host wave

The resumed task now supplies a coherent 221-module Entry2+Style closure: 133 verified unchanged modules were reused and 88 were freshly compiled, with all generated C and native/Wasm objects retained. Parent verification against the integrated checkout passes both the current renderer and storage transitive-source/export receipts (six kernels each), and `verify-runtime-closure.py` reports 221 current modules. Renderer regression checks cover 52 indexed-diff and 48 placement axiom subjects; the storage package replay covers 110 non-helper declarations across three modules. This does not re-audit every package.

Current Wasm/Node/SSG/browser component gates pass under the new SDK. The 1 MiB stack stress found a failure at 10,000 flat siblings in the indexed property-update traversal; it remains a concrete runtime repair item, not an unsupported all-size correctness claim. Smaller tested flat sizes and depth 5,000 passed. Ten-sample comparative native/Wasm measurements are bounded microbenchmarks, not final application latency/FPS or the required 100-sample matrix.

The first [Linux password acceptance](linux-gtk-password-accessibility-acceptance.md) subsequently passed compiled, sanitizer and live AT-SPI checks using the zero-child surface. The later [independent source review](linux-gtk-password-surface-independent-review.md) found conditional callback-lifetime and stale-paste defects and prepared an unapplied correction. Its repair wave is queued **after** the currently reserved combined CLI wave and **before** renderer tail-recursion acceptance. Broad lifecycle acceptance remains withheld; the earlier redaction receipts retain their exact revision and scope.

## Benchmark sample admission follow-up

The [benchmark harness](../../tools/benchmarks/README.md#sample-set-admission)
now rejects empty/unknown/duplicate requested classes, unrequested raw records,
malformed counts, negative/unsafe/noncontiguous indices, and successful build
labels inconsistent with exit/timeout fields. Four new negative groups fail
against the prior validator and pass after repair. The complete selected
validator/provenance fixture suites pass 27 groups without compiler or browser
execution. The retained two-sample web smoke still validates diagnostically with
its manual-receipt/runtime-drift warnings and still fails final admission. This
is validator coverage, not a new performance measurement or final matrix pass.

## Hosted storage promotion and proof-source follow-up

[Storage PR 4](https://github.com/lakeport/lakeport/pull/4) merged as
`5b2563c7` after all nine hosted checks passed. Its retained component receipt
binds GitHub's test merge `e61c9c5c` (parents `b9569bc6` and `051d101e`), not a
relabeled audit checkout. Parent verification matched all 41 source hashes and
571 output hashes, checked 55 printed axiom-policy subjects, confirmed real
SQLite-Wasm execution with 12/12 tests and zero skips, and retained five Linux
plus four Web exact Lean decodes. Linux ran ASan/UBSan; browser OPFS/Worker and
Android-device SQLite remain unrun. The first failed hosted attempt is preserved.
Receipt SHA-256: `3746ea18d681561644974696783a34289066dd4f8a1216025333d94131c270f1`.

The separate [proof-audit source-binding review](proof-audit-header-source-binding-review.md)
records four observed Python header-scanner failures and the absence of a
compiled-import closure cross-check. A compiled stale-cache reproduction and
official-parser repair remain open; these controls do not add kernel coverage
or invalidate historical receipts by themselves.

The [renderer stress runner follow-up](renderer-tailrec-stress-runner-admission.md)
adds private Emscripten cache copies, selected input/product snapshots, linked
Wasm stack-bound checks, post-GC symbol requirements and complete timed-workload
admission. Nine controlled Python groups and a command-plan dry run pass. Actual
compiler/export compatibility, the queued Lean repair, six-kernel replay, fresh
SDK and native/Wasm/browser execution remain unrun in this follow-up.

The [proof-audit companion-cache follow-up](proof-audit-companion-cache-admission.md)
reproduces admission of corrupt synthetic private bytes under the old borrow
policy, then binds all split-module artifacts and dependency companion hashes
in versioned cache metadata. Legacy metadata is a miss; historical caches are
preserved read-only. Seven cache fixture groups plus the existing command and
resource tests pass (22 total). Actual Lean cold/warm/tamper rebuild and fresh
logical replay remain pending, using a new writable cache rather than upgrading
historical metadata in place.

The [next placement-validation experiment](../research/renderer-placement-validation-next-experiment.md)
reconciles the original performance research with the current indexed renderer.
Parent reverified all 44 retained native/Wasm comparison rows and raw medians,
without launching another benchmark. The proposed same-parent planner proof
could avoid repeated reference replay; it is unimplemented. The note also
distinguishes configured Emscripten data-stack bounds from VM call-stack limits;
the retained recursive failure does not identify which stack exhausted.

The [official-header repair preparation](proof-audit-official-header-repair-preparation.md)
adds five pure metadata-admission fixture groups and preserves a separate
SHA-bound Lean/Python integration patch. The patch uses the official parser and
compiled import metadata, but is unapplied and uncompiled. The live scanner gap
remains open until parser, stale-cache, source-inventory and replay acceptance.

The [official storage-driver context follow-up](storage-official-driver-capability-context.md)
reproduces configured persistence/worker claims despite unconditional in-memory,
main-thread execution. The bounded JS repair downgrades those contradictions and
rejects volatile resolver paths for persistent named databases. Five controlled
Node groups and 11 web contract cases pass; the real engine is explicitly
skipped locally. Hosted real-provider re-acceptance remains pending. Configured
VFS/persistence/WAL metadata remains caller-declared; no OPFS proof is implied.

The [independent Python evidence review](python-evidence-cache-independent-review.md)
found and repaired transitive cache-key/memo drift, stale companions after a
recompile, borrow destination handling, incomplete Mode 5 stdout admission and
mutable/invalid Wasm stack-bound metadata. Integrated review commit `8229c1ba`
passes parent reruns of 30 proof-audit and 10 renderer fixture groups. Six
SHA-verified before/after controls flip from accepting to rejecting their bad
cases. The official-header candidate is separately reconciled in an unapplied
patch; all Lean/codegen/kernel/SDK/Wasm/browser gates retain their open status.

The [public authoring-pilot preparation](../../tools/authoring-pilot/README.md)
now defines separate P05/P06/P18/P20 calibration briefs, public witnesses and
five bad-variant outlines each. Five structure-check controls pass, while
protected-run admission always refuses. Hidden oracles, executable mutants,
evaluator isolation, frozen equal budgets and actual compiled app/agent runs
remain unrun. Shared worktrees do not provide hidden-test confidentiality; no
authorability, comparative quality or productivity claim follows from this prep.

[Storage context PR 5](https://github.com/lakeport/lakeport/pull/5) merged as
`4cf66f38` after all nine hosted checks passed. Parent verification matched all
42 source and 572 retained output hashes, including five controlled capability
tests, 12 real SQLite-Wasm tests with zero skips, 55 printed axiom-policy
subjects and nine exact Linux/Web Lean decodes. Receipt SHA-256:
`af679976c65f6f8b8468ecebc05b0740292e17d630496145d8a8d4bd83a6b8d1`.
It retains GitHub test-merge `1f8b947d` (parents `5b2563c7` and `4b89654a`);
no historical receipt is relabeled. Local `main` was fast-forwarded while all
63 unrelated status entries and their byte hashes/diffs were preserved. The
clean owned promotion checkout was removed after verifying the receipt-bound
sources against `main`; its branch, commits and raw artifacts remain retained.
Actual browser OPFS/worker, Android-device SQLite and fresh Apple/Windows storage
runtime reruns are outside this hosted component result.

## Browser SQLite OPFS acceptance candidate

The [browser OPFS worker preparation](storage-browser-opfs-worker-acceptance-prep.md)
adds explicit registered-VFS selection and an actual pinned-provider Chromium
Dedicated Worker test with close/reopen persistence across fresh workers. Parent
review passes fifteen Node controlled groups and nine Python fixture groups.
[PR #6](https://github.com/lakeport/lakeport/pull/6), head `ed18a9a6`, is scoped
from main `4cf66f38` and awaits hosted Linux/Node/Lean/browser acceptance. Real
OPFS execution remains unrun at this checkpoint; no persistence, crash-durability,
WAL or all-platform readiness conclusion is inferred from controlled doubles.

The [native Linux IME guard preparation](linux-native-ime-hmr-guard-preparation.md)
adds a separately hashed unapplied companion to the password lifecycle review:
HMR must observe mounted GtkText/GtkTextView/password preedit as well as the
fallback context. Its C tests and real composition/HMR behavior remain unrun.

The combined CLI wave returned `9ce1362e` with an independently verified observed
binary receipt and reported setup/recovery/cache/differential results. Parent
[source and retained-trace review](combined-cli-parent-admission-review.md)
blocks promotion: two divergent initializer fixtures are classified refused by
the Python harness rather than an observed production decision, and independent
sibling call order remains lexicographic. The candidate is not integrated or
promoted; historical receipts remain unchanged.

The [runtime archive fixture repair](runtime-bundle-archive-fixture-repair.md)
now allows the long module names that previously prevented construction of the
packager's mutation cases. Six lightweight groups pass against the production
archive inspector; full SDK packaging replay remains unrun after this change.

The [hosted browser OPFS acceptance](storage-browser-opfs-hosted-acceptance.md)
now supersedes the PR6 pending checkpoint for its specific storage component:
all nine checks passed, parent verified 46 source and 577 output hashes, and
Chrome157 ran two fresh Dedicated Workers with real OPFS close/reopen persistence
and six exact Lean cross-decodes. PR6 merged as `402fd7db`; main fast-forward
preserved all 63 unrelated edits/untracked paths. WAL/crash durability and other
browsers/devices remain separate gates.

The [indexed-renderer bundle admission](indexed-renderer-proof-bundle-admission.md)
adds a maintained standard selector covering six renderer libraries plus
FastInitialRegression and all 48 placement subjects. Thirty-seven Python audit
fixture groups pass; actual Lean/export/six-kernel use of this selector, the
queued tail repair and the official-header admission patch remain unrun.

The [benchmark retention admission repair](benchmark-retention-admission-repair.md)
rejects impossible selection ranges, changed direction, missing composition text,
and false lifecycle retention assertions. Twenty fixture tests pass; the retained
historical two-sample smoke still validates diagnostically and still fails final
admission. No new live browser timing run is claimed.

The [independent compiled-CLI candidate review](combined-cli-candidate-independent-review.md)
confirms the promotion refusal for `9ce1362e` / binary `1272e0a9`: harness-only
boundary refusal, independent sibling reordering and unbound/unsanitized native
compiler environment remain P0 findings. Setup recovery/transaction repairs are
mostly confirmed, but exact archive-member bijection still needs repair. Parent
reruns all five lightweight review controls; no candidate source or historical
receipt is changed. Separate Setup admission requires a fresh selectively repaired
binary and receipt, not reuse of the rejected combined binary.

The [Setup bijection preparation](setup-exact-object-bijection-preparation.md)
adds an unapplied exact-multiplicity/permutation decision and proof/test patch.
Two Python groups validate three checksum-coherent attack fixtures against the
production archive inspector. Actual Lean/kernel/CLI refusal and productive
packaging acceptance remain unrun; the rejected combined binary is unchanged.

The [retained build-manifest admission repair](cli-retained-build-manifest-admission.md)
binds an optional retained object manifest into observed CLI receipts and requires
it for initializer post-build preflights. Thirty-one Node tests and six Python
fixture groups pass. The historical receipt still validates its binary-only scope
and correctly refuses the newly required object-manifest scope. A fresh observed
build and operational acceptance remain required; initializer promotion blockers
are unchanged.

The [Linux lifecycle and native IME acceptance](linux-password-lifecycle-ime-hmr-acceptance.md)
is integrated locally from `57e88a0c`. Parent verified all five retained compiler
dependency records against the integrated actual repository dependencies (zero
drift), all eight conformance/HMR output digests, and terminal log markers.
The earlier standalone host compile's conservative inventory contains one later
test-only edit; that file is absent from its actual compiler dependencies, and
all subsequent suite inventories match. Plain/sanitized/private-bus tests and
current-221 compiled-Lean conformance/HMR passed. Composition signals are synthetic;
physical IBus/Fcitx and Orca remain unrun. No current-HEAD CLI acceptance is implied.

The [initializer semantic design](initializer-semantic-repair-design.md) and its
13-test Python prototype are integrated as research only. Parent reran 42 combined
prototype/control/harness tests and 16 Linux tooling tests successfully. The
design retains direct initializer guards and source call order, promotes unknown
effects, and proposes an actual production reference fallback. Its Lean interface
patch is unapplied and uncompiled; neither this prototype nor the prior counter
app evidence admits the rejected production optimizer.

The [native stub environment preparation](native-stub-clean-environment-preparation.md)
adds a SHA-bound unapplied patch using Lean's explicit no-inheritance spawn field,
exact native environment keying and a separate clean-environment graph namespace.
Apply and lexical/source-flow checks pass; its three Lean witnesses and subprocess
test are uncompiled/unrun. Compiler/backend/configuration and publication gaps
remain open alongside the production initializer semantics repair.

The [Setup test workspace admission repair](setup-test-workspace-admission.md)
removes destructive reuse of caller-supplied work directories and existing summary
evidence. Five lightweight groups pass; a mocked before/after main-entrypoint
control confirms preservation. No actual installer or compiler gate is closed.

The [selective Setup preparation](setup-selective-component-preparation.md)
assembles reviewed installer/contract/build/test fixes plus exact object bijection
and current workspace guards, excluding rejected optimizer and weaker checker
changes. Five prepared-driver guard groups pass; its 33 proof subjects and all
fresh CLI/installer gates remain unrun. An explicit reference-only Test 6 policy
records the component boundary without claiming initializer semantic admission.

The [CLI publication lock repair](cli-build-publication-locking.md) retains build
exclusion through binary rename, retained metadata, receipt writing and cleanup.
A controlled shell before-case admits a second build and loses the owner's stage
file; the repaired case refuses the contender with exit 75. Three publication
fixture groups and the embedded-contract fixture pass without any compiler or
actual compile-lock acquisition. Fresh observed CLI/native-platform acceptance
remains unrun.

The [Windows resident-source coverage repair](windows-resident-source-coverage-admission.md)
requires the shared producer/consumer staging inventory (107 current files) and
rejects omitted, duplicate-mapped and newly unbound inputs. Nine controlled groups
pass; no actual native run is claimed. `windows-dev` MemFree remains below its
5 GiB launch floor, so the fresh-chat refusal gate remains unrun.

The [initializer semantic review reconciliation](initializer-semantic-review-parent-reconciliation.md)
integrates parser/3 and planner/2 prototype fixes with all production blockers
preserved. Parent verifies retained hashes, reruns 51 tests, and adds a symmetric
simulation-invariant regression (52 now pass). The separate v3 Lean draft remains
uncompiled. The [non-text web handoff review](web-nontext-input-handoff-review.md)
reproduces four predicate discrepancies without changing runtime bytes; canonical
packet, actual Lean and browser repair acceptance remain pending.


## Parent verification of the tail-recursive renderer repair

Commit `058e6ae0` integrates the [compiled BaseIndex repair](renderer-tailrec-baseindex-acceptance.md). Parent verification matched all 24 documented artifact hashes, preserved all 56 public and one private original BaseIndex theorem signatures and all 17 original regression theorem signatures, reran 38 proof-audit and 12 stress-runner Python tests, and independently verified the fresh transitive-source/export receipt through six kernels and the coherent 221-module runtime closure. The new closure receipt is `57f75233f5d0a17e00290877b56415766be99c0ef6f49d19ecddf6c4683d6077`. Historical host receipts retain their earlier closure identities.

The diagnostic stress receipt remains `ok: false`: native workloads pass 15/15, while Wasm workloads pass 14/15. Within the failed flat-10,000 run, noop and all three property-update cases pass, including the former crash. The later head-to-tail move raises `RangeError: Maximum call stack size exceeded` in `HostForest.insertSibling`. The linked Emscripten linear-memory stack was independently verified as 1,048,576 bytes; that configuration is distinct from the Wasm engine call stack named by this error. Pure BaseIndex flat workloads through 50,000 nodes pass, including reference-count teardown. No full-emitter all-size stack-safety claim follows.

The next renderer repair must preserve exact operation semantics while removing the remaining recursive Operations traversal, then repeat proof, closure and real compiled-Wasm acceptance. The accepted browser apps used the explicit unpruned compiled-Lean reference (`LAKEPORT_NO_INIT_TREESHAKE=1`); initializer optimization admission and a fresh combined CLI build remain separate open gates. Required-sandbox proof replay still fails closed because user namespaces are unavailable.

## Current Operations and initializer checkpoints

The [parent-verified insertion candidate](operations-insertion-parent-verification-and-detach-boundary.md)
passes six kernels on 356 subjects and a candidate-only 221-module SDK. Its
flat-10,000 head-to-tail case passes, then `del+prepend-10pct` fails in
`HostForest.detach`; the seventh workload is not reached. The Lean candidate was
reverted, so its original absolute-source receipt is not current-checkout
coherence. A separate explicitly mapped candidate source view verifies it.
The [combined detach source preparation](renderer-detach-source-preparation.md)
remains uncompiled and does not close full renderer core acceptance.

The [first pure initializer typechecks](initializer-pure-model-first-typecheck.md)
verify a repaired prefix and four monotonicity axiom closures, but the full
specification still fails after a follow-up repair (16 diagnostics). Parser,
planner and complete model/bridge/CLI acceptance remain unrun. No pure model
claim establishes that descriptor C produced an archive object.

[Verified source-only checkout retirement](source-only-checkout-retirement-and-detach-budget.md)
retains complete member-hashed archives and branch refs while recovering space
for a revised bounded detach acceptance wave. The disk floor and other resource
and trust gates are unchanged. None of this promotes a release or closes the
initializer, full renderer, host, device or final performance gates.

The subsequent [detach core attempt](renderer-detach-core-acceptance.md) compiled
the corrected Operations and downstream modules and ran direct regressions, but
stopped at concrete witness reduction. The parent [witness transport repair](renderer-detach-witness-transport.md)
now compiles the placement proof module (37 named axiom subjects) and compiles/runs
FP48 and FI62 plus 12 new FI helper audits against verified regular candidate
inputs. Original witness statements and runtime fixture definitions are preserved.
Its SHA-bound candidate remains unapplied; fresh six-kernel, coherent SDK, codegen
and unchanged linked-Wasm stress gates remain required. [Terminal source-restored
checkout retirement](restored-wave-source-retirement.md) preserves complete Git
source and task artifacts while recovering the next wave's resource margin.


## Current package proof coverage follow-up (24 November 2026)

The [current package coverage wave](current-package-proof-coverage.md) corrects the CLI Scheduler-only scope claim: 105 static theorem declarations lie outside that package selection, and separate bundle receipts do not imply complete CLI coverage. Fresh Router library replay passes six kernels on 42 subjects and strict offline source/export verification. Fresh Effects replay covers 185 subjects but remains incomplete at five kernels because Nanoda overflows its stack; the combined run exits 1. Historical receipts remain unchanged. Full package coverage and runtime acceptance remain separate open gates.

The continuation at `7b8ea3cb` now provides complete-library six-kernel receipts for Device Platform (41 subjects), Media Device (75), On-device AI (22), Transport (96), Virtual (146), Primitives (108), and Shadcn (11): 499 subjects across 57 modules. All seven retained exports pass strict current source/tool/export verification. This closes those logical package replay gaps, while Effects' Nanoda limit, remaining package coverage, and actual native/device behavior remain separate. See the [continuation evidence](current-package-proof-coverage.md#plugin-and-ui-replay-continuation).

The [complete CLI library wave](current-package-proof-coverage.md#complete-cli-library-replay) removes the Scheduler-only package exception: all 64 library modules compile and 633 non-helper subjects pass six kernels plus strict current source/tool/export verification. The full required WasmSplit, Scheduler and initializer/planner declarations are present in the retained export. Historical selected-module receipts keep their original scope. Standalone harnesses, runtime/platform glue, Effects' Nanoda limit and broader framework gates remain separate.

The [complete Session wave](current-package-proof-coverage.md#complete-session-library-replay) closes its previously unrun logical library gate: all 375 modules compile and all six kernels pass 4,241 distinct theorem subjects. An accounting fix preserves 4,261 module-inventory occurrences separately, including five shared generated equation names contributing 20 repetitions; the original and corrected exports are byte-identical. Strict offline verification passes. Native/protocol equivalence and broader framework/runtime gates remain separate.

The [complete framework library matrix](current-framework-library-proof-matrix.md) records the finished package-selection pass and the remaining five checker limits. All 831 classified library modules compile; 24 packages pass six kernels, with Desktop inventory-only. No whole-framework release or runtime acceptance is inferred.
