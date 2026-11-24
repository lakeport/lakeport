# Windows configuration-refusal runner hardening

The runner now requires a source-built `lakeport-chat` Windows desktop receipt,
a matching local executable, declared current host-source hashes and explicit
remote build scope. It tests a fresh owned copy of the remote package and leaves
the original executable and metadata unchanged. Debug and release modes are
recorded separately; neither implies signing or distribution acceptance.

The positive case must produce a PNG signature before all fifteen negative
CLI/metadata cases return exit 2 with a fatal diagnostic. Completion admission
requires each ordered case once, one positive PNG digest and the unique final
marker. This rejects an always-refusing executable. A PNG signature establishes
neither correct pixels nor interactive rendering. Fatal/exit diagnostics do not
prove that runtime or DLL initialization never occurred.

Every native launch checks remote free RAM (5 GiB) and disk (10 GiB); package
copying also reserves its predicted size. Each refusal has a five-second timeout,
the positive case thirty seconds, the remote controller 210 seconds, and local
SSH 240 seconds with bounded termination of its owned process group. SSH has null
stdin; the script is passed as a quoted command. Scratch cleanup is restricted
to the unique owned directory. Prior output directories are refused.

## Executed verification

Six Python unittest groups pass on Linux, including a synthetic executable that
produces a PNG header, all-refusal/wrong-exit/hanging/late-image controls,
source-package preservation, receipt tampering, completion admission, output
path guards and mocked SSH timeout cleanup. The synthetic controller fixture
lowers its RAM threshold only within that local test script; it is not a native
Windows resource or runtime result. Bash syntax is also checked by the suite.

The retained log is
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/windows-refusal-fixture-tests.log`
(six tests, exit 0). No Windows executable, compiler, browser or device was
launched for this repair.

## Unrun native gate

A read-only Windows prerequisite check reported `MemFree=427000 kB`, below the
5 GiB launch floor. No unrelated processes were stopped. Actual execution remains
**UNRUN** and requires a fresh source-built chat receipt and admitted resources:

```bash
python3 packages/lakeport-desktop/windows/run_windows_config_refusals.py \
  /absolute/path/to/windows-build-receipt.json \
  /home/ubuntu/.cache/lakeport/tasks/windows-config-refusals-fresh \
  --remote-base /c/Users/russell/Lakeport/owned-build-base \
  --source-root /absolute/path/to/source-checkout
```

The unsigned JSON receipt and its declared source pins are local evidence, not
an independent compiler attestation or a complete application provenance proof.
The compiler, native executable, SSH and Windows remain trusted boundaries.
Historical [Windows conformance](windows-native-conformance.md) and
[loader identity acceptance](windows-hmr-loader-identity-repair.md) keep their
original scopes and receipts.

## Resident source coverage follow-up

The [resident-source admission repair](windows-resident-source-coverage-admission.md)
adds shared producer/consumer coverage checks and mapped-alias refusal. Nine
controlled fixture groups pass; the actual fresh-chat Windows run remains unrun
because its remote memory guard still refuses launch. Historical results above
retain their original scope.
