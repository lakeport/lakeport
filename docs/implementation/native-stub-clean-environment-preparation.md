# Native initializer-stub environment repair preparation

The [independent combined CLI review](combined-cli-candidate-independent-review.md)
found that the native stub builder records a small environment subset but lets
Lean subprocesses inherit the remaining parent environment. Variables such as
`LD_PRELOAD`, `GCC_EXEC_PREFIX`, compiler include paths and default configuration
selectors can therefore affect execution without changing the declared key.
The combined candidate remains rejected.

The later [independent review reconciliation](initializer-semantic-review-parent-reconciliation.md)
also blocks this prepared patch from standalone production admission: its key
namespace and volatile scratch-path identity must be composed with the new
semantic bridge/cache contract. Preserve it as a source draft, not an accepted
cache-performance repair.

Pinned Lean 4.35 `Init/System/IO.lean` provides
`IO.Process.SpawnArgs.inheritEnv : Bool := true`. The prepared repair uses this
existing field, rather than a shell wrapper, to make the native environment
explicit. Its three-file patch is retained outside git:

`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/native-env-prep/native-compiler-clean-env.patch`

SHA-256: `596a1fb306069afec35ab1732e64f4c0011e22b48e920677e457cab84287815d`

The patch targets the read-only combined candidate `9ce1362e`; it has not been
applied to that checkout or to the parent. It changes `NativeOpt.lean`,
`WasmCache.lean`, and a new `native_stub_environment_test.lean`.

## Proposed executed boundary

The native path resolves the requested compiler once and invokes that canonical
path for probing and compilation. A pure environment constructor supplies only
its compiler-directory/system `PATH`, task-local `HOME` and temp paths, fixed
locale/timezone/epoch/cache-disable values, and three explicitly forwarded
platform paths (`ANDROID_NDK_HOME`, `MACOSX_DEPLOYMENT_TARGET`, `SDKROOT`). Unknown
platform entries cannot override these variables. The exact resulting environment,
including the no-inheritance marker, feeds the native stub key.

Native target/backend probes, archive and app `nm` scans, and stub compilation
receive `inheritEnv := false`. Shared scanner interfaces retain default inheritance
for their other callers; the native path explicitly opts out. Clean-environment
archive scans use a separate key preimage containing the base graph preimage,
mode marker and exact ordered set/unset environment entries, preventing reuse of
old inherited-environment graph keys. Backend dry-run probes also receive the
actual native compile flags. Existing pure graph-key structures and their theorem
statements are unchanged.

## Checks and required acceptance

`git apply --check` passes against the unchanged candidate. Full-file lexical
checks find no forbidden proof shortcuts in the three proposed files. Source
checks confirm propagation of the no-inheritance argument, use of the canonical
compiler, environment-to-key wiring and clean graph-key separation. These are
source checks only, not Lean execution or compiler acceptance.

The new Lean test proposes three kernel `decide` witnesses for unknown-variable
refusal, explicit platform-path preservation, and fixed PATH/epoch values. Its
runtime portion spawns `/usr/bin/env` with the proposed environment and
`inheritEnv := false`, requiring exact equality with the declared entries.
**All Lean compilation, kernel checks and runtime tests are unrun.**

The next initializer implementation/acceptance wave must compose this repair
with the [semantic design](initializer-semantic-repair-design.md), compile it,
execute the environment test under controlled ambient poison variables, verify
native cold/warm/cache-invalidation behavior and exercise actual Linux and Android
compiler paths. No loader hook should be executed merely to test its removal.
Reconcile this native environment key with the planned descriptor/graph/stub
schema upgrades rather than preserving two competing cache contracts.

This patch does not complete backend/assembler identity, compiler configuration
file binding, debug/file prefix normalization, concurrent shared Wasm publication,
or Apple shell-planner replacement. Task-local HOME specifies a path; it does not
prove that all files a compiler may read are empty or verified. Native compilers,
their libraries and host filesystem remain trusted. No initializer semantic,
operational or whole-framework promotion gate is closed by this preparation.

Before/after hashes and source-check details are retained beside the patch in
`preparation.json` and `static-checks.json`. Historical candidate source, binary,
receipts, patches and protected toolchains remain untouched. No compiler lock,
compiler process, real Wasm, browser, device or remote process was used.
