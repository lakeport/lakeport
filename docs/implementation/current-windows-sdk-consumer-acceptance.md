# Current repaired-SDK Windows component acceptance

The Windows compiled-host component passes against audit source
`3b92cffe5fc4a24c2764c5a02cbd28ef6addd368` and the repaired 221-module SDK.
This is component acceptance; the audit branch remains a draft integration and
has not been merged, published or deployed.

## Inputs and execution

The source SDK receipt is
`eff0e3353bb5fa18018159650ce9cc077df11b6d43150ea2e3459430baf7377d`.
All 221 emitted C inputs were verified before building a fresh, separate Windows
COFF cache on `windows-dev`, sequentially with pinned Lean 4.35.0 and clang
23.1.0. Existing historical caches and toolchains were preserved.

The new archive has 221 AMD64 COFF members, zero mixed formats, and SHA-256
`c1db8fe21a3a947932ef7152f09c74c6a1b515342cb4995e62cdb4fcd529c1bf`
(13,781,786 bytes). The unchanged provenance inspector inspected actual archive
members. The cache builder verified `leanc_equivalence=identical`.

Task-only copies of the existing builders retain the original compilation flags
and host test body. Their source-custody records bind the adaptations: ready-gated
Windows Job execution, disk-spooled stdout/stderr, and temporary read-only
hardlink staging of SDK oleans. Remote tar staging made independent copies;
the protected SDK was reverified after the run (221 current modules).
No production source was changed by this acceptance wave.

## Executed results

| Gate | Result |
| --- | --- |
| Compiled-Lean Windows host | 141 checks PASS, Session 0 |
| Host TLS-layout negative probe | PASS, offset 0x810 refused before load |
| Wrong preloaded runtime | 21 checks PASS |
| Fresh Unicode path/runtime reuse | 17 checks PASS |
| Loader, worker, TOCTOU and generation-limit negatives | 291 checks PASS |
| Windows Lean kernel axiom audit | 11 subjects PASS, standard three axioms only |
| Ordinary compiled-Lean retirements | BadRestore/Gen1/Gen2 unmapped and deleted; pinned=0/16 |

The cache command took 153.98 seconds locally; its remote job took 135.212
seconds with 202,649,600 bytes peak observed job RSS. The host command took
210.756 seconds locally; its remote job took 190.081 seconds with 559,943,680
bytes peak observed job RSS. These are single-run observations, not statistical
performance admission. The fixture Lean C was freshly emitted on Windows.

## Resource enforcement and retained failures

Compiler/host commands used nonblocking canonical compile locks, local
16 GiB memory/headroom and 10 GiB projected-disk floors, and 3072 MiB RSS
watchdogs. Native Windows jobs used a 3072 MiB RSS bound, free-memory/disk
checks, bounded duration, cancellation, and kill-on-close owned Job Objects.
Actual success, exit propagation, timeout, cancellation and differential
allocation controls passed. Guardian bootstrap remains outside the managed job.
Windows reported private-commit counters are retained verbatim and are not RSS
or proof of a physical-memory maximum.

The first cache attempt halted during source-sync verification under the local
disk projection guard, before a remote compiler job launched. Its interrupted
validator message does not establish source drift. Earlier guardian bootstrap
and stdout-handling failures remain retained separately from the passing v3.

**Retention guard violation:** a later local archive-retrieval precheck failed
at 9.73881149 GiB, but the compound shell command lacked fail-fast handling and
continued the 9,714,440-byte download. This violated retention resource policy;
it was not a compiler/host-test admission failure. All 78 archive members were
stream-verified byte-for-byte, the remote provider checksum was reverified, and
the local duplicate was removed. The initial verifier's rejection of MSYS's
standard binary `sha256sum` mode marker was corrected before full verification.
Future guarded transfers must stop inside one checked control program on failed
admission. This wave does not claim zero guard violations.

## Retention and trust boundaries

The remote retained archive is
`/c/Users/russell/Lakeport/current-sdk-20261123-root-3b92/host-retained-v1.tar.gz`,
SHA-256 `859ea1f25f1f912a44e199bdfbbe8f235ffcf54cd102ed66bd7bf89464849f41`.
Its 78 members preserve executables, fixture DLLs, generated C, Lean fixtures,
logs and manifests. Four stock top-level runtime DLLs are excluded and remain
bound through protected toolchain/runtime manifests. The completed owned remote
build snapshot was retired only after archive verification; the new COFF cache,
archive and toolchains remain. Restore retained source/provider inputs before
rebuilding a retired snapshot.

Evidence root:
`/home/ubuntu/.cache/lakeport/tasks/current-windows-consumer-20261123`.
The aggregate `acceptance.json` binds the following raw receipts:

| Receipt | SHA-256 |
| --- | --- |
| `cache-build-v2/manifest.json` | `89eb9e88abe9e33318d0dd35333a3be90eeee122f90d720e35684673d3c6e4c4` |
| `cache-build-v2/command-receipt.json` | `91121eb1d95a132dfc1e72f23eb8f201591a11ac9edddda0cd7ec97566d1f78f` |
| `host-conformance-v1/command-receipt.json` | `1a4b44fa783b04b9439a83cb2e888aefb9de4814550c97fda5928cbbff0ae2ba` |
| `guard-controls-acceptance.json` | `c85aea983ed9603e984f15c012261dee17943560828d7d068ad6b1095835e854` |
| `retained-archive-verification.json` | `669f267ae4e5a0081caf0309bcbcb696f5117ccee366402c0f26424a25b6abd7` |
| `remote-snapshot-retirement.json` | `f876ec00acd37160a1bb9a5e03544485a1fe0355c1261b7ec1fd64faa0f1a199` |
| `ci-run-45282376579.json` | `433664d997090f77e3853494f70ccfd4a9d6761e14cdcc500498da9bb0fa6d31` |

OS loader, CRT, admitted native code, filesystem and C++/Win32 glue remain trusted.
Session 0 uses the documented D2D fallback. This does not establish physical DXGI,
monitor/DPI changes, physical CJK IME, Narrator/NVDA, current-SDK sanitizer replay,
or current CLI native application packaging/configuration E2E. Pure Lean proofs
do not prove these platform layers.

## Hosted integration checkpoint

[Hosted run 45282376579](https://github.com/lakeport/lakeport/actions/runs/45282376579)
completed successfully for source `3b92cffe`: all nine jobs passed, including
Windows x64 and macOS ARM64 CLI compilation, installer checks, native sanitizer
checks and the hosted storage component. This does not relabel hosted binaries
as the separately observed local CLI artifact or establish Apple Swift-host/iOS
acceptance. The hosted storage artifact was not downloaded in this wave.

[Draft PR 7](https://github.com/lakeport/lakeport/pull/7) remains unmerged.
Independent initializer replay, production split loading, final performance and
remaining delivery/host gates retain their separate status.
