# Browser SQLite-Wasm OPFS + Dedicated Worker Acceptance Preparation

## Status & Scope Boundary

This note records a **source and lightweight-test preparation candidate** for hosted headless Chromium Dedicated Worker + OPFS SAHPool acceptance of `packages/lakeport-plugin-storage`.

- **Prepared base:** `812436c2dce6ec7c9d76a18da3042b2b8651f64d`
- **Target `main` baseline (PR5 accepted):** `4cf66f38d79575ca38b08e2cdb27f486a60feb79`
- **Execution class of this preparation:** pure Node `--test` doubles, `node --check`, `bash -n`, Python unit tests, and docs-hygiene check ONLY.
- **Explicitly UNRUN in this preparation:** real Chromium/browser execution, real `@sqlite.org/sqlite-wasm` Wasm execution (Node or browser), Lean 4 compilation / `leanchecker` / `--verify-outputs` decoding, and Linux C / ASan / UBSan compilation or execution. Do **not** treat these lightweight doubles as empirical browser OPFS/worker acceptance.
- **Target acceptance claim (once hosted CI runs and passes):** bounded browser storage-component acceptance in headless Chromium on Linux using Dedicated Workers and the official `@sqlite.org/sqlite-wasm@3.54.1-build1` OPFS SAHPool VFS. It is **not** a full application/GUI, physical-device, Firefox/Safari/WebKit, WAL, crash-durability/security, or all-platform readiness claim. Lean proof theorems cover only the formalized codec/admission model and do not transfer to JS, C, Wasm, OPFS, browser, or OS runtime behavior.
- **Unchanged contracts:** `lakeport.sqlite.wasm-driver/2`, Wire V1/V2 (`sqlite.*.v1` / `sqlite.*.v2`), `storage.mjs`, all Lean modules, and native Linux/Android/Apple/Windows adapters remain untouched.

## Candidate File Inventory (SHA-256)

| File | Role | SHA-256 |
|---|---|---|
| `packages/lakeport-plugin-storage/native/web/sqlite-wasm-driver.mjs` | Optional verified `options.vfsName` selection (`sqlite3_vfs_find`, passed to `sqlite3_open_v2`, post-open `sqlite3_js_db_vfs` check); preserves VFS `0` / memory default and caller-declared capability labeling | `a0247b328977a5ef5a2fd16e7fb50b7b36f2c5eaacf845952787f00f6146597b` |
| `packages/lakeport-plugin-storage/tests/browser_opfs_harness.mjs` | Pure-Node helpers: Chrome binary discovery, `/dev/shm` + symlink rejection, required Lean fixture & pinned provider dist verification, allowlisted loopback HTTP server (COOP/COEP/CORP + Wasm MIME), and strict report admission validator | `ba31a24379a42dd45b0bb0b23a5d16226ad472ab731eef17cf24dd83983c869b` |
| `packages/lakeport-plugin-storage/tests/browser_opfs_worker.mjs` | Real Dedicated Worker ESM script executing production `storage.mjs` + `sqlite-wasm-driver.mjs` + pinned `index.mjs` across Worker1 (`pauseVfs()`) and fresh Worker2 reopen (`readOnly` + RW + `removeVfs()` scoped cleanup) | `a2bbc8702acdfecafc596d69370c37eb3a846ff97bcc9d6bcd4b01c740942bf9` |
| `packages/lakeport-plugin-storage/tests/test_browser_opfs_worker.mjs` | Hosted headless Chromium CDP runner (`--headless=new`, `--disable-dev-shm-usage`, fresh disk-backed `--user-data-dir`, default disk-backed BrowserContext, bounded timeouts, owned child/profile cleanup) | `b9f9354973faf92d1e8f652cc6c8d02c0b1e1371df45ba1d80bad96773b99548` |
| `packages/lakeport-plugin-storage/tests/test_browser_opfs_admission.mjs` | Pure-Node negative/control tests for `/dev/shm` guards, Chrome discovery, loopback allowlist/headers, 25+ report-admission rejections, and CLI pre-flight failures (no browser launch) | `e6bea5b57e453d0cb31c8f4f18927194b9d40888b00387f314c7aff09f486aa6` |
| `packages/lakeport-plugin-storage/tests/test_official_driver_capability.mjs` | Preserves all 5 existing capability tests and adds 4 controlled VFS selection / unregistration / mismatch / persistence non-inflation test groups | `c11622cf01f0467fb3cdeea41021bf790bb43606d96cabab8adfbbe84982c4cb` |
| `packages/lakeport-plugin-storage/tests/run_hosted_ci.sh` | Starts from exact `main` (`4cf66f38`) script; preserves all existing Lean/Linux/Node gates and adds bounded (`<= 60s`) Chromium OPFS/Worker phase, `for host in linux web browser` Lean cross-decoding, admission tests, and extended receipt | `8d9e8cce539db140efe3420569f36bc3c65449a23814820b4b5f29a5f98279a4` |
| `packages/lakeport-plugin-storage/tests/run_all.sh` | Adds pure-Node `test_browser_opfs_admission.mjs` to `run_web_gate` (no browser execution) | `e845b7cdf31dd6603c3c5be08aa78e13fa2bcb6c819a3f7f60dbd02dfd4d4724` |

## Primary API Provenance (Pinned `@sqlite.org/sqlite-wasm@3.54.1-build1`)

Inspected from a read-only task-owned extraction of `/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/storage-promotion-v2/sqlite-wasm-provider.tgz` (verified SHA-512 base64 `foW427VBLJ3G87bsnvQTZCc9zYe0Fq1wH0pz1I6BlKLKXcArIAyTkHtq0iT2llmhcMQt9T/p6l5PpQQh+6O8uQ==`):

- `package/dist/index.mjs` (SHA-256 `0dcdd860e6ec672623b13b8b8e41bb6c78be7a5df80ec553fc4f69160161c8af`):
  - Built from SQLite `3.54.1` (`SQLITE_SOURCE_ID` `2026-10-16 14:45:20 555e07ef33f69a0957d24d8e555b702464a131d6f1607f4c3c1e4551e8e6ca76`), Emscripten SDK `5.0.5`.
  - Default ESM export: `sqlite3InitModule` (with `locateFile` and `WebAssembly.instantiateStreaming(fetch(..., { credentials: "same-origin" }))`).
  - `capi.sqlite3_open_v2(filename, ppDb, flags, zVfs)` accepts a JS string VFS name or `0` (`wasm.ptr.null`).
  - `capi.sqlite3_vfs_find(vfsName)` returns a non-zero `sqlite3_vfs*` Wasm pointer if registered, `0` otherwise.
  - `capi.sqlite3_js_db_vfs(dbPtr, 0)` calls `sqlite3__wasm_db_vfs(dbPtr, 0)` returning the `sqlite3_vfs*` pointer actually bound to `"main"`.
  - `capi.sqlite3_js_vfs_list()` returns the array of currently registered SQLite VFS names.
  - `sqlite3.installOpfsSAHPoolVfs({ name, directory, initialCapacity, clearOnInit })` registers a non-default `opfs-sahpool` VFS backed by `FileSystemFileHandle.prototype.createSyncAccessHandle()` inside a Dedicated Worker:
    - Uses `opfsIoMethods.$iVersion = 1` (WAL is not supported; driver keeps `walSupported: false`, `walVerified: false`).
    - `xClose` flushes the SyncAccessHandle (`file.sah.flush()`) and unmaps open SQLite files.
    - `xOpen` supports `SQLITE_OPEN_READONLY` on existing pool files without `SQLITE_OPEN_CREATE`.
    - `poolUtil.pauseVfs()` unregisters the VFS and closes all acquired `FileSystemSyncAccessHandle`s **without** clearing OPFS files; `poolUtil.isPaused()` reports paused state.
    - `poolUtil.getFileNames()` enumerates virtual paths mapped in the SAHPool before opening SQLite in Worker2.
    - `poolUtil.removeVfs()` unregisters the VFS, closes SyncAccessHandles, removes `.opaque`, and removes **only** its own bottom-most OPFS directory (`#dhVfsParent.removeEntry(#dhVfsRoot.name, { recursive: true })`). Using a single-level task-prefixed directory (`/lakeport-opfs-test-<runId>`) ensures cleanup deletes only task test data and never all origin storage.
  - When `crossOriginIsolated` is true, `index.mjs` also auto-initializes `opfs` / `opfs-wl` via `new Worker(new URL("sqlite3-opfs-async-proxy.js", import.meta.url))`; therefore `/provider/sqlite3-opfs-async-proxy.js` (SHA-256 `02c38ed7f2d41d2b57ee02241d7f8a09059e1ded16749013f2412137614aa459`) is explicitly allowlisted alongside `/provider/index.mjs` and `/provider/sqlite3.wasm` (SHA-256 `b8a92a19f441a90ff2339fe988fbe317c4adf3ed844096f12aee04aa72d58257`).
- `package/dist/index.d.mts` (SHA-256 `ed4599a52738d0c828e988f1e3a2549a133e9e5beb1690d594a7c3308fc15784`) and `package/dist/node.mjs` (SHA-256 `da54eaac83545d548ed4d85a044a75854870a4c00b6565f0e342d2603e4d00e9`) confirm matching C-API signatures (`sqlite3_vfs_find`, `sqlite3_js_db_vfs`, `sqlite3_js_vfs_list`, `sqlite3_open_v2`).
- Primary SQLite documentation references:
  - [SQLite `sqlite3_open_v2` C API](https://www.sqlite.org/c3ref/open.html)
  - [SQLite `sqlite3_vfs_find` C API](https://www.sqlite.org/c3ref/vfs_find.html)
  - [SQLite Wasm OPFS SAHPool persistence documentation](https://sqlite.org/wasm/doc/trunk/persistence.md#vfs-opfs-sahpool)

## Lean Decoder Protocol Reuse

No Lean source or schema changes are required. `packages/lakeport-plugin-storage/tests/lean_audit_and_fixtures.lean --verify-outputs` already decodes and exact-matches:

- `CAP_V2=<json>` (emitted from both Worker1 and Worker2)
- `REAL_SQLITE_QV2=<json>` (emitted from both Worker1 and Worker2 using Lean-emitted `FIXTURE_QV2`)
- `REAL_SQLITE_TXV2=<json>` (emitted from Worker1 using Lean-emitted `FIXTURE_TXV2`)
- `REAL_SQLITE_MIGV2=<json>` (emitted from Worker1)

This yields 6 verified Lean-decoded lines per browser run (`LEAN_HOST_DECODE_SUMMARY count=6`), validated alongside Linux and Node Wasm decodes.

## Tests Executed Locally vs UNRUN

### Executed Locally (Lightweight Doubles & Syntax Only)

- `bash -n packages/lakeport-plugin-storage/tests/run_hosted_ci.sh` — PASS
- `bash -n packages/lakeport-plugin-storage/tests/run_all.sh` — PASS
- `node --check` on all modified/created `.mjs` files — PASS
- `node --test packages/lakeport-plugin-storage/tests/test_official_driver_capability.mjs` — PASS (9/9: 5 existing capability tests + 4 optional-VFS control groups)
- `node --test packages/lakeport-plugin-storage/tests/test_browser_opfs_admission.mjs` — PASS (6/6: `/dev/shm` + symlink rejection, Chrome discovery, required fixtures & provider dist, loopback allowlist/COOP/COEP/CORP/MIME, 25+ report-admission mutations + raw-file consistency, and CLI pre-flight failures without browser launch)
- `node --test packages/lakeport-plugin-storage/tests/test_web_test_provider.mjs` — PASS (8/8, including contracts-only `test_web_storage.mjs` 11/11 with `wasmRealExecuted=false`)
- `python3 -B -m unittest discover -s packages/lakeport-plugin-storage/tests -p 'test_*.py' -v` — PASS (9/9)
- `python3 scripts/check-docs-hygiene.py --strict-baseline --check-fragments` — PASS

### Explicitly UNRUN (Required in Hosted CI Before Acceptance)

- Headless Chromium Dedicated Worker + OPFS SAHPool execution (`test_browser_opfs_worker.mjs`)
- Real Node `@sqlite.org/sqlite-wasm` execution (`test_web_storage.mjs` with `LAKEPORT_STORAGE_TEST_REQUIRE_REAL=1`)
- Lean 4.35.0 compilation, `leanchecker`, axiom audit, and `--verify-outputs` cross-decoding for `linux`, `web`, and `browser`
- Linux C `storage_linux.c` ASan/UBSan + real `libsqlite3.so.0` execution

## Compatibility Risks to Monitor on First Hosted Run

1. **Hosted Ubuntu 24.04 Chrome/Chromium availability and flags:** `test_browser_opfs_worker.mjs` discovers `/usr/bin/google-chrome` (preinstalled on GitHub-hosted `ubuntu-24.04`) and launches with `--headless=new --no-sandbox --disable-gpu --disable-dev-shm-usage --remote-debugging-port=0 --user-data-dir=<disk-dir>`. If a hosted runner image omits Chrome or changes headless OPFS behavior, the runner fails closed with explicit stderr diagnostics rather than skipping.
2. **Default BrowserContext vs Incognito:** `test_browser_opfs_worker.mjs` intentionally creates its CDP target in the default browser context (no `Target.createBrowserContext`) backed by the fresh per-run `--user-data-dir` on disk, because Chromium off-the-record contexts can restrict or memory-back OPFS.
3. **Auto-init of `opfs` / `opfs-wl` under COOP/COEP:** Because COOP/COEP enables `crossOriginIsolated`, `index.mjs` may spawn nested `sqlite3-opfs-async-proxy.js` workers during `sqlite3InitModule()`. The loopback server allowlists `/provider/sqlite3-opfs-async-proxy.js` so auto-init does not trigger a 4-second timeout or console error; if hosted CI ever logs an unexpected `opfs-wl` warning/error or delays worker shutdown, inspect `browser-opfs.log` and `workerWarnings` in the retained artifact.
4. **Step runtime budget:** The existing `storage_sqlite_component` CI step has `timeout-minutes: 5`. The browser phase is bounded with `LAKEPORT_BROWSER_TIMEOUT_MS=45000` and `timeout 60`, keeping total runtime well within the existing 5-minute step without adding any new runner, job, or workflow trigger.

## Parent Transplant & Hosted CI Verification Instructions

From a clean branch created on `main` (`4cf66f38d79575ca38b08e2cdb27f486a60feb79`), transplant ONLY the owned candidate files from this commit (replace `<CANDIDATE_SHA>` with the commit SHA reported by this task):

```bash
git checkout -b storage-browser-opfs-acceptance 4cf66f38d79575ca38b08e2cdb27f486a60feb79
git checkout <CANDIDATE_SHA> -- \
  packages/lakeport-plugin-storage/native/web/sqlite-wasm-driver.mjs \
  packages/lakeport-plugin-storage/tests/browser_opfs_harness.mjs \
  packages/lakeport-plugin-storage/tests/browser_opfs_worker.mjs \
  packages/lakeport-plugin-storage/tests/test_browser_opfs_worker.mjs \
  packages/lakeport-plugin-storage/tests/test_browser_opfs_admission.mjs \
  packages/lakeport-plugin-storage/tests/test_official_driver_capability.mjs \
  packages/lakeport-plugin-storage/tests/run_hosted_ci.sh \
  packages/lakeport-plugin-storage/tests/run_all.sh \
  docs/implementation/storage-browser-opfs-worker-acceptance-prep.md

# Verify candidate hashes & lightweight local checks before pushing a PR branch:
bash -n packages/lakeport-plugin-storage/tests/run_hosted_ci.sh packages/lakeport-plugin-storage/tests/run_all.sh
node --test packages/lakeport-plugin-storage/tests/test_official_driver_capability.mjs
node --test packages/lakeport-plugin-storage/tests/test_browser_opfs_admission.mjs
node --test packages/lakeport-plugin-storage/tests/test_web_test_provider.mjs
python3 -B -m unittest discover -s packages/lakeport-plugin-storage/tests -p 'test_*.py' -v
python3 scripts/check-docs-hygiene.py --strict-baseline --check-fragments
```

When pushed as a PR against `main`, the existing `cli-and-lean-verify` job's `storage_sqlite_component` step (`timeout-minutes: 5`) will execute `bash packages/lakeport-plugin-storage/tests/run_hosted_ci.sh` and upload `storage-component-<run_id>-<run_attempt>` containing:

- `browser-opfs.log`, `browser-opfs-report.json`, `browser-real-sqlite.out`, `browser-lean-decode.log`, `browser-opfs-admission.log`
- `linux-real-sqlite.out`, `linux-lean-decode.log`, `web-real-sqlite.out`, `web-tests.json`, `web-lean-decode.log`
- `provider-integrity.json`, `lean-audit.log`, `lean-wire-fixtures.txt`, `official-driver-capability.log`, `receipt.json`
