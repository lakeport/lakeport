# Initializer physical association IO acceptance

`LakeportCli.InitArtifactBridge` is accepted for its physical association scope:
the current Lean implementation compiles exact parsed C under framework-selected
recipes and compares the resulting bytes with supplied archive-member bytes.
It does not mint optimizer admission or consume a sidecar's claimed recipe.
The preceding [resource-halted checkpoint](initializer-observer-io-checkpoint.md)
remains a historical record of that earlier wave.

## Executed current-source gate

Pinned Lean 4.35.0 strictly compiled the observer with `-j1` and warnings as
errors. Its current test driver strictly typechecked and executed fourteen
actual IO cases:

- Six exact current SDK object reproductions: `LakeportMemo.Footprint`,
  `LakeportCodec.Checked` and `LakeportWeb.Wire.UInt32` across Linux AMD64 and Wasm.
- Two good fixture reproductions and two effectful fixture reproductions.
  The latter remain classified `effectfulOrUnknown` by the actual Lean parser.
- Two mismatched pure-looking-source/effectful-object refusals, one forbidden
  macro refusal and one wrong-target refusal. None publishes an observation.

Four strict dependency-parser controls run in each case. The compiler receives
an explicit clean environment despite poisoned inherited `CPATH`,
`GCC_EXEC_PREFIX` and `CFLAGS`. Linux uses the observed `-O2 -fPIC` producer;
Wasm uses the observed `-O3` producer. Native target and backend probes are real.
Other producers require their own accepted recipe and remain outside this gate.

Each successful association retains exact staged C/object bytes, command logs,
both depfiles and an observation record. Full dependency sets/hashes and selected
compiler/backend/header hashes match before and after compilation. The pinned
Lean header must occur in the dependency set. Literal object equality is required,
not just matching reported digests. An after-run inspection rehashed all selected
tools and dependencies and verified the retained depfiles and observation fields.

The SDK member inputs are the literal extractions already verified against the
current 221-module archive in the [physical probe](initializer-physical-association-probe.md).
This tests the observed producer/compiler correspondence; it does not prove
compiler correctness, make the toolchain hostile-code-safe or authenticate a
caller that supplies different member bytes.

## Evidence and resources

Task:
`/home/ubuntu/.cache/lakeport/tasks/initializer-observer-accepted-20261123`

`acceptance.json` records the exact source hashes and scope. The test summary
SHA-256 is `ea7aadfd5315fe4be50ee6d687bd7fe4b604d2f052d18a98bfd281e2e2780f2e`.
All sixteen recorded launches passed with enforced 3072 MiB child RSS caps and
post-exit resource checks. Maximum child RSS was 580.8 MiB; minimum sampled disk
free was 10,778,079,232 bytes and minimum raw cgroup headroom was 34,596,139,008
bytes. OOM remained 11. The task-owned prior probe cache was explicitly
transferred for this exclusive wave, checked unchanged, and released afterward.
Both canonical compile locks and the compiler reservation are released.

Before re-admission, verified duplicate retirement recovered 326,430,720
allocated bytes. Its manifest and receipt are under
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/owned-duplicate-retirement-20261123`.
Five terminal task caches retain distinct files and restoration notices; matching
files remain at the recorded protected provider paths. One old test executable
is retained byte-identically at its final task path. Historical receipts, SDK
objects/archives, proof exports and toolchains were not rewritten or removed.

## Remaining production gates

The observer returns association facts and parsed descriptors, deliberately not
`VerifiedMemberReceipt`. Actual constructor/start metadata inspection and
symbol/descriptor bijection must precede planner receipt construction. The
selected-tool list must participate in any future cache identity; the current
observation includes invocation-specific paths and is not a reusable cache key.

The module is not yet registered or wired into the full CLI build. Production
caller integration, full emitted-stub differentials, independent proof replay,
fresh observed CLI/Setup and all current app/host consumers remain open. No
optimizer, installer or whole-framework acceptance follows from this component.
