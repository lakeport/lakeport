# Independent Review: Streaming Wasm Startup (`dc8ddd86`) & CI/Release Gates (`56898d0c`)

**Date:** 2026-11-22
**Branch / Worktree:** `t3/review-startup-ci-commits` (`/home/ubuntu/.t3/worktrees/lakeport/t3-be78ef7e`)
**Reviewed commits (integrated on review branch):**
1. **Startup commit:** `dc8ddd8652b53e6175834567afd0a90046f9b0fc` (`web-runtime: propagate streaming Wasm startup failures and abort channels`, present via merge `03d88514`)
2. **CI/release commit:** `56898d0c00f0f746782efc415f2abaecdbe8dd91` (`ci: run native/web motion tests and fail closed on requested npm publish`, cherry-picked cleanly as `b1d9f573`)

---

## 1. Dispositions

- **Startup commit (`dc8ddd86`):** **Approve with fixes applied** (see Section 2). Core single-settlement and Emscripten 3.1.44 `createWasm`/`readyPromise` contract holds; independent audit surfaced 7 concrete lifecycle/edge defects in `boot.mjs` and `hydration-scheduler.mjs`, all fixed and covered by new unit, virtual-DOM, and **real headless Chromium** regression tests.
- **CI/release commit (`56898d0c` / `b1d9f573`):** **Approve with fixes applied** (see Section 3). Verbatim motion C-sanitizer and web-motion gates execute cleanly and fail-closed `NPM_TOKEN` validation works; independent audit surfaced a real tag-ref `workflow_dispatch` release/publish bug, missing `PyYAML` runner guard, non-idempotent test work-dir reuse, and an overclaim of atomic npm publishing, all fixed and verified.

---

## 2. Startup Review Findings & Fixes (`dc8ddd86`)

### Concrete Defects Found & Fixed

| # | Location | Defect | Fix Applied |
|---|---|---|---|
| 1 | `packages/lakeport-cli/web-runtime/hydration-scheduler.mjs:315-322` | Passing an already-`pending` or `ready` `streamingHook` to `instantiateWasmModule()` silently returned `{}` from `instantiateWasm()`, hanging `factory()` forever. | Reject synchronously before invoking `factory` when `streamingHook.state` is neither `'idle'`, `'failed'`, nor `'aborted'`. |
| 2 | `packages/lakeport-cli/web-runtime/boot.mjs:2069-2082` | `JSON.parse(cfgEl.textContent)` ran outside `try/catch` and accepted JSON `null`/arrays, causing unhandled promise rejections on auto-`boot()` and leaving `#lakeport-status` stuck on `"Loading…"`. | Wrapped `#lakeport-config` parse + plain-object check in `try/catch`, routing failures to `fail(err)` and returning `null`. |
| 3 | `packages/lakeport-cli/web-runtime/boot.mjs:498-548, 2144-2182` | `loadConfiguredPlugins()` and dynamic `import(href)` were not raced against `mountController.signal`; `#importPluginModule()` registered modules even after `this.#disposed === true`. | Added abort-signal racing to `loadConfiguredPlugins({ signal })` and `raceAbort(import(href))`, plus `if (this.#disposed) return null` after `await import(spec)`. |
| 4 | `packages/lakeport-cli/web-runtime/boot.mjs:2165-2177, 2224-2246` | In SSG mode (`data-lp-ssg-route`), `sessionsByContainer.set(root, session)` ran while `LakeportSession` had `container: null` (`#registeredContainer === null`), leaking dead entries in `sessionsByContainer` if cancelled/failed before `attachRenderer(root)`. Also, if `new LakeportSession()` threw after `attachRuntime()`, `client` was not disposed. | Registered `session` after `loadConfiguredPlugins()`, explicitly removed `sessionsByContainer` entry in `cleanupSession`, and tracked outer `client` to dispose it if constructor throws. |
| 5 | `packages/lakeport-cli/web-runtime/boot.mjs:2109-2115, 2227-2232, 2280-2285` | `onChange` could double-call `fail()` during failed `session.start()` and was not guarded against `cancelKind` or container ownership; final `show(null)` lacked a pre-commit abort check; pending mounts without `root` did not key on `status`. | Guarded `onChange` with `mounted && !cancelKind && (!root || sessionsByContainer.get(root) === s)`, keyed pending mounts on `root ?? status`, and checked abort before `mounted = true` / `show(null)`. |
| 6 | `packages/lakeport-cli/web-runtime/boot.mjs:2176, 2188-2192` | Missing/non-string `cfg.wasm` reached `new URL(undefined, baseURI)` or computed a broken binary URL from non-`.js`/`.mjs` paths. | Validated `typeof cfg.wasm === 'string' && cfg.wasm` and restricted `.wasm` rewrite to matching `/\.m?js([?#].*)?$/i`. |
| 7 | `packages/lakeport-cli/tests/wasm_startup_failure.test.mjs`, `packages/lakeport-cli/tests/wasm_startup_browser.test.mjs` | Missing regression tests for reused hook, abort-after-`receiveInstance`-before-`factory`-ready (`onLateModule`), config parse failures, plugin-load cancellation, independent mounts, and **real browser** execution. | Added 6 new unit/virtual-DOM tests (28 total in `wasm_startup_failure.test.mjs`) and new zero-dependency real headless Chromium CDP browser suite (`wasm_startup_browser.test.mjs`, 8 tests). |

### Complexity Assessment

The added loader lifecycle in `hydration-scheduler.mjs` (~391 lines) and `mount()` cancellation/cleanup in `boot.mjs` (~150 lines) earn their safety given Emscripten 3.1.44's `createWasm` contract (where `instantiateWasm(imports, receiveInstance)` takes no reject callback and synchronous throws fall through to `instantiateAsync`). Single settlement, non-reentrant delivery (`deliverCount <= 1`), `onLateModule` disposal, and independent-container isolation (`optContainer` sets `status = null`, keeping `#lakeport-status` untouched) are all verified.

---

## 3. CI / Release Review Findings & Fixes (`56898d0c`)

### Concrete Defects Found & Fixed

| # | Location | Defect | Fix Applied |
|---|---|---|---|
| 1 | `.github/workflows/release-cli.yml:163, 212` | `publish-release` and `publish-npm` checked `startsWith(github.ref, 'refs/tags/v')` without checking `github.event_name == 'push'`. A build-only `workflow_dispatch` (`publish_npm: false`) dispatched on a tag ref would unintentionally create a GitHub Release and publish to npm. | Tightened tag-triggered condition to `(github.event_name == 'push' && startsWith(github.ref, 'refs/tags/v'))` so `workflow_dispatch` with `publish_npm: false` stays build-only even on a tag ref. |
| 2 | `.github/workflows/release-cli.yml:226-308` & `docs/implementation/ci-motion-release-gates.md` | Preflight tarball validation was described as "failing atomically ... rather than half-publishing", overstating atomicity. Multi-package `npm publish` is inherently non-atomic across packages; mid-loop failure under `set -euo pipefail` exited without writing `$GITHUB_OUTPUT` (`published_count`, `publish_status`, `publish_reason`) or `$GITHUB_STEP_SUMMARY` reconciliation details. Also `unexpected_trigger` skipped writing `$GITHUB_STEP_SUMMARY`. | Moved `fail_publish` before the trigger check, added `published_count` output, wrapped `npm publish` to record exact already-published packages + failed tarball on mid-loop failure, and corrected doc language from "atomic" to preflight validation + explicit non-atomic partial-publish reporting. |
| 3 | `.github/workflows/ci.yml:40-47` | Assumed `PyYAML` is always preinstalled on `ubuntu-24.04` runners without verification. | Added `python3 -c 'import yaml'` check with fallback `sudo apt-get install -y python3-yaml` only when absent. |
| 4 | `tests/workflows/verify_workflows.py` | Reusing `--work-dir` appended duplicate lines to `npm_calls.log` (non-idempotent); docstring did not clearly state `GhaExprParser` is a bounded subset evaluator rather than full GitHub Actions expression parity; raw `ModuleNotFoundError` when PyYAML missing. | Cleared per-case work dirs/files before each run (verified idempotent across consecutive runs), documented exact subset-evaluator bounds (no implicit `success()`, case-insensitive equality, or JS-like type coercion), added actionable PyYAML import error, and added tests for tag-ref `workflow_dispatch` and mid-stream partial npm publish failure. |

### Verified `npm pack --dry-run` Artifact Tarball Names

Verified directly against the three package directories in this worktree:
- `packages/lakeport-npm/cli-linux-x64` (`@lakeport/cli-linux-x64`) -> `lakeport-cli-linux-x64-0.1.0.tgz` (matches `lakeport-cli-linux-x64-*.tgz`)
- `packages/lakeport-npm/lakeport` (`lakeport`) -> `lakeport-0.1.0.tgz` (matches `lakeport-*.tgz`)
- `packages/create-lakeport` (`create-lakeport`) -> `create-lakeport-0.1.0.tgz` (matches `create-lakeport-*.tgz`)

No real npm registry publish was performed (`npm publish` only ran against a local stub in `verify_workflows.py`).

---

## 4. Real Compiled Lean Wasm Fixtures & Provenance Bounds

Read-only borrowed compiled Lean Wasm fixtures (verified byte-for-byte unchanged before and after all runs; **not** freshly rebuilt from Lean source in this review):

| Fixture Path | SHA-256 |
|---|---|
| `/home/ubuntu/.cache/lakeport/tasks/cross-hmr/app/dist/web/wasm/app_lp2.js` | `5e7220cd4a58d478193f309b9ceac6cc5726daff62248cd18582a721c842c4a8` |
| `/home/ubuntu/.cache/lakeport/tasks/cross-hmr/app/dist/web/wasm/app_lp2.wasm` | `7d712eacaef08a127fc12d9e1b9f71ffa0427c0ad530c879221d1dc76e04c57b` |
| `/home/ubuntu/.cache/lakeport/tasks/css-registration-grammar/full-suite-v2/apps/workspace-board/dist/web/wasm/app_lp2.js` | `5e7220cd4a58d478193f309b9ceac6cc5726daff62248cd18582a721c842c4a8` |
| `/home/ubuntu/.cache/lakeport/tasks/css-registration-grammar/full-suite-v2/apps/workspace-board/dist/web/wasm/app_lp2.wasm` | `74893b323563d6f06438296bf3ed2c47ec666f8fb2746db8bdb8451574a3a08a` |

**Provenance limit:** Both fixtures are retained compiled Lean Wasm bundles produced by prior builds using Emscripten 3.1.44; they validate the current `packages/lakeport-cli/web-runtime/*.mjs` modules against real compiled Lean Wasm binaries, but do not re-verify the Lean-to-Wasm build pipeline itself.

---

## 5. Independent Commands & Results

All scratch/temp artifacts were kept under `/home/ubuntu/.cache/lakeport/tasks/review-startup-ci` (zero `/dev/shm` usage).

| Command | Subject / Evidence Class | Result |
|---|---|---|
| `TMPDIR=... LAKEPORT_TEST_TMP=... LAKEPORT_WEB_FIXTURE_TASK=... EMCC=/home/ubuntu/.cache/lakeport-web-runtime/emsdk-3.1.44/upstream/emscripten/emcc LAKEPORT_SSG_REAL_DIST=.../workspace-board/dist/web LAKEPORT_REAL_WASM_DIR=.../workspace-board/dist/web/wasm LAKEPORT_REQUIRE_REAL_WASM=1 bash packages/lakeport-cli/tests/run_web_fixture_units.sh` | Empirical: freshly compiled Emscripten 3.1.44 `canonical-host.cjs` & `emscripten-loader-probe.mjs` + virtual DOM + real HTTP + real compiled Lean `workspace-board` Wasm | **PASS** — `116/116` `node --test` (0 skipped, 0 failed) + `9/9` `test_web_router_motion.mjs` |
| `... LAKEPORT_REAL_WASM_DIR=.../cross-hmr/app/dist/web/wasm LAKEPORT_REQUIRE_REAL_WASM=1 node --test packages/lakeport-cli/tests/wasm_startup_failure.test.mjs` | Empirical: Emscripten 3.1.44 probe + virtual DOM + real HTTP + real compiled Lean `cross-hmr/app` Wasm | **PASS** — `28/28` (0 skipped, 0 failed) |
| `... LAKEPORT_REAL_WASM_DIR=.../workspace-board/dist/web/wasm LAKEPORT_REQUIRE_REAL_WASM=1 LAKEPORT_REQUIRE_BROWSER=1 node --test packages/lakeport-cli/tests/wasm_startup_browser.test.mjs` | Empirical: **Real headless Chromium** (`Google Chrome for Testing 159.0.8154.6`) via CDP + real HTTP + real compiled Lean `workspace-board` Wasm (preload reuse, gzip/brotli streaming, wrong-MIME buffered fallback, 404/corrupt/mid-body TCP abort, remount supersession + `unmount`, strict CSP allow/block, real Service Worker online/offline, malformed config auto-boot) | **PASS** — `8/8` (0 unhandled rejections, 0 page errors, preload fetched once without double-fetch) |
| `... LAKEPORT_REAL_WASM_DIR=.../cross-hmr/app/dist/web/wasm LAKEPORT_REQUIRE_REAL_WASM=1 LAKEPORT_REQUIRE_BROWSER=1 node --test packages/lakeport-cli/tests/wasm_startup_browser.test.mjs` | Empirical: **Real headless Chromium** (`159.0.8154.6`) + real compiled Lean `cross-hmr/app` Wasm | **PASS** — `8/8` |
| Missing-Wasm (`LAKEPORT_REAL_WASM_DIR=/nonexistent LAKEPORT_REQUIRE_REAL_WASM=1`) & missing-browser (`LAKEPORT_CHROMIUM=/nonexistent LAKEPORT_REQUIRE_BROWSER=1`) fail-closed checks | Empirical negative guards | **PASS** — both exited non-zero (`rc=1`) |
| `python3 tests/workflows/verify_workflows.py --work-dir /home/ubuntu/.cache/lakeport/tasks/review-startup-ci/wf-verify --execute-ci-motion` (run twice back-to-back on same `--work-dir`) | Empirical: YAML/bash syntax + subset GHA `if:` evaluator + verbatim C ASan/UBSan (`motion_core_san` 6/6, `motion_plugin_san`) + verbatim `motion_virtual_test.mjs` 7/7 + 8 `publish-npm` stubbed scenarios | **PASS** (both runs idempotent) |

---

## 6. Proof / Trust Boundary & Unrun Gates

- **Proof subjects / axioms:** No Lean theorems or `.lean` files were modified or re-checked in this review. All findings and checks above are **empirical tests** (unit, virtual DOM, C ASan/UBSan, local workflow script execution, and real headless Chromium on Linux) — **not** formal Lean proofs over executed definitions.
- **Explicitly unrun / unknown gates:**
  - **Firefox** and **Safari (desktop & iOS)** browser behavior: **unrun / unknown**.
  - **Hosted GitHub Actions** runner execution (`.github/workflows/ci.yml` and `.github/workflows/release-cli.yml` on real GitHub runners, live `gh release create`, live npm registry publish): **unrun** (local subset evaluator does not claim full GitHub Actions parity).
  - **Full Lean / CLI / runtime rebuild** (`lake build`, `lakeport build` on examples, `lean-verify`): **unrun** in this bounded review.
  - **Native desktop/mobile hosts** (GTK4/Linux, macOS AppKit, iOS UIKit, Android, Win32/Direct2D): **unrun**.

---

## 7. Resource Measurements

- Host `MemAvailable`: 50 GiB before start -> 38 GiB before Chromium -> 36 GiB after final Chromium pass (never below 16 GiB).
- Disk `/` free: 69 GiB -> 65 GiB (85% used).
- Agents cgroup (`app-t3code-agents.slice`): `memory.current` 29.5 GiB -> 34.3 GiB (`memory.max` 55.8 GiB, `memory.peak` 53.8 GiB), `oom_kill` stayed at baseline `11` (zero OOM kills during review).
