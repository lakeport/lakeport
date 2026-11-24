# Current split-Wasm execution gap and joint-instantiation experiment

> **24 November follow-up:** [Verified eager split startup](verified-eager-split-startup-acceptance.md) now passes a fresh source-bound CLI build, emitted-page Chromium execution and old/new frontend compatibility. The record below retains its historical source and artifact identities. Progressive loading remains open.

This checkpoint follows `34579d2a`. Production split execution is **NOT
ACCEPTED**. The passing [current Web acceptance](current-web-cli-sdk-acceptance.md)
still establishes monolithic compiled-Lean browser execution and split artifact
integrity separately. No runtime, CLI, SDK or historical receipt was changed by
this experiment.

## Actual emitted-page browser observation

The source-bound SSG output at
`/home/ubuntu/.cache/lakeport/tasks/current-web-consumers-20261123/workspace-v2/dist-ssg-v2/web`
was served unchanged on a bounded loopback HTTP server to Chrome for Testing
159.0.8154.6. A fresh browser context opened `/motion/`, then clicked the real
“Shuffle FLIP” button. The rendered transition counter changed to one.

The request log contains `/wasm/app_lp2.wasm` and contains no request for
`hydration-manifest.json`, `core.wasm` or `chunk-deferred.wasm`. In a second fresh
context, returning HTTP 404 for only `app_lp2.wasm` prevented startup and displayed
the application's startup error, while the split files remained available. Thus
the emitted page does not use its split modules. This agrees with the inspected
`boot.mjs` path, which derives the binary URL from `cfg.wasm` and installs the
ordinary streaming hook.

The first probe mistakenly read `LakeportSession.started` instead of the actual
`LakeportSession.session.started`. Its `started: false` field is not readiness
evidence. Successful real button dispatch, changed rendered text, network
observations and the missing-monolithic control are the evidence used here. The
raw record is preserved unchanged. A corrected second probe was resource-halted
before completion; it is not a passing browser run.

## Bounded joint-instantiation experiment

The durable [actual-Wasm test](../../packages/lakeport-cli/tests/split_wasm_joint_actual.test.mjs)
uses the emitted Emscripten factory and production `RuntimeClient` and
`LakeportSession`. An experimental `instantiateWasm` hook instantiates the primary
module with throwing placeholder imports, instantiates the secondary with the
primary exports, then returns the primary instance to the factory. It eagerly
loads both modules before initialization. It is not a production loader or a
progressive-loading implementation.

The experimental joint instance exactly matches the monolithic reference's
decoded messages and canonical nodes across initialization, `/motion`, `/router`,
`/`, and `/motion` again. Node counts are 267, 172, 131, 267 and 172. All five
transitions are installed and no placeholder is invoked. Omitting the secondary
causes one actual placeholder call and `initFailed` during initialization. The
17-function deferred selection therefore cannot simply be delayed until later
route interaction in this emitted application.

The repository test passed **1/1, zero skips**, under a 3072 MiB owned-process
watchdog (164.7 MiB observed peak). The earlier standalone differential also
passed (125.7 MiB). This proves only the listed concrete transcript under eager
joint instantiation. It does not prove arbitrary-event equivalence, shared-state
safety under partial loading, input settlement, cancellation, digest admission,
HMR generation isolation, or scheduler fairness. It makes no startup-performance
claim.

## Artifact bindings and retained records

The current SSG inputs retain their original identities:

| Artifact | SHA-256 |
| --- | --- |
| Monolithic Wasm | `a67972b321b0a4b792f3b4f5c5931b3425cbe0bcf515af5521acf6e0a14d3082` |
| Core Wasm | `9c8385913e7d2982f8334e0487f9ce1d1e5fcaaa3b3621afca56f148bac21f02` |
| Deferred Wasm | `8155a751f5edb48a2899fdc731d53e8e8810b64b202167def3af541cb225698b` |

Records are under
`/home/ubuntu/.cache/lakeport/tasks/current-web-consumers-20261123/`:

| Record | SHA-256 |
| --- | --- |
| `split-browser-probe-v1/observation.json` | `9b98b8d5627dbbbe6c594090304a3222fa382106df7ff7a7377ffeb542dc680f` |
| `split-browser-probe-v1/command-receipt.json` | `4d4211d0c910b3cd2ae65ca4454ff6f1bd9f45d92836d989f5dd0bc3e7ac7888` |
| `split-browser-probe-v1/joint-differential.json` | `f79b5b15d2c4734b35ae35b958974542e94c5b2297367165d0576a3c57677b27` |
| `split-browser-probe-v1/repository-joint-test-v2.command-receipt.json` | `693b98f740565aef44438d878c49415f7bfa4d878883f573ee6d7541f6ff2aa0` |
| `split-browser-probe-v2/command-receipt.json` (halted) | `261325c63a6deff0eeb8ac642ef7cc9fcc7aeb98c33542cdf5bf676be8e48e1a` |

The successful browser command exited zero in 11.781 seconds with 1704.9 MiB
observed peak RSS. The corrected probe stopped after 2.516 seconds when its
additional 100 MiB output/profile reservation became unavailable above the
10 GiB disk floor. Its owned profile was removed only after confirming no mapped
or open files; cleanup has a separate receipt. OOM remained 11. No compile locks,
remote hosts, devices, `/dev/shm`, deployment or publication were used.

Two completed-build duplicate retirements also retain restoration journals:
`completed-workspace-sdk-duplicates-v18` (224 files; 205,135,872 allocated bytes;
journal SHA-256 `23eec5d15b334401ccfdfd82d2b54e490c24c879284e7b92c3b84911c80a1673`)
and `completed-codegen-duplicates-v19` (three files; 41,041,920 allocated bytes;
journal SHA-256 `1f0873cbbd2cc124e94557dbd36559af55c6cf8402506e5627eedab4b6d11dd0`).
They are under the existing `initializer-reference-preflight-20261123` task.
Restore the generated compiler files before repeating a warm workspace build.
Sources, distinct app modules, raw receipts and passing app outputs remain intact.

## Remaining work

The [progressive hydration authority](page-load-progressive-hydration.md) requires
an honest eager dependency closure, checked activation and actual runtime
conformance before enabling partitioned hydration. The next split work must
address the initialization dependency demonstrated here, bind the typed manifest
and final bytes, integrate shared memory/table loading and settle failures before
advertising executable split support. Eagerly loading both modules is useful
experimental evidence but does not satisfy progressive loading. Required split
requests must not silently report successful split execution through the
monolithic path. Native consumer reacceptance and main integration remain separate
tasks; this optional optimization checkpoint is not a whole-framework release
certificate.

## Follow-up candidate

The [hash-pinned eager-loader candidate](split-wasm-verified-loader-candidate.md)
adds bounded artifact admission, full mapped-table replacement checks and terminal
failure controls. It passes 40 controlled cases and an actual Windows/Node
compiled-Lean five-route differential, including missing/corrupt-secondary controls.
It remains test-only and eager; production page loading and progressive scheduler
admission are still open. The original observations and hashes above are unchanged.
