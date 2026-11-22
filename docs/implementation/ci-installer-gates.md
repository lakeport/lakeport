# CI Hosted Installer Fixture Gates

Date: 2026-11-22
Status: Bounded CI workflow wiring and negative mutant guards verified locally in lightweight mode; hosted GitHub Actions execution of the new installer jobs remains **unrun** until pushed/triggered on GitHub Actions.
Scope: [`.github/workflows/ci.yml`](../../.github/workflows/ci.yml), [`tests/workflows/verify_workflows.py`](../../tests/workflows/verify_workflows.py), [`tests/workflows/test_verify_workflows.py`](../../tests/workflows/test_verify_workflows.py), and this note.

> **Trust & proof boundary:** Workflow YAML, shell/PowerShell invocation wrappers, stubbed workflow verifier harnesses, and installer fixture suites are **trusted CI operational glue verified empirically** — no Lean kernel theorem or logical/formal proof claim is made. [`tests/workflows/verify_workflows.py`](../../tests/workflows/verify_workflows.py) evaluates a bounded GitHub Actions expression subset and isolated local stubs; it does **not** establish full GitHub-hosted Actions runtime parity.

---

## 1. Motivation & Evidence Limits Preserved

Prior hosted CI runs of [`.github/workflows/ci.yml`](../../.github/workflows/ci.yml) checked `bash -n scripts/install.sh` only and did **not** execute the cross-platform installer regression suites introduced in the reviewed installer transaction repair ([`installer-transaction-repair.md`](installer-transaction-repair.md), [`installer-transaction-review.md`](installer-transaction-review.md)).

This change adds bounded hosted installer fixture gates that cherry-pick cleanly onto the `main` (`81f92169`) + installer PR foundation without unrelated dependencies, while preserving honest evidence boundaries:

- **Unix fixture boundary (`installer-unix-tests`):** Executes [`tests/installers/test_install_sh.py`](../../tests/installers/test_install_sh.py) (21 tests covering POSIX `sh`/`dash`/`bash` syntax, URL/redirect handling, archive safety, transactional rollback/recovery, locking, and a tiny compiled C ELF `$ORIGIN/../lib` or Mach-O `@executable_path/../lib` dynamic-loader fixture via host `cc`). This tests the real [`scripts/install.sh`](../../scripts/install.sh) script against synthetic archives and tiny C loader fixtures — it is **not** full compiled macOS or Linux release-package coverage.
- **Windows fixture boundary (`installer-windows-tests`):** Executes [`tests/installers/test_install_ps1.ps1`](../../tests/installers/test_install_ps1.ps1) with `-ScriptPath scripts/install.ps1` (10 tests covering AST parse, dry-run URLs, transactional junction swaps, rollback, Zip Slip/symlink/reparse-point rejection, locking, and crash-journal recovery) under both **Windows PowerShell 5.1 (`Desktop`)** and **PowerShell 7 (`Core`)**. Those fixtures use built-in Windows `System32` PE x64 placeholders (`tar.exe`, `curl.exe`, `where.exe`) — **not** a compiled Lakeport Windows CLI binary or full release package.
- **Prior independent review receipts:** The 21 Unix tests (Linux x64 and macOS x64) and 10-each PowerShell tests (true WinPS 5.1 and `pwsh 7.6.10`) passed during independent review ([`installer-transaction-review.md`](installer-transaction-review.md)); those receipts likewise remain fixture-scoped (except for the separate Linux x64 packaged CLI check recorded in that note) rather than full multi-platform release package coverage.

---

## 2. Workflow & Verifier Changes Implemented

### A. [`.github/workflows/ci.yml`](../../.github/workflows/ci.yml)

1. **`installer-unix-tests` (`ubuntu-24.04` + `macos-15`, `timeout-minutes: 15`, `fail-fast: false`):**
   - Runs unconditionally on `pull_request` and `push` to `main`, with zero SDK downloads and only the host `cc` compiler used for the single tiny C loader fixture test in [`tests/installers/test_install_sh.py`](../../tests/installers/test_install_sh.py).
   - Step `installer_sh_syntax`: runs `sh -n scripts/install.sh`, `bash -n scripts/install.sh`, and `dash -n scripts/install.sh` (when `dash` is installed).
   - Step `installer_sh_tests`: verifies `RUNNER_TEMP` is set and refuses `/dev/shm`, checks `command -v cc >/dev/null` so the native loader test cannot silently skip, binds `LAKEPORT_TEST_SCRATCH` and `TMPDIR` to disk-backed directories under `$RUNNER_TEMP`, cleans them via `EXIT` trap without altering the child exit status, and invokes `python3 tests/installers/test_install_sh.py` with no exit suppression.
2. **`installer-windows-tests` (`windows-2022`, `timeout-minutes: 15`):**
   - Runs unconditionally on `pull_request` and `push` to `main`, with zero SDK downloads or compilation.
   - Step `installer_ps1_winps51` (`shell: powershell`): sets `$ErrorActionPreference = "Stop"`, enforces `$PSVersionTable.PSEdition -eq "Desktop"` and `PSVersion.Major -eq 5` (`Minor -ge 1`), resolves `$PSHOME\powershell.exe`, isolates `$env:TEMP`, `$env:TMP`, and `-ScratchBase` under disk-backed `$env:RUNNER_TEMP`, invokes `& $psExe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File tests/installers/test_install_ps1.ps1 -ScriptPath scripts/install.ps1 -ScratchBase $scratch`, cleans scratch/temp in `finally`, and explicitly propagates non-zero `$LASTEXITCODE`.
   - Step `installer_ps1_pwsh7` (`shell: pwsh`): sets `$ErrorActionPreference = "Stop"`, enforces `$PSVersionTable.PSEdition -eq "Core"` and `PSVersion.Major -ge 7`, resolves `$PSHOME\pwsh.exe`, isolates `$env:TEMP`, `$env:TMP`, and `-ScratchBase` under disk-backed `$env:RUNNER_TEMP`, runs the same `test_install_ps1.ps1 -ScriptPath scripts/install.ps1` command, cleans scratch/temp in `finally`, and explicitly propagates non-zero `$LASTEXITCODE`.
3. **`scripts-and-manifests` (`verify_workflows` step):**
   - Preserves all existing shell, manifest, docs-hygiene ([`ci-docs-hygiene-gate.md`](ci-docs-hygiene-gate.md)), and release/motion workflow verification ([`ci-motion-release-gates.md`](ci-motion-release-gates.md), [`.github/workflows/release-cli.yml`](../../.github/workflows/release-cli.yml)).
   - Appends `python3 tests/workflows/test_verify_workflows.py` right after `python3 tests/workflows/verify_workflows.py`.

### B. [`tests/workflows/verify_workflows.py`](../../tests/workflows/verify_workflows.py) & [`tests/workflows/test_verify_workflows.py`](../../tests/workflows/test_verify_workflows.py)

1. **Structural, parameter-contract, and engine guards (`verify_ci_installer_gates`):**
   - Verifies unconditional, unsuppressed execution (no `if:`, no `continue-on-error`, bounded `timeout-minutes`, balanced PowerShell delimiters, no `|| true` / `set +e` / `ErrorActionPreference = "Continue"` / `catch {}`, no SDK downloads or network publication).
   - Parses `param(...)` directly from [`tests/installers/test_install_ps1.ps1`](../../tests/installers/test_install_ps1.ps1) to confirm every flag passed in `ci.yml` (`-ScriptPath`, `-ScratchBase`) is a real declared parameter, confirms `test_install_ps1.ps1` pins its child engine via `$PSVersionTable.PSEdition` rather than `Get-Command pwsh`, and confirms referenced files (`scripts/install.sh`, `scripts/install.ps1`, `tests/installers/test_install_sh.py`, `tests/installers/test_install_ps1.ps1`) exist on disk.
   - Verifies exact engine separation (`shell: powershell` + `Desktop` + `5.1` + `powershell.exe` vs `shell: pwsh` + `Core` + `>=7` + `pwsh.exe`) and explicit `$LASTEXITCODE` propagation.
2. **Behavioral verification of extracted Unix step (`_verify_unix_installer_step_behavior`):**
   - Extracts `installer_sh_tests` verbatim from `ci.yml` and executes it in an isolated disk-backed `work_dir` using lightweight bash shims for `python3` and `cc` (zero C compilation):
     1. Pass case (`rc=0`) confirming `tests/installers/test_install_sh.py` invocation, disk-backed `LAKEPORT_TEST_SCRATCH`/`TMPDIR` under `RUNNER_TEMP`, and post-exit cleanup.
     2. Child failure propagation (`rc=42` propagates verbatim as `42` with cleanup intact).
     3. `/dev/shm` `RUNNER_TEMP` rejection before invoking `python3`.
     4. Missing `cc` fail-closed rejection before invoking `python3`.
3. **Negative mutant suite ([`tests/workflows/test_verify_workflows.py`](../../tests/workflows/test_verify_workflows.py)):**
   - 12 unit tests mutating the parsed live `ci.yml` (and a synthetic `test_install_ps1.ps1` fixture) to assert rejection of missing jobs/runners/fixture invocations, wrong Windows engines, auto-launched `Get-Command pwsh`, suppressed/ignored exit codes (including a stealth EXIT-trap `42 -> 0` swallow caught by the behavioral check), skipped jobs/steps, missing/unbounded timeouts, `/dev/shm` scratch, missing `cc` guard, undeclared PS1 flags, scope overclaims, SDK/publish creep, and weakened `verify_workflows` wiring.

---

## 3. Local Verification Receipts (Lightweight Mode)

Scratch workspace: disk-backed `/home/ubuntu/.cache/lakeport/tasks/ci-installer-gates` (zero `/dev/shm` usage; removed after verification). No C compiler, Lean, Wasm, browser, or device workloads were executed in this lane.

| Command | Result | Observed Details |
| --- | --- | --- |
| `python3 tests/workflows/verify_workflows.py --work-dir <disk-scratch>` (run twice for idempotency) | **PASS** (`rc=0`) | YAML + `bash -n` (`ci.yml`: 21 steps, `release-cli.yml`: 9 steps), docs hygiene fixtures, `installer-unix-tests` (incl. 4 stubbed behavioral cases), `installer-windows-tests` engine/flag/exit guards, `ci.yml` honesty, and all `release-cli.yml` checks passed. |
| `python3 tests/workflows/test_verify_workflows.py` | **PASS** (`rc=0`) | `12/12` mutant & negative-fixture tests passed. |
| `sh -n scripts/install.sh && dash -n scripts/install.sh && bash -n scripts/install.sh` | **PASS** (`rc=0`) | POSIX `sh`, `dash`, and `bash` syntax verified cleanly. |
| `python3 scripts/check-docs-hygiene.py --strict-baseline --check-fragments --repo-root <sim-pr2>` (`main` `81f92169` + installer PR #2 + this commit) | **PASS** (`rc=0`) | Scanned `250` markdown files, `673` relative links (`508` valid); `0` new missing links, `0` missing fragments, `0` stale baseline entries, `0` new duplicate numbered prefixes; all `25` relative links in this note target only `main` (`81f92169`) + PR #2 + owned files. |
| `python3 scripts/check-docs-hygiene.py --strict-baseline --check-fragments` (on combined parent audit branch `83b934ce`) | `rc=1` (pre-existing unrelated prefix `264`) | `0` new missing links, `0` missing fragments, `0` prefix issues from this note; exited `1` solely due to a pre-existing unrelated duplicate prefix (`264`) on the combined audit branch outside `main` (`81f92169`) and PR #2 (left untouched per ownership scope). |

---

## 4. Explicitly Unrun Gates

- **Hosted GitHub Actions execution** of `installer-unix-tests` (`ubuntu-24.04`, `macos-15`), `installer-windows-tests` (`windows-2022` WinPS 5.1 & `pwsh` 7), and updated `scripts-and-manifests`: **UNRUN** until cherry-picked onto the PR branch and pushed to GitHub Actions.
- **Local execution of [`tests/installers/test_install_sh.py`](../../tests/installers/test_install_sh.py)** (21 tests including C fixture compile) and **`verify_workflows.py --execute-ci-motion`**: **UNRUN** in this lightweight YAML/Python/shell lane (intentionally omitted per resource policy; prior independent review receipts are in [`installer-transaction-review.md`](installer-transaction-review.md) and [`ci-motion-release-gates.md`](ci-motion-release-gates.md)).
- **Local PowerShell AST/runtime execution** of [`tests/installers/test_install_ps1.ps1`](../../tests/installers/test_install_ps1.ps1) / [`tests/installers/test_install_ps1.py`](../../tests/installers/test_install_ps1.py) (`pwsh` is not installed on this Linux host): **UNRUN** in this lane (requires Windows runner).
- **Full compiled multi-platform Lakeport CLI release-package install tests** (`darwin-arm64`, `darwin-x64`, `win32-x64`, `linux-arm64`), live GitHub Releases distribution, and publisher cryptographic signing/Authenticode: **UNRUN / out of scope** for these fixture CI gates.
