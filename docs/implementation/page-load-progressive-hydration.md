# Page-load and progressive Wasm hydration

Authority: Russell, 2026-11-17. Page-load startup is required. Progressive
executable loading is a proposed optimization; it is not implemented or proved.

> **Reconciliation note (2026-11-22, baseline `850eee95`):** The 2026-11-17 statement above remains authoritative for gating and proof obligations. Compiler-side Binaryen split scaffolding (`WasmSplit.lean`) and browser scheduler scaffolding (`hydration-scheduler.mjs`) have since landed, while runtime chunk loading, `registerRoot()` wiring, real compiled-Lean Wasm split execution, Lean proofs, and browser measurements remain unimplemented/unmeasured. See **Status reconciliation (2026-11-22)** below and [263 — Completion Register](263-completion-register-and-plan.md).

> **24 November follow-up:** [Production verified eager split execution](verified-eager-split-startup-acceptance.md) now loads both required partitions before initialization on an explicit split request. This closes the tested emitted-page execution gap; it does not satisfy the progressive scheduling/proof/measurement obligations below.

## Baseline and immediate change

Interactive pages must start loading and hydrating as their page module executes,
without waiting for click, hover, focus, scroll, an idle callback or window load.
`templates/index.html` already calls `mount()` from its module script, and
`web-runtime/boot.mjs` already auto-boots non-manual mounts. The template's
`data-manual-mount` prevents double startup: its inline module owns mounting.
It already preloads the Wasm binary and boot module. Add a modulepreload for the
generated `/wasm/app_lp2.js` loader to avoid discovering that resource only after
boot's module graph has loaded. This is a loading hint, not a measured latency
improvement or a guarantee that hydration finishes before an exceptionally early
input. Static-only routes continue to strip every executable preload and script.

The page-module regression executes the emitted startup script with an instrumented
real `mount`, synthetic app decisions and the existing actual C/Wasm codec/mirror
fixtures. It verifies startup without events, DOM adoption, then one dispatch for
the first click after readiness. It does not test browser resource scheduling or
input during a still-pending download. Existing pre-hydration input/selection
preservation remains required. Do not claim page-load startup eliminates all cold
startup races. Pending-input behavior needs explicit tests; arbitrary pointer,
keyboard and permission-requiring actions cannot safely be replayed as if they
were trusted synchronous browser gestures.

## Smallest useful progressive design

Keep one authoritative Lean state, transaction/admission path and owner/epoch
model. Begin with independently owned route/component modules at explicit typed
boundaries; do not create a Wasm instance and duplicate state for each DOM node.
First inventory the generated module's actual runtime, initializer, dispatch,
render and handler dependencies. A monolithic step/view dispatcher may reach the
whole application. In that case, its honest dependency closure is the whole app;
reordering DOM attachment alone does not reduce executable Wasm startup cost.

1. Compile a deterministic manifest of hydration roots, handler entry points,
   transitive executable dependencies, shared initialization/state requirements,
   artifact hashes and sizes. Include indirect calls, runtime support and error
   paths. Unknown dependencies merge into the eager closure, never disappear.
   Condense dependency cycles into one unit. Start with ordinary module ownership
   and conservative reachability; avoid a second semantic compiler.
2. Start the shared core and initial-route work on page load. The compiler supplies
   likely initial priorities and root identities, not a claim to know the actual
   fold. Runtime geometry depends on viewport, fonts, responsive CSS, scroll
   restoration and content. Thin browser glue reports current visible and nearby
   roots; the scheduler ranks visible executable closures, then nearby roots,
   then remaining roots outwards. Nested scroll containers and keyboard focus
   must be represented. Shared dependencies inherit the most urgent consumer's
   priority. Reprioritize after navigation/viewport changes without restarting
   ready units or issuing initialization effects twice.
3. Hydrate visible work immediately and continue below-fold work proactively with
   bounded yielding and eventual service under explicit host fairness assumptions.
   Interaction may promote already scheduled work; it must never be the only
   trigger. Preserve atomic committed observations: a partially installed
   authoritative tree is not a valid optimization. If independence cannot be
   established, hydrate that closure together. Keep native anchor behavior and
   text/autofill state while work is pending; define pending control behavior
   explicitly rather than silently dropping or guessing gestures.
4. Only introduce real executable partitions after a bounded linked-Wasm spike
   demonstrates shared Lean runtime/heap/table ownership, initialization order,
   RC/lifetimes, failure handling and ABI fidelity. Keep the eager compiled-Lean
   path as the explicit conservative result when splitting is unsupported or
   cannot reduce the closure. No application-JS or remote execution substitution.

Emscripten documents post-link primary/secondary module splitting, but labels the
integration as actively changing. Its on-demand loading mechanism is not our
page-load scheduling policy. Verify the installed toolchain and proactive loading
path; do not adopt its defaults unexamined. Source:
https://emscripten.org/docs/optimizing/Module-Splitting.html
The browser's modulepreload semantics are specified at:
https://html.spec.whatwg.org/multipage/links.html#link-type-modulepreload

## What proofs can make cheap

Use an untrusted planner with a small Lean-authored checked plan validator, so
most priority changes do not require novel per-page proofs. Useful obligations:

- Every admitted handler's required executable closure is ready; shared
  initialization runs once, dependencies precede activation, and stale/disposed
  owners cannot become ready or receive deferred events.
- Activation preserves committed state and observable event/effect traces of the
  eager reference under explicit independent-region and input-order assumptions.
  Hydration mismatch/repair and resource failure remain modeled outcomes.
- Priority promotion preserves dependency closure and ready work; fair finite
  loading eventually services every live root under named host assumptions.

Prove the actual validator/scheduler used in the compiled path. A certificate
about a modeled call graph does not prove the linker emitted that graph: bind it
to generated symbols, indirect-call inventory and artifact hashes, and test the
loader through actual Wasm. Proof erasure can keep proof terms out of the runtime;
checking/planning, loading, memory and scheduling still cost something. Neither
proofs nor a viewport heuristic establish a wall-clock latency guarantee.

## Gates before enabling partitioned hydration

Compare eager and candidate builds on actual applications: bytes until first
visible controls are ready, total bytes, compile/link time, cold/warm startup,
main-thread long tasks, peak memory and first-input response. Exercise no-input
startup, slow/failed chunks, early typing/clicks, focus/keyboard access to offscreen
controls, rapid scrolling, nested scrollers, resize, deep links, restored scroll,
shared-state updates across pending/ready roots, disposal and duplicate effects.
Require exact-source proof closure and actual-Wasm differential/conformance
receipts. Do not enable splitting if it adds complexity without measured gain.

## Status reconciliation (2026-11-22, baseline `850eee95`)

*Historical status (2026-11-17):* Loader preload and bounded page-module regression implemented; partition extraction, viewport scheduler, new proofs and browser performance measurements UNKNOWN.

*Current source-verified status at pinned baseline `850eee9506a25189d43d5612b544fc4492fbc21b` (2026-11-22):*

- **Implemented (scaffolding & build tooling):**
  - Compiler-side Wasm splitting & manifest emitter: `packages/lakeport-cli/src/LakeportCli/WasmSplit.lean` (663 lines: Wasm binary parser `inspectWasmFuncs`, deferred target selector `computeDeferredTargets`, real Binaryen `wasm-split` invocation via `runBinaryenWasmSplit` with `--placeholder-namespace=lakeport_placeholders --import-namespace=lakeport_primary --export-prefix=lp_split_ --placeholdermap -o1 core.wasm -o2 chunk-deferred.wasm`, `.gz`/`.br` compression, optional Node `WebAssembly.compile` check via `verifySplitModulesInNode`, and deterministic `dist/web/hydration-manifest.json` under `lakeport-hydration-manifest/1`).
  - CLI & build wiring: `packages/lakeport-cli/src/LakeportCli/Build/WebBuild.lean:969-990` and `packages/lakeport-cli/src/LakeportCli/Cli.lean:35, 256-327` (`--split` / `--no-split`).
  - Synthetic split test: `packages/lakeport-cli/src/LakeportCli/TestCompiler.lean:1967-2046` (`wasm.split_multi_chunk_binaryen`, testing `emitHydrationManifest` + `wasm-split` + `WebAssembly.compile` on a synthetic 3-function `.wat` module).
  - Browser scheduler module & partial boot integration: `packages/lakeport-cli/web-runtime/hydration-scheduler.mjs` (357 lines: `createStreamingWasmHook`, `validateHydrationPlan`, `capturePendingInputs`/`restorePendingInputs`, `HydrationScheduler` with `IntersectionObserver`, 5-tier priority queue, `advanceEpoch`, bounded-yield `drainSync`); `packages/lakeport-cli/web-runtime/boot.mjs:59-63, 293, 2044-2048, 2061` uses `createStreamingWasmHook(wasmBinaryUrl)` and instantiates `session.hydrationScheduler = new HydrationScheduler()`; `packages/lakeport-cli/templates/index.html:12` preloads `/runtime/hydration-scheduler.mjs`.
- **Still NOT implemented, NOT proved, and NOT verified:**
  - **No runtime split-chunk loader:** `boot.mjs:2044` always fetches monolithic `cfg.wasm` (`app_lp2.wasm`). Nothing in `boot.mjs` or `hydration-scheduler.mjs` reads `hydration-manifest.json`, instantiates `core.wasm` with `lakeport_placeholders`, patches table placeholder slots, or loads `chunk-deferred.wasm`.
  - **No scheduler root registration:** Zero callers of `session.hydrationScheduler.registerRoot(...)`, `advanceEpoch()`, `promote()`, or `dispose()` exist anywhere in `packages/`; `boot.mjs:2083` still calls synchronous `session.attachRenderer(root)`.
  - **Unproved heuristic splitting:** `WasmSplit.lean` has zero Lean proofs over dependency closure, manifest validation, or scheduler invariants (`lakeport-cli` has `0` theorems), and `computeDeferredTargets` includes an upper-half function-index fallback on stripped binaries (`WasmSplit.lean:345-361`) that must be replaced by a fail-closed symbol/closure check before production use.
  - **No real compiled-Lean split execution or browser measurements:** Only the synthetic 3-function `.wat` `WebAssembly.compile` check exists; real compiled-Lean Wasm split execution, ABI5 differential equivalence vs `--no-split`, failure-mode tests, and browser latency/byte/memory measurements remain **unrun / unknown**.

No deployment or all-platform claim follows from this reconciliation; see [263 — Completion Register](263-completion-register-and-plan.md) (Area 6) for the smallest next spike and gates.
