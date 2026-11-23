# Proof-audit companion cache admission

A parent controlled-file reproduction at `4116efa9` confirmed that
`ProofAuditor._try_borrow_olean` admitted and copied corrupt private bytes while
the main `.olean` hash matched. Its old metadata bound only the public object;
split companions were checked for existence, not content. This reproduction
used synthetic files and no Lean/compiler process. The retained control is
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/proof-audit-companion-before-control.json`.

The repair adds `lakeport.proof-audit.module-cache/2` metadata. It binds the main
object and the four Lean 4.35 split-module companions (`.ir`, `.ir.sig`,
`.olean.private`, `.olean.server`). Missing/partial split sets and stray ordinary
module companions refuse admission. Cached metadata must match the complete
on-disk digest map. Parent build keys include dependency build keys
(`dep_build_keys`) alongside dependency artifact maps and public object hashes,
so both private-only changes and transitive upstream changes invalidate
dependents even when an intermediate module produces byte-identical artifacts.
A memoized module's source digest, own artifact map, and transitive repo-internal
dependencies are rechecked when that module is reused. Pre-existing output
artifacts are cleared before launching `lean` and cleaned up on compile failure,
mid-compile source mutation, or partial/unexpected output so stale companions
cannot combine with fresh `.olean` bytes.

Borrowing verifies the full source set, pre-validates every destination path
(refusing symlinks, non-regular entries, `/dev/shm` paths, and self-borrow),
clears stale regular destination files, copies all companions via canonical role
names, verifies the destination (cleaning up partial copies on mismatch), and
only then writes validated metadata. This is accidental corruption and
consistency protection within the existing local trust boundary; it is not a
same-UID hostile-filesystem sandbox or a signed build attestation.

Legacy metadata is intentionally a miss. Do not relabel accepted historical
objects by adding new hashes without recompiling. The next actual replay must
use a new writable cache/evidence directory and budget for cold dependencies
whose historical metadata cannot qualify for reuse. No historical cache, export
or receipt was modified by this follow-up.

Ten controlled cache groups pass: complete borrow/source preservation, every
artifact's tamper/deletion, legacy metadata refusal, copy-time corruption,
pre-copy output-symlink/directory/self-borrow refusal, local cache/memo drift,
transitive and source same-run memo verification, private-only and transitive
dependency build-key invalidation, stale companion clearing across partial
recompiles and split-to-non-split transitions, and partial compiler-output
refusal. The full Python harness suite passes 25 groups including existing
command/resource tests. Compiler calls and resource admission are doubles in
these cache tests; no real compiler, exporter, kernel, shared lock, browser or
device is run.

Actual Lean 4.35 cold/warm split compilation, tamper/rebuild execution and fresh
six-kernel replay remain unrun. Receipt verification and logical coverage retain
their prior scope. This cache repair also does not resolve the separate
[header/source-closure scanner finding](proof-audit-header-source-binding-review.md).
See also the [independent review](python-evidence-cache-independent-review.md).
