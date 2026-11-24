# Current CLI and repaired SDK Linux HMR acceptance

Disposition: **PASS for the named Linux native emission, package and live HMR
component gates**. The current observed CLI `cdb7833d`, current repaired
221-module SDK and unchanged GTK host now execute the four-generation HMR
fixture together. This closes the fresh-emission and positive-HMR gaps left by
the [earlier repaired-SDK consumer](current-linux-sdk-consumer-acceptance.md).
No full release/all-platform or physical IME/screen-reader claim follows.

## Current inputs and runner admission

- Observed CLI SHA-256:
  `cdb7833dc8cfe20f474ba496b0927012cbff01aeb1071043dba203f972018975`,
  original source capture `a92ee827`. The existing observed build receipt and
  retained manifest validate with exact CLI-input-closure reuse and exact runtime
  assets. The new runner requires these artifacts when
  `LAKEPORT_REQUIRE_OBSERVED_CLI=1`, records their admission JSON, and labels the
  actual selected CLI rather than claiming it is a borrowed older compiler.
- Repaired SDK receipt remains
  `eff0e3353bb5fa18018159650ce9cc077df11b6d43150ea2e3459430baf7377d`;
  Linux archive remains
  `96e0241dad3c79c024bf9a83b4131e99481cb3eaf184b1a86a5ae3755d2945f0`.
  All 221 current-repository source hashes and the complete original closure
  inventory were verified. Framework C/olean/archive artifacts were reused,
  not claimed freshly rebuilt for this wave.
- The [runner](../../packages/lakeport-desktop/tests/linux-compiled-conformance/run_linux_compiled_hmr_221.sh)
  supports the current SDK `lib/` layout and legacy `olean/`, requires a fresh
  task directory, preserves older receipts, and uses receipt schema
  `lakeport.linux-compiled-hmr-221/2`. Legacy unbound callers remain explicitly
  labeled `legacy-cli`, not admitted as observed provenance. Two actual shell
  controls refuse existing evidence and missing required receipt inputs before
  any compilation; the former marker is preserved and the latter creates no task.

## Fresh execution and exact scope

The CLI freshly prepares Gen1 (+1, codec v1), Gen2 (+2, v1), Gen3 (+5, v1), and
Bad (+1, codec v2). Each compiles `Hmr.law` and its actual save/load definitions;
all four axiom-print policy checks report only `propext`, `Classical.choice`,
`Quot.sound`. This is fresh Lean compilation plus compiler-output policy checking,
not a new six-kernel independent replay or a proof of C/GTK/dynamic loading.

Fresh generated app C, canonical shared C and the host harness are compiled and
linked to the selected repaired archive. The existing harness warning policy is
retained: `-Wall -Wextra -Werror -Wno-unused-function` for the in-process harness,
`-w` for generated app C, separate common-helper flags. The compiler dependency
inventory binds 28 depfiles and 836 actual user inputs; system headers remain outside
that inventory. No fresh ASan/UBSan/LSan run is claimed; earlier sanitizer gates
retain their own source/artifact identities.

All six live checks pass under private Xvfb/D-Bus/AT-SPI2:

1. Gen1 initializes with GtkText, GtkTextView and LpPasswordSurface (zero custom
   native views), then retains `C=1`, draft `AdaSecretDraft`, focus and selection
   `3..9`.
2. The incompatible compiled candidate refuses publication, preserving state,
   focus and selection.
3. Synthetic text/text-view/password/fallback composition defers both queued
   generations with zero checkpoints, loads or timer cancellations. Once cleared,
   the host admits only newest Gen3; Gen2 is skipped.
4. Gen3 restores the exact state and selection, executes its real compiled `+5`
   behavior (`C=1→6`) and accepts a later draft edit.
5. Focus-out clears deferral and admits compiled Gen2, whose real `+2` behavior
   executes over restored state (`C=6→8`).
6. Removing the password slot clears its deferral and unblocks direct stylesheet
   admission. These signals are synthetic; they do not establish IBus/Fcitx/CJK
   service delivery or physical keyboard behavior.

The full current CLI `build linux` is then run in a separate source-copy fixture.
It emits a new ELF executable; `--smoke` reports `ok:true,status:2,nodes:15` and
`--headless-png` produces the visually inspected fixture (draft, notes, password,
Increment/Toggle Secret). All four emitted Gen1 C translation units are
byte-identical between `prepare-native` used by live HMR and the full packager.
This is finite executable correspondence, not a compiler correctness proof.

ELF SHA-256: `e044fae9126c3a6773c6b4a0550d69477deb695d650ea16a9975d53726b01a59`.
Headless PNG SHA-256: `c961c51db7dcccb04ed720efdc2b0e87f10d7c892fdcf2bdc4602b09e8f5717c`.

## Apple admission remains resource-blocked

The linked `macos-vm` answered SSH and reports installed Xcode 26.6 / `17F113`.
The initial read-only check reports 58% conservative free memory of 24 GiB:
**13.92 GiB < the 16 GiB floor**, with 61,983,584 KiB disk available. No remote
output directory, compiler or device session was created; no simulator/process
was stopped, no VM resource changed and no host access was attempted. The single
observed checkpoint is retained without a wait/poll/retry loop. This is an actual
resource admission halt, not a claim that Linux lacks access to Apple tooling.
The earlier [Apple retention gate](apple-current221-artifact-retention-closeout.md)
still needs fresh current repaired-SDK archives/post-link retention and live
Simulator verification once remote headroom permits it.

## Custody, cleanup and limits

All raw sources, generated C, objects/depfiles, exact CLI admission, four axiom
logs, test binaries/modules, package output, image and command/resource records
are under `/home/ubuntu/.cache/lakeport/tasks/current-host-admission-20261124`.
The source snapshot and actual dependency inventory remain unchanged. SDK source
and shared archive bytes were never moved or modified.

After both gates pass, 1125 private framework compiler files, exactly hash-matching
the protected SDK provider, are retired: 1024757760 allocated bytes. The pre-unlink
SHA-256/provider journal allows exact restoration. App-specific modules, C,
objects, proofs/logs, depfiles, binaries and historical receipts remain. Restore
any missing private warm-cache aliases from the journal before a cache-path
replay; this cleanup does not retire the shared provider or active toolchain.

Live HMR command: 160.003 s, peak owned RSS 1005.4 MiB.
Full package command: 58.309 s, peak RSS 990.4 MiB.
These are single-run observations, not p50/p95 performance admission. The outer
watchdog enforced 3072 MiB with disk-backed staging and 10 GiB disk/16 GiB
host/raw-cgroup floors. Compilation used canonical nonblocking compile locks. OOM maximum stayed 11.

| Record | SHA-256 |
| --- | --- |
| `apple-precheck-v1.json` | `baa6945af72a6b33496e8d829113c9c4327980a8f2341a33d68e0370f6ad8492` |
| `runner-preflight-controls/result.json` | `1814a59b589301e48e1b972353145fa1d7307259246812f951346a2d0ff7c1dc` |
| `linux-hmr-v1/admission.json` | `2597f44e5105ee57362adf1feb3771b0b332c632a2c9c59058e3e7980967849d` |
| `linux-hmr-v1/run/evidence/cli-provenance.json` | `9bd8b779b87b9aad1e91cae9885d969befea2b5fbc9a336402f6c94eb6031740` |
| `linux-hmr-v1/run/receipt.json` | `dbbdd72fb8011a46d4b0d655fd906dbce83d26f13c15c491ffcd160fc5eb37a7` |
| `linux-hmr-v1/run/evidence/compiler-dependencies.json` | `c2d63243a0b85d425a241587793d675e46f2a0d611c925dcab0a870ef2a949ea` |
| `linux-hmr-v1/result.json` | `4f9a9b7ba997d4614ead920300ccea8bc535322b6fc62983297bd5a8b2528325` |
| `linux-package-v1/full-cli-linux-build.json` | `1c572c5734bbd3efd2a8f0ca4f2a70d77d253212ebc1d128823ab581e458ee5e` |
| `linux-package-v1/complete.json` | `763afa737653a0a32a0637b24ee520ce3fb9728073f94c982c30c412e9896138` |
| `native-emission-byte-equivalence.json` | `a88f41c35b1f963ba0c270235e01beff96fe8241654c068bde2fade18aca7266` |
| `duplicate-sdk-retirement.json` | `c96c199442ab22f69ed56cb726d1741742dc9bac64cebe5668e9e078746c8c84` |
| `duplicate-sdk-retirement.complete.json` | `e50cdf2f0bdef4342f20e483346e6ba296174ef89876fa11d2f50e495add8949` |

Remaining separate gates: physical IBus/Fcitx/Orca, current repaired-SDK Apple
acceptance, fresh non-Linux CLI/native consumers where feasible, full signed
install/upgrade/delivery and final multi-target performance. No deployment,
production signing, paid CI rerun or account provisioning occurred.
