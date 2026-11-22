# S1 — compiled Lean Wasm web-runtime pilot (W0/W1 slice)

Review qualification: the saved rebuild demonstrates repeat-build byte equality,
not a proven cache-free clean rebuild. Source aggregate ordering and root Init input
coverage require correction before calling W0 complete reproducibility evidence.
See [independent review](08-web-runtime-review.md). The historical table below records
the original pilot claims; its clean-rebuild wording is superseded by this qualification.

**Superseded in part (2026-11-10, [10-web-abi.md](10-web-abi.md)).** The current artifacts implement
copied-message **ABI 2** with transactional replies, an exact count codec and lifecycle/retirement.
Everything below that names ABI v1, the v1 hashes, `lp_dispatch(len)`, the v1 browser pass or the 18/18
Node runs describes the **historical v1 bytes**, now in
`experiments/web-runtime/historical/abi-v1-2026-11-10/`. It is not evidence for the current `dist/`.
The W0 row's "clean scripted rebuild … byte-identically" claim is withdrawn. The supported wording is
**repeat-build byte equality** from an incremental build (cached generated C and objects). The v1
Init-source aggregate was locale-dependent (en_US.UTF-8) and omitted `Init.lean`. Both are corrected
in 10 §2.

Runnable pilot: [experiments/web-runtime](../../experiments/web-runtime/README.md).
Route: **stock Lean 4.35.0** (`eb6cafb7290e8bd5f2937522d8d804f58f02bafc`) → C → **wasm32 via
Emscripten 3.1.44** (Lean 4.35's own `build-template.yml` pin) with libuv v1.48.0 (Lean's pin).
No 4.34 fork artifacts were used and none are mixed in. There is no JavaScript counter, no server
mode and no remote execution: the JS host only copies 4-byte requests in and writes the
UTF-8 text the Lean code produced into the DOM.

## What was built

- `app/LakeportCounter.lean`: all of the semantics (decode/validate, transition, view text,
  reply encoding) behind a copied-message ABI v1. No shared Lean heap objects cross the boundary.
- `host/lakeport_host.c`: module init, owns the opaque Lean state, copies the byte buffers.
- The Lean runtime (`libleanrt.a`), the full `Init` (653 generated C files → `libInit.a`) and
  libuv were rebuilt from source for wasm32 with exactly two patches: libuv's Emscripten patch
  (copied verbatim from Lean's CMake) and a one-line signature fix for the Lean 4.35 Emscripten
  stub `lean_uv_os_get_group(uint64_t gid)`.
- Two variants: `step1`, plus the control `step3`, which changes one line (`stepSize` 1→3).
  The HTML, host and loader bytes are identical between them; only the Lean-derived wasm differs.

## Gate results (07 W0–W6)

| Gate | Status | Evidence |
|---|---|---|
| W0 provenance | **Passed for this slice** | `evidence/build-manifest.json`: Lean binary/header/Init-source/generated-C hashes, emsdk release hash + tarball sha256/md5 (matches the GCS `x-goog-hash`), libuv commit, patch/script/host hashes, flags, intermediate archive hashes. The module is wasm32 with non-shared memory and no memory64, threadless (no `-pthread`, no atomics instructions, no SAB). It has 16 imports, all Emscripten libc/WASI shims, none unresolved. EH uses legacy wasm exception opcodes. A clean scripted rebuild (`build-all.sh`) reproduced every intermediate archive and both final wasm/js **byte-identically**. |
| W1 compiled execution | **Passed on one browser** | Chrome 156.0.8078.80 stable, Linux x86. The browser served the hashed artifacts, `lp_init` returned rc 0, and the static server was **killed** (connection refused verified). Then 6 real clicks ran with 0 network requests and a Lean reply trace that ends at `count = 1`. The step3 control in the same browser produced +3/−3/reset steps. Node V8 smoke: 18/18 checks pass per variant, including malformed-frame/version/op rejection with state unchanged. See `evidence/browser/browser-run.json` and screenshots. |
| W2 semantics/ABI | **Not run** | Only the small ABI checks above. There is no native/Wasm differential corpus (big Nat, UInt overflow, Unicode/NUL, closures, memory growth, disposal). |
| W3 browser coverage | **Not run** | Chromium desktop only. Firefox, Safari macOS/iOS and Android are unknown. |
| W4 input/host | **Not run** | Click buttons only, no forms or IME. |
| W5 resources | **Partially observed, not measured** | wasm 1,313,498 B (213,319 gzip -9), loader 68,710 B (19,009 gzip). The strict meta CSP `script-src 'self' 'wasm-unsafe-eval'` booted with no violations. No startup/peak-memory/latency measurements; configured memory is 16 MiB initial / 2 GiB max, which is configuration, not measurement. **Offline reload fails** (no service worker), and a reload loses state. |
| W6 reload/HMR | **Not run** | |

## Recorded findings and failures

- `-sFILESYSTEM=0` **fails** module init. `Init.Data.Random`'s `initialize IO.stdGenRef` calls
  `lean_io_get_random_bytes`, which `open()`s `/dev/urandom` even under `LEAN_EMSCRIPTEN`, and
  that gives ENOSYS (`evidence/step1-fs0-init-failure.log`). The shipped build keeps the
  Emscripten default FS, so the loader contains FS/XHR/fetch code paths. The browser run made
  no requests beyond the static load. Removing that dependency means a runtime patch or an
  Init-pruning route, which is left open.
- Lean 4.35 rejects borrow annotations on `@[export]`, so the exported step consumes its arguments.
- The whole `Init` is linked: 3,826 of 4,522 functions come from Init, 5 from the app and 8 from
  the glue (`evidence/*-inventory.json`, attributed by symbol). The inventory counts `extern`,
  `implemented_by` and `unsafe` in Init but does not verify them; that trust is inventoried, not proven.
- Not done: the 4.34 fork specimen control from 07, and a stock 4.35 native-vs-wasm differential.
- Host constraint: `/` on t3-dev is about 100% full. The pipeline keeps work, emsdk temp and
  outputs in `/dev/shm/lakeport-web-runtime` (`TMPDIR` is set in `scripts/env.sh`). The first
  full rebuild was killed (exit 137) and then hit ENOSPC under `/tmp`; after the TMPDIR fix the
  rebuild succeeded with identical hashes. A full rebuild from scratch needs about 1 GB on `/`
  for emsdk, unless `EMSDK` points at an existing install, plus about 0.2 GB of tmpfs.

## Artifact for integration (historical v1; superseded by [10-web-abi.md §3](10-web-abi.md#3-current-evidence-abi-2-bytes))

`experiments/web-runtime/dist/step1/` (`SHA256SUMS` included): wasm
`4626d14605d02212efd2b0c3114219b653b63905649138c329fa8ba97987d87a`, loader
`e55ddd6a26b36a2615f309e8ea1e5c822f571eed68bba57044cf2dca1fccc7fe`; control
`dist/step3/` wasm `e80a0b3ac3e6d4b41a7c0f8f83e02a87681a17d78c1f332bc72e872d073f07fb`.
Interface: `createLakeportCounter()` → `lp_init()`, then write a request into `lp_in_buf()`
(capacity `lp_in_cap()`), call `lp_dispatch(len)`, and read the reply frame at `lp_out_buf()`
(format in the Lean file header). **v1 caveats found by review 08:**
- `-5` meant the transition was committed but no reply was produced.
- The u32 count header wrapped modulo 2^32.
- There was no dispose or retirement protocol.

Use ABI 2 instead.
