# Initializer physical association probe

**Bounded physical probe PASS; production initializer admission remains open.**
Deterministic recompilation provides a productive route for the
[missing C-to-object bridge](initializer-artifact-bridge-admission.md), without
accepting a sidecar's reported compiler facts as evidence of execution.

## Executed association checks

The trusted probe selected producer recipes from the configured, source-bound SDK
build. It did not take a compiler, flags, environment or header authority from the
purported descriptor. Subprocesses received a clean explicit environment, private
HOME/TMPDIR and an isolated copy of the Emscripten cache. Selected compiler,
backend/configuration and runtime-library hashes were checked before and after.

The exact C bytes were staged under the same basename and compiled in explicit C
mode. A preprocessing dependency pass preceded compilation; full `-MD` dependency
sets and every observed header digest matched afterward. Both the pinned Lean
header and stable source/tool inputs were required. Fifty-three distinct observed
header paths have retained content-addressed byte snapshots. Object comparison first checks
the actual archive member digest, with a fresh archive parse and complete member
inventory bound to the current SDK receipt. A supplementary bounded extraction
then compares all six selected member payloads directly with their recompiled
object bytes; every byte matches.

All six comparisons match exactly:

| Generated module | Wasm O3 | Linux AMD64 O2/PIC |
| --- | --- | --- |
| `LakeportMemo.Footprint` | Exact member bytes | Exact member bytes |
| `LakeportCodec.Checked` | Exact member bytes | Exact member bytes |
| `LakeportWeb.Wire.UInt32` | Exact member bytes | Exact member bytes |

The producer's normal optimization/header recipe plus explicit C mode and full
dependency output was sufficient for these objects after source relocation under
the same basename. No object normalization or discarded differing section was
used. This is not a universal reproducibility result for other recipes, debug
objects, targets or compilers. A production mismatch must select reference
initialization rather than asserting semantic equivalence.

## Real effect witness and actual Lean classification

The committed [benign C fixture](../../packages/lakeport-cli/tests/initializer-artifact-bridge/good/ProvenanceProbe.c)
and [effectful C fixture](../../packages/lakeport-cli/tests/initializer-artifact-bridge/bad/ProvenanceProbe.c)
share the same guarded initializer export. The effectful body adds `puts` before
returning success. Both are real compiled objects with the expected native/Wasm
headers. The [classification driver](../../packages/lakeport-cli/tests/init_semantic_c_classification_probe.lean)
executes the compiled Lean parser against their exact source bytes. It identifies
the benign initializer as `pureNoLocal` and the effectful initializer as
`effectfulOrUnknown`. The selected real SDK sources also receive productive pure
initializer classifications, including the UInt32 runtime/meta/legacy phases.

The classification driver explicitly uses a fixture digest function: its output
is a syntax/effect classification, not a cryptographic receipt. Actual source and
object SHA-256 values are observed separately by the compiler driver. No synthetic
`VerifiedMemberReceipt` is admitted by this probe.

Native and Wasm executables each invoke their module initializer twice. The
benign fixture prints only `PROBE_INIT_OK`; the effectful fixture prints
`INITIALIZER_ASSOCIATION_EFFECT` exactly once, followed by `PROBE_INIT_OK`.
Pairing the benign C text with the actual effectful object therefore misdescribes
an observable effect. Their observed recompilation digests differ, so the proposed
association check refuses that pairing. The retained forged-facts JSON is only a
counterexample input: the production loader/optimizer was not executed here.

The canonical repository fixtures are byte-identical to the compiled and executed
copies. The canonical Lean driver was additionally typechecked and executed with
warnings as errors against both repository fixture paths.

## Custody and limits

Evidence lives under
`/home/ubuntu/.cache/lakeport/tasks/initializer-physical-association-20261123/`.
It retains source/controller snapshots, unique command records, compiler outputs,
before/after depfiles, archive inventories, classifications and actual stdout.

| Artifact | SHA-256 |
| --- | --- |
| `evidence/probe-receipt.json` | `5d516c7bd0fc541a460add01218707713a9630530ae008a2c0477e2e67133330` |
| Canonical source binding | `4e89da162a6089fb9557f51edadebe0ca02d6d1446b327b5e71080f874d05a5b` |
| Header snapshot manifest | `3236e6e7202c4bc55133bf2eb18bb090b2844c87c4a54946248c6e7e344e4eb2` |
| Direct member byte comparisons | `fd8b7f4dfc110f74364c80f87f1688fcfe5d40bb4a826ef467104e28fe35dbd0` |

The initial runtime-path assumption `/usr/bin/node` was corrected to the actual
runtime path already recorded by renderer acceptance. No C compilation had then
launched. Later, the fixture driver required an explicit runtime-function
prototype; that failed compile and its source are preserved. Only that driver
compile was corrected; the six passing SDK associations and fixture objects were
reused. The original provider's pre-copy digest map was checked in memory but not
persisted before that diagnostic stop. The final receipt consequently claims only
that its present files match the private copy, not an independent historical
provider-immutability result.

Maximum observed child RSS was 541.6 MiB under an enforced 3072 MiB watchdog.
The minimum sampled disk free was 10,870,808,576 bytes, above 10 GiB; host/raw
cgroup memory floors held and OOM stayed 11. Canonical locks were acquired
nonblocking and checked free afterward. No remote, browser, device, publication
or protected-toolchain mutation occurred.

## Required production work

Port the actual observation into a Lean IO bridge using fixed trusted producer
profiles. The loader must construct recipe facts from that execution and actual
dependency/section observations, never from external recipe JSON. Missing sources,
unsupported recipes, changed inputs and unequal objects retain reference behavior.
Bind cache reuse to these facts without allowing forged persisted metadata to
stand in for compilation correspondence. Then compile and test the actual bridge
and its callers, run emitted-C/initializer differentials and capture a fresh CLI
build. Publisher authenticity, compiler correctness, parser adequacy, other target
recipes and complete optimizer semantics remain explicit separate obligations.
