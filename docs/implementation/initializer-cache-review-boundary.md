# Initializer pruning and cache review boundary

This source review identifies an acceptance gap outside the new CLI
`lakeport-proof-admission/2` receipts. It does not reproduce a miscompiled app.
The Lean admission receipts bind compiled module artifacts and their axiom
closures; they do not prove the semantics of generated C initializer overrides.

The current [Wasm cache implementation](../../packages/lakeport-cli/src/LakeportCli/WasmCache.lean)
skips initializer references while computing object liveness, then forwards
through pruned aggregators using a sorted symbol graph. Object symbols alone do
not establish initializer side-effect, source-order or failure equivalence. Its
comments call the transformation sound, but no theorem over this executed
transformation or dedicated differential initializer suite was found in the CLI
tests. Successful app builds are narrower evidence. The research audit already
requires these differential gates; this note records the concrete cache paths.

Three source-level boundaries need execution tests:

- The persisted symbol-graph reader checks its version header but ignores
  malformed records and accepts incomplete inventories. Its key hashes archive
  bytes and the `llvm-nm` path, without binding the executable's bytes or a
  validated complete graph payload.
- The Wasm stub key hashes generated C, compiler path and flags, including an
  include-directory path. It does not bind the compiler/header byte identities;
  an existing stub object is reused on file existence.
- The [native initializer cache](../../packages/lakeport-cli/src/LakeportCli/NativeOpt.lean)
  shares the planner and uses generated C, compiler string and flags for its key.
  Copy verification checks that cached bytes were copied correctly; it does not
  independently establish that those cached bytes match the intended source and
  toolchain. The Apple shell generator also implements pruning separately in AWK,
  so testing the Lean planner alone cannot establish Apple parity.

A dedicated execution wave must call the actual planner and build paths, compare
its generated overrides with unmodified archives, and cover initializer-only
dependencies, observable effects, sibling order, failure propagation and shared
aggregators. Cache tests must change compiler/header bytes at the same paths,
truncate a graph while keeping its version header, omit an edge, and replace an
existing cached object. Each case must establish safe rebuild or explicit refusal
without accepting stale semantics. Productive valid-cache reuse and real
compiled-Lean app checks must accompany the negative fixtures.

That wave must preserve the no-pruning reference selected by
`LAKEPORT_NO_INIT_TREESHAKE=1`, record exact source/archive/compiler/header/object
bindings, and keep C/LLVM/linker/OS behavior in the empirical trust boundary.
Native and Wasm observations need separate receipts. Until executed, the listed
cases remain unrun; this review neither certifies them nor asserts a demonstrated
runtime failure. The current final CLI and renderer execution waves retain their
source pins, so this review does not modify their captured compiler inputs.
