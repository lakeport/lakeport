# Web runtime copied-message ABI 2 (pilot counter)

2026-11-10. This document implements the remedies from [independent review 08](08-web-runtime-review.md)
for the S1 compiled-Lean Wasm counter in [experiments/web-runtime](../../experiments/web-runtime/README.md).
It is a pilot app-slice contract. It is not a stable general runtime ABI, not framework feasibility,
and it does not complete W2–W6. It keeps the existing route: Lean 4.35.0 → C → wasm32 with
Emscripten 3.1.44, threadless, no JS app semantics and no remote or JS fallback.
The v1 artifacts and evidence are preserved unchanged in
`experiments/web-runtime/historical/abi-v1-2026-11-10/`. **The v1 browser pass applies only to the
v1 bytes.**

> **Amendment (2026-11-10, [14-web-reentry.md](14-web-reentry.md)).** Review 13 finding 2: a nested
> entry retired the instance but the outer `lp_dispatch` could still commit and return a positive
> length, and outer `lp_init`/`lp_dispose` could overwrite retired with ready/disposed. The glue now
> makes retirement sticky across every outer path (contract in 14 §1). Wire format, export set and
> `lp_glue_abi() = 2` are unchanged. The §3 evidence below describes the **pre-remedy** ABI 2 bytes,
> preserved in `experiments/web-runtime/historical/abi-v2-prefix-2026-11-10/`; current-byte
> evidence is recorded in 14 §3.

## 1. Contract

### Layers and authority

| Layer | Owns | Must not |
|---|---|---|
| `app/LakeportCounter.lean` | decode/validate, transition, view text, reply encoding, and the **reply-fit decision** | perform IO |
| `host/lakeport_host.c` (glue ABI 2) | module init once per instance, the one opaque Lean state reference, copying bytes, the length and capacity checks, the **commit point**, lifecycle | inspect request or reply contents beyond their lengths |
| `host/host.js` | DOM event → opcode byte, frame validation, writing Lean's view text, retirement policy | compute counts or text, retry, fall back |

### Wire format (`abiVersion = 2`, little-endian)

- **Request:** exactly 4 bytes: `'L' 'P' 0x02 op`, where `op` is 0 render, 1 increment, 2 decrement or 3 reset.
- **Reply, status 0–3:** `'L' 'P' 0x02 status countLen:u32 count:u8[countLen] viewLen:u32 view:UTF-8[viewLen]`.
  - `count` is the exact Lean `Nat` as an unsigned little-endian magnitude. It is minimal: there is no trailing `0x00`, and zero has `countLen = 0`. There is no modular truncation.
- **Overflow reply, status 4:** exactly `'L' 'P' 0x02 0x04`. It carries no state fields.
- **Length fields:** `countLen` and `viewLen` are exact by construction. Lean computes the full size `need = 12 + countLen + viewLen` before it writes any u32 field. It encodes the reply only if `need ≤ cap`, and `cap` is a `UInt32`, so every written length is below 2^32. Any reply that does not fit becomes status 4. This is the explicit validated bound for the u32 length fields. The count is unbounded in Lean; it reaches the wire exactly, or the reply is rejected as a whole.

### Status semantics (decided in Lean)

| Status | Meaning | State the host holds afterwards | Reply fields |
|---|---|---|---|
| 0 | Transition committed | the candidate `update m s` | describe the new state |
| 1 / 2 / 3 | Bad frame or length / unsupported version / unknown op: **rejected** | the original `s` | describe the current state |
| 4 | Reply would exceed the caller's `cap`: **rejected**, including valid transitions | the original `s` | none |

Status 4 never means "committed without a reply". The candidate is discarded before commit, so
resending the same request with a larger capacity is a first attempt, not a duplicate. v1's
`-5 = committed without a reply` ambiguity is removed.

### Glue exports and transaction protocol

`lp_dispatch(len, cap)` handles the request in `lp_in_buf()[0..len)`:

1. **Guards** (nothing runs; the state is unchanged):
   - retired or busy on entry → `-6`;
   - not ready → `-3`;
   - `len > lp_in_cap()` (64) → `-4`;
   - `cap ∉ [lp_min_reply_cap() = 4, lp_out_cap() = 4096]` → `-7`.
2. `lean_inc(orig)`. The glue **retains the original state** across the consuming `lakeport_step(orig, req, cap)` call. Lean's `step` is pure, and the extra reference also prevents in-place reuse of the state object.
3. **Pre-commit validation:** if the reply size exceeds `cap`, Lean has violated its contract. The glue drops the candidate, keeps the original, counts a rollback and returns `-5`. No reply is written.
4. **Commit point:** the glue copies the reply out, releases the original and installs Lean's returned state, then returns the reply length (> 0). For statuses 1–4, Lean returns `s` itself, so the installed state is the original.

Every negative code leaves the held state exactly as it was before the call. For `-6`, see lifecycle below.
The other exports are:
- `lp_init`, `lp_dispose` and `lp_lifecycle`;
- `lp_glue_abi` (= 2) and `lp_ptr_bytes`;
- `lp_in_buf`, `lp_in_cap`, `lp_out_buf`, `lp_out_cap` and `lp_min_reply_cap`;
- the statistics counters `lp_installs` and `lp_rollbacks`.

### Lifecycle (`lp_lifecycle`)

`0 uninit → lp_init → 1 ready ⇄ (lp_dispose → 2 disposed, lp_init → 1 ready)`

- `lp_init`:
  - from uninit, it runs the Lean module initializer once per Wasm instance. A failure goes to `3 init-failed`, which is **sticky** (`-1`).
  - from disposed, it creates a fresh `initState` without re-running module initialization.
  - from ready, it returns `-2`.
- `lp_dispose` releases the held state. Without a state it returns `-3`.
- **Reentrancy and in-flight guard:** every Lean-calling export sets `busy` for its whole duration. If `busy` is already set on entry, or when `lp_lifecycle` observes it, the instance moves to `4 retired`.
  - Both cases are handled the same way. In single-threaded Wasm, either a Lean call re-entered the glue, or an earlier call never returned (trap, `abort`, OOM unwinding through Wasm).
  - Retired is sticky: `lp_dispatch`, `lp_init` and `lp_dispose` all return `-6` and run nothing. `lp_dispose` deliberately does **not** release memory, because the heap may be mid-update.
  - **Outer calls (amended, 14 §1):** a retirement that happens *during* an outer export (nested entry) is observed by that outer export at every callback point. The outer call then returns `-6`, publishes no reply and installs no candidate, and never writes ready/disposed/init-failed over retired.

### Host policy and recovery limits

- **Retirement:** `host.js` retires the instance when any exception escapes an export or the glue returns `-6`. Retiring sets `ready = false` and `retired = true`, disables the buttons, records `error` and the lifecycle, and stops sending. The view keeps the last *committed* reply. The only recovery is a **new instance** (page reload or new module), which starts at `initState`. In-flight and current state are lost, never reconstructed. There is no persistence.
- **Other errors:** non-zero statuses and other negative glue codes are thrown as "rejected, state unchanged", and the DOM view is not updated. Boot reports a factory, `lp_init` or ABI failure, clears `ready`, and fails visibly (`boot().catch`).
- **No OOM guarantee.** Lean or Emscripten allocation failure aborts, which is a trap that leads to retirement. There is no recoverable OOM, no bounded-memory claim, and no guarantee that the trap happens before rather than after partial heap mutation. Only the *held state value* has transactional rollback, for the outcomes listed above.
- **Not covered:**
  - a JS-side reentrant call from inside Lean. No callbacks exist in this app. Since 14, actual synchronous JS→Wasm reentry at glue sites is tested on the `reentry-step1` test fixture; a callback from inside Lean code itself is still not exercised.
  - `-5`, which cannot be produced without a Lean contract violation. It is defensive and untested.
  - `3 init-failed` on the current build. The FS0 init failure is historical v1 evidence only.

## 2. Provenance fixes (review findings 1–2)

- **Init source input list:** `10-gen-init-c.sh` now builds `Init.lean` followed by C-locale-sorted `Init/**/*.lean`. `60-manifest.sh` re-derives the list, refuses to continue if it differs from the generation input, and writes individual receipts to `evidence/init-lean-sources.sha256` (653 files, including `Init.lean`) and `evidence/init-generated-c.sha256` (653 files).
  - The aggregates are the SHA-256 of those receipt files: sources `8b9ab0f4…eba262`, generated C `421788f4…bfa64`.
  - The generated-C value equals the C.UTF-8 recomputation in review 08, which is consistent.
  - The v1 aggregates are kept only as historical values and are not comparable.
- **Locale:** list steps pin `LC_ALL=C`. Archive steps (30/40) pin `en_US.UTF-8` and fail loudly if it is missing, because archive member order follows glob collation. The C locale would reorder `libInit.a` and `libleanrt.a` members (checked), and the recorded archives were built under en_US.UTF-8.
- **Build wording:** the default is an **incremental repeat build**. Steps 10 and 40 now emit receipts (`preexisting_c_reused`, `preexisting_objects_reused`) that the manifest records.
  - This run reused 653 of 653 generated C files and 653 of 653 objects, so the manifest says `fresh: false` (not a clean-build receipt).
  - `FRESH=1 build-all.sh` removes the generated C and build directories first. **It was not run** for these bytes (it was run later for the post-remedy bytes: 14 §3).
  - Intermediate archives are unchanged from v1: `libleanrt.a 7e64eb49…`, `libInit.a 46b3d7af…` (re-archived under the pinned locale, byte-identical), `libuv.a 4f6dded4…`.
  - Rebuilding all four app variants a second time produced byte-identical `SHA256SUMS`, which is repeat-build equality only.
- No downloads were made and the runtime was not rebuilt. The work stayed in `/dev/shm/lakeport-web-runtime`.

## 3. Current evidence (ABI 2 bytes)

| Variant (role) | wasm SHA-256 | loader SHA-256 |
|---|---|---|
| `dist/step1` (served app) | `01cdd610d27d6556f83e6f17a6732b21f97c6f999fea10c4dce6e6791a107e01` | `f2f4efe2…6654177` |
| `dist/step3` (served control, `stepSize` 3) | `22473c6a28ca78913480c371d0aaf2761e8d9db7398b22a6abb31b01f1376f61` | same |
| `dist/stepbig` (test fixture, `stepSize` 2^64+1) | `ccc48e1cc40a7798259b3a6b4f7ebc8190545f7eafb8c9f4e81c1101747e62e4` | same |
| `dist/fault-step1` (test fixture, `-DLP_FAULT_INJECTION`, never served) | `24f59b56a87248ff5e8bb0bd32c9971b7f86021c40b7de4f96f5a3739eb5b036` | `eb02dbaf…de64430` |

The following files are identical across all variants:
- `host.js` `fde6a64d5ea6f2bf604d64a4cba95d04860e89cdc01971c2508e8956cec4b095`
- `index.html` `f38d9d26…` (unchanged from v1)
- `host.css` `1f8b3826…`

`evidence/build-manifest.json` holds the full sums.

The step1 wasm is 1,316,435 B (214,337 B with gzip -9). Inspection finds 16 imports, wasm32 memory that is not shared and not memory64 (256/32768 pages), and 1 tag. The inventory attributes 12 functions to the glue and 6 to the app.

**Node/V8 (not browser), Node v22.23.4:**
- `node-smoke` (43 checks each, 0 failures) for step1, step3 and stepbig:
  - **nonzero-state** rejection for bad and future version, unknown op, bad magic, short, empty and 5-byte frames, each with the full frame, count and view checked;
  - the `-4` oversize probe with **no copy** past `lp_in_cap()`, and `-7` caps;
  - **transactional overflow**: increment with `cap = need−1` gives status 4, a following render shows the original state, and the same increment with `cap = need` commits with a reply exactly `need` bytes long; rejected requests whose reply exceeds cap 4 also give status 4;
  - dispose, double dispose, dispatch-after-dispose, re-init back to `initState`, Nat truncation, 1000 increments and reset.
- `stepbig-bigcount` (16/0): 12 increments of 2^64+1 cross the wasm32 small-Nat boundary (2^31), 2^32 and 2^64. The LE bytes are exact and minimal and agree with the decimal view. At 1×(2^64+1) the v1 u32 header would have shown `1`.
- `fault-step1-retirement` (12/0): a trap after Lean returns and before commit throws `RuntimeError: unreachable`. After that, `lp_lifecycle` is retired and dispatch, dispose and init return `-6`. A fresh instance starts at count 0, with no recovery.

**Native vs Wasm oracle** (`tests/oracle-diff.mjs`): this is a small coded trace, **not a benchmark**.
- The trace has 3000 deterministic steps (SHA-256 `76ea35e7…`): mostly valid ops, plus malformed and empty frames and random small caps. Status counts for step1 are 2480 ok, 93/77/113 for statuses 1/2/3, and 237 overflow.
- The native side is the variant's Lean source plus `tests/oracle/OracleMain.lean`, compiled natively by the same 4.35 `lean -c` and `leanc`. It folds the pure `step`.
- The Wasm side runs the dist artifact through the transactional glue.
- Step1, step3 and stepbig each had **0 mismatches** with byte-identical reply streams.
- The oracle checks Lean-level semantics only. It does not model the C lifecycle.

**Browser (Chrome 156, Linux; T3 preview tools)**, `evidence/browser/v2-browser-run.json`:
- **step1:**
  - init rc 0 and glue ABI 2. The static server was then killed (curl rc 7).
  - 6 real clicks followed, with 0 requests after the kill. The trace ends at `count = 1`.
  - In-page probes:
    - status 3 and 2 rejections were thrown and the view stayed unchanged;
    - increment with cap 20 gave status 4, a following render showed `count = 1` (not committed), and cap 4096 then committed `count = 2`;
    - cap 3 gave glue `-7`.
- **step3:** the control produced +3/−3/reset steps (online).
- **stepbig:** displayed exact counts of 2^64+1 multiples.
- **fault-step1:** the trap retired the instance in the real host. The page showed the error state, disabled the buttons and refused further sends.

An earlier browser pass ran on a pre-hook `host.js` (`a5d4e2bf…`). It is explicitly excluded.
The other browser limits are:
- Served hashes were taken from a no-store re-fetch, not from captured response bodies.
- No offline reload was tested.

## 4. Gate disposition (no new broad claim)

- **W0:** improved provenance (complete input list, individual receipts, pinned locale, honest build mode). There is still no fresh-output or clean-build receipt and no hermetic build.
- **W1:** one browser (Chromium 156, Linux) on the ABI 2 bytes listed above.
- **W2:** **still incomplete.** This work adds:
  - big-Nat exactness;
  - nonzero-state rejection;
  - overflow, dispose and re-init;
  - trap retirement;
  - a small native/Wasm trace oracle.

  These are still missing:
  - Unicode/NUL text payloads;
  - closures and higher-order data across the boundary;
  - memory growth and pressure;
  - real OOM;
  - JS-reentrant callbacks;
  - `-5`;
  - init failure on current bytes.
- **W3–W6:** unchanged and **incomplete**. W3 lacks Firefox, Safari and mobile. W4 lacks forms, IME and accessibility. W5 lacks measurements. W6 lacks reload and HMR.

None of these gates supports W2–W6 completion, cross-browser or platform support, runtime refinement, or framework feasibility.

## 5. Remaining integration requirements

1. **General ABI shape:** a reusable framework port needs these before it can be generalized beyond this counter:
   - a schema-versioned message codec for typed commands and events (M0 decode/version/domain errors);
   - owner, epoch and request IDs with stale-reply rejection;
   - capability fields.

   The count codec and fit decision here are app-local.
2. **Capacity negotiation:** `cap ≤ 4096` and a 64-byte input are pilot constants. Real views need streaming or chunked replies, or a growable output buffer with the same pre-commit fit rule.
3. **Trap and OOM:** the only recovery is instance retirement. Integration must define:
   - how the host re-creates an instance;
   - what state is restored, from versioned first-order data per architecture §M0 migration and never from raw heap copies;
   - user-visible error UX;
   - memory budgets (W5).
4. **Reentrancy:** once the host exposes callbacks or effects to Lean, the busy guard becomes a real reentrancy rejection. The glue-level outer-call outcome is now defined and fixture-tested (14); an interpreter-level contract (D04) and tests of callbacks from inside Lean are still required.
5. **Lean-side proof:** "the returned state is `s` on statuses 1–4" and "the encoded size equals `need` and is ≤ cap" are executable definitions checked by tests and the oracle. They are **not proved**. Theorems for these, plus the refinement link from model to deployed artifact, remain separate obligations.
6. **Provenance:**
   - run `FRESH=1` once to obtain a fresh-output receipt (done for the post-remedy bytes, 14 §3; still not hermetic);
   - independently re-verify the emsdk tarball;
   - disassemble to prove there are no atomics;
   - re-establish 4.34 fork control if it is still required.
7. **Review harness:** `experiments/web-runtime-review/verify.py` pins the v1 paths. Retarget it to `historical/abi-v1-2026-11-10/`, and write a v2 verifier if an independent re-review is wanted.
