# Managed Web SDK staged functional acceptance

The repaired Linux installer now has passing functional evidence for managed
runtime admission, activation/recovery, readiness checks and an isolated
`init -> check -> build web` using the installed SDK. The final Wasm also passes
actual application codec tests in Node. This is component acceptance across
recorded stages, not one green monolithic invocation, a release certificate or
fresh-machine internet toolchain provisioning.

## Bound inputs and executed stages

CLI `5fe47e2c2ad3bba8309f010b6e07ff402ed9c8a3ad23d552b364c4005ecbd86b`
(90,564,472 bytes) retains captured source
`8055523e4139cc394d54508898755911554a47aa`. The coherent observed build receipt
SHA-256 is `9391a4dc20e6231970596c884c180a79eca09ac4e1c6325ea8b4d7d5c3651f2e`;
its toolchain manifest SHA-256 is
`9687f5343f4ea17916dcb23b9686e4f57ee19d404a77317518fae1f6912f092b`.
Later test/doc commits pass exact input-closure reuse; the receipt is not relabeled.
The current SDK receipt/archive identities remain those in the
[Operations acceptance](renderer-operations-detach-core-acceptance.md).

All paths below are under `/home/ubuntu/.cache/lakeport/tasks`.

| Gate | Actual evidence |
| --- | --- |
| Strict Setup compilation and 33 kernel proof subjects | `initializer-production-io-20261123/setup-proof-wave-v3/axiom-policy.json`; standard three axioms only |
| Fourteen real-CLI recovery faults | `setup-coherent-cli-20261123/operational-v3/recovery/summary.json`; all cases pass |
| URL/dry-run and 22 negative bundle cases | Completed and asserted in `operational-v3/managed-runtime.json`; original prefix/config bytes retained |
| Productive current SDK packaging | 221 modules, 225 closure/lib artifacts, 1,732 manifest files; 2,696 Wasm v1 members across nine archives |
| Eight format attacks and three checksum-consistent member/module attacks | Completed before the later harness assertion in `operational-v3`; exact bijection refusal and prefix/config preservation verified |
| HTTP 302, explicit raw/v versions, legacy route, operator config and installed readiness | Completed in `installation-phase-v1/managed-runtime.json`; fresh-prefix route metadata retained |
| Lock-before-recovery, active/malformed/escaped journals, symmetric recovery, file/receipt tamper and ambient fallback | All Test 5 assertions completed before its printed PASS in that same recorded phase |
| Isolated init and check | Actual copied CLI and installed SDK; completed assertions before the interrupted web build in that phase |
| Resumed final web build | `isolated-build-resume-v1/command-result.json`, exit 0; retained guarded object caches reused |
| Actual application Wasm codec | `isolated-wasm-node-v1/result.json`, exit 0: four methods, depth 512, binary/BigInt, limits, two instances, growth and primitive adversaries |

The installation phase uses package SHA-256
`eed1c70524c0d1a2f2186dda44c2fd5c7f4248a44d56ad77c62fd4c773132a05`
(84,077,298 bytes), exactly the artifact exercised by the completed archive
attacks. The source/receipt identity and interrupted-attempt explanations are in
[the operational checkpoint](setup-current-cli-operational-checkpoint.md).
The installed Lean/EMSDK are real pre-existing pinned toolchains. Tailwind URL,
checksum and path persistence use a controlled local mock; the fresh project is
created with `--no-tailwind`. No fresh internet Lean/EMSDK/Tailwind installation
or broad Tailwind conformance is established here.

The final project build receives only its isolated HOME, LAKEPORT_HOME and
LAKEPORT_TASK_DIR, single-core settings, controlled PATH/TMPDIR and the canonical
XDG cache location for shared compile-lock identity. It receives no ambient repo,
toolchain config, Lean/EMSDK override or manual initializer-disable variable.
Framework runtime-cache behavior still uses the normal XDG location; this is not
an OS filesystem/network sandbox. Controlled curl/git calls made zero external
request attempts in the completed local installation cases.

## Final artifact and resource evidence

The isolated `app_lp2.wasm` is 3,018,482 bytes, SHA-256
`394593d4d23eb02c0943e01340f6d286c6737f423c4c5865422651334b3daf2c`.
Artifact completion receipt SHA-256 is
`18d39593411d90e16ce87c7826dcfa619cad9ed7edcf86507a3726a4680733a9`;
actual Node result JSON SHA-256 is
`090fe9d9d48dd5c054f736ccec169e3040ee51c5967fe657e4246fc44aac4009`.
Node took 0.220 seconds and sampled 70.0 MiB RSS. The resumed build took 409.862
seconds and sampled 253.6 MiB RSS; all owned descendants settled, no observation
error was reported, and resource guards checked after exit. These are raw
observations, not statistical benchmark results or a cold-build timing.

The aggregate `setup-coherent-cli-20261123/staged-functional-acceptance.json`
(SHA-256 `4b757de327689909818a0cbf2aefa0671bfd6506a833473b9d3fc96b467a8d69`)
binds each stage and explicitly records `monolithic_run_passed: false`.
Failed/censored parent runs remain failed. The final build was a new bounded
command on the exact retained isolated project, not a retroactive PASS on the
interrupted parent. No model test or JS substitute replaces the compiled Wasm.

## Performance finding and next gate

The resumed object cache reported 11 hits and zero misses. The linker took 2.110
seconds, while the build's initializer report recorded **389.265 seconds** before
selecting `fallback_reference/no_prunable_inert_init`. All five installed archive
descriptor bundles are absent. This is a measured production-path latency
problem, not an optimization benefit or a failure of initializer trace parity.

A separate unapplied, uncompiled proposal is retained at
`initializer-reference-preflight-20261123/reference-preflight.patch`, SHA-256
`e61b3714d354763b17ac6f66f090e4d5d1bfead47fc980063d498e74d773d72a`.
It proposes returning the compiled reference before constructing a symbol graph
when every archive descriptor bundle is absent. Any present bundle still takes
the full observer/planner path. `git apply --check` passes, but no source approval,
Lean compilation or runtime/performance acceptance is claimed for that patch.
It must preserve productive corpus behavior and reproduce the exact linked Wasm
above before promotion.

Current multi-app/browser/cross-host consumers, independent initializer replay,
final statistics and main/delivery integration remain separate. Pure Lean proofs
and unsigned local receipts do not exclude compiler, C/FFI, OS, filesystem or
finite-allocation failures.

## Subsequent reference-preflight acceptance

The [reference-preflight acceptance](initializer-reference-preflight-acceptance.md)
now records a fresh source-bound CLI, all 28 productive C/object equality checks,
14 recovery faults and the same installed-project output comparison. Initializer
analysis fell from 389.265 to 0.365 seconds and the observed command from 409.862
to 13.713 seconds, with exact Wasm bytes and actual Node codec checks passing.
These later warm observations do not relabel the baseline receipts above or
establish final statistical, browser, cross-host or release acceptance.
