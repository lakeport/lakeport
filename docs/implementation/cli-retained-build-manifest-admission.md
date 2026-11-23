# CLI retained build-manifest admission

The [independent combined CLI review](combined-cli-candidate-independent-review.md)
found that the initializer post-build wave checks a retained object manifest
without binding that manifest's bytes into the observed CLI build receipt.
The candidate `9ce1362e` and binary `1272e0a9` remain unpromoted for their separate
initializer semantics, ordering and compiler-environment findings.

Observed capture now accepts `--retained-build-manifest PATH`. After the build,
it records the canonical path, byte size and SHA-256 of a regular non-symlink
file under `lakeport.cli-retained-build-manifest/1` in the existing v2 receipt.
A requested missing or invalid manifest fails capture. Receipt validation can
require this binding and match it to the selected build directory's manifest;
digest/size changes and substitution of another path fail closed.

Both initial and final initializer post-build preflights now require the selected
`build-objects-receipt.json` binding. The manifest's internal source, generated C,
olean and object checks remain necessary: hashing its bytes does not prove that
the build generated it, that its declarations are true or that native compiler
execution is formally verified. Receipts remain unsigned local evidence.

The shared benchmark path guard also resolves existing ancestors and dangling or
multi-hop symlinks before directory creation, rejecting canonical `/dev/shm`
destinations and symlink cycles. This is a preflight guard, not a guarantee
against concurrent filesystem changes by another process.

## Verification and historical scope

Thirty-one Node tests pass across receipt capture and negative admission suites,
including manifest tampering, missing binding, path substitution, symlink-file
refusal and disk-backed symlinks targeting nonexistent shared-memory paths. Six
Python post-build fixture groups pass. These use synthetic build scripts and
controlled fixtures; no Lean/C/compiler, real CLI build, browser or device was
executed and no compile lock was acquired.

The unchanged historical observed receipt `fc049f3a` still passes the read-only
checker at its original binary-only scope. Supplying its retained object manifest
now exits 2 with the missing-binding diagnostic, as required. Historical receipts
are not upgraded or rewritten. The next accepted CLI wave must capture a fresh
receipt with the manifest option, retain the manifest, validate its internal
bindings and rerun operational gates against that binary. The candidate's
stronger internal object checks must be preserved during selective integration.

Logs are retained under
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/` as
`retained-build-manifest-fixture-tests.log`,
`retained-build-manifest-python-tests.log`,
`retained-manifest-historical-binary-scope.json` and
`retained-manifest-historical-object-refusal.log`.
