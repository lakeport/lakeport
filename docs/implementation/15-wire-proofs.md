# Checked wire properties of the actual ABI 2 counter

2026-11-10. The proof module imports the production module
`experiments/web-runtime/app/LakeportCounter.lean`, freshly rebuilt directly from
source using installed Lean 4.35.0. It does not copy definitions into a model.
Pinned SHA-256: `c27833769ad166f125a383a693616cdc04ce63b6263e29a4ef77532afc9e3365`.
No production source changed.

Run from the repository root:

```sh
python3 experiments/wire-proofs/check.py
```

The script checks the hash, compiles the original module to an isolated fresh
import path, checks `WireProofs.lean`, records actual tool version and axiom
output in `experiments/wire-proofs/receipt.json`, and removes its temporary build.
It uses `/dev/shm/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin/lean`;
no runtime rebuild or download occurs.

Universal checked results in `LakeportCounter.WireProofs`:

- `encode_spec`: if `encodeReply? cap status s = some r`, its size is exactly
  `4 + 4 + (natLE s.count).size + 4 + (view s).toUTF8.size`, at most `cap.toNat`,
  at least four, and actual reply byte `r[3]!` equals `status`.
- `step_size`: for every state/request, under `4 ≤ cap.toNat`, returned size
  is at least four and at most `cap.toNat`.
- `nonzero_preserves`: nonzero **actual returned byte 3** implies the returned
  entire State equals the input State. No capacity premise or assumed abstract
  branch label is used.
- `decode_error_preserves`: every decode error preserves the entire input state.
- `encode_overflow_preserves`: failure to encode the selected candidate/error
  response returns exactly `(s, overflowReply)`.
- `export_correspondence`: the actual exported Lean definition satisfies
  `exportStep s req cap = step s req cap` by definitional equality.

`append_prefix` and `pushU32_prefix` prove every existing byte survives append
and u32 writing; `header_status` proves header byte 3. Size proofs use the actual
ByteArray operations. No codec equality is assumed. The size statement concerns
computed count/text sizes and does not assume Nat magnitude correctness.

Actual printed axiom closure is `{propext, Quot.sound}` for `encode_spec`, and
`{propext, Classical.choice, Quot.sound}` for the other five public results above.
These are the explicit standard axiom allowlist. There are no admitted holes or
custom axioms, and no native decision, unsafe, partial, external or implementation
replacement declarations in the proof module. Witnesses use kernel `decide`.

Successful concrete witnesses include increment from 7, overflow retaining 7 and
emitting status 4, bad-op retaining 7 and emitting status 3, cap-zero's four-byte
reply, and Nat bytes for 0 and 256. The harness requires rejection of four false
claims: fit without cap≥4, overflow committing the candidate, overflow status
zero, and header size five. It also compiles an isolated seeded copy of the
whole actual source with the valid-request overflow branch changed to return
the candidate, then requires the unchanged proof suite to fail. This copy is
only a negative control. All controls were rejected; diagnostics are retained.

The initial wire-proof receipt is preserved unchanged. A subsequent codec
extension below discharges general Nat roundtrip/minimality and bounded u32
field decoding. A complete reply parser/encoder roundtrip remains outside these
results.

These are source theorems about the imported running-module definitions, not
runtime refinement. Compiler, generated C, runtime, Emscripten, C/FFI ownership,
commit/lifecycle implementation, Wasm engine and host copying remain trusted or
separately tested. Export correspondence does not prove deployed Wasm implements
the theorem. No OOM, resource, latency, fresh runtime build or W2–W6 completion
claim follows. Contract 10 section 5's two Lean source properties are now proved
for this pinned source; artifact refinement remains open.


## Codec extension: general exactness and minimality

`CodecProofs.lean` imports the same actual module via `WireProofs`; it does not
replace the production encoder. Its independent mathematical decoder is:

```lean
decodeBytes [] = 0
decodeBytes (b :: bs) = b.toNat + 256 * decodeBytes bs
decodeNat b = decodeBytes b.data.toList
readU32 b offset = decodeBytes ((b.data.toList.drop offset).take 4)
```

The checked universal claims are:

- `natLE_roundtrip`: for every unbounded `Nat n`, `decodeNat (natLE n) = n`.
- `natLE_canonical`: the actual encoded byte array is empty or its final
  (most significant) byte is nonzero.
- `natLE_empty_iff`: `(natLE n).size = 0 ↔ n = 0`.
- `natLE_shortest`: for **every** byte array `bs` with `decodeNat bs = n`,
  `(natLE n).size ≤ bs.size`. This is shortest representation, not merely a
  no-padding convention or a bounded test.
- `natLE_injective`: equal `natLE` byte arrays imply equal input Nats.
- `pushU32_roundtrip`: for **every arbitrary prefix** `b` and every `n < 2^32`,
  `readU32 (pushU32 b n) b.size = n`. The theorem reads the four newly written
  bytes at the prefix length. It does not assume an empty prefix.

The Nat proof establishes the actual encoder's fuel sufficiency from
`n < 2^(n.log2 + 1) ≤ 256^(n.log2 / 8 + 1)`. An accumulator invariant for the
actual `natLE.go` proves decoded value preservation under sufficient fuel.
A separate induction proves its nonzero final byte. A general decoder bound
and an actual-`go` size lemma prove shortest length among all representations.
The u32 proof checks the actual shift, mask and byte conversion operations and
reassembles their values arithmetically. Earlier prefix-preservation theorems
remain available.

Run the codec checker separately; it preserves the earlier receipt:

```sh
python3 experiments/wire-proofs/check-codecs.py
```

`codec-receipt.json` records fresh original-source compilation, both checked proof
modules, tool version, explicit axiom closures and all rejection diagnostics.
The checker requires every printed closure to be a subset of
`{propext, Classical.choice, Quot.sound}` and all six codec theorem names to occur.
It also audits both proof files against prohibited proof declarations/tactics.
All five Nat theorem closures are exactly `{propext, Quot.sound}`; the u32
closure additionally contains `Classical.choice`.

Kernel witnesses exercise `2^80+1`, 65536, a nonempty prefix and `2^32−1`.
Four intentionally false claims are rejected: unbounded u32 roundtrip at `2^32`,
a big-endian interpretation, canonical trailing-zero padding, and two-byte
encoding of 65536. The `n < 2^32` premise is necessary: writing `2^32` actually
reads back as zero, as a separate successful witness checks.

Three isolated whole-source mutants are compiled and rejected by the unchanged
codec suite: cap Nat fuel at two bytes, append zero padding for counts above
65535, and use shift 8 instead of 16 for the third u32 byte. Each mutant first
passes the previous wire suite, then fails the codec suite and a concrete
semantic witness. This distinguishes the new obligations from earlier wire
invariants and small examples; it also checks a real false behavior rather than
accepting any compilation error as evidence of a semantic defect. The canonical
production source remains byte-for-byte unchanged.

Remaining limits: a full reply parser roundtrip and deployed-artifact/runtime
refinement remain open. The `readU32` definition is a mathematical four-byte
window; it does not itself validate framing or reject short input. The proved
`pushU32` result always provides all four bytes. No runtime resource, OOM or
compiler-correctness claim is added by these source proofs.
