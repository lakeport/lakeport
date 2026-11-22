# Web Wasm Re-Acceptance, Real Browser SSE/IME Supersession, and Bounded Compiled-Lean HMR Smoke

- **Date:** 2026-11-22
- **Branch / Base / Code Commit:** `t3/web-wasm-browser-acceptance` (base `cb0b60d93ff8d8197eed55151d0bd5edd9112176`, runtime fix & tests committed at `8f3dcaac92aff2ee33f18ba2aa7684232f90967d`)
- **Scope:** Re-accept current web runtime JS against freshly compiled Lean Wasm dists (using borrowed read-only `d287` CLI + verified 220-module Entry2+Style closure), run full Node + serialized Chrome 159 / Firefox 159 BiDi acceptance suites, add real browser `EventSource` SSE + CDP Blink preedit A/B/C supersession coverage, and run a bounded (`n=2`, non-final) real compiled-Lean web HMR + IME supersession smoke via `tools/benchmarks/run-benchmark.mjs`.
- **Related Notes:** [review-web-dom-composition-bootstrap.md](review-web-dom-composition-bootstrap.md), [web-publication-ssg-browser-acceptance.md](web-publication-ssg-browser-acceptance.md), [benchmark-fixture-readiness.md](benchmark-fixture-readiness.md)

---

## 1. Real-Wasm Runtime Bug Found & Surgical Fix (With Proof Boundary)

### 1.1 Root Cause
While exercising real browser `EventSource` SSE + CDP Blink `Input.imeSetComposition` / `Input.insertText` against real compiled Lean Wasm (`examples/benchmark-conformance`), candidate activation after `compositionend` was unexpectedly refused with:

```text
HMR input state needs a supported handoff; finish the active composition or input first
```

Root-cause trace across C, Lean, and JS:
1. When a user types or commits an IME preedit in `<input>`, `packages/lakeport-cli/web-runtime/boot.mjs` calls `canonicalObserveInput(serial, generation, text)` (updating the C mirror's physical value in `lp_mirror_observe_input`) and dispatches `capture(input, text)` to Lean.
2. In real compiled Lean Wasm (`LakeportHost.Protocol.needsValueWrite`), when Lean accepts the edit and updates `s.draft` to match the observed DOM value, `needsValueWrite committed observation = false`, so Lean emits `setElement(id, props={content:{kind:'input', value: text}}, valueWrite=[0] /* preserve */)` so the DOM adapter will not clobber the live control or reset the caret.
3. In `packages/lakeport-cli/web-runtime/dom-renderer.mjs`:
   - `setElement` updated `node.props.content.value` to the newly committed Lean value, while intentionally keeping `node.value` unchanged (`n.value = physical`) on `valueWrite=[0]`.
   - However, `DomRenderer.hasUnmigratedInputState()` compared `String(node.el.value ?? '') !== node.value`. Because `node.value` stayed pinned to the initial mount value across `valueWrite=[0]` preserve commits, `hasUnmigratedInputState()` falsely returned `true` after **every** real compiled-Lean input edit or IME commit, refusing every subsequent Wasm hot-swap.
4. Prior synthetic Node tests (`hmr_effects.test.mjs`, `hmr_state_and_reconciliation.test.mjs`, `hmr_sse_composition_supersession.test.mjs`) hardcoded `valueWrite: [1, next.note]` (`forceValueWrite`), masking the mismatch with real compiled Lean Wasm.

### 1.2 Minimal Fix & Formal Proof Boundary
- **Fix (`packages/lakeport-cli/web-runtime/dom-renderer.mjs`, lines 205–221):** `hasUnmigratedInputState()` now compares `String(node.el.value ?? '')` against `String(node.props?.content?.value ?? node.value ?? '')` (the latest Lean-committed value delivered by the canonical C mirror).
- **Regression Coverage:**
  - Added a 7th test in `packages/lakeport-cli/tests/hmr_sse_composition_supersession.test.mjs` proving that accepted `valueWrite: [0]` preserve commits clear `hasUnmigratedInputState()` and allow HMR, while unreported DOM mutations and Lean-ignored (`noCommit`) edits still return `true` and refuse `hotSwapWasm`.
  - Added real browser `EventSource` SSE + CDP Blink preedit A/B/C and mid-fetch supersession suite in `packages/lakeport-web/tests/hmr_sse_ime_browser.test.mjs` against real compiled Lean `examples/benchmark-conformance` Wasm.
- **Proof & Trust Boundary (Explicit):**
  - **Formally proved in Lean:** `LakeportHost.Protocol.needsValueWrite` and `LakeportHost.Renderer.Presentation` establish when canonical `setElement` emits `valueWrite = preserve ([0])` vs `write ([1, v])`; `examples/benchmark-conformance/src/Domain/Hmr.lean` proves `load (save s) = some s` with zero `sorry` and zero custom axioms; `d287` enforced `lakeport-proof-admission/1` kernel `.olean` policy on all compiled app modules.
  - **Unproved JS host adapter boundary:** `DomRenderer.hasUnmigratedInputState()`, `DomRenderer` preflight/commit DOM mutations, and `LakeportSession` HMR/SSE orchestration are unproved JS host code. Preflight refusal performs zero DOM mutation before throwing, **but** session `#invariant` terminates, disposes, and clears the root container whenever the client is `READY`; runtime hook exceptions during commit can leave physical DOM partial. Live DOM retention across unsupported view moves is **not** claimed.

---

## 2. Artifact Provenance & Exact SHA-256 Bindings

All compiler/build inputs were verified read-only before reuse; repo `.lakeport/`, shared toolchain, and `/home/ubuntu/.cache/lakeport/tasks/web-acceptance-20261122/` were never modified.

| Artifact | Path | SHA-256 | Verification / Notes |
|---|---|---|---|
| Borrowed CLI (`d287`) | `/home/ubuntu/.t3/worktrees/lakeport/t3-2449a4b1/packages/lakeport-cli/bin/lakeport` | `f042717e9e6ed3ed0fb7042c44c8ccee98f70739158f4c256fc3406f2f1ffd33` | Source commit `d287d7eefecd970be230d5735b23f3906e401cbe` (NOT `HEAD`); `git diff d287d7ee..8f3dcaac -- packages/lakeport-cli/{build.sh,build.ps1,c,src}` is empty (61 files, `inputTreeSha256: aaa8647cf132c4ef47b94527e08e839d938c692c9642d9ee30ffe74a8e789f02`) |
| Native v1 CLI Build Receipt | `/home/ubuntu/.cache/lakeport/tasks/cli-scheduling-review/evidence/cli-build-receipt.json` | `d2757d52759ca8a3fe3cfecf57338dd31342a870a95c59c9fae83fc9fb17d9d1` | `lakeport.cli-build-receipt/1`, `exit_status: 0`, `dirty: false` |
| Manual v2 CLI Receipt (non-final) | `/home/ubuntu/.cache/lakeport/tasks/web-reacceptance-20261122/cli-receipt-d287-manual.json` | `664dcbb232f2bcf5b5444840bd6433c1363e7f76c29b9fa66c518470292f1fab` | `operator-asserted-manual`, `eligibleForFinal: false` |
| 220-Module Closure Receipt | `/home/ubuntu/.cache/lakeport/tasks/web-acceptance-20261122/closure/receipt.json` | `84559092de021aff6cfac27ee0db9ffa3931bf4d0f32d37a2aedb1f35ec4f1a8` | `python3 tools/verify-runtime-closure.py`: `verified 220 current modules` (Entry2+Style); accepted by `d287` strict matcher |
| 220-Module Closure Wasm Archive | `.../closure/archives/libComponentEntry2Closure.a` | `d8392de4ff0e0b6d7e6c40f7d511b135a76e92b9196e540894ad9ed4f3de58dd` | Verified against `receipt.json` and `d287` |
| 220-Module Closure Linux Archive | `.../closure/archives/libComponentEntry2Closure_linux.a` | `0e02f6e728477221e7779e623de45ee34dd068940bb0c2dc423b24e7fac4d1a7` | Verified against `receipt.json` |
| Own Toolchain Overlay | `/home/ubuntu/.cache/lakeport/tasks/web-reacceptance-20261122/toolchain-220-closure.json` | `f4c1e926e4e8d7f56bf6b643919fdea4ee524575a94e2daec57eb26f31720cc7` | Base `.lakeport/toolchain.json` (`41798aa8...`) + pinned 220-module closure overlay |
| Retained C Fixture (`canonical-host.cjs`) | `/home/ubuntu/.cache/lakeport/tasks/web-acceptance-20261122/fixtures/canonical-host.cjs` | `8340ee53d4ed1e607c85d27213a229968dae7d2b2897d28ab8a148c9943e790d` | 4 runtime C sources unchanged (`git diff 3e7aca69..8f3dcaac` empty) |
| Retained Emscripten Probe | `/home/ubuntu/.cache/lakeport/tasks/web-acceptance-20261122/fixtures/emscripten-loader-probe.mjs` | `54e90e72b7569bd52a98cfbc59e60cd483ef6f57539097906118a84b2b4c8172` | Unchanged fixture source |
| Runtime JS `boot.mjs` | `packages/lakeport-cli/web-runtime/boot.mjs` | `8e6d279f180e801f57f67c7c8c443a747e5e1e31849974d00c80f26aff3515f1` | Repo parity `true` in fresh dist |
| Runtime JS `dom-renderer.mjs` | `packages/lakeport-cli/web-runtime/dom-renderer.mjs` | `6bb71feb7700e555a505a8061a49b350105ae832f64060223aa9213ae7c1ac19` | Updated from `9005c615...` (`valueWrite=[0]` fix); repo parity `true` in fresh dist |
| Fresh `workspace-board` Wasm | `/home/ubuntu/.cache/lakeport/tasks/web-reacceptance-20261122/workspace-board/dist/web/wasm/app_lp2.wasm` | `0527cdf93f8e4ac788d7d99e554ae485d27b9ebaffea26b958d8e14372ee65de` | `1,713,982` B (gzip `313,023` B); 15 app modules, `lakeport-proof-admission/1`, built in `30.7s` |
| Fresh `workspace-board` Glue | `.../workspace-board/dist/web/wasm/app_lp2.js` | `61004ff9bd95a1ff0e1966a4265df8b5a4cc2b546665b6deb3a74dea388a1aab` | `154,130` B |
| Fresh `workspace-board` Receipt | `/home/ubuntu/.cache/lakeport/tasks/web-reacceptance-20261122/workspace-board/dist/bootstrap-receipt.json` | — | `--check-only --require-receipt --require-repo-parity` PASS (`driftedRuntimeFiles: []`, `runtimeCDrift: []`, `webRuntimeJsDrift: []`) |
| Fresh `benchmark-conformance` Wasm | `/home/ubuntu/.cache/lakeport/tasks/web-reacceptance-20261122/bench-conformance-app/dist/web/wasm/app_lp2.wasm` | `d6496c55690f778de405cd3a098ac73b4efeecf5e09354b8b1cc1bc7db26ab7d` | `1,467,160` B (gzip `264,058` B); proof-backed `Domain.Hmr` checkpoint/restore |
| Retained `KeyedReorderRoot` Wasm | `/home/ubuntu/.cache/lakeport/tasks/integration-validation-20261122/keyed-reorder-wasm/wasm/app_lp2.wasm` | `28492b545fb2ef73b3667c123039e73d872a6fb6b4cf487d8861b3ab5048e384` | Used by Chrome & Firefox keyed-reorder tests (`app_lp2.js` `18c8a021...`) |

---

## 3. Re-Acceptance Gate Results (Post-Fix `dom-renderer.mjs` `6bb71feb...`)

All suites below were executed against the fresh `workspace-board` dist (`0527cdf9...`) and final `dom-renderer.mjs` (`6bb71feb...`) + `boot.mjs` (`8e6d279f...`). Existing browser binaries only (zero downloads); browsers strictly serialized (one browser at a time) with `>= 16 GiB` host `MemAvailable` and `>= 16 GiB` cgroup headroom verified before every launch.

| Gate | Command / Scope | Result | Notes & Limitations |
|---|---|---|---|
| Dist bootstrap + parity check | `bootstrap_workspace_board_dist.mjs --check-only --require-receipt --require-repo-parity` | **PASS** | `driftedRuntimeFiles: []`, `runtimeCDrift: []`, `webRuntimeJsDrift: []`, `lakeport-proof-admission/1` |
| 10 Node Web Suites (real Wasm + parity) | `elements_a11y`, `typed_elements`, `hmr_effects`, `hmr_sse_composition_supersession` (7/7), `hmr_state_and_reconciliation` (4/4), `transports_media_plugins`, `ssg_svg_release` (incl. 6/6 `[real wasm]` SSG), `wasm_startup_failure` (28/28, 0 skipped w/ `LAKEPORT_TEST_EMSCRIPTEN_PROBE`), `dom_reorder_composition` (12/12), `ssg_fixture_bootstrap` (7/7) | **146/146 PASS** (23 suites, 0 skipped) | `LAKEPORT_REQUIRE_REAL_WASM=1 LAKEPORT_REQUIRE_DIST_REPO_PARITY=1` + retained byte-verified C fixtures |
| Router & Motion | `packages/lakeport-cli/tests/test_web_router_motion.mjs` | **9/9 PASS** | Uses retained `canonical-host.cjs` |
| Actual App Codec | `canonical_codec_actual.test.mjs` with `LAKEPORT_TEST_ACTUAL_RUNTIME=.../workspace-board/dist/web/wasm/app_lp2.js` | **PASS** | Real fresh `workspace-board` Wasm binary |
| Production Codec | `production_codec_actual.test.mjs` | **PASS** | Default retained synthetic `root-runtime.mjs` codec only (explicitly **not** new app conformance) |
| Chrome 159 Startup | `packages/lakeport-cli/tests/wasm_startup_browser.test.mjs` (`Chrome/159.0.8154.6`) | **8/8 PASS** (6.71s) | Real HTTP + streaming/buffered/gzip/brotli/CSP/SW/cancellation on fresh `workspace-board` Wasm |
| Chrome 159 Keyed Reorder + CDP Preedit | `packages/lakeport-web/tests/keyed_reorder_browser.test.mjs` | **7/7 PASS** (5.91s) | Real CDP `Input.imeSetComposition` Blink preedit under native `moveBefore` and `/fallback` |
| Chrome 159 HMR SSE + CDP Preedit A/B/C | `packages/lakeport-web/tests/hmr_sse_ime_browser.test.mjs` (new) | **2/2 PASS** (2.24s) | Real `EventSource` SSE + real CDP `Input.imeSetComposition` & `Input.insertText` on compiled Lean `benchmark-conformance` Wasm (`candidateANeverActivated`, zero fabricated `compositionend`, state/focus/selection/scroll preserved) |
| Firefox 159 Nightly (Gecko WebDriver BiDi) | `packages/lakeport-web/tests/firefox_cross_browser.test.mjs` (`firefox-1572`) | **4/4 PASS** (4.89s) | Fresh `workspace-board` + `KeyedReorderRoot` Wasm; composition checks use weaker synthetic DOM `CompositionEvent` (not OS/native IME preedit) |

---

## 4. Bounded Compiled-Lean Web HMR + IME Supersession Smoke (`n=2`, Non-Final)

Executed via `tools/benchmarks/run-benchmark.mjs` bound to committed `HEAD` `8f3dcaac92aff2ee33f18ba2aa7684232f90967d`, borrowed `d287` CLI + `cli-receipt-d287-manual.json`, `--allow-input-closure-reuse`, `--allow-runtime-asset-drift`, `--toolchain-manifest toolchain-220-closure.json`, `--cache-policy cold-project`, `--target web --profile dev --samples 2 --build-repeats 0 --max-jobs 1 --poll-ms 250`.

- **Output directory (retained):** `/home/ubuntu/.cache/lakeport/tasks/web-reacceptance-20261122/smoke-dev`
- **Diagnostic validation (`validate .../smoke-dev`):** **PASS (`ok: true`, `errors: []`)** with explicit provenance warnings (`operator-asserted-manual`, `explicit-drift-diagnostic`).
- **Final validation (`validate .../smoke-dev --require-final`):** **REJECTED (`ok: false`, exit non-zero)** as required — rejects `operator-asserted-manual`, cross-revision runtime-asset drift (`8038b916... != 48ffaeb8...`), `eligibleForFinal=false`, and `n=2 < 100`.

### 4.1 Raw Sample & Assertion Summary (Non-Final Diagnostic Only)

| Edit Class | `ok / rej / fail` | Classification | Raw `totalEditToFrameMs` (ms) | Non-final p50 / p95 (ms) | Generations | Mandatory Interactive & Policy Assertions |
|---|---|---|---|---|---|---|
| `edit_css` | `2 / 0 / 0` | `live_hmr_css: 2` | `347.033`, `198.196` | `272.615` / `339.591` | `1->1`, `1->1` | `state/focus/selection/scroll/ime/effects` all `true`, `staleEffectCallbacks: 0`, `pageErrors: []` |
| `edit_view_lp` | `2 / 0 / 0` | `live_hmr_wasm: 2` | `25148.326`, `26829.664` | `25988.995` / `26745.597` | `1->2`, `2->3` | `count` `3->3`, `4->4`; `bench-input` focus + sel `2..8` + scroll `96/112, 14` preserved; `effectsReconciled: true` |
| `edit_lean_logic_proof` | `2 / 0 / 0` | `live_hmr_wasm: 2` | `24639.838`, `26265.310` | `25452.574` / `26184.036` | `3->4`, `4->5` | `count` `5->5`, `11->11`; `bench-input` focus + sel `2..8` + scroll preserved; `effectsReconciled: true` |
| `edit_target_specific` | `2 / 0 / 0` | `live_hmr_wasm: 2` | `16384.824`, `15431.650` | `15908.237` / `16337.165` | `5->6`, `6->7` | `count` `14->14`, `17->17`; `bench-input` focus + sel `2..8` + scroll preserved; `effectsReconciled: true` |
| `edit_failure_retains_gen` | `0 / 1 / 0` | `retained_old_generation: 1` | `null` | `null` / `null` | `7->7` | `oldGenerationRetained: true`, `oldAppResponsive: true` (`count 20->23` interactive click), `rejectedActivationRecorded: true` (`mcp-get_errors`), all interactive invariants `true` |
| `edit_slow_proof_retains_gen` | `1 / 0 / 0` | `live_hmr_wasm: 1` | `22346.668` | `22346.668` / `22346.668` | `8->9` | `oldGenerationActiveDuringSlowCheck: true`, `oldAppResponsiveDuringSlowCheck: true` (`countDuringSlowCheck: 29`), `noUnprovedIntermediateActivation: true`, all interactive invariants `true` |
| `composition_defer_supersede` | `1 / 0 / 0` | `live_hmr_wasm: 1` | `20163.111` (`postCompositionEndToFrameMs: 129.5`) | `20163.111` / `20163.111` | `9->10` | `deferredWhileComposing: true`, `candidateASuperseded: true`, `candidateANeverActivated: true`, `candidateBActivatedOnEnd: true`, `committedInputValue: "日本"`, `count 33->33`, focus/scroll/effects preserved |

### 4.2 Measurement & Proxy Honesty
- **Unavailable sub-phases:** `detect` (bounded by `pollGranularityMs=250`), `analyze`, `check`, `compile`, `link`, `instantiate`, `migrate`, and (in slow-proof/composition scenarios) `transfer`/`publish` are recorded honestly as `unavailable_from_cli` rather than fabricated.
- **Presentation clock proxy:** `frame` (`10.7–29.2 ms`) uses `headless-chromium-double-raf-commit-upper-bound-proxy` (`isPhysicalDisplayScanout: false`). It is an explicit headless compositor-commit upper-bound proxy, **not** physical display scanout latency.
- **IME input semantics:** `tools/benchmarks/lib/runner.mjs` (`composition_defer_supersede`) drives composition via `synthetic-cdp-dom-composition-events` (`isPhysicalOsIme: false`). Native Blink CDP preedit (`Input.imeSetComposition` + `Input.insertText`) is separately verified in `packages/lakeport-web/tests/hmr_sse_ime_browser.test.mjs` and `keyed_reorder_browser.test.mjs`. Neither is physical OS/hardware IME evidence.

---

## 5. Resource Telemetry, Concurrency Context, and Unrun Gates

- **Proactive host cache reclaim intervention (22:54:20Z):** Root performed a one-time proactive 8 GiB file-cache reclaim on `app-t3code-agents.slice` (`headroom 12.98 -> 21 GiB`, `file 30.32 -> 23.18 GiB`, `anon 9.49 -> 8.67 GiB`, `swap +~0.89 GiB`, `oom_kill=11` unchanged, cgroup limits unchanged). Prior to Firefox BiDi, we also ran an unprivileged read-only `POSIX_FADV_DONTNEED` pass on our own worktree/closure files (`cgroupHeadroomGiB 15.94 -> 18.12 GiB`).
- **Before / After Telemetry:**
  - Pre-reacceptance (`workspace-board` build): `MemAvailable 44.60 GiB`, `cgroupHeadroom 20.58 GiB`, `oom_kill=11`.
  - Pre-Chrome startup / keyed / HMR SSE: `MemAvailable 44.68–44.78 GiB`, `cgroupHeadroom 16.01–16.33 GiB`, `oom_kill=11`.
  - Pre-Firefox BiDi: `MemAvailable 45.30 GiB`, `cgroupHeadroom 18.29 GiB`, `oom_kill=11`.
  - Pre-`smoke-dev` / Post-`smoke-dev`: `MemAvailable 45.30 -> 42.10 GiB`, `cgroupHeadroom 18.29 -> 12.99 GiB`, **`oom_kill=11` unchanged** (zero new OOM kills).
- **No clean statistical timing claim:** Because peer build/validation lanes shared the machine and cgroup cache management was active, all `smoke-dev` timings are **non-final functional/lifecycle smoke observations only**, not clean statistical `n=100` benchmark figures.
- **Unrun / Separate External Gates:**
  - Physical OS/hardware IME (macOS/Windows/Linux IBus/Fcitx/CJK candidate windows).
  - Screen readers (NVDA, JAWS, VoiceOver, Orca).
  - Safari / WebKit browser acceptance.
  - Physical display scanout measurement.
  - Final `n=100` benchmark matrix with an observed `capture-build` CLI receipt at target `HEAD` (owned separately by `5e33`).

### Retained Disk-Backed Artifacts (for Future `n=100` / Follow-Up Reuse)
- `/home/ubuntu/.cache/lakeport/tasks/web-reacceptance-20261122/workspace-board/dist/web` + `.../dist/bootstrap-receipt.json`
- `/home/ubuntu/.cache/lakeport/tasks/web-reacceptance-20261122/workspace-board-task/logs/workspace-board-build.log`
- `/home/ubuntu/.cache/lakeport/tasks/web-reacceptance-20261122/toolchain-220-closure.json`
- `/home/ubuntu/.cache/lakeport/tasks/web-reacceptance-20261122/cli-receipt-d287-manual.json`
- `/home/ubuntu/.cache/lakeport/tasks/web-reacceptance-20261122/bench-conformance-app/dist/web`
- `/home/ubuntu/.cache/lakeport/tasks/web-reacceptance-20261122/smoke-dev` (`manifest.json`, `samples.jsonl`, `summary.json`)
