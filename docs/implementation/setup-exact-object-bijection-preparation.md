# Setup exact archive-object bijection preparation

The [independent combined CLI review](combined-cli-candidate-independent-review.md)
finds that Setup validates receipt-module membership as a subset, losing duplicate
archive members and module rows in maps. The packager already checks exact
membership; the installer must enforce the same admitted domain.

A separately preserved patch against candidate `9ce1362e` adds the executed
`closureObjectBijectionPure` decision: both input lists have no duplicates and
archive member names are a permutation of receipt module names suffixed `.o`.
The IO installer retains original member/module multiplicities and calls that
predicate before derived-receipt materialization or activation. The patch includes
a proposed universal soundness theorem for the actual predicate and kernel
positive/extra/duplicate/missing witnesses. Stock Lean 4.35 provides the List.Perm
and Nodup decidable instances; no custom axiom or native_decide is introduced.
These Lean definitions and proofs are **uncompiled and unrun**.

Patch: `/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/setup-bijection-prep/setup-exact-object-bijection.patch`

SHA-256: `8f0d42311fdb34773e4fcdaf7614f3f6db274aee80bfa04606235df9bb906c71`

It changes only candidate `Setup.lean`, `setup_admission_proofs.lean` and the
managed-runtime test script. Python AST parsing and `git apply --check` pass on
a small disk-backed source copy. No checkout's Lean source was modified, and
accepted candidate/receipt artifacts remain untouched. The base/before/after
hashes are in the adjacent `preparation.json`.

## Checksum-coherent negative fixtures

Committed Python fixture helpers construct three attacks from a valid bundle:
extra object, duplicate object and duplicate receipt module row. They update
archive SHA bindings in the historical receipt, relocation hashes/counts and
manifest hashes consistently. Long names use the repaired GNU ar helper. Thus
a future install test must reach the explicit bijection error rather than
passing on an unrelated hash/format refusal. The added test hook requires that
specific diagnostic and byte-for-byte old prefix/config preservation.

Two lightweight Python groups pass, covering all three coherent mutations through
the actual production archive inspector and rejecting invalid/ambiguous base
fixtures. This executes no tar/SDK packaging, CLI, compiler or real Wasm object.
The appended Wasm-v1 headers are format fixtures, not claimed linkable generated
objects. Reused fixture inputs are never changed in place.

## Required acceptance and integration separation

After the current Linux wave, select the reviewed Setup/contract/build/test
changes separately from rejected WasmCache/NativeOpt candidate changes, retain
the parent's stronger lexical checker, apply this patch and compile a fresh CLI
with a new observed receipt. Kernel-check the new predicate/proofs, rerun all
managed Setup tests and the recovery matrix, exercise all three coherently
mutated real bundles and verify a productive isolated init/check/web build.
The current helper and long-name test files must accompany the patched test hook.

This preparation closes no compiled gate and approves neither the combined
binary nor initializer pruning. The initializer semantic/environment findings
remain independent promotion blockers.
