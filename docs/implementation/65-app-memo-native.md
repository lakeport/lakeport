# Memo–App generated-C native conformance

2026-11-10. PASS for generated-C native execution of the unchanged frozen corpus. This additive experiment follows accepted
pure integration53 and independent review62. It does not change the frozen App,
Memo, Signals, Core, memo–App implementation/checker/oracle or their accepted
markers. Compiled Wasm remains a separate required milestone; no Wasm build,
import narrowing, JavaScript route or remote fallback is part of this experiment.

## Frozen subject and build plan

The subject is the unchanged 24-group `examples/reactive-app-memo/Fixtures.lean`,
including its actual optimized operations, independent reference evaluations,
full Report field assertions, literal expectations and existing main. It is not
a newly invented domain/JS oracle. The accepted pure marker remains SHA256
`35580424ecde370758b00471be5a5958b5f30a81d0af2d285a98411134b075c5`, with receipt
`61d13455a87756bc3f924473d75651279253689588a7f11b0771b491af51c901`.
The pure/interpreter/IR receipt is preserved separately and is not promoted into
native conformance by itself.

`experiments/app-memo-native/plan.py` verifies 3,876 frozen binding entries and
copies exact source bytes into an owned source snapshot. The root's complete
local import closure contains 84 modules. Direct stock imports are Init, Std and
Lean. Sources are copied under canonical module paths, then every local module
is freshly elaborated with stock Lean4.35, simultaneously generating its own
`.olean` and C. A single fresh LEAN_PATH contains only these new local artifacts;
standard modules resolve from the pinned installed stock toolchain. This avoids
mixing newly named C initializers/private symbols with differently named local
artifacts. Source declarations/imports and expectation literals remain unchanged.

Every source-to-C invocation uses `lean -j1 --root=<snapshot/sources> -o ... -c ...`.
Every generated C file is compiled with the same installation's `leanc -O2
-DNDEBUG -DLEAN_EXPORTING -c`. All 84 objects link through leanc's stock native
archive recipe with verbose command output, actual input trace and a link map.
Every Lean/C/link compilation holds `/dev/shm/lakeport-pure-compile.lock`; no
parallel compiler stream or shared-cache regeneration is used. Native binary
execution is a separate process, not `lean --run`.

The initial inventory found 27 GiB free /dev/shm, 34 GiB free workspace disk and
approximately 21 GiB available RAM. The installed coherent distribution supplies
native Init/Std/Lean archives and bundled Clang23.1.0. No standard module needs C
regeneration. Every local source/C/olean/object and generated module initializer,
actual imported stock artifact visibility part, compiler executable/dependency,
header inventory, archive/runtime input and link flag is retained or hash-bound
by the experiment records. Availability of an archive is distinguished from
actual archive members selected in the link trace/map.

## Fixture tooling boundary

The sole direct `import Lean` in the local closure is
`packages/lakeport-app/tests/AppEvidenceFixtures.lean:7`, an existing fixture
module. Its executable Bool/report-comparison definitions contain no calls to
Lean APIs; source inspection finds Lean only in that import. Nevertheless its C
initializer calls `initialize_Lean`, so the native corpus links and initializes
compiler/tooling code. Signals.Data still imports Std and calls initialize_Std.
Neither import is removed or bypassed here.

This is useful native corpus conformance with stock native archives. It does not
establish a minimal production/web runtime closure. Binary size and complete
process duration include fixture/tooling initialization and the entire corpus;
they are not isolated production startup or representative application timings.
The prior static IR result remains a static fap/pap closure with 51 unresolved
dynamic application sites and 30 extern frontiers, not universal execution
unreachability. Native corpus execution likewise tests the supplied concrete
closures, not every possible caller-supplied program.

## Execution and receipts

The reproducible entrypoint is `python3 experiments/app-memo-native/build.py`
after `plan.py`. Fresh attempts retain their exact driver, plan, source snapshots,
commands, generated code, compiler output, import inventory and failure/success
receipts. A nonzero process or differing native output fails the campaign; frozen
expectation literals are not adjusted. A current NATIVE_SUCCESS marker is emitted
only after complete generation, object compilation, linking, native execution,
repeated exact output comparison and final binding checks.

The successful execution receipt is `execution-attempt-07cnk7wd`, using the exact
fresh artifacts from build attempt `attempt-t1669vox`. The x86_64 Linux ELF was
executed directly in four processes; all four returned zero and emitted exactly
the unchanged 24 PASS lines. The assertions include actual retained-cache hits,
full erased Report comparisons where specified by the frozen corpus, diamond/
branch/fuel behavior, rollback, disposal/reload and observer/admin rules. These
are finite concrete runtime checks, not a theorem about compiler correctness or
all possible programs.

| Subject | Exact identity |
|---|---|
| Native success marker SHA256 | `6b8670b4e702ad65c3a3a342ba036aea0f35bfb206996ff4ee17325c8b398c70` |
| Execution receipt SHA256 | `f6355e1135ae7ef15e996dd49e32f07485281c42e8a831ca6946d2a01d9cee04` |
| Native binary SHA256 | `08ade700f2fa857f433df7c931a64339f3e3614cafde43eb45d702e7dad2fa10` |
| Exact native output SHA256 | `999797c53fa0efdd26bcc8bb9ba2ff17d1dc7aa70fe1a8204091bf3ddbf7c38c` |
| Source/C/object map SHA256 | `ec721180068954d156b7563ae5a2695400322d01516db9d4738541a111c00140` |

All 84 local modules have separately bound source, fresh olean, emitted C and
compiled object identities. There are 6,373,560 bytes of generated local C and
683 recorded initializer declaration/call lines. The actual frontend import
inventory contains 2,458 modules: 84 fresh local and 2,374 stock. Its 9,580 visible
artifact parts comprise 2,458 oleans plus 2,374 each of private/server/IR parts.
These stock split parts are explicitly bound, unlike the monolithic local
artifacts. The original accepted libraries are provenance inputs, not reused
native objects inferred from source hashes.

The build records 176 commands; every one of its 174 Lean/C/toolchain commands
holds the shared lock (the other two record disk/memory). Link verbose output,
actual archive-member trace and map identify selected inputs. The stock Lean,
Std, Init, leancpp and leanrt archives supply native runtime/code; bundled C/C++/
GMP/UV/unwind, CRT/glibc and actual dynamic loader/runtime files are inventoried.
Four compiler/driver dependency sets and complete installed include headers are
also bound. Archive availability is not equated with selected members: the link
trace/map is authoritative for that distinction.

Native symbol and generated-root-C records identify the actual `_lean_main`,
AppMemoFixtures initialization, optimized/reference entries, bounded evaluator
and tooling initializer. This directly executed generated C through the stock
native runtime; no Lean interpreter command or newly generated domain answer was
used to obtain the native result.

The binary is 119,528,560 bytes (about 114 MiB). The successful receipt's three
repeat complete-process durations were approximately 0.0742, 0.0978 and 0.0778 seconds.
They include fixture/compiler-tooling initialization and execution of the whole
corpus; no isolated startup, production-size budget or performance advantage is
inferred from these small observations.

## Preserved setup/metadata failures

Initial generation, all object compilation and native linking succeeded. The
first campaign then stopped before native execution because optional inspection
utility `/usr/bin/file` was absent. Its failure.json, full source/C/object/link
outputs and original driver snapshot remain unchanged. `/usr/bin/readelf` supplied
ELF inspection instead; `resume.py` verified every recorded source/C/object/olean,
stock import part, original binding and actual binary before executing it.
No application, oracle, import or native compilation change was involved.

The first resumed execution already passed all four native runs, but its metadata
collector redundantly hashed an entire static archive for each traced member
(including 1,227 occurrences of libLean.a). That own post-execution inventory loop
was interrupted, with successful output, exact driver snapshot and explicit
interruption/failure records retained. The repaired collector deduplicates file
paths; the final resumed attempt repeated the checks and direct native executions.
This is receipt-processing maintenance, not a semantic mutant kill or a native
compiler/link mismatch. `driver-repair.diff` also preserves the optional-inspection
and duplicate-inventory repairs for future clean builds. Expectations stayed fixed.

`verify.py` independently recomputed 14,024 unique receipt/dependency/artifact
bindings and all four exact output files with zero drift. `verification.log`
records the command's result. A post-receipt `native-artifacts.tar` preserves all
253 local generated C/olean/object/binary files, with a separate per-file hash
inventory and archive checksum. It preserves already bound execution artifacts;
it does not substitute a later hash for a missing execution-time binding.

## Reproduction and remaining boundary

For a new complete build, run `plan.py` then the repaired `build.py`. The actual
recorded two-phase campaign is reproducible from its original build snapshot and
`resume.py <build-attempt>`; the missing-file failure remains failed rather than
being relabeled a clean first campaign. `python3 experiments/app-memo-native/verify.py`
checks current exact bytes and literal native output without recompilation.

The pure/interpreted/IR receipts remain separate and byte-identical. Compiled Wasm
is still required later and has not been built here. The direct Lean/Std fixture
closure is not a selected minimal web or production-native dependency boundary.
No import narrowing or existing Init-only Wasm archive is promoted by this result.
No performance superiority, heap/peak-memory bound, physical publication,
platform release support or full-framework completion is claimed. Kernel,
compiler, bundled native archives, runtime, linker/checker and OS remain trusted.
