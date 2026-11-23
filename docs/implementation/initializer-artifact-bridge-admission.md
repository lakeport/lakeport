# Initializer artifact bridge admission

Production optimization remains blocked by C-to-object correspondence. The
[pure component acceptance](initializer-pure-component-acceptance.md) checks
executed Lean decisions relative to supplied model records; it does not establish
that an archive object came from the parsed C.

## Concrete unsafe path and prepared quarantine

The queued, unapplied IO tranche's `loadVerifiedBundleForArchive` reads
`observed_compile_recipe` from an external descriptor sidecar. It computes the
actual member digest and audits actual sections, but fills the recipe's C digest
from independently supplied C text. Consistency checks on that assembled record
cannot connect the two artifacts. Compiler/header paths, digests and allowed
header prefixes are supplied by the same sidecar. They are not a trust root.

A separate source-only companion replaces this loader with an empty evidence
map, retaining its caller interface. The planner can then choose its explicit
compiled-reference path. It does not change the pure planner or claim productive
optimization. Apply it after the IO-after-pure tranche, before any attempted CLI
admission until a real bridge replaces it.

The subsequent [physical association probe](initializer-physical-association-probe.md)
executes exact recompilation/member comparison and observable-effect controls. It
confirms a productive route for a Lean IO implementation, without admitting the
queued loader or optimizer.

- Patch: `/home/ubuntu/.cache/lakeport/tasks/initializer-artifact-bridge-quarantine-20261123/external-descriptor-quarantine.patch`
- SHA-256: `9503da2dc18177e12226d438b5d5340776e7e88274efc6ba7d808f6e97463096`
- Input `WasmCache.lean`: `b983758ec183e9e383e8fdae672fd6587a0a0fe30fe404bce6321960df149f82`
- Candidate `WasmCache.lean`: `efae27e5493731da71db7b0c6fce063557a79c403c2d0bf3bc58c683d016665f`

`patch --dry-run --batch -p1` passes against the reconstructed IO source.
The patch is unapplied and uncompiled. No runtime refusal is claimed from this
source check. Original patches and receipts are unchanged. No compiler, archive
scanner, linker, browser or compile lock was used for this preparation.

## Smallest productive replacement

Use local recompilation and exact object-byte comparison as the initial bridge.
External descriptors provide candidate source text and member locators only.
A trusted local observer must perform these steps before constructing a verified
member record:

1. Resolve the compiler, backend tools, target and header root from the admitted
   toolchain configuration. Do not accept these authorities from descriptor JSON.
   Snapshot their actual bytes and the clean execution environment before launch.
2. Parse the exact staged C bytes. Compile those bytes in C mode with the fixed
   admitted recipe. Reject LTO, response files, plugins, macro overrides, forced
   includes and extra source inputs. Include order and compiler configuration are
   recipe inputs. Use stable staged paths and supported prefix-map flags; do not
   normalize away arbitrary differences in the resulting object.
3. Collect a full dependency file including system headers (`-MD`, rather than
   relying on `-MMD`). Verify every resolved dependency against admitted roots and
   snapshot its digest. Require the pinned Lean header to be an actual dependency.
   Refuse changed inputs observed after compilation. Preserve the depfile and
   exact command, exit status, stdout, stderr and input/output snapshots.
4. Require successful compilation and byte-for-byte equality between its output
   and exactly one uniquely named archive member. An unequal result selects
   compiled reference; it is not evidence of semantic equivalence. Audit sections
   and symbols from those same observed bytes, rejecting unsupported object
   formats, constructors, ambiguous providers and unexpected initializer edges.
5. Construct recipe facts from these observations inside the trusted observer,
   then call the existing pure receipt derivation and planner. Never deserialize
   a ready-made `VerifiedMemberReceipt` as authority. Bind any reuse to the exact
   C/object/archive, toolchain, full dependency closure, clean environment, recipe,
   parser and planner identities. Revalidate those bindings on every cache hit.

This establishes correspondence under the explicit trusted compiler/runtime,
filesystem and process-observer boundary. It is not a proof of C compiler
correctness, a hostile-process sandbox, or protection against an actor replacing
the trusted toolchain/observer. Compiler non-determinism may reject legitimate
members; improve reproducibility with observed producer recipes before broadening
admission. Do not replace exact comparison with a claimed checksum receipt.

## Required compiled challenges

The next exclusive CLI wave must execute the bridge, not merely construct model
records. A valid local member must admit and preserve differential traces; swapping
its source for equally pure-looking C must refuse even with self-consistent JSON.
Also test substituted member bytes, forged compiler/header fields, changed included
headers, duplicate members, constructors, LTO and unexpected initializer symbols.
Verify compiler failure and interrupted publication leave no accepted receipt.
A warm hit must revalidate all bindings; changing each bound input must miss or
refuse. Run emitted-C trace tests for sibling order, first error, shared guarded
partial failure, all four initializer phases and unknown effects.

Finally capture a fresh observed CLI receipt and test the actual web/native
callers, including an archive without descriptors taking compiled reference.
Target-specific recipes need separate execution evidence. These gates, including
productive optimization, remain UNRUN. The renderer compiler reservation is
independent and is not interrupted by this source-only preparation.
