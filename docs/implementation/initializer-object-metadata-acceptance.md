# Initializer object metadata inspection acceptance

`LakeportCli.InitObjectAudit` inspects actual object bytes for automatic
initialization metadata. Its scoped gate passes on current Linux AMD64 ELF and
Wasm object producers. It is not a complete object validator, native-code sandbox,
C semantic proof or optimizer admission.

## Executed decisions

The ELF inspector validates the supported header, bounded section/name tables and
payload ranges. It rejects initialization names and ELF section types 14, 15 and
16 (`INIT_ARRAY`, `FINI_ARRAY`, `PREINIT_ARRAY`) independently of their names.
Extended numbering and unsupported targets refuse.

The Wasm inspector validates bounded section framing, u32 LEBs, names and linking
metadata version 2. It rejects start sections, forbidden segment/section names,
nonempty linking subsection 6 (`init_funcs`), unknown/duplicate linking metadata
and malformed input. Constructor entries live inside `linking`; a top-level
section-name inventory alone does not inspect them. Linked final modules without
object linking metadata are outside this object-only API.

Pinned Lean 4.35.0 strictly compiled the module and test driver with warnings as
errors. The final driver executed:

- All **442** object files in the current **221-module** SDK, checking their
  SHA-256s against its existing receipt before and after inspection.
- Thirteen fixture-object cases: ten SDK/ordinary/effectful object witnesses,
  native and Wasm constructor refusals, and a renamed typed ELF constructor.
- Twelve synthetic controls for start/linking constructors, empty constructor
  lists, malformed versions/subsections, duplicate metadata, unknown sections,
  LEB overflow, truncation and section policy. The durable driver also renames
  `.init_array` bytes without changing the ELF section type to defeat name-only
  regression.

The three public theorems `admitInventory_sound`, `admitInitFunctions_sound` and
`admitElfSection_sound` cover guards called by the executed inspectors. Stock
Lean kernel compilation and axiom inspection pass with only `propext`,
`Classical.choice` and `Quot.sound`. Independent six-kernel replay is unrun.
These theorems do not prove correctness of every byte-decoding operation.

## Challenges and retained diagnostics

A before-control confirmed that the first inspector admitted a renamed
`SHT_INIT_ARRAY`. The corrected section-type guard refuses it; the final SDK and
fixture matrices ran after that correction. Both the earlier source/module and
the before-control remain preserved.

The initial Wasm C constructor fixture was optimized into static data and had no
runtime constructor metadata. Its source, object and failed test assumption are
retained. The final C fixture calls an external effect, forcing actual constructor
metadata. GCC and Emscripten compiled it; the scanner rejects both objects for
the precise expected reason. Independent raw `readelf -SW` confirms native
`.init_array`; `llvm-readobj --all` confirms Wasm `InitFunctions` inside `linking`.
No fixture constructor was linked or executed.

Early Lean diagnostics (reserved identifier and nonreducing ground witnesses)
are retained. The ground binary cases are execution tests; no compiler-trust
proof shortcut was used. The generic guard theorems are kernel-checked proofs.

## Custody and resources

Final evidence:
`/home/ubuntu/.cache/lakeport/tasks/initializer-object-audit-final-20261123`

`acceptance.json` binds the final module, driver and compiled C fixture hashes.
It references `durable-final-test-summary.json`,
`current-sdk-final-inspection.json`, `final-guard-proofs.json`,
`typed-section-before.json` and `precise-inspection.json`. Raw logs, command/input
observations, module output and every diagnostic object remain retained.

An earlier wave halted at the projected disk floor; its refusal remains under
`/home/ubuntu/.cache/lakeport/tasks/initializer-object-audit-20261123`.
After that wave was released, verified duplicate retirement in the completed
failed renderer task recovered 82,821,120 allocated bytes. Its exact file and
retained-provider mapping is under
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/failed-renderer-cache-retirement-20261123`.
No source, historical receipt, proof export, SDK object/archive or toolchain was
removed. A fresh wave then admitted the final work.

The final wave enforced 3072 MiB child RSS caps and before/during/after resource
checks. Maximum observed child RSS was 499.0 MiB; minimum sampled disk free was
10,818,195,456 bytes. OOM remained 11. The transferred task-owned cache remains
byte-identical, both canonical locks are free and the compile reservation is
released.

## Production boundary

Combine this metadata inspection with the accepted
[physical association observer](initializer-observer-io-acceptance.md), actual
symbol/descriptor bijection and observed tool/code identities before constructing
planner receipts. An effectful guarded initializer can legitimately have no
automatic constructor metadata; passing this scanner does not classify it inert.

The new modules are not yet registered in the full CLI build. Production caller
wiring, complete emitted-stub differentials, fresh observed CLI/Setup, other
object producers and current app/host consumer acceptance remain separate gates.
