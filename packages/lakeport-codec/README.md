# Lakeport codec (provisional)

Standalone pure Lean 4.35.0 unsigned little-endian primitives and checked u32
windows. No core/backend dependency; library imports only Lean Init/Std and its
own modules. No frame format, transport, ownership protocol or runtime behavior
is specified. No framework consumer imports this package yet.

```lean
import LakeportCodec
open Lakeport.Codec
-- Exact unbounded Nat magnitude; zero is empty.
#eval (natLE 65536).data                 -- #[0, 0, 1]
#eval decodeBytes [0, 0, 1]              -- 65536
-- Checked writes reject every Nat ≥ 2^32.
-- Checked reads require offset + 4 ≤ byte-array size.
```

Public API (namespace `Lakeport.Codec`):

- `natLE : Nat → ByteArray` and mathematical `decodeNat : ByteArray → Nat`;
  `decodeBytes` exposes the list evaluator `b₀ + 256*(b₁ + …)`.
- `Canonical b`: empty or a nonzero final/high byte. The decoder accepts padded
  magnitudes; `Canonical` describes the encoder's output rather than a parser gate.
- `appendU32 : ByteArray → Nat → Except Error ByteArray`: `.outOfRange` on
  `n ≥ 2^32`, otherwise exactly four bytes appended after the prefix.
- `readU32Checked : ByteArray → Nat → Except Error Nat`: `.outOfBounds` on
  incomplete four-byte windows, including offsets past the end; otherwise the
  decoded Nat is below `2^32`. Nat arithmetic does not wrap.

`Internal.pushU32` is the extracted unchecked fixed-width implementation detail;
framework callers should use `appendU32`. The mathematical helper `readU32` can
evaluate a truncated window; use `readU32Checked` for a checked field read.

Proved: exact Nat roundtrip, empty iff zero, no trailing zero, shortest length
among all byte arrays decoding to the input, injectivity, raw bounded u32
roundtrip after any prefix, checked wrapper correspondence, size/prefix
preservation, exact error conditions and successful checked readback.
See `tests/Audit.lean` for the exact 26 audited theorem names.

Build without downloads using the already installed toolchain:

```sh
/dev/shm/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin/lake -d packages/lakeport-codec build
python3 packages/lakeport-codec/tests/check.py
```

Run from the repository root. Lake outputs go to
`/dev/shm/lakeport-codec-v0-build`; the checker uses a fresh small temporary
`/dev/shm` directory and removes it. `lean-toolchain` pins stock 4.35.0.
No additional packages are downloaded.

The checker rebuilds all library sources, audits the exact theorem-name set
against `{propext, Quot.sound, Classical.choice}`, runs boundary witnesses and
requires four false claims and five semantic mutants to fail. A scratch-only
harness rebuilds the original counter source and checks extraction correspondence.
The library never imports experiment modules. `tests/receipt.json` records the
checks and source hashes; `tests/source-manifest.sha256` records durable package
inputs. The original counter hash is
`c27833769ad166f125a383a693616cdc04ce63b6263e29a4ef77532afc9e3365`.
All experiment files remain unchanged.

Trust is at Lean's source/kernel boundary. The standard axiom closure is audited;
compiler, runtime, generated native/Wasm code and host/FFI implementation are
not proved. No resource, OOM or performance guarantees follow. Full frame parser
and runtime refinement remain open; this is a reusable prerequisite, not broad
framework integration.
