# Web runtime: outer-call retirement (reentry remedy)

2026-11-10, implementation subagent; no children. Remedies [review 13](13-web-abi-review.md)
finding 2 in [experiments/web-runtime](../../experiments/web-runtime/README.md). This amends contract
[10](10-web-abi.md) §1. The wire format, export set and `lp_glue_abi() = 2` are unchanged. This is an
ordinary ABI remedy, not a new feature. It is not a stable general ABI, not a Lean proof, not runtime
refinement, and it does not complete W2–W6. The canonical `app/LakeportCounter.lean` was **not**
changed (its hash is unchanged, so the parallel wire-proof work is unaffected).

## 1. Corrected contract

### Defect (pre-remedy ABI 2)

A nested entry while `busy` was set (`lp_enter` or `lp_lifecycle`) set `g_life = RETIRED`, but the
still-running outer export never re-read it:
- outer `lp_dispatch` copied the reply, installed the candidate and returned a positive length;
- outer `lp_init` wrote `READY` over `RETIRED`;
- outer `lp_dispose` wrote `DISPOSED` over `RETIRED`.

After that, the instance was usable again. This is now **reproduced**, not only source-derived (§3).

### Callback points

A *callback point* (marked `CB` in `host/lakeport_host.c`) is any place where control can leave the
glue and run code that might call back into an export. These are:
- `initialize_LakeportCounter`, `lakeport_init_state` and `lakeport_step` (Lean code);
- `lean_io_result_show_error`, which prints through Emscripten's JS stdout;
- every `lean_dec` / `lean_dec_ref` of a Lean object (possible finalizers).

`lean_alloc_sarray` can only trap (OOM), which is the existing post-trap path.

### Rule

After **every** callback point, the outer export re-reads the lifecycle (`g_life` is `volatile`). If
it is retired, the outer export:

1. **returns `-6`**, and never a positive length, `0`, `-1`, `-2`, `-3` or `-5`;
2. **publishes no reply**. Reply bytes this call had already copied to `lp_out_buf()` are zeroed. If
   retirement is seen before the copy, the buffer still holds the previous call's reply, which the
   host already published;
3. **installs no candidate**. The commit order is now: copy the reply, release the reply, release the
   original (`g_state = NULL` first), and only then `g_state = next`. Nothing after the install is a
   callback point, so a positive return implies no retirement was observed anywhere in the call;
4. **never writes `READY`, `DISPOSED` or `INIT_FAILED` over `RETIRED`.** Retirement wins over every
   other outcome, including init failure;
5. **performs no further Lean heap operations.** References the outer call still owns are
   *abandoned* (leaked), not released. Nothing pretends to roll back.

### Heap ownership after retirement is unknown

Retired is a separate state from the ordinary negative pre-commit outcomes. Those outcomes (`-3`,
`-4`, `-7`, `-5`, `-2`, `-1`) keep their existing meaning: the held state is exactly as before. A
retired instance makes **no state-recovery claim**. The only cleanup is dropping the Wasm instance.

| Site where retirement is observed | Old held state | Candidate / new state | Reply |
|---|---|---|---|
| `lp_init`, after the module initializer (site 1) or after its release/print | none held | `res` abandoned; module may be partially initialized | — |
| `lp_init`, after `lakeport_init_state` (site 2, from uninit or disposed) | none held | `s0` abandoned, never installed (`g_state` stays NULL) | — |
| `lp_dispatch`, after `lakeport_step` (site 3) or after releasing the pair | still referenced by `g_state`, never used again | `pair` / `next` / `reply` abandoned | not copied |
| `lp_dispatch`, `-5` path, after releasing the candidate (site 7) | still referenced, never used again | `next` released; `reply` **abandoned** (not released); no rollback counted | not copied; `-6` replaces `-5` |
| `lp_dispatch`, `-5` path, after releasing the reply (site 8) | still referenced, never used again | both released before observation; no rollback counted | not copied; `-6` replaces `-5` |
| `lp_dispatch`, after copying and releasing the reply (site 4) | still referenced, never used again | `next` abandoned, not installed | zeroed |
| `lp_dispatch`, after releasing the original (site 5) | **already released**: the instance holds no state | `next` abandoned, not installed | zeroed |
| `lp_dispose`, after releasing the state (site 6) | **already released** | — | — |

If the original was released before the retirement was observed, it stays released. The lifecycle is
retired, not disposed, and nothing reconstructs it.

### Other behaviour

- **Nested calls:** a nested `lp_dispatch`, `lp_init` or `lp_dispose` runs nothing and returns `-6`.
  A nested `lp_lifecycle` returns 4 and also retires, because it cannot tell reentry from a trapped
  call. Unguarded constant/statistics exports (`lp_glue_abi`, `lp_in_cap`, `lp_installs`, …) do not
  retire.
- **Exceptions:** a JS exception thrown from a callback unwinds through the outer export, like a
  trap. `busy` is left set, so the next `lp_lifecycle` call or guarded entry retires the instance.
- **`host.js`:** `-6` from `lp_dispatch` already retired the instance. `-6` from `lp_init` at boot now
  retires too, instead of failing as a generic error. No other host change.
- **`lp_installs`** counts only observable commits. It is incremented only together with a positive
  return.

## 2. C/JS ownership and reentry review notes

- **Normal paths** keep the reference accounting from review 13. The one ordering change is in the
  commit step: the original is now released before `g_state = next`, where before it was released
  after the install. Same references, different order. While that release runs, `g_state` is NULL
  but `busy` is set, so no nested export can see it. A trap there leaves `busy` set, which leads to
  retirement.
- **Abandoned references** on retirement are intentional leaks in an instance that must be dropped.
  They are not released, because a re-entrant callback may have run arbitrary JS and Wasm, so the
  heap is not trusted.
- **Unreachable in the current app:** the counter's `State` is a `Nat`, with no finalizers or
  external objects, and the app has no callbacks or IO. So in the *served* variants no nested entry
  can happen during an outer call. The new checks are defensive there. Only the fixture reaches them,
  through injected hooks.
- **`lp_lifecycle` from inside a callback retires the instance.** Future callback APIs must not poll
  the lifecycle as a harmless query while a call is in flight.
- **`-5` branch (oversize-guard correction).** The first remedy released the candidate and the
  reply and only then checked retirement once, counting a rollback regardless (glue `9f61e307…`,
  preserved). That violated rule 5 at site 7: a retirement observed during the candidate release
  was followed by the reply release. The parent inserted a check after **each** release (the reply
  is abandoned if the first release retires) and the rollback is counted only on a real `-5`. The
  `-5` branch is still unreachable in the served variants (the Lean encoder emits the 4-byte
  overflow frame instead); it is now **executed** only through the test fixture in §3.

## 3. Evidence

### Pre-remedy reproduction

`experiments/web-runtime/evidence/reentry-prefix-control/` holds the reproduction of the pre-remedy
defect:
- `lakeport_host_prefix_hooked.c` (`45248885…26da5`) is the historical pre-remedy glue
  (`717f2b2f…7b4cd`) with only the same six hook points inserted at the equivalent sites.
- It was linked with the reentry fixture's app object, giving wasm `93327a61…26ca5a`, which was not
  kept.
- Running the same `tests/reentry-smoke.mjs` against it gave **108 of 208 checks failing**
  (`prefix-hooked-reentry-result.json`):
  - outer dispatch returned **22**, a positive reply length, after nested retirement, and
    `lp_installs` went 2→3;
  - outer init returned 0 with the lifecycle back to READY;
  - outer dispose returned 0 with the lifecycle DISPOSED;
  - afterwards, dispatch, init and dispose worked again.
- The harmless-hook controls, unarmed run and throwing-hook case passed there too, so the test
  discriminates on the retirement rule itself.
- This is a hooked reconstruction, not the preserved production bytes.

### Current bytes

Amended for the `-5` oversize-guard correction: the archives below come from the FRESH=1 build;
the current dist is an **app relink** against them (see *Current artifacts*). Results for the
pre-guard FRESH=1 dist are kept under *Superseded* for history.

#### Pre-remedy bytes preserved

The pre-remedy bytes were preserved before the rebuild. Every pre-remedy ABI 2 `dist/` and
`evidence/` file, plus the pre-remedy glue source, was copied unchanged to
`experiments/web-runtime/historical/abi-v2-prefix-2026-11-10/`. Its `HISTORICAL-SHA256SUMS`
(`871ddd66…8db995`, 71 files) verifies:
- step1 `01cdd610…a107e01`;
- step3 `22473c6a…1376f61`;
- stepbig `ccc48e1c…747e62e4`;
- fault-step1 `24f59b56…eb5b036`;
- glue `717f2b2f…7b4cd`.

The v1 historical sums also still verify.

#### True fresh-output build

Command: `FRESH=1 JOBS=2 bash scripts/build-all.sh`, run inside a watchdog that would stop the build
if `/`, `/dev/shm` or MemAvailable fell below 1 GB.
- **Exit 0.** Lowest values seen during the run: MemAvailable 2725 MB, `/dev/shm` 9166 MB, `/` 86742 MB.
- **No downloads:** the sources and emsdk were already present, and step 00 only checked their pins.
- **Receipts:** `modules=653 c_files=653 preexisting_c_reused=0` and
  `objects=653 preexisting_objects_reused=0`. The manifest records `buildMode.fresh: true`.
- **Same bytes as the cached build.** The fresh outputs equal the earlier incremental outputs:
  - generated Init C receipt aggregate `421788f4…`;
  - Init source receipt aggregate unchanged;
  - `libleanrt.a 7e64eb49…`, `libInit.a 46b3d7af…`, `libuv.a 4f6dded4…`.

  This is a fresh-output receipt on this machine. It is **not** a hermetic build and not an
  independently downloaded toolchain.
- **Manifest rerun.** After the build, `60-manifest.sh` was edited so that its `statement` text
  depends on the build mode, and then rerun alone with `FRESH=1`. It only reads the fresh receipts
  and hashes. So `evidence/build-manifest.json` records the current script hashes, including the
  parent's `40-build-init.sh` fix (`6af36880…`).

#### Current artifacts (oversize-guard app relink; supersedes the FRESH=1 table below it)

The parent's per-release checks in the `-5` branch change compiled glue, so every variant was
relinked. Before that, all pre-guard `dist/` and `evidence/` files and the pre-guard glue source were
copied unchanged to `experiments/web-runtime/historical/abi-v2-reentry-preguard-2026-11-10/`
(`HISTORICAL-SHA256SUMS` `58eb0fbb…db31`, 91 files).

- **Build mode: app relink, not a fresh build.** Command:
  `RELINK_FROM_MANIFEST=historical/abi-v2-reentry-preguard-2026-11-10/evidence/build-manifest.json JOBS=2 bash scripts/relink-apps.sh`
  (exit 0). Init C generation and `libleanrt.a` / `libInit.a` / `libuv.a` were **not** rebuilt; the
  archives are reused and hash-equal to the prior FRESH=1 manifest (`99faea53…3a28`), which
  `60-manifest.sh` checks and records as `buildMode.mode = "app-relink"`, `fresh: false`,
  `archivesReusedFrom`. App Lean C was regenerated (unchanged, `fd3e6b28…`) and the glue recompiled.
  Manifest `a25ae845…42a2`. No repeat-equality relink was run.
- **Host sources:** `lakeport_host.c` `c23109c966d15ce526ec7f9521ca50e6058826c35d3c918ba1cce39098c81321`
  (parent's guard `db864e70…` plus test-only instrumentation and the top-comment fix); `host.js`
  unchanged `3de8810a…`.
- **Production object unchanged by the test instrumentation:** the glue object compiled without
  test defines from `c23109c9…` is byte-identical to the one from the parent's `db864e70…`
  (`aa0e8b97…21ef`), which is the object linked into step1/step3/stepbig.

| Variant (role) | wasm SHA-256 | loader SHA-256 |
|---|---|---|
| `dist/step1` (served app) | `15a5267d5b56a3643d8270e86e9f302315da3934be9441f15f28a2b8efde7a1b` | `f2f4efe2…6654177` (unchanged) |
| `dist/step3` (served control) | `0995e947aa2e35211857522c79904a65aca94b49ece9240516429e58fb943f9e` | same |
| `dist/stepbig` (test fixture) | `7139c194dc2d28650e68e8a5084c33017ec69d77478432d696c9fbc42165f159` | same |
| `dist/fault-step1` (test fixture, never served) | `64e9aa4424413bf875cc478f8c67e4e2ff754ac7659701c859969a80ef26a968` | `eb02dbaf…de64430` (unchanged) |
| `dist/reentry-step1` (test fixture, never served) | `99c64b3d0b8031803c2cc23a72ee71914428e75875ace989b962ace17cb71358` | `c9aff0fe…c73c7b8` (unchanged) |
| `dist/capviolation-step1` (**new** test fixture, `-DLP_REENTRY_TEST -DLP_CAP_VIOLATION_TEST`, never served) | `dc8cc1e3ca91465afcb9104d3bba44552a00a7b1f44909ebf42560f5e7d9a16f` | `5df7a48e…ceb59b` |

step1 wasm is now 1,316,722 B, 16 imports. The capviolation fixture has 17 imports and exports
exactly `lp_test_arm_reentry`, `lp_test_violate_cap_contract`, `lp_test_releases`,
`lp_test_heap_ops` as test hooks.

**The `capviolation-step1` fixture (NON-PRODUCTION).** `lp_test_violate_cap_contract(c)` makes the
glue pass `c` to `lakeport_step` instead of the caller's cap, *before* the step; the glue's own
`n > cap` check is unchanged. With `c = 4096` and caller cap 4, the unchanged Lean encoder returns
its real full reply, so the real `-5` branch runs. Two reentry sites were added in that branch:
7 (after the candidate release) and 8 (after the reply release). Test-only counters record each
Lean heap/runtime operation **issued by the glue** (inc, dec, alloc, Lean entry points; releases
separately). They do not count work inside Lean code.

#### Node/V8 runs on the relinked bytes (`tests/run-all.sh`, Node v22.23.4; not browser)

| Suite | Result |
|---|---|
| `node-smoke` step1 / step3 / stepbig | 43/43 each |
| `stepbig-bigcount` | 16/16 |
| `fault-step1-retirement` | 12/12 |
| oracle-diff step1 / step3 / stepbig | 3000 steps each, 0 mismatches |
| `reentry-step1-reentry` | 208/208 |
| **`capviolation-step1-capviolation`** (new) | **137/137** |
| `fixture-exports` (now 6 variants, incl. counters/violation absence) | 6/6 |

**`capviolation-step1-capviolation` (`evidence/capviolation-step1-capviolation.json`, `791b9ebb…`):**
- without the violation hook, cap 4 gives the Lean overflow frame (status 4), not `-5`;
- **plain `-5`** (increment, decrement, render at cap 4; increment at full-reply − 1): `-5`,
  rollbacks +1, installs unchanged, exactly 3 glue releases (pair, candidate, reply), out buffer
  untouched, lifecycle ready; afterwards render 3 / +1 → 4 / −1 → 3 and dispose/re-init work, so the
  held state was preserved;
- **site 7 and site 8, actual JS reentry** with nested dispatch / lifecycle / init / dispose: hook ran
  once, nested result `-6` (or 4), nested call issued no glue heap op, outer `-6`, **glue heap-op
  count at return equals the count at the end of the hook** (no heap work after retirement),
  releases 2 at site 7 (reply abandoned) and 3 at site 8, no rollback, no install, out buffer
  untouched, retired, and 3 further rounds of every export give `-6` with zero heap ops;
- the same no-heap-op-after-retirement assertion at the six earlier sites (nested dispatch);
- controls: a harmless hook at 7/8 gives an ordinary `-5` with state preserved; a throwing hook at
  7 escapes, stops after 2 releases, counts no rollback, and the instance is retired.

**Discriminating control** (`evidence/capviolation-preguard-control/`): the same instrumentation
with only the `-5` branch reverted to the pre-guard ordering fails **16/137** checks: at site 7 the
reply release runs after retirement and a rollback is counted; at site 8 a rollback is counted. The
pre-guard outer return was already `-6`; the defect was heap work and accounting after retirement.

#### Browser on the relinked bytes (Chrome 156, Linux; T3 preview tools)

Record: `evidence/browser/v4-browser-run.json` (`bd35391c…5054`), request log
`v4-static-server-requests.log`. In-page re-fetch hashes equal the step1 and fault-step1 rows above
and `host.js`. step1: boot rc 0, ABI 2, no test hook; real clicks render 0, + → 1, + → 2, − → 1;
cap 20 → status 4 then render 1; cap 3 → `-7`; cap 4096 → 2; still ready. fault-step1: trap →
retired, view keeps `count = 1`, buttons disabled. **Online only.** Not done: offline phase/reload,
step3, stepbig, other browsers, and any fixture with reentry or the cap violation (Node only).

### Superseded: FRESH=1 artifacts before the oversize guard

These rows, the FRESH=1 receipt and the Node and v3 browser results below are **historical** for the
pre-guard bytes now in `historical/abi-v2-reentry-preguard-2026-11-10/`. They do not describe the
current dist.

The canonical `LakeportCounter.lean` hash `c2783376…` and the generated app C are unchanged.

| Variant (role) | wasm SHA-256 | loader SHA-256 |
|---|---|---|
| `dist/step1` (served app) | `2ef24696aa3258e84292ded771cd29dc29c462e64349d93f41c993e4ee904e70` | `f2f4efe2…6654177` (unchanged) |
| `dist/step3` (served control) | `60475269ea6824154dce70f6d0b9b6b7ba871e99dbc4c3bf897de595da5cf32d` | same |
| `dist/stepbig` (test fixture) | `112974ec144e9c859f76632216819be8d2e143e4d619b73c463cf0c0a4229ba8` | same |
| `dist/fault-step1` (test fixture, never served) | `42de6c3efe78f7700852aadd1efcbb840b8d4a7a0925250d60f9bf7cf2d014c6` | `eb02dbaf…de64430` |
| `dist/reentry-step1` (**new** test fixture, `-DLP_REENTRY_TEST`, never served) | `96379f13397d3f657913c1fde5132b453d5d929aa87eaacc4517d1c41fbeef86` | `c9aff0fe…c73c7b8` |

- **Host sources:** `host.js` `3de8810ae870ca3bb4a0753952759690941fa4f9d50eeb939b55158031155bf3` and
  `lakeport_host.c` `9f61e307880c361240af6a74ddbcb951fb025b5682be998c840ffc579187e331`.
- **Repeat equality:** the `reentry-step1` wasm from the fresh build equals the one from the earlier
  incremental build of the same source.
- **step1 wasm:** 1,316,711 B (214,378 B with gzip -9), 16 imports, wasm32 memory that is not shared
  and not memory64, 1 tag, 12 glue and 6 app functions.
- **reentry fixture:** 17 imports (the extra one is the EM_JS hook) and 13 glue functions
  (`lp_test_arm_reentry` is the extra one).

#### Pre-guard Node/V8 runs (historical; Node v22.23.4, `tests/run-all.sh` inside the build; not browser)

| Suite | Result |
|---|---|
| `node-smoke` step1 / step3 / stepbig | 43/43 each |
| `stepbig-bigcount` | 16/16 |
| `fault-step1-retirement` (post-trap path) | 12/12 |
| oracle-diff step1 / step3 / stepbig | 3000 steps each, 0 mismatches |
| **`reentry-step1-reentry`** | **208/208** |
| **`fixture-exports`** | **5/5** |

**`reentry-step1-reentry` details.** A JS hook calls the real exports while the outer export's
frame is live:
- **Dispatch** at sites 3, 4 and 5, each with a nested `dispatch`, `lifecycle`, `init` or `dispose`.
  Every case checks:
  - the hook ran exactly once at the site;
  - the nested result was `-6` (or 4 for `lifecycle`);
  - the outer call returned `-6`;
  - `lp_installs` was unchanged;
  - the output buffer was untouched (site 3) or zeroed for the reply's length (sites 4 and 5);
  - the lifecycle is retired;
  - three further rounds of dispatch, init, dispose and lifecycle all give `-6` / retired, with no
    install.
- **Init** at site 1 from uninit and site 2 from uninit and from disposed, with the same nested
  calls. The outer init returns `-6`, and READY / INIT_FAILED is never written over retired.
- **Dispose** at site 6. The outer dispose returns `-6` and the lifecycle stays retired (not
  disposed). Init cannot revive it.
- **Controls:**
  - the hook calling only `lp_glue_abi` at each of the six sites lets the operation complete
    normally (commit, dispose and re-init);
  - an unarmed run gives init, +1, +1, −1, overflow rejection, render, dispose, re-init and render
    as expected;
  - a throwing hook unwinds through the outer dispatch, after which the instance is retired and
    stays retired;
  - a fresh instance starts at 0.

**`fixture-exports`.** step1, step3 and stepbig expose neither `lp_test_arm_trap` nor
`lp_test_arm_reentry`, and their loaders and symbol maps contain no reentry hook. fault-step1 exposes
only the trap hook, and reentry-step1 only the reentry hook.

#### Pre-guard browser record v3 (historical; Chrome 156, Linux; T3 preview tools)

Record: `evidence/browser/v3-browser-run.json`.
- **Hashes:** in-page re-fetch hashes equal the step1 and fault-step1 rows above and the new `host.js`.
- **step1:**
  - boot gives init rc 0 and glue ABI 2, and no test hook is exposed;
  - real clicks: render 0, + → 1, + → 2, − → 1;
  - probes: cap 20 gives status 4, a following render shows 1 (not committed), cap 3 gives `-7`,
    and cap 4096 commits 2;
  - the instance stays ready.
- **fault-step1:** the trap leads to retirement. The view keeps the last committed `count = 1`, the
  buttons are disabled and further sends are refused.
- **Not done:** the reentry fixture in a browser (`host.js` exposes no module handle for the hook),
  step3, stepbig, the offline phase and reload, and other browsers.
- The v2 browser record stays attached only to the pre-remedy bytes (`evidence/browser/README.md`).

## 4. Remaining limits

- **Hooks run in glue code.** The hooks run JS at glue sites right after Lean returns (or after a
  release). A callback from *inside* Lean code, an `@[extern]` IO effect, or a real finalizer is
  still not exercised, because that needs a Lean source change and an interpreter contract (D04).
- Retired heap ownership is unknown by design. There is no leak bound or memory-pressure test, and
  no recovery or persistence.
- **`-5`: executed only in the NON-PRODUCTION fixture.** Plain `-5` and retirement at both of its
  release sites now have Node/V8 evidence on `capviolation-step1`, reached by deliberately violating
  the cap contract before the step. The served bytes never take this branch (the encoder emits the
  overflow frame), and there is no browser run of it. The fixture's glue differs from the served
  glue only by test-define code; the shared production object is byte-identical to the parent's
  guarded source.
- **Init failure is still unrun**, including retirement inside it (`lean_io_result_show_error` and
  the release after it). No fixture forces a failing module initializer.
- The heap-op counters cover only operations the glue issues, not work inside Lean code or the
  runtime's internal frees.
- **Browser coverage on current bytes is only the short v4 record** in §3: one browser, step1 and
  fault-step1, online only. The v3 record applies only to the pre-guard bytes and the fuller v2
  record (offline clicks, step3, stepbig) only to the pre-remedy bytes. Reentry and the `-5`
  fixture have no browser evidence.
- These tests are Node/V8 runs. They are not Lean theorems and not C/runtime verification. The
  parallel wire proofs (encode size bound, nonzero-status state preservation) are term proofs about
  the Lean source. They are not evidence for this glue.
- W2 still lacks Unicode/NUL payloads, higher-order data, memory growth and OOM, callbacks from
  inside Lean, `-5` on served bytes and current init failure. W3–W6 are unchanged and **incomplete**.
