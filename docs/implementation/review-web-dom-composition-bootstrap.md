# Review & Repair Note: Web DOM Composition Reorder, SSG Bootstrap & HMR SSE Supersession

- **Date**: 2026-11-22
- **Review Branch / Base**: `t3/review-web-dom-bootstrap` on prepared audit base `223a80683025062ceea5e1f7b1925ce3bbeed4c1` (integrating web commits `d3ba3dc2` + `2c7d8c6e` via `fd221388` + `7c2f845a` plus parent doc correction `223a8068`)
- **Disposition**: **REPAIRED FOR NODE UNIT & CONTRACT SCOPE; CLI DIST REFRESH + BROWSER RERUN STILL REQUIRED** before re-accepting updated checkout artifacts. Does **not** claim interactive benchmark pass, full HEAD CLI rebuild, Safari/WebKit, physical OS IME, or all-platform readiness.
- **Related Notes**: [web-publication-ssg-browser-acceptance.md](web-publication-ssg-browser-acceptance.md), [266-runtime-renderer-integration-validation.md](266-runtime-renderer-integration-validation.md), and cross-owner handoff `31d8b934:docs/implementation/benchmark-fixture-readiness.md` (§5 Blocker 2, lines 211–213).

---

## 1. Publication & Teardown Boundary Verification

Inspecting [boot.mjs](../../packages/lakeport-cli/web-runtime/boot.mjs) (`#step`, `#installed`, `#invariant`, `#stop`, `dispose`) and [dom-renderer.mjs](../../packages/lakeport-cli/web-runtime/dom-renderer.mjs) (`preflight`, `commit`, `#apply`, `#moveDomChild`) confirms the exact runtime order:

1. **Lean + C canonical acceptance already happened before JS DOM preflight**: `client.dispatch()` advances the Lean state and `client.acceptCanonical(token)` accepts the frame into the C canonical mirror before `renderer.preflight(applied, { remounting })` runs.
2. **Preflight refusal boundary (`domMayBePartial: false`)**: `DomRenderer.preflight()` is read-only — it never mutates host DOM and never invokes untrusted plugin `nativeViews` factories. On any of the 7 predictable refusal reasons, it throws `ERR_COMPOSITION_MOVE_UNSUPPORTED` before `commit()` runs, before `#syncTitle()` / `this.session` updates, and before any `presented` commands or `ack` are queued.
3. **Session teardown boundary (corrected in [web-publication-ssg-browser-acceptance.md](web-publication-ssg-browser-acceptance.md))**: `#installed` records `this.canonicalDomFailure` with `domMayBePartial: false` and calls `#invariant('dom', e)`. `#invariant` sets `this.terminal`, resolves any pending deferred HMR with `{ ok: false, terminal: true }`, releases native views, and — whenever `client.lifecycle() === LIFECYCLE.READY` — calls `dispose('hostInvariant:dom')` → `renderer.dispose()` → `reset()` (tearing down and clearing `root`; under `mount()`, `onChange` also transitions the shell to `fail()`). Therefore, preflight refusal is a **fail-closed terminal teardown boundary**, not live in-place DOM/composition retention across the failure and not a rollback or guarantee that the prior Lean generation remains runnable.
4. **Runtime host-throw boundary (`domMayBePartial: true`)**: The 8th refusal reason (`moveBefore-rejected`) can only arise during `commit()` if the browser's `parent.moveBefore` throws unexpectedly at runtime. Earlier ops in the same batch may already have mutated DOM, so `domMayBePartial: true` is recorded truthfully before `#invariant('dom', e)`.

### Exact Protocol / C / Lean Interface Required for Non-Terminal Composition Deferral

No silent rearchitecture was introduced in C or Lean. Achieving true non-terminal deferral (retaining the previous Lean generation and live DOM untouched until `compositionend`) would require an explicit cross-layer contract:

- **Option A (Pre-dispatch host capability / composition-lock gate)**: Expose an explicit host capability bit (`supportsAtomicMoveBefore`) and active-composition subtree/node-id set to the canonical runtime, or add a Lean/C staging entrypoint (`_lp_preview_commit` / abortable transaction) that computes the pending patch set **without** advancing canonical state, `transportSeq`, or `generation`, allowing the host to return `DEFER_COMPOSITION` so the runtime holds the transition until a real `compositionend` event replays it.
- **Option B (Explicit rollback snapshot in C/Lean)**: Snapshot/restore the pre-step Lean + C canonical state (`_lp_checkpoint_step` / `_lp_rollback_step`) scoped strictly to `ERR_COMPOSITION_MOVE_UNSUPPORTED` before `#installed` acknowledges presentation, with a formally specified queue policy for subsequent user events arriving during active IME composition.
- **Dependencies**: Requires changes in `packages/lakeport-host/native/web_host.c`, `packages/lakeport-web/host/lakeport_runtime.c`, `packages/lakeport-cli/web-runtime/runtime-abi.mjs`, and Lean `Runtime`/`HostProtocol` proofs (all outside this bounded web JS review).

---

## 2. Findings & Repairs

### 2.1 `dom-renderer.mjs` Preflight & Runtime Counterexamples (D1–D7)

All 7 findings were reproduced with concrete counterexamples in [dom_reorder_composition.test.mjs](../../packages/lakeport-cli/tests/dom_reorder_composition.test.mjs) and repaired in [dom-renderer.mjs](../../packages/lakeport-cli/web-runtime/dom-renderer.mjs):

| ID | Counterexample / Defect Found | Repair Applied |
|---|---|---|
| **D1** | Mid-commit `nativeViews` registry mutation (a plugin registering a native view or an earlier op / external hook mutating `nativeViews` after preflight) could bypass `#preflightCompositionSafety` and clear/detach an active composing subtree during `#nativeViewAttrs` or `#apply` `place`. | Added runtime `#subtreeHasComposing(id)` guards in `#nativeViewAttrs` (`native-view-mount-detaches-composing`) and `#apply` `place` (`native-or-void-container`). |
| **D2** | `#preflightCompositionSafety` checked static `el.isConnected` / `parent.isConnected` / `getRootNode()` instead of simulated batch topology. Placing a composing node into a newly created parent (`createElement` in same batch) or moving into a parent attached earlier in the batch caused false refusals/admissions; disconnected parents also had `getRootNode() === parent !== doc`, misreporting `cross-root-no-moveBefore` instead of `disconnected-moveBefore-unavailable`. | Rewrote `#preflightCompositionSafety` to track `simExists`, `created`, `simLpParentOf`/`simLpChildrenOf`, `simDomParentOf`/`simDomChildrenOf`, dynamic `simConnected`/`simRoot`/`simHasGetRootNode`/`simOwnerDoc`, and created-parent prototype checks (`protoHasMoveBefore`/`protoHasGetRootNode`). Aligned refusal precedence in both `#preflightCompositionSafety` and `#moveDomChild`: `bothConnected && !sameRoot` → `cross-root-no-moveBefore`, `!hasMoveBefore` → `cross-parent-no-moveBefore`, `!bothConnected` → `disconnected-moveBefore-unavailable`, `!hasBothGetRoot` → `cross-root-no-moveBefore`. |
| **D3** | `setElement` unmounting a `nativeView` (switching to a non-native element) or changing its `viewType` without updating simulated native-container membership, and foreign non-Lakeport DOM siblings interleaved in a container, caused model-vs-DOM index mismatch during preflight. | Tracked `simNativeMounted` transitions on `setElement` and simulated full DOM child arrays (`simDomChildrenOf`) including foreign siblings. |
| **D4** | Multi-composing descendant checks and ancestor cycles through newly placed parents were incomplete when multiple composing nodes moved or an intervening sibling contained a composing descendant. | Checked full composing-descendant sets across simulated subtrees and updated `simLpParentOf` / `simDomParentOf` per op in batch order. |
| **D5** | In `#apply` `place`, `n.parentId` and `lpChildren` were mutated before `#moveDomChild` ran, leaving the internal mirror desynchronized from DOM if `#moveDomChild` threw `moveBefore-rejected`. | Moved `#moveDomChild` (and native/void container refusal check) **before** mutating `n.parentId` / `lpChildren`. |
| **D6** | When `parent.moveBefore` threw on a same-parent move blocked by another composing sibling, `#moveDomChild` misreported `'conflicting-composing-siblings'` instead of `'moveBefore-rejected'`. | Recorded `moveBeforeThrew` and threw `'moveBefore-rejected'` when `moveBefore` itself rejected the move. |
| **D7** | `LakeportSession.#installed` called `renderer.preflight()` and then `renderer.commit()`, which unconditionally ran `#preflightCompositionSafety()` a second time. | Added `options?.preflighted` to `DomRenderer.commit(applied, options = null)` and passed `{ preflighted: true }` from `boot.mjs` `#installed`. |

### 2.2 Cross-Owner Acceptance Handoff — Blocker 2 (`wireHmrEventSource` Composition Supersession)

- **Root Cause (`31d8b934:docs/implementation/benchmark-fixture-readiness.md` §5, lines 211–213)**: In [boot.mjs](../../packages/lakeport-cli/web-runtime/boot.mjs), `wireHmrEventSource` previously chained every SSE `type: 'wasm'` event onto `queue = queue.then(() => session.hotSwapWasm(url, { deferOnComposition: true, ... }))`. When Candidate A arrived during active IME composition, `hotSwapWasm(A)` returned a Promise that stayed unresolved until `compositionend`, preventing `wireHmrEventSource` from calling `hotSwapWasm(B)` until after A had already activated — violating strict `candidateANeverActivated` / `candidateASuperseded` gates.
- **Repair in [boot.mjs](../../packages/lakeport-cli/web-runtime/boot.mjs)**:
  - Added `get disposed()` and `supersedePendingHmr()` on `LakeportSession`, fast-failed `hotSwapWasm` when `this.terminal` is set, incremented `#hmrAttempt` on deferred admission, added `onDeferred` / `onFlushStart` callbacks to `hotSwapWasm`, and ensured `#stop()` and `dispose()` resolve `#pendingDeferredHmr` cleanly with `{ ok: false, terminal: true / disposed: true }`.
  - Replaced the sequential `queue.then(...)` chain in `wireHmrEventSource` with a serialized newest-candidate scheduler (`activeRun` + `pendingNext` + `lastReload`):
    - Composition-deferred candidates invoke `onDeferred` synchronously so `activeRun` clears while parked; subsequent SSE candidates B and C immediately supersede the parked candidate in `hotSwapWasm` without instantiating A or B.
    - Non-composing or post-`compositionend` in-flight swaps hold `activeRun` until settled (no parallel mutating swaps), while newer SSE arrivals overwrite `pendingNext` and call `session.supersedePendingHmr()` so the in-flight candidate aborts before publication and disposes its client.
    - Rejects malformed SSE JSON / empty or non-string `url` / invalid `cssUrl` / negative or non-integer `reload` / stale `reload <= lastReload`, suppresses spurious `reportClientError` on `superseded`/`disposed`/`terminal` outcomes, and ignores SSE events after `dispose` or `terminal` stop.
    - Preserves zero leaked host effects and old-generation retention when a candidate fails `init` or `restore`.
- **Verification**: Added 6 real-SSE + real-`mount()` + dynamic-`import()` tests in [hmr_sse_composition_supersession.test.mjs](../../packages/lakeport-cli/tests/hmr_sse_composition_supersession.test.mjs) (registered in [run_web_fixture_units.sh](../../packages/lakeport-cli/tests/run_web_fixture_units.sh)). **6/6 PASS**. Benchmark harness gates were not modified or weakened.

### 2.3 SSG Fixture Bootstrap & Receipt Audit (`bootstrap_workspace_board_dist.mjs`)

- **Provenance verified accurately (no overclaims)**:
  - Borrowed `lakeport` CLI binary (`3378f068...`) is exact `3e7aca69` (`git diff 3e7aca69..HEAD -- packages/lakeport-cli/src/` is empty) — **not** a fresh HEAD CLI rebuild.
  - 220-module closure (`84559092...` / `d8392de4...`) comprises 177 + 41 source/dependency-verified reused modules + 2 freshly compiled modules — **not** an all-fresh 220-module build.
  - All 4 runtime C files hashed in `bootstrap-receipt.json` match the checkout bit-for-bit (`packages/lakeport-web/host/lakeport_runtime.c`, `packages/lakeport-host/native/web_host.c`, `packages/lakeport-host/native/web_projection.c`, `packages/lakeport-desktop/linux/lp2_wire_native.c`); the 3 misstated paths in [web-publication-ssg-browser-acceptance.md](web-publication-ssg-browser-acceptance.md) §3 were corrected.
- **Hardening applied to [bootstrap_workspace_board_dist.mjs](../../packages/lakeport-cli/tests/bootstrap_workspace_board_dist.mjs) and [ssg_fixture_bootstrap.test.mjs](../../packages/lakeport-cli/tests/ssg_fixture_bootstrap.test.mjs)**:
  - Enforced **both** host `MemAvailable >= 16 GiB` and cgroup `memory.max - memory.current >= 16 GiB` before compile/link.
  - Extended `validateRealDist()` to verify `hydration-manifest.json` (`web_mode`, `core_chunk.{wasm_sha256,wasm_raw_bytes,js_sha256,js_raw_bytes}`), `asset-manifest.json` (declared font files' byte length and SHA-256), and all `.mjs` files in `dist/runtime/` (`runtimeFiles`, `driftedRuntimeFiles`, `allRuntimeJsMatchesRepo`).
  - Added `--require-receipt` and `--require-repo-parity` flags to `--check-only`, verifying all 7 receipt output fields + `components.webRuntimeJs` and reporting `repoDrift.{runtimeCDrift, webRuntimeJsDrift}`.
  - Verified against the retained read-only `22:02Z` dist: `--check-only --require-receipt` passes on receipt/dist integrity and accurately flags `driftedRuntimeFiles: ["boot.mjs", "dom-renderer.mjs"]`; `--require-repo-parity` fails closed as expected until the next CLI dist refresh.

---

## 3. Source & Artifact SHA-256 Bindings

| File / Artifact | Provenance | SHA-256 |
|---|---|---|
| [dom-renderer.mjs](../../packages/lakeport-cli/web-runtime/dom-renderer.mjs) | Repaired checkout (this commit) | `9005c615d5c662f9d0c2e2b99714d422f089f2e5be0a623a4028cf8e76993539` |
| [boot.mjs](../../packages/lakeport-cli/web-runtime/boot.mjs) | Repaired checkout (this commit) | `8e6d279f180e801f57f67c7c8c443a747e5e1e31849974d00c80f26aff3515f1` |
| [dom_reorder_composition.test.mjs](../../packages/lakeport-cli/tests/dom_reorder_composition.test.mjs) | Expanded unit suite (12/12) | `49e17d38eabe21d551907c079f2723ad41e9df88a29b027289026dbe73394be1` |
| [hmr_sse_composition_supersession.test.mjs](../../packages/lakeport-cli/tests/hmr_sse_composition_supersession.test.mjs) | New SSE supersession suite (6/6) | `aa8a87ef0dc25b066fdd49b38f344b8fe446396dc1bd664d0d354dbf158872db` |
| [bootstrap_workspace_board_dist.mjs](../../packages/lakeport-cli/tests/bootstrap_workspace_board_dist.mjs) | Hardened bootstrap & checker | `d386b2d6233abc245d981620e76b31158f28f61408567b51ff9ba69d6ba08829` |
| [ssg_fixture_bootstrap.test.mjs](../../packages/lakeport-cli/tests/ssg_fixture_bootstrap.test.mjs) | Expanded fail-closed suite (7/7) | `f832501014e0492701d4fd0a000a2c7fdf2d30aa96032745e08a6de94083da30` |
| [run_web_fixture_units.sh](../../packages/lakeport-cli/tests/run_web_fixture_units.sh) | Registered new SSE test | `b91ad847d991b8d3706f4d01985718314df254069da1813c0ebf9580e317c028` |
| Retained `22:02Z` `workspace-board` `app_lp2.wasm` (`1,713,982` B) | Read-only retained fixture (untouched) | `0527cdf93f8e4ac788d7d99e554ae485d27b9ebaffea26b958d8e14372ee65de` |
| Retained `22:02Z` `workspace-board` `runtime/dom-renderer.mjs` | Pre-repair `22:02Z` dist (drift detected) | `8fc407035f63bce867ca0f2608d5c4b396fb9dac57cf6fdc544fbd7cc8ab317e` |
| Retained `22:02Z` `workspace-board` `runtime/boot.mjs` | Pre-repair `22:02Z` dist (drift detected) | `1aa76abfbaf01d379e6bab16e6654f6d9be2d1c046add34bc11e537c96397a5c` |
| Borrowed CLI `3e7aca69` (`packages/lakeport-cli/bin/lakeport`) | Read-only borrowed binary (0 diff in `packages/lakeport-cli/src/`) | `3378f0680f14114bf0e757611afaaa568b68a79ac87e81bb6002bb2cdf39cc71` |
| 220-module closure `receipt.json` / `libComponentEntry2Closure.a` | Read-only retained closure (`177 + 41 reused + 2 fresh`) | `84559092de021aff6cfac27ee0db9ffa3931bf4d0f32d37a2aedb1f35ec4f1a8` / `d8392de4ff0e0b6d7e6c40f7d511b135a76e92b9196e540894ad9ed4f3de58dd` |

---

## 4. Verification Summary & Unrun Gates

| Gate | Command / Evidence Class | Result |
|---|---|---|
| Full Node web unit suite (10 files incl. real compiled-Lean Wasm startup + real `workspace-board` SSG dist + DOM reorder/composition + SSE HMR supersession + bootstrap) | `LAKEPORT_REQUIRE_REAL_WASM=1 LAKEPORT_REAL_WASM_DIR=.../dist/web/wasm LAKEPORT_SSG_REAL_DIST=.../dist/web LAKEPORT_TEST_CANONICAL_HOST=... LAKEPORT_TEST_EMSCRIPTEN_PROBE=... node --test ...` (direct `node --test`, no `emcc`) | **145/145 PASS** (23 suites, 0 fail, 0 skipped; includes 12/12 `dom_reorder_composition`, 6/6 `hmr_sse_composition_supersession`, 7/7 `ssg_fixture_bootstrap`, 28/28 `ssg_svg_release`, 9/9 real-Wasm `wasm_startup_failure`) |
| Web Router & Motion unit suite | `LAKEPORT_TEST_CANONICAL_HOST=... node packages/lakeport-cli/tests/test_web_router_motion.mjs` | **9/9 PASS** (0 fail) |
| Retained `22:02Z` dist receipt + drift gate | `node packages/lakeport-cli/tests/bootstrap_workspace_board_dist.mjs --check-only --require-receipt --out-dir .../dist/web` (and with `--require-repo-parity`) | **PASS** on receipt/manifests; **`--require-repo-parity` FAIL-CLOSED** on `boot.mjs, dom-renderer.mjs` drift (expected) |
| Scoped docs hygiene | `python3 scripts/check-docs-hygiene.py --check-fragments --json --roots docs/implementation/web-publication-ssg-browser-acceptance.md docs/implementation/review-web-dom-composition-bootstrap.md` | **45/45 relative links valid** (`new_invalid_links: []`, 0 new duplicate prefixes from owned unnumbered note; exit `1` strictly from pre-existing base duplicate prefix `264`) |
| Post-repair CLI dist refresh & Chromium/Firefox browser reruns | Out of review permission (no compiler/emcc or browser launch) | **UNRUN** — required before re-accepting updated JS in browser dists |
| Interactive HMR benchmark (`candidateANeverActivated` / `candidateASuperseded`) | Out of review scope/permission | **UNRUN** — Blocker 2 code fix + Node real-SSE unit coverage landed; end-to-end browser benchmark rerun remains required |
| Safari/WebKit (macOS/iOS), physical OS IMEs, Windows Edge/WebView2, Android WebView, full HEAD CLI rebuild, other native hosts | Out of scope | **UNRUN** |

---

## 5. Resource & Cleanup Telemetry

- **No compiler / emcc / browser runs executed** during this review; `/home/ubuntu/.cache/lakeport/tasks/web-acceptance-20261122/` was strictly read-only and never modified; zero `/dev/shm` usage.
- **System memory telemetry**: `MemAvailable = 42.98 GiB`, cgroup headroom observed at `13.88 GiB` (concurrent sibling load; no compile/browser launched), `/proc/vmstat` `oom_kill = 11` (unchanged, **0** OOM kills).
- **Temp cleanup**: Owned scratch directory `/home/ubuntu/.cache/lakeport/tasks/review-web-dom-tmp` removed prior to final commit.
