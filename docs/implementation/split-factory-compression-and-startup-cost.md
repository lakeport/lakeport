# Split factory compression repair and measured startup cost

The new startup measurement caught a real packaging regression: immutable split
factory aliases were frozen before critical assets were compressed, omitting
`.gz`/`.br` aliases and reporting pre-compression size estimates. `Build.WebBuild`
now compresses those assets before `WasmSplit` freezes their aliases and records
sizes. Factory/core/secondary raw bytes and runtime modules remain identical to
the accepted split execution. The manifest pin changes because its compressed
size fields become exact. Both partitions remain eager and explicit opt-in.

## Executed acceptance

- Strict Lean 4.35 `-j1 -DwarningAsError=true` compilation of the actual changed
  `Build.WebBuild` PASS. Its generated C is byte-identical to the subsequent
  coherent CLI build (`5d91234a177950d60aac377630e0830fe7e42fdba5d5e58d565c684dc8c8eb76`).
- Fresh observed CLI: `cdb7833dc8cfe20f474ba496b0927012cbff01aeb1071043dba203f972018975`,
  90625912 bytes, source `a92ee827ec7e1cac35fb126964ae80f27f2da7ff`.
  Capture: 114.546 seconds, peak RSS 1920.6 MiB, warm cache. Its retained build
  is a regular private copy; the old provider was not mutated. Strict receipt
  validation passes exact-commit source and exact-match runtime assets. Subsequent
  docs-only commits may reuse its exact input closure without relabeling capture.
- Fresh four-route split SSG and physical encoded-asset check PASS. Factory and
  both Wasm partitions' gzip/Brotli files decode to their exact pinned raw bytes;
  actual sizes equal manifest fields. The new gate rejects the retained old
  fixture specifically for the missing factory gzip alias (before control).
- Actual Node split differential 2/2, Chromium startup 11/11 and Firefox 8/8 PASS,
  zero skips, against the corrected emitted fixture. This includes unchanged
  emitted-page startup, tamper/CSP failures, and Firefox stalled-secondary
  cancellation. The physical compressed variants have their separate gate;
  the benchmark below serves gzip, while browser failure controls also exercise
  identity-encoded assets.

## Corrected 100-pair comparison

![Empirical startup CDF](assets/split-startup-cost.png)

| Mode/cache | Ready-frame p50 / p95 ms | Post-ready input-frame p50 / p95 ms | Completed response transfer p50 bytes |
| --- | --- | --- | --- |
| reference:cold-context | 392.45 / 551.64 | 28.5 / 37.805 | 887589 |
| reference:warm-context | 161.35 / 221.215 | 25.6 / 32.11 | 16979 |
| split:cold-context | 421.9 / 591.82 | 26.3 / 34.95 | 912376 |
| split:warm-context | 192.6 / 243.445 | 26.2 / 33.01 | 17144 |

Each cohort has 100 raw samples; there are 400 successful navigations and one
initial canonical-tree digest. Reference/split order alternates by pair. A new
HTTP-cache BrowserContext is followed by a second warm navigation in that context;
one browser process, the OS and its compiled-code caches remain warm/shared.
Loopback HTTP serves gzip only where the producer actually emits a gzip variant.
The reference is the retained fresh `856b937a` no-split SSG build; its original
Lean Wasm and runtime bytes match the corrected build exactly. This exact-artifact
reuse is not relabeled as a new reference CLI build.

Readiness requires the real live started Lean session, matching root instance and
attached renderer. Hidden pre-rendered SSG UI alone cannot pass. A double-rAF
observation is a presentation upper-bound proxy, not a physical-display timestamp.
The post-ready input is a hit-tested CDP mouse click after fonts settle, followed
by the actual Lean shuffle transition. This is not pending-download input latency.
Transfer totals cover completed same-origin browser ResourceTiming responses by
the ready-frame timestamp; they are not total physical wire traffic, and omit
unfinished responses. Long-task intervals and exact resource entries are retained.
The default headless viewport is not separately pinned as a support target.

Paired split-minus-reference ready-frame medians are +52.55 ms for fresh contexts
(72/100 slower pairs) and +20.55 ms warm (79 slower, 20 faster, one tie). A median
of paired differences differs from the difference between two cohort medians.
These are descriptive results, not causal, independent-trial, confidence-interval
or cross-host performance claims. Host load changed between the two full runs,
so their absolute latency reduction cannot be attributed solely to the repair.

The factory's encoded response shrinks deterministically from 154,678 raw bytes
to 38,868 gzip bytes: **115,810 fewer body bytes**. In this setup, the corrected
split path still transfers 24,787 more completed-response bytes than its reference
at the fresh-context median and remains slower. The [unmodified baseline](split-startup-cost-baseline.md)
retains the larger byte count and all earlier timings. No dataset was overwritten.
The result justifies no automatic activation or progressive speedup claim.

## Interpretation and next gate

The current app requires its full initialization closure, including all 17 deferred
functions. Loading both modules eagerly cannot produce the desired independent
progressive startup. Registering viewport roots around that closure would relabel
ordinary eager work without reducing executable readiness dependencies. The next
progressive implementation needs independently owned typed boundaries, a linked
artifact-bound dependency/activation validator, shared-state/epoch semantics and
proof/refinement plus actual early-input/viewport conformance. Unknown dependencies
must stay eager. The existing scheduler scaffolding remains unwired; this repair
and benchmark do not imply it is proved or accepted.

## Retained provenance and operational limits

Records are under `/home/ubuntu/.cache/lakeport/tasks/split-startup-cost-20261124`;
Chromium/Node conformance records are separately under `../vss28`. The immutable
factory raw SHA remains `18c8a0210bf61073bb2873301edab20360a4edf1ac8225f26723f77c9654e84d`;
corrected manifest SHA is `5336951640638cb08c79f767e9dd3dc72f439caab6f071431d97a0724ebb1ed0`.
The CLI receipt input closure is `f8756cfcc5f3f356418b3d73fe35820530c34695623af13b3808e35d001e2ced`.

| Record | SHA-256 |
| --- | --- |
| `compression-compile-v1/complete.json` | `03bd3465145da28410dbd7cd2cb8287cfcfc6d3e877014f4d4421187f3cffd5c` |
| `compression-before-control.json` | `70a85b0234c10b16f3f454c5b3a21011ec27e4e8c26a887ade50cbc89ad3d7b7` |
| `cli-capture-v1/cli-build-receipt-v2.json` | `cee3a7fa13571ae0981a1ae1d4024702f6c27256b98d1786e26ded6280f5c980` |
| `cli-capture-v1/build/build-objects-receipt.json` | `9b05035f83d795b9f2741abaad258cefad534a260dc2a54e9bf1388ed07b2f4d` |
| `corrected-consumer-v1/complete.json` | `4c3e6087fe0008fae3f77eeded1c21b806481b6019be7cad76a9480d21695f08` |
| `corrected-consumer-v1/encoded-asset-admission.json` | `9d8e2b04d3fcbbb5794ab582866c14d5bcd825bc354bb30d5d97c9efb1f09b15` |
| `corrected-100-v1/wrapper-result.json` | `f7af78c2700cf1bc81309a1de37ef11bd5c6c89cefd75f9ec89a8f30b9302b2a` |
| `corrected-100-v1/measurements/admission.json` | `71b3f1fb711cbf3f88c43039d5ef8e559320881da6f0ae4768927543526caf3e` |
| `corrected-100-v1/measurements/samples.jsonl` | `1706d5d622cc1f5048055e5923d4b574f9af9292840d7a1e960e860e4d922503` |
| `corrected-100-v1/measurements/validated-summary.json` | `5d875cc7d0cd51e8451bae919895fb1b15a61564c98e06c9b9b6c91706e96655` |
| `firefox-corrected-v1/result.json` | `1083081ea81321a7ab5cd7b861c8a325d1a5bad6056c3ad4d27405467c0d65eb` |
| `vss28/node-actual.json` | `1e58fc12b13d89d2c54271b1e5613b6c3657ee298637ef4c58dca5729c208377` |
| `vss28/chrome-actual.json` | `3145f4250e762968fb7eb3862343d08ffa1b6f7b1df30195e306a0f622450db6` |

Corrected measurement: 187.781 seconds, peak owned-process RSS
1754.0 MiB. Both full runs enforced a 3072 MiB watchdog and 10 GiB
disk/16 GiB host/raw-cgroup floors; OOM maximum stayed 11. Browser profiles were
removed after owned processes exited. No global cache reclaim, VM/resource
changes, `/dev/shm`, paid CI rerun or external dependency provisioning occurred.
This is bounded browser/runtime and I/O evidence, not a new Lean theorem or proof
of compiler/OS/compression-tool correctness. Full multi-app/network/device
performance, progressive proofs and final release delivery remain open.

## Superseded cache retirement

After the corrected CLI and consumers passed, the superseded
`verified-split-startup-20261124/cli-capture-v2/build` was archived with every
member's size/SHA-256 verified before retirement. Its 304,975,872 allocated bytes
are preserved in a 78,066,658-byte archive, reclaiming 226,902,016 net allocated
bytes. The original tiny retained manifest stays at its captured path. Restoration
from `cli-capture-v2/superseded-build-objects-v4.tar.gz` is required before replaying
historical warm compiler checks that used that provider.

The relocation/member inventory is
`cli-capture-v2/superseded-build-relocation-v4.json`; no accepted historical JSON
was rewritten. The new provider is
`split-startup-cost-20261124/cli-capture-v1/build`, and the old `856b937a` CLI is
preserved byte-for-byte at `cli-capture-v1/previous-cli/lakeport` within that task.
Current SDK, sources and the active toolchain remain untouched.
