# Streaming Wasm startup failure propagation

Date: 2026-11-22
Scope: Bounded runtime startup failure tranche (`packages/lakeport-cli/web-runtime/hydration-scheduler.mjs`, `packages/lakeport-cli/web-runtime/boot.mjs`, startup integration/tests).

## Root cause in the actual Emscripten 3.1.44 + `boot.mjs` caller chain

Inspection of the compiled Emscripten 3.1.44 loader emitted by `Toolchain.ldflagsWasm` (`-sMODULARIZE=1 -sEXPORT_ES6=1 -sEXPORT_NAME=createLakeportRuntime`, `runtimeMethods = #["HEAPU8", "wasmMemory", "stackSave", "stackRestore", "stackAlloc"]`, observed in `app_lp2.js` SHA-256 `5e7220cd4a58d478193f309b9ceac6cc5726daff62248cd18582a721c842c4a8`) establishes the exact `instantiateWasm` contract:

1. `createLakeportRuntime(moduleArg)` creates `Module["ready"] = new Promise((resolve, reject) => { readyPromiseResolve = resolve; readyPromiseReject = reject; })` and returns `moduleArg.ready`.
2. `createWasm()` calls `addRunDependency("wasm-instantiate")` and invokes `Module["instantiateWasm"](info, receiveInstance)`. Emscripten passes only `(info, receiveInstance)` — neither `readyPromiseReject` nor `abort` is exposed on `Module` or passed to `instantiateWasm`.
3. Returning `{}` synchronously from `instantiateWasm` suppresses Emscripten's own `instantiateAsync` fallback, leaving `Module["ready"]` pending indefinitely unless `receiveInstance` runs or Emscripten's internal `abort()` fires. Conversely, throwing synchronously from `instantiateWasm` calls `readyPromiseReject(e)` **and still falls through** to `instantiateAsync(...)`.
4. Prior to this change, `createStreamingWasmHook` in `packages/lakeport-cli/web-runtime/hydration-scheduler.mjs`:
   - caught all async errors (`fetch` rejection, non-OK HTTP status, `resp.arrayBuffer()` failure, streaming + buffered `WebAssembly.instantiate` failure) with `console.error(...)` and returned without signaling failure, hanging `await factory(factoryOpts)` in `boot.mjs` `mount()` forever;
   - called `receiveInstance(result.instance, result.module)` **inside** the streaming-fallback `try/catch`, so a synchronous error thrown by `receiveInstance` (for example missing Emscripten exports or `initRuntime()` failure) fell through to `resp.arrayBuffer()` and risked a second instantiation / double `receiveInstance` delivery;
   - evaluated `new URL(wasmUrl, window.location.href)` synchronously outside the async block;
   - had no cancellation/disposal channel for remount supersession, `unmount(root)`, or `AbortSignal`, and `LakeportSession.dispose()` did not dispose `session.hydrationScheduler`;
   - in `boot.mjs`, `fail()` hid `#lakeport-status` (`status.hidden = !text`) if `cfg.failure` was omitted or empty.

## Implemented changes

### `packages/lakeport-cli/web-runtime/hydration-scheduler.mjs`

- **`createStreamingWasmHook(wasmUrl, options = {})`** (lines 54-243):
  - Retains the Emscripten `instantiateWasm(imports, receiveInstance)` function return shape (and `undefined` outside HTTP(S) / when `fetch` or `WebAssembly.instantiateStreaming` is unavailable / when `wasmUrl` resolves to a non-HTTP(S) scheme such as `file:` or `data:`).
  - Enforces a single-settlement state machine (`idle -> pending -> ready | failed | aborted`) with `deliverCount <= 1`:
    - Synchronous re-invocation after `idle` returns `{}` without fetching or calling `receiveInstance` again.
    - `new URL(wasmUrl, baseUrl)` runs inside the async task so malformed URLs settle through the failure channel without triggering Emscripten's synchronous `instantiateAsync` fallthrough.
    - Non-OK HTTP responses cancel the response body best-effort and throw without touching `WebAssembly.instantiate*`.
    - `application/wasm` responses attempt `WebAssembly.instantiateStreaming(Promise.resolve(resp.clone()), imports)`; on success, the unused clone body is cancelled best-effort. On streaming failure (while not aborted), execution falls through to buffered **compiled-Wasm** `resp.arrayBuffer()` + `WebAssembly.instantiate(buf, imports)` (preserving `streamErr` on `bufErr.cause` when both fail). No JS or remote application fallback is introduced.
    - `receiveInstance(result.instance, result.module)` is invoked outside the streaming-fallback `try/catch` behind a `deliverCount` guard so delivery/runtime-init failures never trigger buffered fallback or double readiness.
    - Exposes explicit failure/cancellation surface on the hook function: `hook.onFailure(listener)`, lazy `hook.settled` getter (no unhandled rejections if unused), `hook.abort(reason)` / `hook.dispose(reason)`, plus read-only getters `state`, `mode`, `error`, `deliverCount`.
- **`instantiateWasmModule(factory, factoryOpts = {}, options = {})`** (lines 253-351):
  - Coordinates Emscripten `factory(opts)` with `streamingHook`, `Module.onAbort`, and external `AbortSignal` into one single-settlement promise.
  - Resolves only when `factory(opts)` resolves to the initialized Emscripten module.
  - Rejects immediately if `streamingHook` fails/aborts, Emscripten calls `onAbort`, `factory(opts)` throws/rejects, or `signal` aborts; aborts in-flight `fetch` and forwards any late module resolution to `onLateModule`.

### `packages/lakeport-cli/web-runtime/boot.mjs`

- Re-exports `instantiateWasmModule` alongside `createStreamingWasmHook` (lines 61, 79).
- Tracks in-flight mounts per container in `pendingMountsByContainer` (line 287); `unmount(target, reason)` aborts any pending mount on that container before disposing active sessions (lines 313-323).
- `LakeportSession.dispose()` now disposes `this.hydrationScheduler` (line 690).
- `mount(options = {})` (lines 2007-2167):
  - Uses per-mount `AbortController`, forwarding optional caller `options.signal`, and superseding any prior in-flight mount on the same `root` without letting the superseded mount call `fail()` or clobber the winning mount's DOM/status.
  - Uses `instantiateWasmModule` with `createStreamingWasmHook` (resolving against `doc?.baseURI ?? win?.location?.href` and accepting `.js`/`.mjs` with optional query/hash).
  - Guarantees visible `#lakeport-status` error settlement (`hidden = false`, `data-state="error"`, non-empty fallback text when `cfg.failure` is absent) and optional `options.onError(err)` notification on real startup failures while returning `null` (preserving the existing `templates/index.html` and `boot()` caller contract).

## Formal proof evaluation vs trusted JS/loader boundary

**No new Lean theorem was added in this tranche.**

- **Trusted JS/loader boundary (not Lean-proved):** Everything fixed here — `fetch`, HTTP status handling, `Response.clone()`, `WebAssembly.instantiateStreaming`, buffered `WebAssembly.instantiate`, Emscripten `createWasm()` / `Module.ready` promise settlement, pre-instantiation `AbortSignal` / remount cancellation, and `#lakeport-status` error rendering — executes strictly **before** any compiled Lean Wasm module is instantiated in memory. When Wasm fetch or instantiation fails, no compiled Lean code can execute to decide startup failure or render the fallback status banner.
- **Why no Lean model proof was added:** Writing a Lean state-machine model of JS promises that is neither compiled to Wasm nor executed by `hydration-scheduler.mjs` / `boot.mjs` would be a disconnected model proof and would not establish runtime correspondence on the JS loader. Per `AGENTS.md` and `docs/architecture.md`, this pre-instantiation path is inventoried explicitly as trusted JS/Emscripten loader glue, covered by executable unit, real-Emscripten-probe, and real-compiled-Lean-Wasm tests.
- **Preserved compiled-Lean guarantees:** Both streaming (`WebAssembly.instantiateStreaming`) and buffered fallback (`resp.arrayBuffer()` -> `WebAssembly.instantiate`) execute the compiled Lean Wasm binary. No JavaScript or remote execution fallback was added, and no existing Lean theorems, axioms, or post-instantiation Lean admission/session paths were weakened or modified.

## Verification commands and empirical results

All temporary artifacts and `TMPDIR` were kept under `/home/ubuntu/.cache/lakeport/tasks/wasm-startup-failure` (never `/dev/shm`).

1. **Compiled Lean Wasm fixtures exercised (read-only inputs, SHA-256 recorded):**
   - `workspace-board`:
     - `app_lp2.js`: `5e7220cd4a58d478193f309b9ceac6cc5726daff62248cd18582a721c842c4a8`
     - `app_lp2.wasm`: `74893b323563d6f06438296bf3ed2c47ec666f8fb2746db8bdb8451574a3a08a` (2.8 MiB)
   - `cross-hmr/app` (Counter):
     - `app_lp2.js`: `5e7220cd4a58d478193f309b9ceac6cc5726daff62248cd18582a721c842c4a8`
     - `app_lp2.wasm`: `7d712eacaef08a127fc12d9e1b9f71ffa0427c0ad530c879221d1dc76e04c57b` (2.5 MiB)
   - Freshly compiled Emscripten 3.1.44 probe (`packages/lakeport-cli/tests/fixtures/emscripten-loader-probe.c`, `-sMODULARIZE=1 -sEXPORT_ES6=1 -sEXPORT_NAME=createLakeportRuntime`):
     - `emscripten-loader-probe.mjs`: `54e90e72b7569bd52a98cfbc59e60cd483ef6f57539097906118a84b2b4c8172`
     - `emscripten-loader-probe.wasm`: `59b93627dadbd541cda6bfa6b8213bfb05214b00c1f6f5669817e023c884c7cb`

2. **Targeted startup failure suite against Counter compiled Lean Wasm + Emscripten 3.1.44 probe:**
   ```bash
   EMCC=/home/ubuntu/.cache/lakeport-web-runtime/emsdk-3.1.44/upstream/emscripten/emcc \
     LAKEPORT_WEB_FIXTURE_TASK=/home/ubuntu/.cache/lakeport/tasks/wasm-startup-failure/web-fixtures \
     LAKEPORT_REQUIRE_REAL_WASM=1 \
     LAKEPORT_REAL_WASM_DIR=/home/ubuntu/.cache/lakeport/tasks/cross-hmr/app/dist/web/wasm \
     bash packages/lakeport-cli/tests/run_web_fixture_units.sh packages/lakeport-cli/tests/wasm_startup_failure.test.mjs
   ```
   Result: **22/22 passed, 0 failed, 0 skipped, 0 unhandled rejections** (`[unit]` 12/12, `[real Emscripten probe + HTTP]` 2/2, `[real compiled Lean wasm + HTTP + virtual DOM]` 8/8).

3. **Full `run_web_fixture_units.sh` suite against `workspace-board` compiled Lean Wasm:**
   ```bash
   EMCC=/home/ubuntu/.cache/lakeport-web-runtime/emsdk-3.1.44/upstream/emscripten/emcc \
     LAKEPORT_WEB_FIXTURE_TASK=/home/ubuntu/.cache/lakeport/tasks/wasm-startup-failure/web-fixtures \
     LAKEPORT_TEST_TMP=/home/ubuntu/.cache/lakeport/tasks/wasm-startup-failure/tmp \
     LAKEPORT_SSG_REAL_DIST=/home/ubuntu/.cache/lakeport/tasks/css-registration-grammar/full-suite-v2/apps/workspace-board/dist/web \
     LAKEPORT_REAL_WASM_DIR=/home/ubuntu/.cache/lakeport/tasks/css-registration-grammar/full-suite-v2/apps/workspace-board/dist/web/wasm \
     LAKEPORT_REQUIRE_REAL_WASM=1 \
     bash packages/lakeport-cli/tests/run_web_fixture_units.sh
   ```
   Result: **110/110 passed (`node --test`), 9/9 passed (`test_web_router_motion.mjs`), 0 failed, 0 skipped, 0 unhandled rejections**.

4. **Standalone check and explicit missing-Wasm guard:**
   - `node --test packages/lakeport-cli/tests/wasm_startup_failure.test.mjs` -> 12 passed, 10 explicitly skipped (env-gated probe/real-Wasm suites), 0 failed.
   - `LAKEPORT_REQUIRE_REAL_WASM=1 LAKEPORT_REAL_WASM_DIR=/nonexistent node --test packages/lakeport-cli/tests/wasm_startup_failure.test.mjs` -> exited non-zero as required.

## Resource observations

- Node.js `v22.23.4`, Emscripten `3.1.44`.
- Host `MemAvailable`: 50–52 GiB throughout; agent cgroup `/sys/fs/cgroup/user.slice/user-1000.slice/user@1000.service/app.slice/app-t3code.slice/app-t3code-agents.slice`: `memory.max = 59889623040`, observed `memory.current` 28.6–30.5 GB (headroom >= 25 GiB throughout), `oom_kill = 11` unchanged from baseline.
- Root filesystem `/` available: 70 GiB (84% used).

## Unrun gates and explicit scope limits

- **Browser execution gate (UNRUN):** All `boot.mjs mount()` tests above ran in Node.js v22 with real local HTTP + `fetch` + `WebAssembly.instantiateStreaming` + real Emscripten/compiled-Lean Wasm, against `ssg-prerender.mjs`'s virtual DOM (`loadPage`). Virtual DOM is **not** browser evidence. Real Chromium, Firefox, Safari (desktop and iOS) verification — including browser `modulepreload`/`preload` scheduling, strict CSP (`wasm-unsafe-eval` / `script-src`), COOP/COEP, Service Worker/offline interception, compressed transfer (`Content-Encoding: br`/`gzip`) with `Response.clone()` + `instantiateStreaming`, and real DevTools console/DOM visibility on startup failure — remains unrun.
- **Full CLI rebuild & `lakeport test` (UNRUN):** No Lean compiler sources were modified; `packages/lakeport-cli` binary rebuild and full `lakeport test` (including `VerifyStage3b`, native GTK/Android/Windows/Apple packs) were not run in this bounded tranche.
- **Native / mobile device gates (UNRUN):** iOS, macOS, Android, Windows, and Linux native hosts are unaffected and unrun in this web-runtime startup tranche.
