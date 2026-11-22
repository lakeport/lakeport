# Host2 JS prep (LP2 Stage 4 prep): browser2, tests2, demo2

2026-11-11. This is pure JS, HTML and CSS plus `node --test`. No `lean`, `lake`, `emcc`, `clang` or `gcc` was run. Nothing was written to `/dev/shm`, and no bare-metal host was accessed. Temporary files went to `/home/ubuntu/.cache/lakeport/tasks/renderer/host2-js-prep/`.

**What this is not:**
- It is not runtime conformance. `lp2_shim.c` and the Wasm bundle do not exist yet. Every ABI test runs against a JS spec model of the frozen table (`lp2-mock-module.mjs`).
- Matching `interactive-demo-vectors-v1.json` shows that the codecs agree with Lean interpreter output. It is not evidence for the compiled root.

Hashes and the full test output are in `host2-prep-receipt-v1.json`.

## Inputs (read-only, re-hashed before and after: unchanged)

| File | sha256 |
|---|---|
| `docs/implementation/128-…disposition.md` | `76dd4d26…` |
| `docs/implementation/129-…release.md` | `73da9294…` |
| `packages/lakeport-web/host/lp2.h` | `6033d2db…` |
| `wire2-pure/entry2-c-layout-preparation-v1/status-table-v2.json` | `ab8b308f…` |
| `experiments/component-view-producer/entry2-root/interactive-demo-vectors-v1.json` | `b297e75b…` |

The JS codecs were transliterated from these sources:
- `LakeportWeb/Wire/Raw.lean`;
- `Wire2/{Pack,Request2,Reply2,ReplyDecode,Snapshot,SnapshotDecode,Reject,RejectX}.lean`;
- `lakeport-data-codec/LakeportDataCodec/{Prim,Length,Code,Term,Handle,Payload}.lean`;
- `ComponentEntry2Root.lean` (`completionCode`, `limits ⟨512,32,16⟩`, `host ⟨91,2,3⟩`);
- `ComponentEntry2RootFixtures.lean` (scenario, `childEpoch ⟨11,n,0⟩`);
- `component-embedding/sources/{DomainOperations,ResourceCodec}.lean` (composed command codec).

## Contract decisions to flag

1. **The ABI names follow the frozen `lp2.h`, not the brief.** The brief and the Release A text in Report 129 use names that are not in the frozen header: `lp2_abi_version`, `lp2_max_input_bytes`, `lp2_max_output_bytes`, `lp2_input_ptr` and `lp2_token`. They also use the lifecycles `TERMINAL=2` / `CONTEXT_FAILED=4` and the status meanings `-8 = init runtime` and `-10 = already init`. The client implements the header and `status-table-v2.json` exactly:
   - functions `lp2_glue_abi`, `lp2_in_cap`, `lp2_public_cap`, `lp2_held_cap`, `lp2_in_buf` and `lp2_call_token`;
   - lifecycles `0 UNINIT, 1 READY, 2 DISPOSED, 3 INIT_FAILED, 4 RETIRED`;
   - statuses `-8 CONTRACT`, `-10 TOKEN_EXHAUSTED`, `-11 TERMINAL`, `-12/-13` context failures.

   **Stage 2 must implement the header's names.** A shim built from the Report 129 Release A wording would fail `attachLp2` (`MissingExport`).
2. **Caps are instance-reported.** Per `lp2.h` ("callers must not hardcode them"), `attachLp2` reads `lp2_in_cap`, `lp2_public_cap` and `lp2_held_cap`. It records whether they equal the provisional 65536 / 1048576 / 1048576 values and enforces those values only with `requireProvisionalCaps: true`. It does enforce exact equality for `glue_abi == 4`, `wire_schema == 2` and `min_public_cap == 52`.
3. **A refused frame is positive.** `ResultClass.refused` and `undecoded` map to dispatch status **`1` (`LP2_FRAME_REFUSED`)**, with exactly `pub == 52` and `held == 0`. That 52-byte public frame is the `RejectX` frame, tag `0x2500`. Installed frames (status `2`) include installed noCommit.
4. **Behaviour the table leaves unspecified** is marked `UNSPECIFIED` in the mock and chosen conservatively:
   - `lp2_dispose()` returns `-1` in UNINIT and the sticky code in INIT_FAILED;
   - `lp2_dispatch()` in INIT_FAILED repeats the sticky init code.

   Stage 2 should pin these.

## Deliverables

### `browser2/` (new)

| File | Contents |
|---|---|
| `wire2.mjs` | Exact Raw frame, Pack and Request2 encode/decode (with Lean error precedence). Reply2, Snapshot and RejectX decoders (RejectX also encodes). DataCodec payload/code/term encode/decode, including canonical-Nat, width, depth and size limits. Component codecs: unit payload (txn 0), completion payload (txn 11), and the composed command decoder for `noted`, `initialized`, `resumed`, `fetch` and `cancel`. Lean `repr` renderers for structural comparison. |
| `lp2-abi.mjs` | `attachLp2` and `Lp2Client` over all 18 functions: `init`, `dispose`, `dispatch` and `dispatchRawLength`. Fresh `HEAPU8` views for both input and output. The token must advance, and `lp2_output_status(token)` is checked before and after the copy. Size and pointer rules are enforced (held length 0 ⇒ pointer 0). Outputs are `slice()` copies. The client also detects reentry and traps and reports `memoryGrew`. |
| `host2.mjs` | `Host2` coordinator and `DomRenderer`, described below. |
| `view-mirror.mjs` | DOM-free view mirror. |
| `trace.mjs` | Canonical 33-op structured scenario and `verifyCanonicalTrace`. |
| `lp2-mock-module.mjs` | **Explicit test/replay model** of the shim, on a real `WebAssembly.Memory` with real growth and detachment. |
| `vector-root.mjs` | **Explicit replay root.** It answers only exact next-step bytes and caps; any other request traps. Vector loading is sha256-pinned. |

`Host2` covers:
- Bootstrap: `init → Initialize → Ack`.
- Authoritative session state taken only from decoded headers: generation, commit, sequence, phase and readiness.
- Ack/Drain plumbing, automatic or manual.
- An Effect Outbox: fetch effects move pending → completed, cancelled or retired.
- Retained retired button serials and incarnations, for stale press and stale completion.
- One-shot armed caps, a capacity-refusal record and exact-bytes `retryUnconsumed` (manual or automatic, using `max(default, need)`).
- Host invariants: epoch, `nextTransportSeq == seq+1`, held-snapshot binding and tree shape. On a violation Host2 stops and disposes.
- `data-lakeport-*` DOM attributes.

### `demo2/` (new)

`index.html`, `styles.css` and `app.mjs`: no CDN and no build step. The page has four panels: the live view, the effect and stale-authority lab, the capacity lab, and telemetry with the 33-step verifier. `window.__LAKEPORT_DEMO__` exposes `snapshot()` and `verifyTrace()`.

Sources:
- **Default:** compiled Wasm from `?wasm=` (default `./wasm/component_entry2.js`). If that fails to load, the page says **"Wasm bundle pending Stage 3 link"**, keeps the live panels empty and substitutes nothing.
- **`?source=replay`:** an explicitly bannered recorded-vector replay. Only on-trace bytes are dispatched; everything else is logged as `gated`.
- **Vectors** are fetched from the original path and verified by sha256. In an insecure context without WebCrypto they are labelled UNVERIFIED.

### `tests2/` (new): `node --test packages/lakeport-web/tests2/*.test.mjs` gives **64 pass, 0 fail**

- **`wire2-vectors.test.mjs` (39 tests).** One test per vector step (33), plus framing, verifier, tamper detection, payload and error-precedence tests. For every step:
  - the request is rebuilt from structured parameters plus the recorded `before` values, and equals `request_hex` byte for byte; decode/encode also round-trips;
  - the public and held outputs equal the vector's `public_decoded` / `held_decoded` Lean repr after whitespace normalization;
  - the RejectX word split equals `public_rejectx`, and the frame re-encodes;
  - the mirrored tree equals `after.mountedLabels`;
  - the header session values equal `after`;
  - every held command image decodes to a component command, cross-checked against `after.childPending`, `childIncarnation` and `childValue`, and re-encodes byte for byte.
- **`lp2-abi.test.mjs` (16 tests).** Table numerals against `status-table-v2.json`. The exact version gate. UNINIT `-1`. Single-shot init `-5`. Sticky `-4`, `-12` and `-13`. Refused and installed packets, and owned copies. Preflight `-2`/`-3`: the token advances first, the old packet goes stale, the context is untouched and edge caps are accepted. Memory growth mid-`lp2_dispatch`: the old view detaches (`byteLength 0`) and the copy is still correct. `-8` contract violations and `-11` terminal, each followed by `-7`. `-10` token exhaustion with no wrap. C-level and JS-level reentry. Trap. Dispose `-6`. Host-contract tamper checks. Raw `lp2_*` exports.
- **`host2-replay.test.mjs` (7 tests).** The full 33 steps run through DOM clicks and Host2 actions, with memory growth on every step. Checked along the way:
  - parent counter, Mount, Unmount and remount at incarnations 0 and 1;
  - completions 7 and 5;
  - stale serial 7 refused `deadTarget` without consuming the sequence;
  - stale incarnation-0 completion: noCommit `staleEpoch`, effect not completed;
  - `publicCap 52` and `heldCap 0` refusals, then an identical-bytes retry;
  - frames byte-equal to the vectors.

  The other tests cover manual plumbing, automatic capacity retry, the off-trace trap, host-invariant stop and dispose, the replay gate and a preflight surface.
- **`demo2-smoke.test.mjs` (2 tests).** Runs `app.mjs` itself on a page-shaped shim. In replay mode the full scenario runs through the rendered controls and the verifier reports 33/33. With no Wasm, the page shows "pending", substitutes nothing, and the verifier still works.

  This found and fixed a real bug: `replaceChildren(null)` would have rendered the text "null".

## Not earned / open

- No browser was driven. The demo was exercised only through the Node shim, and its CSS layout has not been seen rendered.
- No real `lp2_shim.c` or Wasm module was available, so attach, memory growth and lifecycle are proven only against the JS model.
- The Wasm loader assumes an Emscripten `MODULARIZE` / `EXPORT_ES6` factory (`default` or `createLakeportLp2`) at `demo2/wasm/component_entry2.js`. Stage 3 has to confirm the export names and the `HEAPU8` export.
- Host2 identifies the child slot from the group created and placed in the same reply as `initialized`. That is specific to this component.
