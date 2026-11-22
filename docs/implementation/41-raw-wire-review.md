# Independent raw wire review

Reviewed 2026-11-10. Scope: raw Lean UInt32/frame codec, raw checker, raw browser codec and its existing shared fixture. Typed reply bridge, renderer, native builds, Wasm correspondence and runtime conformance are excluded. No implementation or proof source was changed.

## Findings

- **High:** none found in the reviewed snapshot.
- **Medium:** none found in the reviewed snapshot.
- **Low:** `LakeportWeb/Wire/Raw.lean`'s `decodeCount` documentation says frame and body lengths are each measured once, but `body.length` appears both in the record-count precheck and as the initial carried count. The source therefore expresses two body traversals; no compiler optimization was established. Minimal fix: bind `let bodyRemaining := body.length` and use it twice, or qualify the comment. This does not invalidate equivalence or imply a superlinear implementation.

## Evidence and reproducibility

Owned evidence directory: `experiments/raw-wire-review/`. Both it and this report were absent before review. `initial-hashes.json` records every inspected input; all four initial source hashes exactly matched the supplied raw receipt. `original-receipt.json` preserves that receipt. A byte-identical snapshot of the two raw sources and both imported codec sources lives under `snapshot/packages/`. The checker copy changes only the lock location and temporary-directory parent; its derived repository root redirects all inputs and output to the snapshot. No shared cache was rebuilt or locked.

Commands executed from the repository root:

```sh
python3 experiments/raw-wire-review/snapshot/packages/lakeport-web/tests/check-wire.py > experiments/raw-wire-review/check.log 2>&1
node --test packages/lakeport-web/tests/wire.test.mjs > experiments/raw-wire-review/js-tests.log 2>&1
```

The checker ran once, compiling each module sequentially with `-j1` under the existing pinned Lean 4.35.0 executable. It passed all 17 transitive axiom audits, Lean fixtures and three source mutants. Its independently generated receipt is `snapshot/packages/lakeport-web/evidence/wire.json`; temporary build artifacts were removed by the unmodified cleanup behavior. Toolchain SHA-256: `bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38`. The audit contains only `propext`, `Classical.choice`, and `Quot.sound`; no native BV certificate axiom appears. The earlier failed BV audit remains preserved as `prior-rejected-audit.json` and in the project evidence.

`hand-layout.json` records an independent 49-byte construction using Python `struct.pack('<I', ...)` and explicit Unicode octets, without importing either codec. The header, tag, number `0x89abcdef`, lengths and payload offsets agree with the Lean and JavaScript fixture and receipt hex. This is a finite fixture check, not universal cross-language correspondence.

`final-hash-check.json` confirms that none of the inspected original files changed during this run. Initial source hashes:

| Module | SHA-256 |
| --- | --- |
| LakeportCodec.Basic | ea352755190e531a64dd1951eac55c76b9507ee2bc17e95b2fecab366bf98dcd |
| LakeportCodec.Checked | 9fc7905e98afd39461ebb9b34756c76746e2cd18ff55d713c93dec86f545a399 |
| LakeportWeb.Wire.UInt32 | bcceee2426be2a9b51f3b2625d15b9a65ef808ee91a82b37d2c3a107b25f7556 |
| LakeportWeb.Wire.Raw | d87ada4bdabe71b017b4d822499cb63445d55f55957b807a6a083c6f6dd4cc99 |

## What the evidence establishes

The reviewed theorem statements refer directly to `encode`, `decode`, `encodeTail` and `decodeCount`. Successful encoding implies decoding recovers the same frame; successful decoding implies encoding recovers exactly the original bytes. The latter includes canonical exact EOF rather than acceptance of arbitrary suffixes. The size theorem connects actual encoded byte length to `frameSize` and the 2^31−1 cap. Counted decoder and tail encoder equivalence are pointwise over their public frame functions; helper equivalence explicitly supplies the actual unread-list length. Arbitrary callers of count-carrying helpers must supply that invariant; their unconstrained count arguments are not independently certified by these statements.

UTF-8 inversion uses stock `String.fromUTF8?` and actual `String.toUTF8`, with both directions audited. Lean fixtures cover embedded NUL, FEFF, U+10FFFF, invalid overlong UTF-8, surrogate UTF-8, beyond-max scalar UTF-8, corrupt magic/version, truncated bytes, malformed counts and trailing bytes. Numeric, text and record counts have minimum-byte prechecks before count-driven loops; counted helpers propagate unread length and the top-level function initializes it from the real body. No coercion of arbitrary Nat counts to UInt32 is justified without an encodability bound.

The three Lean mutations alter real decode code: byte order, exact EOF, and numeric-count precheck. They fail proof compilation at semantic obligations, rather than merely searching for source text or rejecting a changed hash. The count mutant removes an observable `impossibleCount` branch; rejection can depend on error equivalence as well as accepted-byte behavior. These are three focused negative controls, not comprehensive mutation coverage.

The existing browser suite passes 7/7 tests. Read-only inspection confirms little-endian DataView operations, unsigned validated words, fatal UTF-8 with BOM preservation, unpaired-surrogate rejection, count prechecks and exact EOF. Its suite additionally checks all fixture prefixes, 392 single-bit fixture mutations, capacity boundaries and five actual JavaScript source mutants. This supports the inspected JavaScript implementation and shared examples; no theorem links JavaScript or compiled Wasm execution to Lean.

## Limits

The cap is a mathematical accepted-size limit, not a memory reservation, allocation success guarantee, instruction bound, latency bound or OOM proof. Lists, UTF-8 conversions, reversals, concatenations and preflight traversals still incur work and allocations; tail-recursive loops and carried counts do not establish a formal asymptotic bound or stack behavior in a compiled target. No enormous inputs, native executable, browser process or Wasm runtime were exercised. No downloads, device interaction, host access, external writes or commits were performed.
