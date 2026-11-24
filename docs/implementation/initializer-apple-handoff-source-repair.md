# Apple initializer handoff: source repair and remaining provenance blocker

The [independent production-tranche review](initializer-semantic-production-independent-review.md)
correctly blocks the original `bfddc59b...` patch. Its Apple shell branch treated
an environment-supplied object and an unsigned checksum receipt as semantic
admission evidence. A matching hash establishes byte identity, not compiler,
source, target or initializer provenance.

The queued source correction removes that admission path. Apple shell builds
return `fallback_reference` with `unsupported_target_bridge`, leave `TS_OBJ`
empty and keep the compiled Lean reference until an observed Mach-O producer and
verifier exist. Manual disable retains its separate reason. External object and
receipt environment variables no longer authorize pruning. A stale owned object
is neither selected nor deleted. This does not implement Apple pruning, replace
Lean execution, change application contracts or claim the missing producer gate
has passed.

## Immutable patch bindings

The original unified patch remains unchanged at
`/home/ubuntu/.cache/lakeport/tasks/init-semantic-impl-20261123/initializer-semantic-production-tranche.patch`,
SHA-256 `bfddc59b78acd9984eeb96a074bf9c91f4e4607127477cf850dd6ff3534a23e7`.

New artifacts under
`/home/ubuntu/.cache/lakeport/tasks/init-semantic-apple-repair-20261123/`:

| Artifact | SHA-256 |
| --- | --- |
| `apple-unverified-handoff-removal.patch` (applies after original tranche) | `ed0fa1fc7515b09ebd8446565622d7a166575cab66dcf48ed241f2ff8193cd4a` |
| `initializer-semantic-production-v2.patch` (unified nine-file source candidate) | `fac7b04b81a50c6c22f8b748d1918b8ff3163d7104026c3856b14e099050116f` |
| Revised NativeOpt source | `6078dc06f83a58f1f073814e352e6bb5ff178aa15b112f8e97744e39ac08e9da` |

Both production variants are **unapplied and uncompiled**. Only non-Lean fixture,
control and documentation changes are committed. `git apply --check` passes for
the unified v2 against the current baseline. The other eight source chunks are
unchanged from the original tranche. No production, build-script, historical
patch or raw review evidence was overwritten.

## Executed source/shell controls

Ten targeted Python groups pass. The strengthened preflight now rejects the old
checksum-only branch instead of treating arbitrary text as a verified stub.
Controls cover default/manual reference paths, checksum-consistent arbitrary
text, Mach-O-looking bytes, empty data, ar-looking bytes, tampered receipts and a
stale output. No compiler or object code executes. The same forged object and
receipt produce `admitted_pruned` before the correction and `fallback_reference`
afterwards, with no copied output afterwards. Exact observations are retained in
`before-after.json`, source hashes in `manifest.json` and tests in
`targeted-tests.log` beside the patches.

The historical review controls now reconstruct their exact frozen source from
the SHA-bound patch and use owned temporary outputs. They no longer write into
historical review evidence directories. Their two passing results document the
known-bad historical candidate, not admission of either production variant.

## Still blocked

The C/object derivation P0 remains unchanged in v2. The loader reads compiler,
header and recipe facts from adjacent JSON, but no observation proves that this
compiler compiled this parsed C into this archive member. Fresh hashes and real
section inspection cannot establish that derivation. A future producer/verifier
must bind the actual compilation under a trusted compiler boundary, or perform
controlled reproducible compilation and compare object bytes. Recipe flags,
compiler/backend/config identity, environment, exact headers and target must be
verified from that process; they cannot become authoritative by naming JSON
fields `Observed` or `verified`. The documented sidecar schema/path and loader
also still need reconciliation.

The native target-probe caller gap and actual-planner differential runner remain
open. Corpus materialization and Python parser parity are not execution of the
Lean planner or its emitted C. Lean typechecking, all 27 proposed theorem audits,
productive verified pruning, actual recipe production, cache/target/concurrency
checks, fresh observed CLI build and host/application acceptance remain **UNRUN**.
Do not promote or execute a combined CLI as accepted based on this follow-up.
