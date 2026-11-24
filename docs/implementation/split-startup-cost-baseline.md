# Split startup cost — retained pre-compression-repair baseline

The executed verified-eager split path has a measured cost on the current
workspace app. This baseline preserves 400 successful navigations: 100 per
mode/cache cohort, with the reference/split order alternated by pair. Each fresh
HTTP-cache BrowserContext is immediately followed by a warm navigation in the
same context. One Chromium 159 process and the OS remain warm/shared. Gzip is
served where the emitted `.gz` file exists. This is not cold-process, cold-OS,
Internet/mobile-network, all-app or universal performance admission.

| Mode/cache | Ready-frame p50 / p95 ms | Ready input-frame p50 / p95 ms | Complete response transfer p50 bytes |
| --- | --- | --- | --- |
| reference:cold-context | 468.4 / 699.305 | 27.4 / 48.215 | 887589 |
| reference:warm-context | 193.2 / 278.75 | 26.2 / 35.615 | 16979 |
| split:cold-context | 526.3 / 719.91 | 28.1 / 43.885 | 1028186 |
| split:warm-context | 227.9 / 347.945 | 25.8 / 33.62 | 17144 |

Readiness requires the actual live started Lean session and renderer, the root's
matching instance ID, and hidden status. Double-rAF is a presentation upper-bound
proxy, not a pixel capture or physical display timestamp. SSG's initially hidden
status alone is explicitly insufficient. All 400 initial canonical trees match.
The post-ready input is an actual CDP mouse click on a centered, hit-tested
Shuffle FLIP button after fonts settle, followed by the real Lean transition and
a double-frame proxy. It does not measure typing/clicks during pending download.
Transfer totals are complete same-origin PerformanceResourceTiming responses up
to the ready-frame timestamp, including browser-estimated HTTP overhead; they do
not include unfinished bodies or constitute physical wire byte counts.

The paired split-minus-reference ready-frame median is +52.2 ms for fresh
contexts (70/100 slower pairs) and +34.15 ms for warm contexts (81 slower,
18 faster, one tie). These are descriptive observations with no independence,
statistical causality, confidence-interval or cross-host guarantee. Both eager
partitions still initialize together; the result justifies no default progressive
activation or speedup claim.

## Actionable artifact-generation finding

The split factory alias is 154,678 raw bytes and has no `.gz`/`.br` in the accepted
split fixture, while the same ordinary factory has a 38,868-byte gzip variant.
`Build.WebBuild` currently emits/copies immutable split aliases before the later
critical-asset compression phase. `WasmSplit` can copy only variants already
present. This ordering bug accounts for most of the measured 140,597-byte fresh
context transfer increase. The unchanged baseline is retained for comparison;
a corrected producer must receive its own compiled CLI/build receipt, physical
compressed-byte checks and browser/measurement replay. No post-fix numbers are
implied by this baseline. New eager execution remains explicit opt-in.

## Provenance and replay

The reference was freshly emitted using observed CLI `856b937a` and the current
221-module SDK with `--no-split --ssg`. Its pre-split original Wasm exactly matches
the accepted split app's original Wasm. Runtime module bytes match between both
outputs. The split fixture retains the acceptance identities from
[verified startup](verified-eager-split-startup-acceptance.md).

The reusable harness is
[run-split-startup-browser.mjs](../../tools/benchmarks/run-split-startup-browser.mjs),
with [guarded entry point](../../tools/benchmarks/run-split-startup-cost.py).
It retains raw JSONL, resource entries, long-task intervals, canonical tree digest,
source/tool/fixture pins and both R-7/nearest-rank percentiles. Raw samples must
have all 400 unique `(pair, mode, cache)` keys, a single canonical-tree digest,
actual successful input replies, and zero page/unhandled errors. No arbitrary
speed threshold is used. The guarded wrapper enforces 10 GiB free disk, 16 GiB
host/raw-cgroup memory and 3072 MiB owned-process RSS; the browser profile is
removed after close. Its one-pair smoke run passes separately.

Initial pilot failures are excluded: a fixed-header occlusion misdirected the
first CDP click to the menu, and hidden SSG markup falsely appeared ready before
a live session. Corrected hit-testing and live-session admission precede the
accepted pilot and 100-pair run. No production app/runtime changed to obtain a
passing benchmark. The plot is an empirical CDF with a log2 time axis.

Raw records live under
`/home/ubuntu/.cache/lakeport/tasks/split-startup-cost-20261124`.

| Record | SHA-256 |
| --- | --- |
| `reference-v1/build.json` | `a0878c61ffd0bfbb25e1c93ecafb9418d350fbc1faa1a970029aa2693fbba452` |
| `reference-v1/complete.json` | `0148292a0ffa32f3591918f4988a3d3657f782189c02fd7c4b318bf5197e7913` |
| `samples-100-v1/wrapper-admission.json` | `61f569dab145528981d77ae9a4516f60d2e7d8fa3b6a67f19b76ddc5b28206ca` |
| `samples-100-v1/wrapper-result.json` | `ed08bc5d5460fb80536aca6b25cc09dec7ef283ef201dae7a214dc6d94c3d650` |
| `samples-100-v1/measurements/admission.json` | `6e1318f5fde902f57fab6e08074e846fe105e251d9b5ce6b9041049f4bbc376d` |
| `samples-100-v1/measurements/samples.jsonl` | `074e217b790c772d3ba14f81092d479bb4b7a0e00a42cb32090bcc130b0b9474` |
| `samples-100-v1/measurements/validated-summary.json` | `fb05f89b71b26fee8f9dcb4863acb02297a936b5c4eb6e1ce334aa6f9bc615e7` |
| `samples-100-v1/measurements/startup-comparison.png` | `4ddee66be28dbd02f71d3eb0529de2dd299eb3fd5a1cba772777fd5f04c47d2a` |
| `wrapper-smoke-v1/complete.json` | `20c4254873f8de17639367074c174d5ca058b0b648c85a7dec625d8374c9ec1b` |

Accepted measurement wall time 228.948 s; peak owned RSS 1729.4 MiB. OOM maximum stayed 11. No `/dev/shm`, paid CI rerun, tool provisioning, remote or host-resource changes were used. Progressive closure/activation proofs, independent module ownership and final multi-app/device/network performance remain open.

## Corrected producer follow-up

The [compiled compression-order repair and repeated measurement](split-factory-compression-and-startup-cost.md) closes the missing factory-variant finding. The original 400-sample baseline above remains unchanged.
