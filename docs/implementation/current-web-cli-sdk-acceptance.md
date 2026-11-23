# Current CLI and SDK scoped Web acceptance

Current compiled-Lean Web consumers now have passing SPA, SSG, Node and browser
evidence against the repaired insertion/detach SDK. This is scoped acceptance,
not a release certificate. Native consumers, split-runtime browser execution and
final statistical/delivery gates remain open.

## Inputs and actual outputs

The CLI is `caba6ed91c97f87c38b50279833227cabe64ef5ba696c3496d78227d81bed352`
(90,572,664 bytes), retaining captured source
`7f43c8f17048fb4f111a904b62e5bdeafecdb004` and observed receipt
`fa88753e2e38fb13ea14cf2063d4905e862b5be0f79e544b7f93b6a8a9f10b5b`.
Later test/tool commits pass exact input-closure reuse; the capture is not
relabeled. The SDK verifies 221 current modules, receipt `eff0e335...`, framework
Wasm archive `79bc73fc...`. [Core acceptance](renderer-operations-detach-core-acceptance.md)
retains the full kernel/stress and source bindings.

Artifacts and command JSON are under
`/home/ubuntu/.cache/lakeport/tasks/current-web-consumers-20261123`.

| Consumer | Actual Wasm bytes / SHA-256 |
| --- | --- |
| workspace-board SPA | 3,277,527 / `a67972b321b0a4b792f3b4f5c5931b3425cbe0bcf515af5521acf6e0a14d3082` |
| benchmark-conformance | 3,030,889 / `09dd7c2ae146616b6395f10c21467d0554f1a933a37e070315446e2f7612f6d5` |
| KeyedReorderRoot | 2,760,966 / `ae1c26b1a1e4c86ed4a549bbaffcc7b17fe7a9cb1d10048953ec6a193db1d8ba` |

The two applications use the actual fresh CLI with default initializer admission
(no manual disable), recording `fallback_reference/missing_semantic_descriptor`.
The keyed fixture is a separately compiled, strict Lean/C, direct unpruned link,
not a production optimizer receipt. All use the same current framework archive.
No JavaScript model substitutes for those Wasm consumers.

## Executed gates

| Gate | Result / retained record |
| --- | --- |
| Workspace build and strict bootstrap receipt/repository parity | PASS, `workspace-v2/resume-v3-completion.json`; SPA receipt `a480892b...` |
| Benchmark application build | PASS, `benchmark-v1/completion.json`; 26.048 seconds raw observation, 982.9 MiB sampled peak |
| Keyed fixture build | PASS, `keyed-reorder-v1/build-receipt.json`; pinned current Lower/CLI oleans, private cache, sequential compilers |
| Node Web suites | 160/160 PASS, zero skips, `node-startup-v1/node-fixtures.json` |
| Router/motion | 9/9 PASS in the same command |
| Actual workspace Wasm codec | PASS: four methods, depth512, binary/BigInt, limits, instances, growth and C adversaries |
| Chrome 159 startup | 8/8 PASS, `node-startup-v1/chrome-startup.json` |
| Chrome 159 keyed reorder and Blink CDP preedit | 7/7 PASS, `browser-keyed-v1/chrome-keyed.json` |
| Chrome 159 SSE HMR and Blink CDP preedit supersession | 2/2 PASS, `browser-hmr-v1/chrome-hmr-ime.json` |
| Firefox 159 BiDi | 4/4 PASS, `browser-keyed-v1/firefox-bidi.json`; composition events are synthetic DOM events |
| CLI SSG and strict chunk/receipt/repository parity | PASS for `/`, `/motion`, `/router`, `workspace-v2/ssg-v2-completion.json` |
| Shipped compression variants | Eight gzip/Brotli Wasm/JS files decode exactly to their raw artifacts; `ssg-evidence-v2/compressed-artifacts-check.json` |

Browser suites ran serially with real browser processes and disk-backed short
profile paths, without skips. Blink CDP preedit is not a physical IBus/Fcitx/CJK
test. Firefox reported the host user-namespace sandbox restriction; this is not
sandbox-admission evidence. These runs do not establish physical GPU, Safari,
spoken screen-reader or ARM64 behavior.

## Linked-code inspection and its boundary

`linked-codegen-v4/completion.json` verifies all five repaired BaseIndex families
and four Operations families in the workspace and benchmark binaries: actual
Wasm loops, zero direct self-calls, no originating recursive-reference/measure
calls. Live callgraphs reach `emitPresented`, `Complete.emit`, `emitFastCore`,
indexed helpers and repaired Operations families; the reference emitter is
eliminated. Their recorded link argv contains exactly the one current framework
archive plus four expected pinned runtime archives.

The first inspector falsely rejected a Std TreeMap `get?` specialized at
`updatePropsIndexedRef`. Lean encodes the specialization site after `___at___`;
that lookup is not the recursive reference. The maintained checker now matches
the originating function, with 14 unit tests including actual-style
specialization names and retained real-reference/recursion refusals. A second
inspection requested a public detach wrapper removed by optimization; the
corrected analysis follows its reachable repaired helper family. Original failed
inspections and source snapshots remain. Reanalysis reuses exact retained
workspace disassembly after checking unchanged inputs.

The O3 keyed binary does not retain several expected helper names. Its strict
named-family codegen check remains **NOT ESTABLISHED**; no weaker PASS replaces
it. Its source-bound build and browser results stand on their own. This does
not imply a different renderer implementation or prove that missing names
represent any particular inlining transformation.

## Fixture repairs and real SSG output

`--reuse-stage` checks the staged workspace-board/ui-kit source trees against
the checkout before preserving generated caches. Drift, missing/extra files and
source symlinks refuse reuse. It still executes the real CLI and emits a new,
separately named build log. The initial source-reuse controls passed; later
focused bootstrap/reuse validation passes 14/14 tests with an actual SPA fixture
and no skips. Default fresh staging remains supported.

The first CLI SSG command succeeded and generated three pages, but the old
fixture validator compared the split core's digest against the monolithic
fallback. The repair checks each declared core/deferred file, placeholder map
and fallback independently, refuses path escapes and binds chunk digests in new
bootstrap receipts. Digest-consistent artifact/manifest drift still refuses the
old receipt. This changes test tooling, not the CLI runtime or Wasm outputs.

Fresh SSG receipt `654bbf48...` records core `9c838591...` (3,274,608 bytes),
deferred `8155a751...` (4,680 bytes), placeholder map `7e564428...` and unchanged
monolithic fallback `a67972b3...`. SSG receipt/parity validates all files.
Actual browser loading/invocation of this split SSG deferred module remains a
separate gate; the passing browser suites above use their specified monolithic
fixtures. SPA build metadata was preserved under `ssg-evidence-v1` before the
same staged project wrote later SSG metadata. Original receipts remain unchanged.

The subsequent [split execution probe](current-split-runtime-execution-gap.md)
confirms that the emitted page still loads the monolithic file. Experimental
eager joint instantiation matches five actual route transcripts, but omitting
the secondary fails during initialization. Production split execution remains
unaccepted.

## Resource and preservation record

All heavy launches used disk-backed task scratch, canonical nonblocking compile
locks where required, sequential compilers and the 3072 MiB child RSS watchdog.
Maximum sampled successful command RSS was 1813.3 MiB; OOM maximum stayed 11.
Earlier task-cap and projected disk-floor refusals remain failed. No VM changes,
unowned process termination, bare-metal access, promotion or publication occurred.

Exact duplicate retirement recovered compiler files from superseded Linux runs
and completed installation/test fixtures. SHA-bound journals retain provider
paths, bytes and modes; distinct binaries, sources, original receipts and logs
remain. `preservation-providers.json` lists immutable providers, including the
current SDK/CLI, isolated installed runtime/predecessor CLI and keyed fixture
cache. Restore historical paths and verify all digests before replaying retired
fixtures or repeating their warm/readiness checks. The isolated installed SDK
itself remains intact. The aggregate `acceptance.json` binds the stage receipts
and cleanup records; prior `checkpoint.json` remains a historical failed checkpoint.

Current native-host rebuilding, independent initializer replay, final n=100
statistical benchmarks and delivery/main integration remain open. Pure Lean
proofs and unsigned local receipts do not prove compiler, C/JS, browser or OS
correctness outside their explicit scope.
