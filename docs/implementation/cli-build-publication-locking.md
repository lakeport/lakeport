# CLI build publication locking

The reviewed build script released its compilation locks before stripping and
renaming `lakeport.new`, writing retained object metadata and the optional build
receipt, or cleaning its build directory. A second cooperating build could enter
that interval and overwrite or remove the first build's staged binary.

`build.sh` now runs `finalize_build` inside the same critical section as compilation.
Finalization includes binary publication, the retained `build-objects-receipt.json`
when `KEEP_BUILD_DIR=1`, optional legacy build receipt writing, and cleanup. The
Linux flock path acquires both existing coordination locks nonblocking and exits
75 on contention. The existing portable lock-directory path also refuses
contention immediately and retains its sentinel through finalization. It does
not introduce a replacement identity for a running Linux compile lock.

Variables needed by finalization are explicitly exported to the locked bash
child, and both compilation and finalization failures propagate. The retained
manifest generator is adopted from the reviewed candidate without adopting its
optimizer changes. Its internal artifact checks and the separate observed v2
receipt binding remain necessary; this shell change proves neither compiler
semantics nor complete framework acceptance.

## Executed controlled verification

Three new Python test groups execute the production lock and finalization bodies
with synthetic stage files and a recording build-body shim. Each fixture uses
new disk task directories and its own locks, never the actual compile locks or
the compilation body. Controlled barriers at binary rename, retained-manifest
writing and cleanup show that a contender exits 75 before entering its build
body. Manifest failure propagates and releases the lock for another attempt.
Both flock and simulated no-flock shell branches pass on Linux. The existing
embedded-contract invalidation fixture also passes: four groups total.

A before/after shell control uses candidate `9ce1362e`'s actual lock body with
publication outside it. The contender exits 0 and both build shims execute; the
first owner then exits 1 because its staged file has disappeared. With the new
scope, only one build shim executes, the contender exits 75 and the owner exits 0.
The control is retained at
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/cli-build-publication-before-after.json`.

`bash -n` passes. No Lean/C compiler, real CLI binary, browser or device ran.
Native macOS/Windows and a fresh full observed CLI build remain unrun. This is
cooperative build exclusion, not a hostile-filesystem sandbox or an atomic
rollback transaction across the binary and every receipt. A failed finalization
must not be relabeled as a successful captured build.
