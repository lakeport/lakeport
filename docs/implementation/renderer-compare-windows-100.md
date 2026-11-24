# Windows Node renderer comparison — 100 paired observations

The retained current renderer stress Wasm executed on Windows Node 24.22.2 with
100 paired observations for each of 22 workloads: **4,400 individual timings**.
All workload, sample-count, operation-count, checksum, median and completion-marker
checks pass. This is a scoped emitter microbenchmark, **not final performance
admission** or a new cold build/browser measurement.

![Selected measured emitter distributions; logarithmic milliseconds, p50 markers and p95 ticks](renderer-compare-windows-100.svg)

The figure's geometry is generated from the admitted values; all plotted values
were checked against its axis bounds. Browser rendering was not inspected. The
complete 22-workload table follows so the selected figure does not replace the
full result set.

## What was compared

Both evaluators run in the same unchanged compiled-Lean Wasm binary:
`priorEmitWithPlaceFast` and the current `Complete.emit`. This is not a comparison
of two released framework versions. The [harness source](../../packages/lakeport-host/tests/RendererTailRecStress.lean)
retains `@[noinline]` evaluators, an `IO.Ref` input/sink, exact operation-list
comparison before timing and a checksum over timed evaluator results.

The artifact comes from the [accepted insertion/detach wave](renderer-operations-detach-core-acceptance.md).
Its harness SHA-256 is
`f6fed89965e1ee1ab2d7ba6594f707f4b84961be4dfa54a8fb31ae02f8b6935b`;
its linked Wasm SHA-256 is
`2476ea1c9acc5b6ff78891540625c5139883a44f4dd336009e7d47c6b06faf69`.
The original source/closure/product hashes were checked before reuse; current
repository Lean sources match their retained bindings. This does not claim a
fresh build or repeat the earlier code-generation/stack inspection. The retained
binary's linked Emscripten C stack is 1 MiB.

The original harness performs one warmup, then always evaluates the prior
algorithm before the indexed algorithm within each pair. Durations are truncated
to integer microseconds by that harness. The new summarizer validates original
printed upper-middle medians, then reports p50/p95 using nearest rank
`ceil(N × q)`, retaining every observation and removing no outliers. Thus its p50
convention can differ from the harness's printed median for an even sample count.
First-half/second-half medians and zero-quantized counts are retained in JSON.

## Empirical sample percentiles

All values below are **milliseconds**. P95 is an empirical sample percentile,
not a 95% confidence interval or a promised latency bound.

| Workload | Prior p50 | Prior p95 | Indexed p50 | Indexed p95 |
| --- | ---: | ---: | ---: | ---: |
| `n=100:noop` | 1.639 | 2.078 | 0.091 | 0.143 |
| `n=100:text-edit-1` | 1.513 | 2.259 | 0.140 | 0.264 |
| `n=100:text-edit-10pct` | 2.179 | 3.215 | 0.198 | 0.247 |
| `n=100:text-edit-100pct` | 2.080 | 3.021 | 0.130 | 0.241 |
| `n=100:head-to-tail` | 1.129 | 1.879 | 0.108 | 0.199 |
| `n=100:del+prepend-10pct` | 2.000 | 2.593 | 0.322 | 0.619 |
| `n=100:reverse` | 2.678 | 4.041 | 1.297 | 2.158 |
| `n=100:random-42` | 2.325 | 3.552 | 1.046 | 1.613 |
| `n=500:noop` | 37.479 | 52.959 | 0.465 | 0.659 |
| `n=500:text-edit-1` | 38.153 | 55.750 | 0.810 | 1.197 |
| `n=500:text-edit-10pct` | 46.881 | 70.431 | 0.887 | 1.716 |
| `n=500:text-edit-100pct` | 60.335 | 85.250 | 0.910 | 1.574 |
| `n=500:head-to-tail` | 40.731 | 57.895 | 1.053 | 1.615 |
| `n=500:del+prepend-10pct` | 42.161 | 63.997 | 4.104 | 7.180 |
| `n=500:reverse` | 67.323 | 92.714 | 28.181 | 48.521 |
| `n=500:random-42` | 67.523 | 99.714 | 27.797 | 45.007 |
| `n=1000:noop` | 155.925 | 218.122 | 0.993 | 1.968 |
| `n=1000:text-edit-1` | 146.735 | 198.566 | 1.497 | 3.111 |
| `n=1000:text-edit-10pct` | 161.786 | 233.371 | 1.491 | 2.673 |
| `n=1000:text-edit-100pct` | 221.024 | 286.412 | 1.500 | 2.496 |
| `n=1000:head-to-tail` | 133.906 | 181.816 | 1.596 | 2.592 |
| `n=1000:del+prepend-10pct` | 164.466 | 234.899 | 12.119 | 24.383 |

Fixed ordering, one warmup and correlated observations in one process leave
JIT/tiering, allocator/GC, cache, environment and host-load effects uncontrolled.
The source barriers and sink checks are not a proof that every compiler
transformation preserves the intended timing cost. These data do not establish
browser FPS, frame/layout/paint latency, cold/warm startup, network behavior,
build performance, cross-host superiority or a controlled non-regression result.
Placement validation still scans per move; the full emitter has no global
O(N log N) guarantee. Larger/fresh-process and counterbalanced runs, real application
measurements and the remaining final matrix remain open.

## Execution and data custody

No source rebuild or large-Wasm execution ran on Linux below its disk floor.
The fixture and small input snapshot were streamed to `windows-dev` and ran under
the existing Windows Job guardian: 3072 MiB sampled RSS limit, native memory/disk
floors, ready gate, timeout/cancel and kill-on-close. The guarded job exited zero
in 159.138 seconds, peak observed job RSS 75,599,872 bytes. These job-wide observations
include setup and checks, not per-workload memory measurements. Guardian bootstrap
lies outside the managed job and private-commit counters are not RSS.

The Node executable was pinned **before and after** execution to
`1c331340fa6cac5e4294725959070a143fa0507195a78ad77eed7943f719aac9`,
version 24.22.2. Transferred inputs were SHA-256 checked before execution and their
local providers rechecked afterward. Original receipts and artifacts remain
unchanged. The remote task snapshot is
`/c/Users/russell/Lakeport/renderer-compare-100-20261124-v1`.

Local evidence root:
`/home/ubuntu/.cache/lakeport/tasks/renderer-compare-windows-20261124/run-v1`.
It retains `input-manifest.json`, pre/post Node inventories, native job receipt,
raw stdout/stderr and `summary-v2.json`. The first and second generated summaries
are byte-identical. Summary SHA-256:
`a1ec878038ade4e85aad562332e2995f58b35ea11b6b02d60e2500fce2cb6031`.
The parent task `acceptance.json` binds these files and the summarizer sources.

Versioned review copies retain the [complete summary and raw samples](../../tools/benchmarks/evidence/renderer-compare-windows-100-5fdc5e13/summary.json),
[raw stdout in a lossless gzip envelope](../../tools/benchmarks/evidence/renderer-compare-windows-100-5fdc5e13/stdout.log.gz)
and [input/tool/job custody](../../tools/benchmarks/evidence/renderer-compare-windows-100-5fdc5e13/custody.json).
The custody file is a derived compact view linked to the original raw job receipt
by SHA-256; original task records are unchanged. These are unsigned local records,
not independent performance measurement or publisher authentication.

The [summarizer](../../tools/benchmarks/summarize-renderer-compare.py) reuses the
existing strict stress-output admission, preserves raw observations, refuses
canonical `/dev/shm` paths and output symlinks and cannot overwrite raw input or existing
evidence. Known-distribution, quantization, malformed-data and IO-refusal controls
pass as part of **20/20** renderer benchmark Python tests. Hosted CI now runs those
lightweight fixtures; it does not run this actual Wasm measurement.
