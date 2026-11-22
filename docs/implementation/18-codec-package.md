# Provisional reusable codec package

2026-11-10. `packages/lakeport-codec/` extracts the already proved unsigned
little-endian primitives into a standalone pure Lean 4.35.0 package. It imports
no experiment, core or backend module. No application frame or host protocol
was added. All existing experiments and their evidence remain unchanged.

Public namespace `Lakeport.Codec` provides exact unbounded `natLE`, mathematical
`decodeBytes`/`decodeNat`, and `Canonical`. The checked framework API is
`appendU32 base n : Except Error ByteArray` and
`readU32Checked bytes offset : Except Error Nat`. Writes reject `n ≥ 2^32` with
`.outOfRange`; reads reject every incomplete four-byte window with
`.outOfBounds`. Raw fixed-width writing is explicitly under `Internal` and is an
implementation detail. A separate mathematical `readU32` helper evaluates a
four-byte window without a bounds check; callers use `readU32Checked`.

The extracted proofs retain universal Nat roundtrip, canonical nonzero high byte,
zero iff empty, injectivity and **shortest length among every byte array decoding
to n**. They retain arbitrary-prefix fixed-width u32 roundtrip under necessary
`n < 2^32`, exact size and prefix-byte preservation. New wrapper theorems prove
successful writes correspond exactly to the raw primitive plus representability;
errors occur exactly on out-of-range/short inputs; successful reads are below
`2^32`; and every successful write reads back successfully at the original
arbitrary prefix length. `checked_roundtrip_of_lt` gives the composed Except
result for every explicitly representable input.

Checks performed:

```sh
/dev/shm/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin/lake -d packages/lakeport-codec build
python3 packages/lakeport-codec/tests/check.py
```

Both pass. Lake builds package modules with outputs in `/dev/shm`. The Python
checker rebuilds independently in a fresh temporary `/dev/shm` import path,
checks the exact 26 names in `tests/Audit.lean` and rejects axiom closures outside
`{propext, Quot.sound, Classical.choice}`. It audits source for prohibited proof
escapes and library imports for dependency isolation. Actual per-theorem closures
are in `tests/receipt.json`; no admitted axiom or proof hole is accepted.

`tests/Correspondence.lean` imports only in the scratch test environment the
freshly built, unchanged original counter source (SHA-256
`c27833769ad166f125a383a693616cdc04ce63b6263e29a4ef77532afc9e3365`).
Its `go_source` induction proves extracted Nat recursion equals actual original
recursion, and `natLE_source` transfers this to every Nat. `u32_source` is
fixed-width definitional correspondence; `append_source` proves the checked
writer returns exactly the original primitive's bytes under representability.
These are general equalities, not a collection of coincident example outputs.
The source-only library has no dependency on that harness or original counter.

Witnesses cover zero, 65536, `2^80+1`, `2^32−1` after a nonempty prefix,
`2^32` rejection, zero/three-byte/offset-short windows and an enormous offset.
Four false claims fail: accepting unbounded u32, accepting a short read,
big-endian interpretation and canonical trailing-zero padding. Five isolated
mutants fail their retained proof suite and independent concrete semantic
witnesses: cap Nat fuel at two bytes, add high zero padding, duplicate the second
u32 byte as the third, omit the reader's four-byte bound, and admit `2^32` in the
writer. For semantic checks the harness strips theorem declarations from the
same mutant's executable definitions, rebuilds those definitions, and requires
its false behavior witness to fail. This avoids treating a fragile proof script
alone as evidence of a real behavior difference.

`tests/source-manifest.sha256` and the receipt record durable package source
hashes and the original source pin. The package reuses the original proved
primitives and adapted controls rather than a new model. It has no real consumer
import yet, so broader integration is **not established**. Full frame parsing,
application protocol and deployed-runtime refinement remain open.

Trust remains the Lean kernel/source boundary and the enumerated standard
axioms. Compiler/runtime/native/Wasm/FFI conformance is separately assumed or
tested, not established by these proofs. No bounded-resource, OOM, wall-clock,
performance or broad framework-support claim follows.
