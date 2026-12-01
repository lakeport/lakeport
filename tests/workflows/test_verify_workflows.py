#!/usr/bin/env python3
"""Self-contained negative mutant and fixture tests for verify_workflows.py.

Verifies that the workflow verifier in `tests/workflows/verify_workflows.py`
accepts the live `.github/workflows/ci.yml` and rejects mutated workflows with:
  - missing installer jobs, matrix OSes, or actual fixture test invocations
  - wrong PowerShell engine (shell, executable, edition/version guard, or auto-launch)
  - suppressed or ignored exit codes (|| true, set +e, EXIT trap exit 0, continue-on-error, missing $LASTEXITCODE)
  - skipped jobs or skipped steps (`if: false`, event gating)
  - missing/unbounded job timeouts, missing referenced files, or undeclared PS1 flags
  - `/dev/shm` scratch usage or missing `cc` fixture-compiler guard

Runs purely in Python + lightweight bash shims (zero C compilation, zero SDKs,
disk-backed scratch directory refusing `/dev/shm`).
"""

from __future__ import annotations

import copy
import os
import pathlib
import shutil
import sys
import tempfile
import unittest
from typing import Any

WORKFLOW_TEST_DIR = pathlib.Path(__file__).resolve().parent
if str(WORKFLOW_TEST_DIR) not in sys.path:
    sys.path.insert(0, str(WORKFLOW_TEST_DIR))

import verify_workflows as vw


def _make_scratch_dir() -> pathlib.Path:
    base_str = (
        os.environ.get("RUNNER_TEMP")
        or os.environ.get("TMPDIR")
        or str(pathlib.Path.home() / ".cache" / "lakeport" / "tasks" / "workflow-verifier-tests")
    )
    base = pathlib.Path(base_str)
    vw.ensure_non_shm(base)
    base.mkdir(parents=True, exist_ok=True)
    return pathlib.Path(tempfile.mkdtemp(prefix="wf-mutants-", dir=str(base)))


class WorkflowInstallerMutantTest(unittest.TestCase):
    def setUp(self) -> None:
        self.base_ci: dict[str, Any] = vw.load_workflow(vw.CI_WORKFLOW)
        self.work_dir = _make_scratch_dir()

    def tearDown(self) -> None:
        if self.work_dir.exists():
            shutil.rmtree(self.work_dir, ignore_errors=True)

    def _clone_ci(self) -> dict[str, Any]:
        return copy.deepcopy(self.base_ci)

    def _assert_installer_rejected(self, ci: dict[str, Any], expected_substr: str | None = None) -> None:
        with self.assertRaises(AssertionError) as ctx:
            vw.verify_ci_installer_gates(ci, self.work_dir)
        if expected_substr is not None:
            self.assertIn(expected_substr, str(ctx.exception))

    def test_live_ci_workflow_passes(self) -> None:
        vw.check_shell_syntax("ci.yml", self.base_ci)
        vw.verify_scripts_verify_workflows_step(self.base_ci)
        results = vw.verify_ci_installer_gates(self.base_ci, self.work_dir)
        self.assertEqual(len(results), 2)

    # --- Missing jobs, matrix runners, fixture tests, and referenced files ---

    def test_rejects_missing_installer_jobs(self) -> None:
        ci_no_unix = self._clone_ci()
        del ci_no_unix["jobs"]["installer-unix-tests"]
        self._assert_installer_rejected(ci_no_unix, "installer-unix-tests")

        ci_no_win = self._clone_ci()
        del ci_no_win["jobs"]["installer-windows-tests"]
        self._assert_installer_rejected(ci_no_win, "installer-windows-tests")

    def test_rejects_missing_unix_matrix_os_or_exclude(self) -> None:
        for dropped_os in ("ubuntu-24.04", "macos-15"):
            ci = self._clone_ci()
            inc = ci["jobs"]["installer-unix-tests"]["strategy"]["matrix"]["include"]
            ci["jobs"]["installer-unix-tests"]["strategy"]["matrix"]["include"] = [
                e for e in inc if e.get("os") != dropped_os
            ]
            self._assert_installer_rejected(ci, dropped_os)

        ci_excl = self._clone_ci()
        ci_excl["jobs"]["installer-unix-tests"]["strategy"]["matrix"]["exclude"] = [{"os": "macos-15"}]
        self._assert_installer_rejected(ci_excl, "exclude")

    def test_rejects_missing_fixture_test_invocations(self) -> None:
        ci_unix = self._clone_ci()
        step = vw.find_step(ci_unix["jobs"]["installer-unix-tests"], step_id="installer_sh_tests")
        step["run"] = step["run"].replace("python3 tests/installers/test_install_sh.py", "bash -n scripts/install.sh")
        self._assert_installer_rejected(ci_unix, "test_install_sh.py")

        ci_win_no_file = self._clone_ci()
        step_w5 = vw.find_step(ci_win_no_file["jobs"]["installer-windows-tests"], step_id="installer_ps1_winps51")
        step_w5["run"] = step_w5["run"].replace(
            "-File tests/installers/test_install_ps1.ps1", "-File scripts/install.ps1"
        )
        self._assert_installer_rejected(ci_win_no_file, "test_install_ps1.ps1")

        ci_win_no_script_path = self._clone_ci()
        step_w7 = vw.find_step(ci_win_no_script_path["jobs"]["installer-windows-tests"], step_id="installer_ps1_pwsh7")
        step_w7["run"] = step_w7["run"].replace(" -ScriptPath scripts/install.ps1", "")
        self._assert_installer_rejected(ci_win_no_script_path, "-ScriptPath")

    def test_rejects_undeclared_ps1_flag_and_missing_referenced_file(self) -> None:
        ci_bad_flag = self._clone_ci()
        step_w5 = vw.find_step(ci_bad_flag["jobs"]["installer-windows-tests"], step_id="installer_ps1_winps51")
        step_w5["run"] = step_w5["run"].replace(
            "-ScratchBase $scratch", "-ScratchBase $scratch -BogusFlag 1"
        )
        self._assert_installer_rejected(ci_bad_flag, "undeclared parameter -BogusFlag")

        ci_missing_script = self._clone_ci()
        step_w7 = vw.find_step(ci_missing_script["jobs"]["installer-windows-tests"], step_id="installer_ps1_pwsh7")
        step_w7["run"] = step_w7["run"].replace("-ScriptPath scripts/install.ps1", "-ScriptPath scripts/missing.ps1")
        self._assert_installer_rejected(ci_missing_script, "scripts/install.ps1")

        # Empty fake repo root triggers missing referenced file detection even on valid YAML.
        empty_root = self.work_dir / "empty-repo"
        empty_root.mkdir()
        with self.assertRaises(AssertionError) as ctx:
            vw.verify_ci_installer_gates(self._clone_ci(), self.work_dir, repo_root=empty_root)
        self.assertIn("missing file", str(ctx.exception))

    # --- Wrong engine mutants ---

    def test_rejects_wrong_windows_engine_mutants(self) -> None:
        # 1. WinPS 5.1 step accidentally uses shell: pwsh
        ci1 = self._clone_ci()
        vw.find_step(ci1["jobs"]["installer-windows-tests"], step_id="installer_ps1_winps51")["shell"] = "pwsh"
        self._assert_installer_rejected(ci1, "shell: 'powershell'")

        # 2. WinPS 5.1 step launches pwsh.exe instead of powershell.exe
        ci2 = self._clone_ci()
        s2 = vw.find_step(ci2["jobs"]["installer-windows-tests"], step_id="installer_ps1_winps51")
        s2["run"] = s2["run"].replace('"powershell.exe"', '"pwsh.exe"')
        self._assert_installer_rejected(ci2, "powershell.exe")

        # 3. WinPS 5.1 step removes Desktop edition guard
        ci3 = self._clone_ci()
        s3 = vw.find_step(ci3["jobs"]["installer-windows-tests"], step_id="installer_ps1_winps51")
        s3["run"] = s3["run"].replace('$PSVersionTable.PSEdition -ne "Desktop"', '$false')
        self._assert_installer_rejected(ci3, "Desktop")

        # 4. PowerShell 7 step accidentally uses shell: powershell
        ci4 = self._clone_ci()
        vw.find_step(ci4["jobs"]["installer-windows-tests"], step_id="installer_ps1_pwsh7")["shell"] = "powershell"
        self._assert_installer_rejected(ci4, "shell: 'pwsh'")

        # 5. PowerShell 7 step launches powershell.exe instead of pwsh.exe
        ci5 = self._clone_ci()
        s5 = vw.find_step(ci5["jobs"]["installer-windows-tests"], step_id="installer_ps1_pwsh7")
        s5["run"] = s5["run"].replace('"pwsh.exe"', '"powershell.exe"')
        self._assert_installer_rejected(ci5, "pwsh.exe")

        # 6. PowerShell 7 step removes Core edition / Major >= 7 guard
        ci6 = self._clone_ci()
        s6 = vw.find_step(ci6["jobs"]["installer-windows-tests"], step_id="installer_ps1_pwsh7")
        s6["run"] = s6["run"].replace("$PSVersionTable.PSVersion.Major -lt 7", "$false")
        self._assert_installer_rejected(ci6, "Major")

        # 7. Auto-launching engine via Get-Command pwsh in test_install_ps1.ps1 itself
        bad_ps1 = self.work_dir / "bad_test_install_ps1.ps1"
        bad_ps1.write_text(
            "param([string]$ScriptPath = '', [string]$ScratchBase = '')\n"
            "$exe = (Get-Command pwsh).Source\n",
            encoding="utf-8",
        )
        with self.assertRaises(AssertionError) as ctx:
            vw._parse_ps1_declared_params(bad_ps1)
        self.assertIn("Get-Command pwsh", str(ctx.exception))

    # --- Ignored / suppressed exit code mutants ---

    def test_rejects_suppressed_or_ignored_exit_codes(self) -> None:
        # 1. Unix step appends || true
        ci1 = self._clone_ci()
        s1 = vw.find_step(ci1["jobs"]["installer-unix-tests"], step_id="installer_sh_tests")
        s1["run"] = s1["run"].replace(
            "python3 tests/installers/test_install_sh.py",
            "python3 tests/installers/test_install_sh.py || true",
        )
        self._assert_installer_rejected(ci1, "|| true")

        # 2. Unix step adds set +e
        ci2 = self._clone_ci()
        s2 = vw.find_step(ci2["jobs"]["installer-unix-tests"], step_id="installer_sh_tests")
        s2["run"] = "set +e\n" + s2["run"]
        self._assert_installer_rejected(ci2, "set +e")

        # 3. Unix step EXIT trap swallows child exit code 42 -> 0 (bypasses static regex, caught by behavioral Case 2!)
        ci3 = self._clone_ci()
        s3 = vw.find_step(ci3["jobs"]["installer-unix-tests"], step_id="installer_sh_tests")
        s3["run"] = s3["run"].replace(
            """trap 'rm -rf "$scratch_dir" "$tmp_dir"' EXIT""",
            """trap 'rm -rf "$scratch_dir" "$tmp_dir"; exit ${FORCE_RC:-0}' EXIT""",
        )
        self._assert_installer_rejected(ci3, "42")

        # 4. continue-on-error: true on Unix step and Unix job
        ci4 = self._clone_ci()
        vw.find_step(ci4["jobs"]["installer-unix-tests"], step_id="installer_sh_tests")["continue-on-error"] = True
        self._assert_installer_rejected(ci4, "continue-on-error")

        ci5 = self._clone_ci()
        ci5["jobs"]["installer-unix-tests"]["continue-on-error"] = True
        self._assert_installer_rejected(ci5, "continue-on-error")

        # 5. Windows WinPS 5.1 drops $LASTEXITCODE propagation
        ci6 = self._clone_ci()
        s6 = vw.find_step(ci6["jobs"]["installer-windows-tests"], step_id="installer_ps1_winps51")
        s6["run"] = s6["run"].replace("if ($rc -ne 0) { exit $rc }", "")
        self._assert_installer_rejected(ci6, "propagate non-zero $LASTEXITCODE")

        # 6. Windows WinPS 5.1 maps non-zero exit to exit 0
        ci7 = self._clone_ci()
        s7 = vw.find_step(ci7["jobs"]["installer-windows-tests"], step_id="installer_ps1_winps51")
        s7["run"] = s7["run"].replace("if ($rc -ne 0) { exit $rc }", "if ($rc -ne 0) { exit 0 }")
        self._assert_installer_rejected(ci7, "exit 0")

        # 7. Windows pwsh 7 sets ErrorActionPreference = "Continue"
        ci8 = self._clone_ci()
        s8 = vw.find_step(ci8["jobs"]["installer-windows-tests"], step_id="installer_ps1_pwsh7")
        s8["run"] = s8["run"].replace('$ErrorActionPreference = "Stop"', '$ErrorActionPreference = "Continue"')
        self._assert_installer_rejected(ci8, "ErrorActionPreference")

        # 8. Windows pwsh 7 swallows errors with catch {}
        ci9 = self._clone_ci()
        s9 = vw.find_step(ci9["jobs"]["installer-windows-tests"], step_id="installer_ps1_pwsh7")
        s9["run"] = s9["run"].replace("} finally {", "} catch { Write-Host 'ignored' } finally {")
        self._assert_installer_rejected(ci9, "catch")

        # 9. continue-on-error: true on Windows step and Windows job
        ci10 = self._clone_ci()
        vw.find_step(ci10["jobs"]["installer-windows-tests"], step_id="installer_ps1_pwsh7")["continue-on-error"] = True
        self._assert_installer_rejected(ci10, "continue-on-error")

        ci11 = self._clone_ci()
        ci11["jobs"]["installer-windows-tests"]["continue-on-error"] = "true"
        self._assert_installer_rejected(ci11, "continue-on-error")

    # --- Skipped job / skipped step mutants ---

    def test_rejects_skipped_jobs_and_steps(self) -> None:
        for job_id, expr in (
            ("installer-unix-tests", "false"),
            ("installer-unix-tests", "github.event_name == 'workflow_dispatch'"),
            ("installer-windows-tests", "false"),
        ):
            ci = self._clone_ci()
            ci["jobs"][job_id]["if"] = expr
            self._assert_installer_rejected(ci, "unconditionally")

        for job_id, step_id in (
            ("installer-unix-tests", "installer_sh_syntax"),
            ("installer-unix-tests", "installer_sh_tests"),
            ("installer-windows-tests", "installer_ps1_winps51"),
            ("installer-windows-tests", "installer_ps1_pwsh7"),
        ):
            ci = self._clone_ci()
            vw.find_step(ci["jobs"][job_id], step_id=step_id)["if"] = "false"
            self._assert_installer_rejected(ci, "unconditionally")

    # --- Timeouts, scratch hygiene, cc guard, scope honesty, and verify_workflows step ---

    def test_rejects_missing_or_unbounded_timeouts(self) -> None:
        for job_id in ("installer-unix-tests", "installer-windows-tests"):
            for bad_timeout in (None, 0, 90, True):
                ci = self._clone_ci()
                if bad_timeout is None:
                    ci["jobs"][job_id].pop("timeout-minutes", None)
                else:
                    ci["jobs"][job_id]["timeout-minutes"] = bad_timeout
                self._assert_installer_rejected(ci, "timeout-minutes")
                with self.assertRaises(AssertionError):
                    vw.check_shell_syntax("ci.yml", ci)

    def test_rejects_dev_shm_scratch_and_missing_cc_guard(self) -> None:
        # 1. Hardcoded /dev/shm scratch
        ci_shm = self._clone_ci()
        s_shm = vw.find_step(ci_shm["jobs"]["installer-unix-tests"], step_id="installer_sh_tests")
        s_shm["run"] = s_shm["run"].replace(
            'LAKEPORT_TEST_SCRATCH="$scratch_dir"',
            'LAKEPORT_TEST_SCRATCH="/dev/shm/lakeport-bad"',
        )
        self._assert_installer_rejected(ci_shm, "/dev/shm")

        # 2. Removing /dev/shm RUNNER_TEMP refusal (caught by behavioral Case 3!)
        ci_no_shm_guard = self._clone_ci()
        s_nos = vw.find_step(ci_no_shm_guard["jobs"]["installer-unix-tests"], step_id="installer_sh_tests")
        s_nos["run"] = s_nos["run"].replace("/dev/shm|/dev/shm/*", "/nonexistent-sentinel")
        self._assert_installer_rejected(ci_no_shm_guard, "/dev/shm")

        # 3. Removing cc presence check (caught by behavioral Case 4!)
        ci_no_cc = self._clone_ci()
        s_nocc = vw.find_step(ci_no_cc["jobs"]["installer-unix-tests"], step_id="installer_sh_tests")
        s_nocc["run"] = s_nocc["run"].replace("command -v cc >/dev/null\n", "")
        self._assert_installer_rejected(ci_no_cc, "cc is missing")

        # 4. Windows step drops -ScratchBase
        ci_win_no_scratch = self._clone_ci()
        s_ws = vw.find_step(ci_win_no_scratch["jobs"]["installer-windows-tests"], step_id="installer_ps1_winps51")
        s_ws["run"] = s_ws["run"].replace(" -ScratchBase $scratch", "")
        self._assert_installer_rejected(ci_win_no_scratch, "-ScratchBase")

    def test_rejects_scripts_verify_workflows_step_weakening(self) -> None:
        ci_omit = self._clone_ci()
        step = vw.find_step(ci_omit["jobs"]["scripts-and-manifests"], step_id="verify_workflows")
        step["run"] = step["run"].replace("python3 tests/workflows/test_verify_workflows.py\n", "")
        with self.assertRaises(AssertionError) as ctx:
            vw.verify_scripts_verify_workflows_step(ci_omit)
        self.assertIn("test_verify_workflows.py", str(ctx.exception))

        ci_or_true = self._clone_ci()
        step2 = vw.find_step(ci_or_true["jobs"]["scripts-and-manifests"], step_id="verify_workflows")
        step2["run"] = step2["run"].replace(
            "python3 tests/workflows/verify_workflows.py",
            "python3 tests/workflows/verify_workflows.py || true",
        )
        with self.assertRaises(AssertionError) as ctx2:
            vw.verify_scripts_verify_workflows_step(ci_or_true)
        self.assertIn("|| true", str(ctx2.exception))

        ci_skip = self._clone_ci()
        vw.find_step(ci_skip["jobs"]["scripts-and-manifests"], step_id="verify_workflows")["if"] = "false"
        with self.assertRaises(AssertionError) as ctx3:
            vw.verify_scripts_verify_workflows_step(ci_skip)
        self.assertIn("unconditionally", str(ctx3.exception))

    def test_rejects_scope_overclaim_and_sdk_or_publish(self) -> None:
        ci_unix_name = self._clone_ci()
        ci_unix_name["jobs"]["installer-unix-tests"]["name"] = "Full Unix Release Package Tests"
        self._assert_installer_rejected(ci_unix_name, "fixture scope")

        ci_win_name = self._clone_ci()
        ci_win_name["jobs"]["installer-windows-tests"]["name"] = "Full Windows CLI Release Tests"
        self._assert_installer_rejected(ci_win_name, "System32 PE")

        ci_unix_pub = self._clone_ci()
        s_u = vw.find_step(ci_unix_pub["jobs"]["installer-unix-tests"], step_id="installer_sh_tests")
        s_u["run"] += "\nnpm publish --dry-run\n"
        self._assert_installer_rejected(ci_unix_pub, "npm publish")

        ci_win_sdk = self._clone_ci()
        s_w = vw.find_step(ci_win_sdk["jobs"]["installer-windows-tests"], step_id="installer_ps1_pwsh7")
        s_w["run"] = "# install lean\n./elan-init.ps1\n" + s_w["run"]
        self._assert_installer_rejected(ci_win_sdk, "elan-init")

    # --- Release workflow timeout bounds (1..360), canary (1..300) vs CI bounds (1..60) ---

    def test_release_timeout_bounds_and_ci_canary_60min_cap(self) -> None:
        canary = vw.load_workflow(vw.CONSUMER_CANARY_WORKFLOW)
        rel = vw.load_workflow(vw.RELEASE_WORKFLOW)
        rel_target = vw.load_workflow(vw.RELEASE_TARGET_WORKFLOW)

        # Live workflows pass their respective timeout bounds.
        vw.check_shell_syntax("consumer-canary.yml", canary)
        vw.check_shell_syntax("release-cli.yml", rel)
        vw.check_shell_syntax("release-target.yml", rel_target)
        vw.verify_consumer_canary_workflow(canary)
        vw.verify_release_workflow(rel, self.work_dir, rel_target=rel_target)

        # consumer-canary.yml builds the release before exercising it: bounded at 300, not 60.
        canary_over = copy.deepcopy(canary)
        canary_over["jobs"]["canary"]["timeout-minutes"] = 301
        with self.assertRaises(AssertionError) as ctx_c:
            vw.check_shell_syntax("consumer-canary.yml", canary_over)
        self.assertIn("(1..300)", str(ctx_c.exception))

        # ci.yml must still reject timeout-minutes > 60.

        ci_over = self._clone_ci()
        ci_over["jobs"]["cli-and-lean-verify"]["timeout-minutes"] = 61
        with self.assertRaises(AssertionError) as ctx_ci:
            vw.check_shell_syntax("ci.yml", ci_over)
        self.assertIn("(1..60)", str(ctx_ci.exception))

        # release-target.yml accepts up to 360 (GitHub-hosted max), rejects 0, >360, missing, or bool.
        rt_ok = copy.deepcopy(rel_target)
        rt_ok["jobs"]["stage-50-closure"]["timeout-minutes"] = 360
        vw.check_shell_syntax("release-target.yml", rt_ok)

        for bad_t in (None, 0, 361, True):
            rt_bad = copy.deepcopy(rel_target)
            if bad_t is None:
                rt_bad["jobs"]["stage-50-closure"].pop("timeout-minutes", None)
            else:
                rt_bad["jobs"]["stage-50-closure"]["timeout-minutes"] = bad_t
            with self.assertRaises(AssertionError) as ctx_r:
                vw.check_shell_syntax("release-target.yml", rt_bad)
            self.assertIn("(1..360)", str(ctx_r.exception))

        # Reusable workflow caller job must not declare timeout-minutes directly.
        rel_caller_tmo = copy.deepcopy(rel)
        rel_caller_tmo["jobs"]["build-target"]["timeout-minutes"] = 60
        with self.assertRaises(AssertionError) as ctx_call:
            vw.check_shell_syntax("release-cli.yml", rel_caller_tmo)
        self.assertIn("reusable workflow call", str(ctx_call.exception))

        # Disallowed/retired runner labels (e.g. macos-13, self-hosted) are rejected.
        for bad_runner in ("macos-13", "self-hosted"):
            rel_bad_os = copy.deepcopy(rel)
            rel_bad_os["jobs"]["build-target"]["strategy"]["matrix"]["include"][2]["os"] = bad_runner
            with self.assertRaises(AssertionError) as ctx_os:
                vw.verify_release_workflow(rel_bad_os, self.work_dir, rel_target=rel_target)
            self.assertIn("disallowed/retired runner", str(ctx_os.exception))


if __name__ == "__main__":
    unittest.main(verbosity=2)
