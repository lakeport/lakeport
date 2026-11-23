# Current CLI managed Setup operational checkpoint

This supersedes the pending-build status in the
[selective Setup source acceptance](setup-selective-source-acceptance.md).
The later [staged functional acceptance](setup-staged-functional-acceptance.md) completes the isolated build and actual Wasm codec gate. The checkpoint below retains its original interrupted-run status. Completed gates and interrupted
runs are separated below; no package has been published or deployed.

## CLI and coherent SDK identities

Clean captured source is `8055523e4139cc394d54508898755911554a47aa`.
The actual CLI is 90,564,472 bytes, SHA-256
`5fe47e2c2ad3bba8309f010b6e07ff402ed9c8a3ad23d552b364c4005ecbd86b`.
The CLI input closure is
`30879b3a3bdf323b64c8be290c20bc6d9e925a0b0869a6c81daf023bf24b7702`;
14 runtime assets retain
`83da611f323bf2588999adfce47b4662244076a1ab16c2b6fdaf2d8874bd03f2`.
The retained object manifest SHA-256 is
`88e57f5cfc982d54241ad64db1709cfc42648fde1f8628be08d4909a68004111`.
Setup's olean matches the separately strict-compiled/proof-checked Setup olean
byte for byte. Ten initializer modules' source, olean, C and object hashes match
the earlier 28-case compiled production API test; this is component byte reuse,
not a new CLI Main differential run.

The first new-source build took 227.490 seconds; monitored owned descendants
peaked at 1919.6 MiB, below 3072 MiB. Its receipt
`setup-current-cli-20261123/cli-build-receipt-setup-v2.json` has SHA-256
`e029e0e6d0df27ad3ec1476ae57b737de9a46ca4d016c70e2a1f3ca920e6e486`.
That manifest still paired a current archive/olean directory with an old
`closureReleaseDir`, which productive packaging correctly refused. This does
not invalidate CLI compilation, but it is not a coherent SDK packaging pass.
The predecessor manifest and failed packaging log remain unchanged.

The successor `setup-current-cli-20261123/toolchain-coherent.json` aligns
`s3TaskCache`, `oleanBaseSource`, `closureReleaseDir`, `closureOleanDir` and current
archive pins. Its SHA-256 is
`9687f5343f4ea17916dcb23b9686e4f57ee19d404a77317518fae1f6912f092b`.
`verify-runtime-closure.py` verified all 221 current modules before a fresh warm
capture. That capture relinked the copied current build inputs in 9.270 seconds,
with owned descendant peak 1383.5 MiB, reproducing exactly the same CLI bytes.
It is not a cold compilation measurement.

The coherent observed v2 receipt is
`setup-coherent-cli-20261123/cli-build-receipt-setup-v2.json`, SHA-256
`9391a4dc20e6231970596c884c180a79eca09ac4e1c6325ea8b4d7d5c3651f2e`.
Strict validation passed with exact-commit source and exact-match runtime assets.
Later test/documentation commits retain source `8055523e` in that original
receipt and require exact input-closure reuse, not relabeling.

The CLI C build still emits its pre-existing `handle_http_client` snprintf
path-truncation warning. No warning-free C or fully verified HTTP server claim is
made. These are raw single-run build observations, not final statistics.

## Executed operational gates

Evidence is under `/home/ubuntu/.cache/lakeport/tasks`:

- `setup-coherent-cli-20261123/operational-v2/recovery/summary.json`: all 14 real-CLI
  recovery faults PASS, including prior-presence symmetry, cleanup-failure retry,
  retired-journal cleanup and symlinked-parent refusal.
- The managed test completed URL/dry-run checks and all 22 negative admission
  cases, with existing prefix/config bytes preserved.
- Productive packaging completed: 221 closure modules, 225 closure/lib artifacts,
  1,732 manifest files and 2,696 Wasm v1 members across nine inspected archives.
  The local bundle is 84,077,460 bytes; SHA-256
  `40863c33f5ce8a7d6e165970a31486933b460a41965cd2574d5fe7e42fe187ee`.
- Eight non-ar/non-Wasm archive attacks and all three checksum-consistent
  extra-object/duplicate-object/duplicate-module attacks were rejected. The latter
  reached the specific exact object/module bijection refusal and retained prior
  prefix/config bytes.

## Interrupted attempts and harness correction

`operational-v1` was stopped by a disk-accounting observer race during normal
packager temporary-file deletion. No whole-run PASS is claimed. Its replacement
observer tolerates vanished files and propagates permission/read failures; three
controlled checks pass. RAM/disk/OOM floors and the RSS cap were not reduced.

`operational-v2` completed the gates above, then exceeded its 2.25 GiB output cap
at 2,431,225,856 allocated bytes. Disk still had 12,487,008,256 bytes free, sampled
RSS peaked at 243.9 MiB and OOM remained 11. Its routing fixture used `--force`
on the whole installer, which correctly requested a managed Lean reinstall
instead of reusing the explicitly supplied external toolchain. Therefore this
failed attempt was not loopback-only: an actual dependency download occurred.
It was stopped before end-to-end acceptance, not treated as a successful test.

The harness now uses fresh owned prefixes for each positive version/legacy
routing install. It preserves their installed metadata before retiring redundant
bundle copies. Forced offline recovery explicitly requires successful local
runtime installation alongside truthful `needs_artifact` core-tool steps and
exit 0 with `ready: false` in apply mode. Production `--force` semantics are unchanged. Curl/git guard tools reject
external downloads and remote git operations in those harness calls; local
file/curl and local git operations still execute the real tools. This is a
controlled test guard, not an OS network sandbox. Four new controls plus ten
existing setup harness unit tests pass. Full corrected operational execution
remains pending at this checkpoint.

The unaccepted interrupted elan download/extraction was inventoried (7,854
entries, inventory SHA-256
`904a7a6dfd7c8f8953339b3f72908525a94f3366f2f885b238a739b61b839dcb`)
and version headers preserved before retiring 2,078,142,464 allocated bytes.
No accepted compiler output used those temporary files; the active pinned
`shm-offload-20261110` toolchain was untouched.

## Remaining gates

Corrected successful HTTP installs, installed-state checks, combined lock/crash
cases and isolated init/check/web still need a passing complete run. Current
app/browser/cross-host integration, final performance and main integration remain
separate. Hashes, local receipts and pure Lean proofs do not prove all compiler,
OS, filesystem or C/FFI behavior, or independent publisher authenticity.

The next guarded attempt (`operational-v3`) also passed the positive HTTP routing, installed-state checks and initial lock contention cases. It stopped at a harness assertion that incorrectly expected exit 1 for a successful partial offline apply. The report correctly showed zero failed steps, two core `needs_artifact` steps, runtime `installed` and `ready: false`. The assertion now requires exit 0 plus those exact readiness outcomes; the failed result is preserved.

## Staged installation/build execution

A further full replay (`operational-v4`) stopped on projected disk headroom while
repeating the archive attack matrix; no new functional failure was established.
The remaining run is now separated at the existing package boundary. The default
`--phase all` still executes the entire suite. `--phase install-build` requires
an explicit local release directory and recorded archive SHA-256, verifies the
archive/checksums/release-manifest binding before creating its workspace, and
reports that packaging/negative cases were not replayed in that phase. Four new
binding/refusal controls bring the setup harness unit total to 18 passing tests.

This permits executing remaining Tests 4–6 against the already attacked package
from `operational-v3`, without retaining another large mutation workspace. It is
not a new negative-matrix pass. The installation phase has its own 1.5 GiB output
reservation and unchanged 10 GiB disk, 16 GiB RAM/headroom and 3072 MiB RSS floors.
Failed installed bundle copies were checked for live users and exact duplicates
retired against the protected SDK/runtime providers: 4,839 files and 874,602,496
allocated bytes. The restoration journal SHA-256 is
`7575a13d886087c27c6f9dc7773a187290dfad4eeda79641db6345cd63505909`
under `setup-coherent-cli-20261123/failed-install-duplicate-retirement-v1`.
Distinct metadata and historical receipts are unchanged; restore each recorded
provider to its original path before replaying a retired installation.
