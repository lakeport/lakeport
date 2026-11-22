#!/usr/bin/env python3
"""Static contract checks for scripts/install.ps1 (plus local pwsh AST/runtime when available).

Note on evidence class:
  Static checks here do NOT prove PowerShell runtime execution. Runtime execution
  requires running tests/installers/test_install_ps1.ps1 under PowerShell on Windows.
"""

from __future__ import annotations

import pathlib
import re
import shutil
import subprocess
import unittest


REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
INSTALL_PS1 = REPO_ROOT / "scripts" / "install.ps1"
PS1_TEST_SCRIPT = REPO_ROOT / "tests" / "installers" / "test_install_ps1.ps1"


class InstallPs1StaticAndLocalTest(unittest.TestCase):
    def setUp(self) -> None:
        self.src = INSTALL_PS1.read_text(encoding="utf-8")

    def test_repo_and_latest_release_url_contract(self) -> None:
        self.assertNotIn("lakeport-dev/lakeport", self.src, "Old repository slug must not remain")
        self.assertIn("https://github.com/lakeport/lakeport/releases", self.src)
        self.assertIn("$trimmed/latest/download", self.src)
        self.assertIn("$trimmed/download/$Ver", self.src)
        self.assertIn("latest/download", self.src)

    def test_security_inventory_and_transaction_guards_present(self) -> None:
        required_tokens = [
            "Assert-ValidVersion",
            "Get-ExpectedSha256",
            "Expand-VerifiedZip",
            "ExternalAttributes",
            "0xF000",
            "0x0400",
            "Assert-PeX64Binary",
            "OpenRead",
            "Test-CandidateInventoryAndSmoke",
            "Invoke-SmokeVersion",
            "CleanPath",
            "Acquire-InstallLock",
            "FileShare]::None",
            "Restore-InterruptedTransaction",
            "Restore-PreviousPointer",
            "oldPrevTarget",
            ".tx-journal.json",
            "[switch]$Rollback",
            "[switch]$NoModifyPath",
            "[switch]$DryRun",
            "Authenticode/publisher signature not verified",
            "NTFS does not provide a single-syscall atomic replacement",
        ]
        for tok in required_tokens:
            self.assertIn(tok, self.src, f"Missing expected guard/notice in install.ps1: {tok}")

        # Must not use Expand-Archive directly (uses canonical entry-by-entry extraction instead)
        self.assertNotRegex(self.src, r"(?m)^\s*Expand-Archive\b")

    def test_balanced_braces_and_no_old_partial_copy_pattern(self) -> None:
        # Ensure we do not have the old copy-lib-before-checking-bin pattern
        self.assertNotIn('Copy-Item -Path $_.FullName -Destination (Join-Path $installLib $_.Name)', self.src)
        self.assertEqual(self.src.count("{"), self.src.count("}"), "Unbalanced curly braces in install.ps1")

    def test_pwsh_ast_parse_if_available(self) -> None:
        pwsh = shutil.which("pwsh")
        if pwsh is None:
            self.skipTest("pwsh not installed on this host; PowerShell parse/runtime must be verified on Windows")
        cmd = [
            pwsh,
            "-NoProfile",
            "-Command",
            (
                f"$t=$null; $e=$null; "
                f"[System.Management.Automation.Language.Parser]::ParseFile('{INSTALL_PS1}', [ref]$t, [ref]$e) | Out-Null; "
                f"if ($e.Count -gt 0) {{ $e | Format-List; exit 1 }}"
            ),
        ]
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=30)
        self.assertEqual(r.returncode, 0, f"pwsh AST parse failed: {r.stdout}\n{r.stderr}")


if __name__ == "__main__":
    unittest.main(verbosity=2)
