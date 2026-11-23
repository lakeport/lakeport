# Fresh CLI and initializer semantic corpus acceptance

This checkpoint accepts the recorded Linux CLI build and the bounded initializer
semantic tests described here. It does not establish whole-framework release,
managed setup, cross-host, browser or package-publication acceptance.

## Observed CLI identity

The build captured clean source `6d9654ce4bc54a945b50829ccfed7745722c22b3`.
Later documentation commits do not change that recorded source identity.

| Artifact | Identity |
| --- | --- |
| `packages/lakeport-cli/bin/lakeport` | 90,462,072 bytes; SHA-256 `5ca7f0c93297b8e475a2ff3e0af05bfad3e15fa992928826674217ced687427e` |
| `cli-build-receipt-native-rebuilt-v2.json` | SHA-256 `1b2fd67d9f6b44b1a3ddb443245264b92a4580a7bedab72929aed6d3c6ad2152` |
| CLI input closure | SHA-256 `0ae238a2f4efee53df7f46b9de8c13d7e2870f4370c86296594653fc204ad412` |
| 14 runtime assets | SHA-256 `83da611f323bf2588999adfce47b4662244076a1ab16c2b6fdaf2d8874bd03f2` |
| Retained `build-objects-receipt.json` | SHA-256 `e896759acca74f9e60e4175727cd29f8d950919a71a37ab5df73dc22a1898879` |

Artifacts are retained under
`/home/ubuntu/.cache/lakeport/tasks/initializer-production-io-20261123`.
The observed v2 receipt binds the retained object manifest and the current
221-module overlay at `renderer-detach-sdk-stress-20261123/toolchain.json`.
The original 65 native objects were inventoried against their preservation
archive, retired, and all 65 freshly compiled and linked. Lean-generated C and
oleans were reused from the preceding strictly compiled, byte-checked wave.
This is a cold native C rebuild, not a single cold full-Lean build measurement.

The recorded build exited zero in 283.272 seconds, with a sampled maximum owned
descendant RSS of 1380.6 MiB under the enforced 3072 MiB limit. The monitor
observed 148 process identities, with no RSS observation error. Disk, host RAM,
finite ancestor cgroup headroom and OOM guards were enforced before, during and
after execution. This is one raw timing, not a statistical performance result.

Strict receipt validation passed with `exact-commit`, `exact-match` runtime
assets and no errors. `--version` and `--help` passed. The actual CLI's
`__proof-audit` checked 3,761 constants across Spec, Parser, Planner, ObjectAudit,
ArtifactBridge, WasmCache, NativeOpt and LeanScheduler, with zero violations and
only the standard Lean axioms. This is not six-kernel initializer replay.

## Executed production semantic tests

The actual Lean production APIs physically recompiled descriptor C, checked
archive association and metadata, ran the production planner, emitted guarded C,
and compiled that output. Native and real Wasm reference/pruned programs matched
stdout, stderr and exit status across 14 cases per target. All 28 admitted
productive pruning; this was not an all-reference fallback result.

The cases cover live effects, dead aggregators calling effectful children,
independent Z-before-A source order, first-error short-circuit, repeated roots,
guarded recursion, runtime bootstrap, four initializer phases, synthetic RNG-like
and FFI effects, inert subsets, shared-aggregator partial failure followed by a
distinct parent, and actual C functions sharing one guard. Shared guards were
conservatively retained while an independent inert sentinel was pruned.

Case 09 is a synthetic RNG-like effect, not actual `IO.stdGenRef` randomness.
Case 11's historical name mentions weak/common/whole-archive/LTO, but its C is
only an inert fixture: it provides no coverage of those link modes. These modes
and actual user Lean initializer applications need separate integration tests.

Native summaries are `actual-native-corpus-summary.json` (12 cases) and
`actual-native-extensions-canonical-summary.json` (2). Wasm results are
`actual-wasm-corpus-summary.json` (14). Sources and per-command logs are retained
in `actual-semantic-corpus-v2`, `actual-semantic-corpus-v4` and
`actual-semantic-corpus-wasm-v4` respectively. Earlier invalid phase-global and
noncanonical-C preparation attempts remain retained, without relabeling them as
passing tests. Wasm links emitted existing tempfile/tempdir signature warnings;
no warning-free runtime claim is made. These fixture links requested a 1 MiB
stack, but do not independently verify the linked stack bounds.

## C-compiled API cross-check

A separate native driver uses the production static-runtime `leanc` recipe and
64 retained object inputs: the CLI module objects excluding Main, plus its FFI
object. Its source, C, object and executable are bound to the exact retained CLI
manifest. It executes both native and Wasm production APIs on all 28 cases and
reproduces each differential test's emitted C and object bytes exactly.

`compiled-production-api-v3/results.json` has SHA-256
`51d33934ae270050c0adeae57ac9245ae24fd2252f6692166b836fcc9a635502`.
The driver executable has SHA-256
`5db618740edfbf17feb44390a8d309deeb1173fc301d299faf486ea02b9d08c5`
and is 115,605,440 bytes. This directly checks the C-compiled production module
objects, rather than relying only on Lean interpreter execution. The test driver
is not the CLI Main executable and does not establish application build parity.

The original `binding.json` copied a shared-library inventory from an earlier
harness. It is preserved unchanged. The separate
`link-binding-correction.json` (SHA-256
`eaf84872725f17044b41d73e12087735ce6da7d8c90372c0eeed6ec65e5d637c`)
records the actual pinned `leanc --print-ldflags`, static archive inventory and
ELF dynamic section. No Lean shared-runtime dependency is present. A linker map
was not captured; the archive inventory binds the selected recipe, not per-symbol
archive attribution. The earlier shared-runtime driver segfaulted on its first
API call; that failed harness remains preserved and its cause is unresolved.
The production static-runtime driver passes all 28 calls.

## Historical failures and remaining gates

The [capture checkpoint](owned-descendant-watchdog-and-cli-capture-checkpoint.md)
retains two earlier failed captures. A third attempt subsequently failed its
checkout allocation cap during strip and did not produce an admitted receipt.
It also reused native objects despite an intended retirement, so it is not a
cold native rebuild. The final successful capture above explicitly verified
retirement and rebuilt all 65 objects with a funded 336 MiB checkout reservation;
no RAM or disk floor was reduced. Failed artifacts and receipts remain separate.

The [production IO component record](initializer-production-io-acceptance.md)
describes physical association, metadata, cache-tamper, target and input-pin
gates. Compiler correctness, platform glue, finite allocation/no-OOM semantics
and filesystem behavior remain explicit trust boundaries. Checksummed local
receipts are not publisher attestations or hostile-code sandboxes.

Still open: fresh-binary managed setup/recovery and isolated init/check/web;
current application, browser and cross-host consumers; actual user Lean
initializer side effects; unsupported linker-mode controls; independent
initializer replay; final performance statistics; review and integration into
main. No push, publication or deployment is established by this record.
