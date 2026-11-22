# 36 — Existing compiled Lean Wasm counter cost baseline

Measured 2026-11-10. This is a bounded Node/V8 cost baseline of the **existing
step1 counter**, not another counter implementation or a framework benchmark.
No runtime rebuild, browser/device action, download, native build or host access.

Reproduce with `node experiments/performance-baseline/benchmark.mjs`.
[Harness and boundaries](../../experiments/performance-baseline/README.md),
[machine summary](../../experiments/performance-baseline/evidence/summary.json),
and 20 `evidence/run-N.json` files retain raw timings (milliseconds), environment,
exact input hashes, compression settings, memory samples and full build manifest.
Both deliberate wrong-hash and wrong-count controls fail as expected; their exact
errors are in `evidence/negative-controls.json`. No arbitrary performance budget
was applied. All measured outcomes and final states passed the ABI checks.

## Subject and receipts

The current `dist/step1` manifest entries match the actual bytes; canonical app
and all host source hashes match too. The complete hashed step1 input directory,
manifest, ABI client and relevant source files were unchanged before/after the
run. Harness SHA-256 is in the summary. Important subject identities:

* Wasm: `15a5267d5b56a3643d8270e86e9f302315da3934be9441f15f28a2b8efde7a1b`.
* Loader: `f2f4efe252e1415b3100dfcfd264164c0f9c63cae7e67d7ec31cecdad6654177`.
* Browser host: `3de8810ae870ca3bb4a0753952759690941fa4f9d50eeb939b55158031155bf3`.
* C glue: `c23109c966d15ce526ec7f9521ca50e6058826c35d3c918ba1cce39098c81321`.
* App Lean: `c27833769ad166f125a383a693616cdc04ce63b6263e29a4ef77532afc9e3365`.

Recorded build receipts identify Lean 4.35.0 commit
`eb6cafb7290e8bd5f2937522d8d804f58f02bafc`, Emscripten 3.1.44,
libuv 1.48.0 and exact compiler flags, archives and Init receipts. This run checks
artifact/manifest agreement; it does not rebuild or independently reproduce the
compiler provenance. ABI 2 and retirement limits remain those of
[10](10-web-abi.md) and [14](14-web-reentry.md), including their historical/current
artifact distinctions and unresolved runtime gates.

## File sizes

Standard Node zlib 1.3.1-e00f703, gzip level 9; Brotli 1.1.0 quality 11.
Compression is per-file, in memory, with default generic Brotli mode. These are
reproducible encoded sizes, not measured network transfers; they need not equal
historical gzip CLI results from another compressor version.

| Shipping file | Raw bytes | gzip bytes | Brotli bytes |
|---|---:|---:|---:|
| Wasm | 1,316,722 | 220,181 | 156,301 |
| Loader | 69,231 | 19,260 | 17,015 |
| host.js | 5,906 | 2,501 | 2,172 |
| index.html | 885 | 457 | 325 |
| host.css | 369 | 251 | 184 |
| Total | 1,393,113 | 242,650 | 175,997 |

Other step1 files (Lean/generated C, symbol map, flags, source diff and receipts)
are individually measured but excluded from shipping totals. Other variants,
including all fault/reentry/capviolation/big-count fixtures, are excluded entirely.

## Startup and dispatch

Linux x64, kernel 6.8.0-147-generic; Intel Xeon E-2388G; 12 visible CPUs;
Node v22.23.4, V8 12.4.254.21-node.57, no Node flags. One runtime child at a time,
20 fresh processes; OS disk caches were **not** cleared. Other project/proof
work could run concurrently: load average at completion was 3.11 / 2.79 / 2.62.
These noisy observations have no isolation or comparative speed claim.

| Phase | n | p50 ms | p95 ms |
|---|---:|---:|---:|
| File reads | 20 | 1.207 | 1.442 |
| VM creation + loader evaluation | 20 | 4.838 | 5.861 |
| Emscripten factory / Wasm compile + instantiate | 20 | 14.501 | 23.742 |
| `_lp_init` / Lean initialization | 20 | 64.008 | 96.822 |
| First render through existing ABI client | 20 | 0.830 | 1.087 |
| Complete child process wall (includes benchmark) | 20 | 286.075 | 337.078 |

Node startup/imports are included only in complete process wall; they are not
isolated. Factory compilation and instantiation are not separately instrumented.
p99 is deliberately omitted for 20 startup samples.

Each child validates an untimed trace first, then 2,000 eight-operation traces:
16,000 measured operations, 10,000 successful and 6,000 rejected. The fixed trace
includes increment/decrement, saturation at zero, bad-version and unknown-op
rejections, and rejected increment due to cap 4. State stays between zero and
two, returns to zero every trace and is checked at the end. All 320,000 measured
replies were decoded and checked. No uncertain result was retried.

| Warm interval (320,000 samples pooled) | p50 µs | p95 µs | p99 µs |
|---|---:|---:|---:|
| Preallocated request copy + export + reply copy | 1.287 | 2.130 | 4.440 |
| Dispatch export only | 0.774 | 1.266 | 2.019 |
| Host input/output copy portions | 0.493 | 0.894 | 2.435 |

The export includes C glue, Wasm/Lean runtime, allocation, decoding, transition,
view generation, encoding and internal copies. It is not pure Lean transition
cost. Warm copy timing excludes request allocation and reply decoding/assertions;
first render includes them. Timer instrumentation is material at this scale:
one child's adjacent `performance.now` p50 was 0.040 µs, p99 0.081 µs (10,000
samples); all children retain their overhead distributions. No subtraction was
applied. Outliers reach milliseconds; pooled operations are correlated, include
warm-up, and are not independent replicates. No confidence interval is claimed.

Validated loop throughput (including decoder/checks and measurement overhead)
had a median **177,546 operations/s** across 20 processes; median loop wall was
87.999 ms per 16,000 operations. It must not be read as renderer throughput or
inverted from the dispatch median.

## Memory and remaining gates

Each child's Wasm memory buffer remained **16,777,216 bytes** before init, before
warm work, after 16,000 operations and after disposal. Full per-process RSS
snapshots are in the summary. In the first child RSS was 57,638,912 bytes before
init, 67,526,656 before warm work, 76,963,840 afterward and 76,963,840 after dispose.
The measurement host also retains timing arrays and decoder allocations. RSS is
not Lean live heap size; unchanged Wasm capacity is not proof of absence of
leaks. Dispose releases app state while the Wasm instance and allocator remain.
No forced GC, peak sampling, memory pressure, growth or OOM experiment ran.

No coherent native comparison artifact was measured; no native build was made.
Browser startup/network, frame/DOM/IME costs, larger states, Unicode, reactive
runtime workloads, supported platforms, refinement and framework comparisons
remain unmeasured. This counter baseline does not pass W3–W6 or turn a model
proof into a runtime conformance proof.

## Separate appendix — multiple existing counter instances

This later experiment leaves the baseline harness and evidence above unchanged.
It is an executable prerequisite investigation for future compiled reload, **not
session/HMR implementation**. Run separately:

```sh
node experiments/performance-baseline/multi-instance.mjs
```

[Multi-instance harness](../../experiments/performance-baseline/multi-instance.mjs)
and [full separate evidence](../../experiments/performance-baseline/multi-instance-evidence/summary.json)
record five sequential fresh Node processes, each exercising multiple live
instances in one process. `run-0.json` through `run-4.json` retain raw checks and
timings; `alias-negative-control.json` retains the expected failing assertion.
The source/artifact hashes are checked before instantiation and again afterward,
and all current step1 and fault-step1 manifest entries agree. Canonical app/host
source hashes agree too. Exact source, ABI-client, loader, Wasm, manifest and
harness hashes plus toolchain receipts and Node versions are retained. The
fault fixture is test-only and remains excluded from shipping sizes.

In each process the **same evaluated step1 loader in the same VM context** has
its module factory invoked three times. The three returned modules have distinct
WebAssembly memory buffers; every instance initializes independently. Inputs and
expected counts are frozen in the harness before measurement. The interleaved
schedule checks A + → 1, B render → 0, B + → 1, B + → 2, A render → 1,
A − → 0, B render → 2, A − → 0. Replies check ABI, status, exact count,
view count and minimal representation.

A bounded legal write to A's advertised request buffer leaves B's entire input
and output buffers byte-identical and B's rendered count at 2. Disposing A
leaves B ready and able to increment to 3; reinitializing A gives zero while B
still renders 3 and the third instance C still renders zero. No arbitrary
memory corruption is used. The discriminator deliberately aliases client A for
B in a separate negative-control process: it fails at B's expected initial
zero after A's increment, rather than merely relying on pointer identity.

A fault-step1 instance uses its **different loader in a separate VM context**,
while the healthy step1 instances retain their shared original factory/context.
After two successful fault-instance increments, its real test export arms a
trap after Lean returns the next candidate and before commit. A RuntimeError
escapes, the fault instance reports retired, and dispatch/init/dispose each
return −6. B's input/output bytes remain unchanged through the fault; B remains
ready and increments from 3 to 4, while C independently increments from 0 to 1.
A fresh step1 instance created after retirement through the original factory
starts at zero; B remains 4. All healthy instances dispose successfully. The
fault instance is abandoned with unknown heap ownership as required by ABI 2;
there is no recovery claim. No uncertain operation is retried.

### Simultaneously live memory and initialization observations

The following snapshots occur after creating and initializing each of the first
three step1 instances, before any fault fixture is loaded. Factory and `_lp_init`
intervals are measured separately for the newly added instance. RSS is for the
**whole process** and is not an individual-instance allocation estimate.

| Live step1 instances | New factory median ms (range) | New init median ms (range) | Process RSS median bytes (range) |
|---|---:|---:|---:|
| 1 | 23.254 (18.704–30.421) | 73.240 (66.779–117.294) | 70,524,928 (69,971,968–71,155,712) |
| 2 | 13.139 (8.882–19.394) | 8.081 (5.129–8.662) | 75,608,064 (75,214,848–76,267,520) |
| 3 | 13.967 (11.805–17.633) | 6.654 (3.315–9.972) | 76,685,312 (75,997,184–77,180,928) |

Each of the distinct Wasm buffers is 16,777,216 bytes at each snapshot: aggregate
buffer capacity for 1/2/3 instances is 16/32/48 MiB. Buffer capacity is not RSS,
resident physical memory or Lean live heap. Baseline process RSS before loading
ranged from 51,232,768 to 52,580,352 bytes. Raw records also retain RSS immediately
before/after every initializer, loader setup time and final process RSS.
The later fault checks temporarily add the fixture and a fresh instance; those
later RSS values are not the three-instance table above.

There are only five process repetitions, so no tail percentile or performance
pass is claimed. Node/kernel/CPU match the baseline environment; contemporaneous
load average was 6.04 / 4.85 / 3.62, with concurrent project work possible.
Later factory/initializer timings may benefit from same-process engine/code
warm-up; this does not establish its cause, browser compiled-module reuse, or a
portable initialization speedup. No linear per-instance cost is inferred.

The third identical counter is only a runtime proxy for a possible switch peak;
it is not a real coordinator/app-module arrangement or a framework memory
forecast. This covers the particular counter artifacts, factory behavior and C
glue in Node/V8. It does not establish general callback/import/state isolation,
browser/CSP behavior, admission generations, migration, publication atomicity,
old-owner disposal, rollback, or a trapped candidate being safe for HMR.
