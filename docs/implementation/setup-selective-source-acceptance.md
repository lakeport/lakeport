# Selective Setup source and proof acceptance

The selective prepared installer patch is now applied to the audit branch. The
previous fresh CLI `5ca7f0c9` contained the older Setup module: its initializer
results remain separately valid, but it is not the repaired installer binary.
The attempt to run the old proof file first exposed that integration omission;
its failed proof log remains preserved rather than counted as acceptance.

## Source integration

Applied the exact prepared patch `70f2e556704afb6a7c2489880cf5153dd0c042cbb022985db0a4ebb453ee5171`
from `polish-orchestration-ixh7p28u/setup-selective-component-prep-v2`.
It changes only Setup, its embedded bundle contract, and three installer test
files. It imports no rejected WasmCache/NativeOpt implementation and leaves the
current build/publication scripts intact. Setup source SHA-256 is
`4f13d88d679fca9da5f02da50d1cda097141d05d878b9006da30d09da66e1e40`;
proof source SHA-256 is
`b90fc8eda8fc23e29942c154b0770259958eef2bf2bccb2ca6f1cef1531d89b7`.

The source implements the previously reviewed journal recovery, canonical locks,
disk-path/config validation, actual Wasm archive inspection, exact closure-member
bijection, release routing and installed-state checks. Source compilation does
not establish that every transactional fault is handled at runtime.

## Executed gates

- Strict Setup compilation and C emission: PASS, Lean 4.35.0, `-j1`,
  `-DwarningAsError=true`, canonical nonblocking compile locks.
- All 33 printed proof subjects: PASS, standard `propext`, `Classical.choice`,
  `Quot.sound` only; no forbidden proof axiom. The successful proof run took
  89.432 seconds, with sampled descendant peak RSS 2110.9 MiB under a 3072 MiB cap.
- Ten Python recovery-oracle/workspace-preservation unit tests: PASS.
- Python syntax and `git diff --check`: PASS.

Evidence is retained under
`/home/ubuntu/.cache/lakeport/tasks/initializer-production-io-20261123`:
`setup-source-wave-v2/compile-setup.json`,
`setup-proof-wave-v3/setup-proofs.json` and `setup-proof-wave-v3/axiom-policy.json`.
The proof result JSON SHA-256 is
`7b0554886832dc9c361248e5282215135aa0916e3da0260d8191edac9aae6523`.
The new Setup olean and generated C are separate from the previous accepted CLI
build directory, which is unchanged.

## Resource halt and exact duplicate retirement

The first repaired proof attempt was terminated by the resource guard after
37.708 seconds at 902.1 MiB RSS, as disk availability fell below 10 GiB. It is
not a proof failure or a passing run. Before any new compiler launch, completed
CLI gate `sched-run-6jfp34_u` was checked for live mappings/open descriptors.
Exactly 3,609 byte-identical generated build files were retired against retained
providers within that completed directory, freeing 3,215,753,216 allocated bytes.
Historical receipt `750c95a2e3257b7f205b9e78195ffc6b5dd6228925eb763e3df91ab8185392d7`,
logs, fixture sources and distinct bytes were left unchanged.

The restoration journal is
`polish-orchestration-ixh7p28u/terminal-cli-gate-duplicate-retirement-20261123/journal.jsonl`,
SHA-256 `9750da024b10455753648ad2009689bc198cb533072274746d47b23e10d7f103`.
Restore a retired path from its recorded provider, mode and SHA-256 before replay.
Old test build directories are no longer complete until that restoration.

Separately, 1,378 exact duplicate files in the completed tail-recursion
workspace-board em-cache were retired against its benchmark em-cache provider,
with the same restoration procedure recorded in
`terminal-emcache-dedup-20261123-late`. The C-compiled API test executable was
stream-compressed and decompressed-hash-verified before retirement; its exact
115,605,440 bytes remain in `compiled-production-api-v3/production-api-native.preserved.gz`
(compressed SHA-256 `dda722e55fcdd73b4746c1e774e08e8e71a4e02f514cdac62e875e01e182ce45`).
No toolchain, current SDK archive, distinct evidence, VM setting or unrelated
process was changed. The OOM counter remains 11.

## Remaining acceptance

A new observed CLI build, strict receipt validation, the 14-case recovery fault
matrix, productive packaging/admission and isolated init/check/web are still
required. The older CLI must not stand in for this repaired installer. No package
promotion, publication or deployment is established by this component record.
