# Verified eager split startup — local acceptance

Explicit `build web --split` (or project `split = true`) now emits a page that
executes its real compiled-Lean primary and secondary Wasm modules. The production
loader verifies the page-pinned manifest, factory JavaScript and every declared
Wasm/map artifact, patches the shared table, then allows initialization. Both
partitions are required before initialization. The shared contract explicitly
says `mode: verified-eager`, `initializationChunks: [core, deferred]` and
`progressive: false`. No progressive loading or startup-speed gain is claimed.

This follows the [execution-gap probe](current-split-runtime-execution-gap.md)
and [research candidate](split-wasm-verified-loader-candidate.md). Their original
receipts remain historical; the results below use the final CLI/runtime inputs
at `9a1a4a68d1ae794bc9247d1c9d6de64630174ab4`.

## Result and compatibility

- Fresh current-221 SDK workspace build: required split plus four-route SSG PASS.
  Three interactive pages carry the exact pinned descriptor; `/static` contains
  no execution script. Factory/core/secondary/map filenames contain their full
  SHA-256, and the pinned manifest matches its alias. Generated stale split files
  are removed; the link step owns and recreates the Wasm output namespace.
- Actual Node compiled-Lean tests: 2/2 PASS, zero skips. Production `mount()`
  matches the monolithic reference across five canonical states (267, 172, 131,
  267, 172 nodes) and four typed route replies. Missing/corrupt secondary,
  factory and manifest fail terminally without requesting monolithic Wasm.
  Node uses a trusted host factory-import capability; native Blob import is
  separately exercised in Chromium.
- Chromium 159.0.8154.6: 11/11 PASS, zero skips. The unchanged emitted page's
  inline startup and shipped runtime auto-mount using pinned manifest/factory/
  core/secondary/map requests, with no `app_lp2.js` or `app_lp2.wasm` request.
  Five-state differential, missing/corrupt assets, Blob-import CSP refusal,
  ordinary streaming/buffered MIME behavior, service worker and cancellation
  checks pass. Required fixture flags prevent a missing emitted-page skip.
- Focused controlled/HTTP/actual-Wasm startup suite: 82 PASS, zero failures,
  two explicitly skipped optional Emscripten-probe cases. Those two probe
  cases are not counted as executed acceptance.
- Old CLI `eefe5409` with new frontend assets but only the old ten-file runtime
  inventory: actual Lean counter 0 → 1 → 2 PASS. The loader import is dynamic
  only when the descriptor exists, preserving this ordinary startup graph.
- New CLI with legacy frontend resources from `2e37827d`: ordinary no-split
  build and actual counter 0 → 1 → 2 PASS, canonical trees identical to the
  preceding case. Required split is refused before compilation, preserving the
  previous output byte-for-byte. New runtime files remain optional for legacy
  SDK staging; newly packaged SDK directories include them without changing
  the managed runtime bundle's mandatory-file contract.
- Automatic build without an explicit split request retains ordinary startup;
  descriptor absent and actual compiled-Lean counter 0 → 1 → 2 PASS. Automatic
  artifact splitting alone does not advertise verified executable activation.

## Lean, physical admission and observed CLI

`WasmSplit`, `Build.Common`, `Setup` and `Build.WebBuild` compile with pinned
Lean 4.35.0, `-j1 -DwarningAsError=true`. The original required-split theorem
signatures remain intact. The new universal bad-digest rejection theorem uses
only the standard Lean axioms. `SplitStartupRuntime.lean` executes the actual
producer contract decoder and physical final-byte guard: 7/7 valid/tampered
core/factory/secondary/map/pinned-manifest/alias cases PASS. This interpreter/FFI
component test is not a full-CLI malicious bundle-hook test or a proof of JS/OS.
The final guard runs after bundle hooks before success/receipt emission.

Observed CLI SHA-256: `856b937a8cf9dca3384eab384be119d821a6fd21334db415faaa37d7e39d116d`;
size 90630008 bytes. Source capture is exactly `9a1a4a68`;
input closure `635b28bf5087320e170e9471bf5ca1f934546e1bb8f16bfb455b7f151cb8ee47`.
Strict validation passes with exact-commit source and exact-match runtime assets
at that source. Later documentation-only commits may use exact-input-closure
reuse; they do not relabel the original captured source revision.

Final capture V3 is a 47.686-second **warm observed resume**, peak RSS 1430.3 MiB.
It uses V2's retained build directory after hash-verifying unchanged artifacts
and recompiling changed C objects through the actual build recipe. It is not a
cold build benchmark. V2 completed Lean compilation but halted near linking
under the remaining-growth disk projection; its last exact guard sample was
not persisted. The post-stop projection and partial-link retirement are recorded
separately. V3 preserves durable resource samples and uses a justified smaller
remaining-growth reservation with the same 10 GiB disk/16 GiB memory floors and
3072 MiB child RSS cap. No VM/global-cache/resource-policy bypass occurred.

Initial component attempts exposed reserved Lean names, a helper argument-order
error and a proof reduction issue; final strict compilation supersedes those
failed attempts. The first browser attempt caught a Blob `import.meta.url`
resource-resolution error, repaired using Emscripten's supported `locateFile`.
A long Chromium profile path failed before tests; final profiles use a short
owned disk path. Compatibility V1 stopped before process launch because its old
backup lacked execute permission; V2 executes an unchanged-hash private copy.
None of these failures is counted as a passing gate.

## Artifact inventory

Task records are under
`/home/ubuntu/.cache/lakeport/tasks/verified-split-startup-20261124`;
final browser/Node records are under `../vss27`. All raw command results and
source/tool pins are retained. The current provider is `cli-capture-v2/build`;
`cli-capture-v3` contains its observed capture, not a second copied build tree.

| Record (relative to the stated root) | SHA-256 |
| --- | --- |
| `verified-split-startup-20261124/cli-capture-v3/cli-build-receipt-v2.json` | `dc039059192354f6c7fca0e33682565b479ca9e8358a295d36d5fd77086fcbc8` |
| `verified-split-startup-20261124/cli-capture-v2/build/build-objects-receipt.json` | `1fe9ff84235f17368211b0fd9de45bf8f729f6f78d04a14b6260d33296101ade` |
| `verified-split-startup-20261124/frontend-compile-v8/complete.json` | `afc61425cf1d2223802278ca410769a9bd1b45fdd024339e4085bceb7eb3acbb` |
| `verified-split-startup-20261124/descriptor-io-v1/complete.json` | `ed0bf96d99157fc5c7e58aa653862b103f27c23d197876d9de5fb63db2646d40` |
| `verified-split-startup-20261124/consumer-v2/complete.json` | `c6b150e5fb0e7fcd0e5aa17ed2762016a070bb32ce7045311d1cd9d436f8f62e` |
| `verified-split-startup-20261124/compatibility-v2/complete.json` | `4e87778febd9673d3893da26c8a68bc3c362f02f178043ce76bd675970d41c3b` |
| `verified-split-startup-20261124/automatic-v1/complete.json` | `3cb88b03a83432b22ba27e425dc844bfaa93449b016ed6647f647be1956bcb50` |
| `verified-split-startup-20261124/units-v4/result.json` | `4c8138d1370dc420ed58a5d9c799b2d411c56b57b29942c71cfc985174aa64ed` |
| `vss27/node-actual.json` | `30b0c8c3204207a6b9d9bd9f4606a83f5e1728b953852563a75e808b56516f84` |
| `vss27/chrome-actual.json` | `40df5dbe6ca4b7380812ed3a33f5329c090acebc113aa823d204a3f3b1b643dc` |
| `task-cache-cleanup-20261124/private-compiler-completion-v2.json` | `8fb391cfd21afe13a81119911931482a8dafe0924727d988169366a15aacf23e` |

| Emitted artifact | SHA-256 |
| --- | --- |
| Manifest | `7801a77af3bca7c779f4dc634f6688f769651d01cdf8bc023331e87a367b657b` |
| Factory | `18c8a0210bf61073bb2873301edab20360a4edf1ac8225f26723f77c9654e84d` |
| Primary | `9c8385913e7d2982f8334e0487f9ce1d1e5fcaaa3b3621afca56f148bac21f02` |
| Secondary | `8155a751f5edb48a2899fdc731d53e8e8810b64b202167def3af541cb225698b` |
| Placeholder map | `7e5644283fa027d19138351e29672a07192f38c7b47e4d53124dd5ee11a99e68` |

## Trust boundary, cleanup and remaining gates

SHA-256 pins bind bytes to the trusted emitted page; they do not authenticate a
publisher or defend against a malicious writer of the page and its pin. JS,
WebCrypto, browser/OS, compiled factory and Lean/C/Emscripten/Binaryen toolchains
remain trusted. Shared table/reference behavior is checked for the concrete
transcript, not universally proved for arbitrary programs or events. The default
browser path requires same-origin HTTP(S), WebCrypto, Blob module import and a
CSP allowing that import plus Wasm compilation. Unsupported policy fails visibly.
All installed partitions remain eager, with no silent JS or remote semantics.

The starter regression was repaired for the current Model/AppLaws template and
real increment button; actual init/overwrite/proof-rejection/build/Wasm 0 → 1
passed with intermediate CLI `57723fed` and real Tailwind 4.3.5. That is a separate
binary identity, not a final-CLI starter replay. Successful starter tests now
journal and retire only their private compiler intermediates after preserving
source, generated C, final Wasm and receipts; failures remain inspectable.

Cleanup retired 9,099 obsolete private compiler files (8,060,538,880 allocated
bytes) with a SHA-256/inode retirement journal. Sources, generated C, final app
binaries, logs and historical receipts remain. One live/shared referenced root
was excluded. Current CLI build, SDK and active toolchain remain available;
historical warm compilation of retired intermediates requires regeneration.

Open: checked progressive dependency/activation plans, scheduler/root integration,
universal split semantic preservation, pending-input/epoch/HMR split conformance,
Firefox/WebKit and other-host reacceptance of this new production loader, final
statistical startup/byte measurements, current Apple repaired-SDK acceptance and
release delivery. Local success is not a green hosted CI result. GitHub's most
recent jobs were refused before startup by its payment/spending-limit gate; no
rerun, billing change or paid provisioning is part of this acceptance.

## Firefox follow-up

The [Firefox acceptance](firefox-verified-split-startup-acceptance.md) subsequently passes eight real Gecko checks, including emitted-page auto-start, five-state equivalence, six failure cases and actual stalled-secondary cancellation. It closes the bounded Firefox gate listed above; progressive loading and WebKit remain open.
