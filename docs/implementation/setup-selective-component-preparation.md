# Selective managed Setup component preparation

The [independent combined CLI review](combined-cli-candidate-independent-review.md)
rejects candidate `9ce1362e` and binary `1272e0a9` for initializer semantics,
ordering and compiler-environment defects. Its installer fixes can be compiled
and assessed separately, without adopting the rejected optimizer implementation.
That is a component acceptance path, not permission to distribute a CLI containing
known optimizer defects or to claim default initializer semantics are accepted.

A single unapplied patch against parent `1899ed2a` is retained at:

`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/setup-selective-component-prep/setup-selective-component.patch`

SHA-256: `a72968b4b26423f377bd2e00aaeb725525aa3a1287a3900cc2d2027c71edb1ed`

It selects only candidate `Setup.lean`, `runtime-bundle-contract.json`, `build.sh`,
Setup proofs and the managed-runtime/recovery test drivers. It composes the
[exact archive bijection preparation](setup-exact-object-bijection-preparation.md)
and preserves the parent's [workspace/evidence guards](setup-test-workspace-admission.md).
It excludes `WasmCache.lean`, `NativeOpt.lean` and both candidate lexical-checker
files, preserving the parent's stronger checker. Source inspection confirms the
selected Setup module does not reference either optimizer module.

The prepared managed test driver adds an explicit
`--initializer-policy reference` choice for isolated Test 6. This sets
`LAKEPORT_NO_INIT_TREESHAKE=1` only in that fresh project's test environment and
records the policy and absence of semantic optimizer admission in its summary.
The existing default policy remains unchanged. This permits testing managed SDK
resolution, compilation and packaging against the compiled Lean reference while
the production semantic repair proceeds independently; it is not an automatic
production refusal implementation or an optimizer acceptance result.

## Executed source checks

- `git apply --check` passes against the parent; `bash -n` passes for the prepared
  build script and both Python drivers parse successfully.
- Five workspace-preservation fixture groups pass against the prepared newer
  managed-runtime driver, without executing its CLI or packaging stages.
- Full-file lexical checks find no forbidden proof shortcuts in prepared Setup
  or its 33 printed proof subjects. These are lexical checks, not kernel checking.
- Before/after digests, selection exclusions and check details are retained in
  adjacent `preparation.json` and `static-checks.json` files.

No parent or candidate Lean source was changed. No compiler lock, compiler, CLI,
SDK/tar packaging, real Wasm, browser or device was used for this preparation.

## Required next compiled wave

After the exclusive renderer wave releases its lane, apply this patch to a new
tool-managed checkout with the parent's GNU ar fixture helper and coherent bundle
mutation helpers intact. Bind the available current SDK source and closure by
actual hashes; do not relabel a prior closure as current after renderer changes.
Compile a fresh CLI with an observed v2 receipt and retained
`build-objects-receipt.json`, using the newly required
`--retained-build-manifest` capture option. Preserve the manifest's internal
source/C/olean/object checks as well as its outer observed-receipt binding.
Source inspection also shows the selected build script releases its compilation
lock before renaming `lakeport.new` and writing the retained manifest. Before
capture, extend lock ownership through publication and add a controlled concurrent
publisher refusal test, so a second cooperating build cannot enter that interval.
This publication ordering has not been exercised concurrently here.

Kernel-check all 33 Setup subjects, execute Tests 1–6 with the explicit reference
policy and all 14 recovery fault cases against that exact fresh binary, and
require all three checksum-coherent extra/duplicate object/module attacks to
reach the specific bijection refusal while retaining prior prefix/config bytes.
Retain productive packaging, isolated init/check/web output and exact provenance.
All those compiled/operational gates are **unrun** on this prepared source.

The parent also rechecked `macos-vm` via its existing SSH alias: conservative free
RAM was 65% of 24 GiB (15.6 GiB), below the 16 GiB launch floor. No Apple build or
simulator action followed; unrelated host occupancy was left untouched. Local
renderer work remains separately reserved and was not polled.
