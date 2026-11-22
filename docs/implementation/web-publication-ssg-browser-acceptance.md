# Web Publication, SSG Fixture Bootstrap & Cross-Browser Acceptance

- **Date**: 2026-11-22
- **Worktree / Branch**: `t3/composition-safe-dom-reorder` (base audit HEAD `b666cb9c0e4c68b9563f35dd61c823342d6378a7`)
- **Prerequisite Tranches (present in base checkout)**:
  - Runtime/codec thread-safety (`2b22b6e0`, [264-runtime-codec-thread-safety-evidence.md](264-runtime-codec-thread-safety-evidence.md)) + C fixes (`29c96834`, [266-runtime-renderer-integration-validation.md](266-runtime-renderer-integration-validation.md))
  - Keyed-placement renderer (`77b6516b`, [265-keyed-placement-optimization.md](265-keyed-placement-optimization.md))
  - CLI `3e7aca69` binary (borrowed read-only for `workspace-board` fixture bootstrap; not rebuilt from HEAD)
- **Disposition**: **ACCEPTED FOR LINUX WEB PUBLICATION / SSG / CHROMIUM 159 + FIREFOX 159** within bounded owned web scope (pre-review `22:02Z` dist snapshot). Safari/WebKit (macOS/iOS), physical OS IMEs, Windows Edge/WebView2, Android WebView, and non-Linux native runtimes remain explicitly **unrun**; this note does not claim all-platform promotion.
- **Post-Review Update**: Independent review & repair ([review-web-dom-composition-bootstrap.md](review-web-dom-composition-bootstrap.md)) fixed 7 `dom-renderer.mjs` preflight/runtime bugs, tightened `bootstrap_workspace_board_dist.mjs` receipt/manifest/cgroup verification, and fixed Blocker 2 (`wireHmrEventSource` newest-candidate supersession during IME composition). Digests in §3 and browser runs in §5 below record the pre-review `22:02Z` snapshot; CLI dist refresh and Chromium/Firefox reruns against the repaired checkout JS are still required.

---

## 1. Priority 1 — State-Preserving Compatibility Reorder & Prior-Publication Composition Contract

### 1.1 Avoidable Fallback Composition Regression Closed
In [266-runtime-renderer-integration-validation.md](266-runtime-renderer-integration-validation.md), `DomRenderer.#moveDomChild` preferred atomic `parent.moveBefore(el, ref)` and fell back to detach + `insertBefore`, which detached an active/composing node on LIS head-to-tail moves (`[A(active), B, C] -> [B, C, A]`) when `moveBefore` was unavailable — cancelling live Blink IME preedit so `Input.insertText('漢字')` appended to `'かな'` instead of replacing it, and forcing a synthetic `node.composing = false` reset + queued `compositionend`.

**Implemented fix** in [dom-renderer.mjs](../../packages/lakeport-cli/web-runtime/dom-renderer.mjs) and [boot.mjs](../../packages/lakeport-cli/web-runtime/boot.mjs):
1. **State-preserving same-parent anchored relocation (`#moveDomChild`, `stats.movedFallbackAnchored`)**:
   - When `moveBefore` is unavailable or rejected, `el.parentNode === parent`, and `el` holds focus or active IME composition (and no intervening sibling is composing), `el` stays connected in the DOM and intervening siblings are relocated around `el` in exact order:
     - Forward move (`curPos < targetIdx`): `parent.insertBefore(sib, el)` for each intervening sibling `children[curPos + 1 .. targetIdx]`.
     - Backward move (`curPos > targetIdx`): `parent.insertBefore(sib, children[curPos + 1] ?? null)` for each intervening sibling `children[targetIdx .. curPos - 1]`.
   - Scroll offsets on relocated siblings are captured and restored; `el` itself is never detached, producing zero `blur`/`focus` churn, zero physical input `.value` writes, exact target DOM order, and exact mirrored `lpChildren` / `parentId` ownership.
2. **Strict WHATWG `moveBefore` precondition guard (`#canUseMoveBefore`)**:
   - Checks `typeof parent.moveBefore === 'function'`, `parent.isConnected && el.isConnected`, `parent.getRootNode() === el.getRootNode()`, and `!el.contains(parent)`.
3. **Prior-publication composition safety preflight (`preflight(applied, options)` / `#preflightCompositionSafety`)**:
   - Before any DOM mutation (skipped only when `options?.remounting === true`), simulates the full commit batch's parent/child/native-mount transitions against all currently composing nodes.
   - Refuses detectable unavoidable composition detachment **before publication** by throwing `Error` with `code = 'ERR_COMPOSITION_MOVE_UNSUPPORTED'` and a structured `reason`:
     - `cross-parent-no-moveBefore`: composing node reparented to a different parent without atomic `moveBefore`.
     - `cross-root-no-moveBefore`: composing node moved across root/shadow boundaries without atomic `moveBefore`.
     - `disconnected-moveBefore-unavailable`: composing node or target parent is disconnected and cannot use `moveBefore`.
     - `native-or-void-container`: target parent is a native-mounted or void container where DOM sibling relocation is unsupported.
     - `native-view-mount-detaches-composing`: a `nativeView` mount/remount would clear or replace an ancestor/container holding an active composition.
     - `conflicting-composing-siblings`: an intervening sibling in a same-parent anchored relocation is itself actively composing.
     - `ancestor-cycle-unsupported`: move would create an ancestor cycle (`el.contains(parent)`).
   - Separate runtime refusal: `moveBefore-rejected` means atomic `moveBefore` threw during commit on a composing node that cannot be relocated without detachment. Earlier operations in the batch may already have mutated DOM; `domMayBePartial` is then true. Preflight cannot predict arbitrary host-method exceptions.
   - Removed silent `node.composing = false` drops and fabricated `#pendingCompositionEnds` callbacks on detachment.
4. **Fail-closed `LakeportSession` wiring ([boot.mjs](../../packages/lakeport-cli/web-runtime/boot.mjs))**:
   - `#installed` passes `{ remounting: h.outcome === 'remounting' }` into `this.renderer?.preflight(applied, ...)` and `{ preflighted: true }` into the subsequent `commit()` call so preflight runs once.
   - On preflight refusal, `DomRenderer.preflight()` mutates zero DOM nodes and throws before `commit()`, and `LakeportSession` records `canonicalDomFailure` with `{ code, reason, domMayBePartial: false }` and queues zero commands/acks before invoking `#invariant('dom', e)`. `#invariant('dom', e)` marks the session terminal and, when `client.lifecycle() === READY`, calls `dispose('hostInvariant:dom')` → `renderer.dispose()` → `reset()` (tearing down and clearing `root`; under `mount()`, `onChange` also transitions the shell to `fail()`). This is a fail-closed terminal teardown boundary — **not** deferred publication, live in-place DOM/composition retention across the failure, or a guarantee that the previous Lean generation remains runnable. Runtime host exceptions after `commit()` starts have a separate partial-DOM boundary (`domMayBePartial: true`).

---

## 2. Priority 2 — Durable Reproducible `workspace-board` SSG Fixture Bootstrap & Real-Wasm Closure

### 2.1 Why Doc 266's 6 `[real wasm]` SSG Tests Previously Failed
In [266-runtime-renderer-integration-validation.md](266-runtime-renderer-integration-validation.md), all 6 `[real wasm]` tests in `packages/lakeport-cli/tests/ssg_svg_release.test.mjs` failed solely because `examples/workspace-board/dist/web` had not been built against the updated runtime/closure. Additionally, the 177-module closure at `/home/ubuntu/.cache/lakeport/tasks/integration-validation-20261122/closure` was built for `--root LakeportWeb.Entry2.Root` only and omitted the 43 `LakeportStyle`/`LakeportAppMemo`/`LakeportMemo`/`Lakeport.Core.Component` modules imported by `examples/workspace-board`.

### 2.2 Verified 220-Module Closure & Durable Bootstrap Script
1. **Verified 220-module Entry2 + `LakeportStyle` closure** assembled sequentially (`--jobs 1`, `LEAN_NUM_THREADS=1`, `EMCC_CORES=1`) in owned disk-backed scratch `/home/ubuntu/.cache/lakeport/tasks/web-acceptance-20261122/closure`:
   - Reused all **177** source/dependency-verified modules from `/home/ubuntu/.cache/lakeport/tasks/integration-validation-20261122/closure` (0 mismatches).
   - Reused **41** source/dependency-verified unchanged `LakeportStyle`/`LakeportAppMemo`/`LakeportMemo`/`Lakeport.Core.Component` modules from `/home/ubuntu/.cache/lakeport/tasks/unify-history.drzeyr/root-promotion/closure` (0 mismatches).
   - Freshly compiled only the **2** transitively affected modules (`LakeportStyle.App`, `LakeportStyle`).
   - Verified with `python3 tools/verify-runtime-closure.py /home/ubuntu/.cache/lakeport/tasks/web-acceptance-20261122/closure/receipt.json` → `verified 220 current modules`.
2. **Durable bootstrap script & fail-closed tests**:
   - [bootstrap_workspace_board_dist.mjs](../../packages/lakeport-cli/tests/bootstrap_workspace_board_dist.mjs): stages a temporary `toolchain.json` overlay (never mutating the repo's `.lakeport/toolchain.json`), runs the CLI build sequentially with `EMCC_CORES=1` and a disk-backed `EM_CACHE`, verifies runtime JS parity (`domRendererMatchesRepo`, `bootMatchesRepo`), fails closed on missing inputs or `/dev/shm` paths, and writes a machine-readable `bootstrap-receipt.json` with separate component input digests.
   - [ssg_fixture_bootstrap.test.mjs](../../packages/lakeport-cli/tests/ssg_fixture_bootstrap.test.mjs): validates fail-closed CLI/closure/path guards and receipt integrity; wired into [run_web_fixture_units.sh](../../packages/lakeport-cli/tests/run_web_fixture_units.sh) along with [dom_reorder_composition.test.mjs](../../packages/lakeport-cli/tests/dom_reorder_composition.test.mjs).
3. **Fresh `examples/workspace-board` SPA dist** built sequentially in `280.4s` into `/home/ubuntu/.cache/lakeport/tasks/web-acceptance-20261122/workspace-board/dist/web` (receipt: `/home/ubuntu/.cache/lakeport/tasks/web-acceptance-20261122/workspace-board/dist/bootstrap-receipt.json`), closing all 6 previously failing `[real wasm]` tests in `ssg_svg_release.test.mjs` (**28/28 PASS**; prerendered `index.html` 26,068 bytes, `hydrated=267`; static-only `index.html` 24,981 bytes).

---

## 3. Separate Component Input & Output SHA-256 Digests

Each input provenance class is recorded separately (in particular, the borrowed read-only CLI `3e7aca69` binary is **not** claimed as freshly rebuilt from HEAD; `git diff 3e7aca69..HEAD -- packages/lakeport-cli/src/` is empty):

| Component / Artifact | Provenance | SHA-256 |
|---|---|---|
| Borrowed `lakeport` CLI binary (`3e7aca69`) | Read-only from `/home/ubuntu/.t3/worktrees/lakeport/t3-678fff31/packages/lakeport-cli/bin/lakeport` (0 diff in `packages/lakeport-cli/src/` vs `b666cb9c`) | `3378f0680f14114bf0e757611afaaa568b68a79ac87e81bb6002bb2cdf39cc71` |
| `packages/lakeport-web/host/lakeport_runtime.c` | Checkout (`29c96834`/HEAD, untouched) | `a89c14ebd304fc5cd62cf61e583a90f1fa8273df8a4e4bb271dd5388d4d63e53` |
| `packages/lakeport-host/native/web_host.c` | Checkout (`29c96834`/HEAD, untouched) | `ffc866a319f44f723a8dc54cba81d2ba43e49d65c7ea6f8851f74aa53344eed9` |
| `packages/lakeport-host/native/web_projection.c` | Checkout (`29c96834`/HEAD, untouched) | `302ece838a9fcf023b57b3d781cc82271bc7e3b6849657dd1ef5492bba19aad4` |
| `packages/lakeport-desktop/linux/lp2_wire_native.c` | Checkout (`29c96834`/HEAD, untouched) | `909c450f1d23347f45bf2487accfab1912270bbd96d89d725d5d42f2c3f1a040` |
| [dom-renderer.mjs](../../packages/lakeport-cli/web-runtime/dom-renderer.mjs) | Owned edit (this branch) | `8fc407035f63bce867ca0f2608d5c4b396fb9dac57cf6fdc544fbd7cc8ab317e` |
| [boot.mjs](../../packages/lakeport-cli/web-runtime/boot.mjs) | Owned narrow edit (this branch) | `1aa76abfbaf01d379e6bab16e6654f6d9be2d1c046add34bc11e537c96397a5c` |
| [dom_reorder_composition.test.mjs](../../packages/lakeport-cli/tests/dom_reorder_composition.test.mjs) | New owned test suite | `c3b1e5cad93700db284b18dbb3601004e98ed5bc296d4c045647cb91b0ce5455` |
| [bootstrap_workspace_board_dist.mjs](../../packages/lakeport-cli/tests/bootstrap_workspace_board_dist.mjs) | New owned bootstrap helper | `d5f226af4b2535f30aa2c371d06f2326a8b35560203682216e0364a2aaaea59c` |
| [ssg_fixture_bootstrap.test.mjs](../../packages/lakeport-cli/tests/ssg_fixture_bootstrap.test.mjs) | New owned bootstrap unit suite | `8361cb0d28229432adaef9535fcf127fd8cde0d2e9abda62490699e87dd87f6e` |
| [run_web_fixture_units.sh](../../packages/lakeport-cli/tests/run_web_fixture_units.sh) | Updated owned test runner | `f66b7ad64cc395738dec52b77c2750fdce4ff8a69ecbfbbffecabf83c82ae06d` |
| [keyed_reorder_browser.test.mjs](../../packages/lakeport-web/tests/keyed_reorder_browser.test.mjs) | Updated owned Chromium suite | `75871f58ba904eba798b61a3801154f8ad2d39c022d455f1ede9c091051f04ce` |
| [firefox_cross_browser.test.mjs](../../packages/lakeport-web/tests/firefox_cross_browser.test.mjs) | New owned Firefox BiDi suite | `5b7ab97905ef181a6d18c622abb5f9d6b1e20fb36c856a776c8ac4d8d79d8756` |
| 220-module closure `receipt.json` | Verified Entry2 + Style closure | `84559092de021aff6cfac27ee0db9ffa3931bf4d0f32d37a2aedb1f35ec4f1a8` |
| `libComponentEntry2Closure.a` (220-module Wasm) | Owned closure build (`web-acceptance-20261122/closure`) | `d8392de4ff0e0b6d7e6c40f7d511b135a76e92b9196e540894ad9ed4f3de58dd` |
| `libComponentEntry2Closure_linux.a` (220-module Linux) | Owned closure build (`web-acceptance-20261122/closure`) | `0e02f6e728477221e7779e623de45ee34dd068940bb0c2dc423b24e7fac4d1a7` |
| `workspace-board` `bootstrap-receipt.json` | Fresh SPA build receipt | `5cfb47d88d4ddab631e852a5ce4cba6c4f57bbfc845cf10f98887fb1150c15af` |
| `workspace-board` `app_lp2.wasm` (`1,713,982` bytes) | Freshly built against 220-mod closure + HEAD C/JS | `0527cdf93f8e4ac788d7d99e554ae485d27b9ebaffea26b958d8e14372ee65de` |
| `workspace-board` `app_lp2.js` | Freshly built Emscripten loader | `61004ff9bd95a1ff0e1966a4265df8b5a4cc2b546665b6deb3a74dea388a1aab` |
| `KeyedReorderRoot` `app_lp2.wasm` | Verified 177-mod closure (`9cf0ec59...`, Doc 266) | `28492b545fb2ef73b3667c123039e73d872a6fb6b4cf487d8861b3ab5048e384` |
| `KeyedReorderRoot` `app_lp2.js` | Verified Emscripten loader (Doc 266) | `18c8a0210bf61073bb2873301edab20360a4edf1ac8225f26723f77c9654e84d` |

---

## 4. Epistemic Boundaries & Proof vs. Empirical Evidence

1. **Lean kernel proofs (unchanged from Doc 266)**:
   - No Lean renderer/core definitions or proofs were modified. The existing **48** standard-axiom theorems over `HState` prove logical forest topology, node identity, and zero physical `setElement` value writes on kept inputs. They do **not** prove browser DOM focus, caret/selection, scroll, or IME behavior.
2. **JS DOM adapter trust boundary**:
   - State-preserving same-parent relocation (`#moveDomChild`), WHATWG `moveBefore` checks (`#canUseMoveBefore`), and prior-publication refusal (`#preflightCompositionSafety`) live in the trusted JS host adapter ([dom-renderer.mjs](../../packages/lakeport-cli/web-runtime/dom-renderer.mjs), [boot.mjs](../../packages/lakeport-cli/web-runtime/boot.mjs)) and are validated empirically by exhaustive Node DOM tests plus real browser tests against compiled Lean Wasm.
3. **Browser IME evidence hierarchy (explicitly separated)**:
   - **Chromium CDP `Input.imeSetComposition` + `Input.insertText`**: exercises real Blink in-flight preedit composition state (verified to **replace** `'かな'` with `'漢字'` on both `/native` and `/fallback` same-parent moves, and preserved untouched on `/fallback` cross-parent preflight refusal). This is real Blink preedit evidence, **not** physical OS/hardware IME (macOS Japanese/Chinese IME, Windows IME, IBus/Fcitx, iOS/Android virtual keyboard).
   - **Firefox WebDriver BiDi**: W3C WebDriver BiDi has no native IME preedit command equivalent to CDP `Input.imeSetComposition`. In [firefox_cross_browser.test.mjs](../../packages/lakeport-web/tests/firefox_cross_browser.test.mjs), real Gecko `Element.prototype.moveBefore`, focus, selection, scroll, zero `blur`/`focus` churn, and compiled Lean Wasm execution are directly verified in Firefox Nightly `159.0`, whereas composition-flag paths use synthetic DOM `CompositionEvent` dispatch and are explicitly classified as weaker synthetic-event evidence.

---

## 5. Verification & Per-Browser Acceptance Matrix

| Gate | Environment / Evidence Class | Result | Raw Counts & Notes |
|---|---|---|---|
| Exhaustive DOM reorder & composition contract | Node `v22.23.4` (`packages/lakeport-cli/tests/dom_reorder_composition.test.mjs`) | **PASS** | **9/9** (4!×4=96 & 5!=120 permutations, root inserts/deletes/clamping, nested composing, readonly input, native-mounted views, all 8 refusal reasons, spec `moveBefore` + throw, `LakeportSession` fail-closed `domMayBePartial=false`, 0 queued effects) |
| Full web fixture unit suites + SSG real Wasm + Router/Motion | Node `v22.23.4` (`LAKEPORT_REQUIRE_REAL_WASM=1 bash packages/lakeport-cli/tests/run_web_fixture_units.sh` with fresh `workspace-board` dist) | **PASS** | **130/130 PASS (0 fail, 0 skipped)** + **9/9 Web Router & Motion PASS**; includes **28/28** `ssg_svg_release.test.mjs` (**6/6 `[real wasm]` PASS**) and `ssg_fixture_bootstrap.test.mjs` |
| Actual compiled Wasm codec tests (`workspace-board`) | Node `v22.23.4` (`canonical_codec_actual.test.mjs`, `production_codec_actual.test.mjs`) | **PASS** | Verified against fresh `workspace-board` `app_lp2.{js,wasm}` (`0527cdf9...`) |
| **Chrome for Testing `159` (Linux)** — Wasm startup | Real Chromium 159 + HTTP + CDP (`packages/lakeport-cli/tests/wasm_startup_browser.test.mjs`, `LAKEPORT_REQUIRE_BROWSER=1 LAKEPORT_REQUIRE_REAL_WASM=1`) | **PASS** | **8/8 PASS** (6.7s) against fresh `workspace-board` `app_lp2.{js,wasm}` |
| **Chrome for Testing `159` (Linux)** — Keyed reorder + Blink CDP preedit + cross-parent | Real Chromium 159 + HTTP + CDP (`packages/lakeport-web/tests/keyed_reorder_browser.test.mjs`, `LAKEPORT_REQUIRE_BROWSER=1 LAKEPORT_REQUIRE_REAL_WASM=1`) | **PASS** | **7/7 PASS** (7.7s) against compiled Lean `KeyedReorderRoot` Wasm (`28492b54...`): `/native` & `/fallback` head-to-tail, tail-to-head, reverse; Blink preedit `'かな' -> '漢字'` **replaces** cleanly (`'gamma漢字'`, `'epsilon漢字'`) synced to Lean with `blurDelta=0`, `focusDelta=0`, `eventsDuringReorder=[]`, 0 physical writes; cross-parent atomic pass on `/native`, preflight refusal (`cross-parent-no-moveBefore`) on `/fallback` preserving DOM & Blink preedit |
| **Firefox Nightly `159.0` (Linux, Gecko)** — Startup + `moveBefore` + anchored `/fallback` + cross-parent | Real Firefox Nightly `159.0` + HTTP + WebDriver BiDi (`packages/lakeport-web/tests/firefox_cross_browser.test.mjs`, `LAKEPORT_REQUIRE_FIREFOX=1 LAKEPORT_REQUIRE_REAL_WASM=1`) | **PASS** | **4/4 PASS** (5.4s): `workspace-board` streaming/wrong-MIME/404; `KeyedReorderRoot` native Gecko `Element.prototype.moveBefore` (`true`) head-to-tail/tail-to-head/reverse (`blur=0`, `focus=0`, selection `(1,4)`, scroll `(45,50)`, 0 writes); `/fallback` anchored relocation (`fallbackAnchoredDelta=1`, `blur=0`, `focus=0`, synthetic `CompositionEvent` preserved until `compositionend` syncs `'alpha漢字'`); cross-parent atomic Gecko `moveBefore` vs `/fallback` preflight refusal (`cross-parent-no-moveBefore`) |
| **Safari / WebKit (macOS / iOS)** | Out of Linux host scope (Apple lane owns macOS/iOS) | **UNRUN** | Explicitly unrun; Linux Playwright WebKitGTK is not macOS/iOS Safari and is not substituted |
| **Physical OS IMEs, Windows Edge/WebView2, Android WebView** | Out of Linux headless scope | **UNRUN** | Explicitly unrun |
| Docs hygiene (scoped to new doc) | `python3 scripts/check-docs-hygiene.py --check-fragments --json --roots docs/implementation/web-publication-ssg-browser-acceptance.md` | **PASS** | **23/23** relative links valid, `0` invalid links, `0` new duplicate numbered prefixes; `scripts/docs-hygiene-baseline.json` and docs 263–266 untouched |
| Docs hygiene (repo-wide on base `b666cb9c`) | `python3 scripts/check-docs-hygiene.py` & `scripts/test-check-docs-hygiene.py` | **PRE-EXISTING BASE FAIL (outside owned scope)** | 6/6 checker unit tests pass; live-repo check fails strictly on pre-existing `b666cb9c` items outside owned files: 4 stale links to pre-rename `264-keyed-placement-optimization.md` in `docs/research/{15-compiler-runtime-wasm-performance.md,current-framework-comparison.md}` and 2 pre-existing duplicate prefixes (`263`, `264`) from the prepared audit checkout |

---

## 6. Resource Safety & Operational Telemetry

- **Sequential execution**: Max 1 local compiler/emcc build at a time (`--jobs 1`, `LEAN_NUM_THREADS=1`, `EMCC_CORES=1`); max 1 headless browser at a time; zero `/dev/shm` scratch usage.
- **Transient cgroup headroom guard respected**: At `22:14:24Z`, shared agent slice `app-t3code-agents.slice` temporarily reached `40.23 GiB / 55.78 GiB` (`15.55 GiB` headroom, below the `16 GiB` floor) due to concurrent sibling workloads. An in-flight Firefox test run (`task-300`) was canceled, obsolete owned build intermediates (`workspace-board-task/`, `tmp/*`) were cleaned, and the bounded Firefox suite was only executed after a prelaunch guard confirmed **both** `host_avail = 41.73 GiB >= 16 GiB` and `cg_headroom = 23.44 GiB >= 16 GiB`.
- **OOM counter**: `/proc/vmstat` `oom_kill = 11` (unchanged across the entire session; **0** OOM kills).
- **Retained fixtures** (disk-backed under `/home/ubuntu/.cache/lakeport/tasks/web-acceptance-20261122/`):
  - `closure/` (verified 220-module closure + `receipt.json`)
  - `workspace-board/dist/web/` + `workspace-board/dist/bootstrap-receipt.json`
  - `fixtures/` (unit test fixtures)
