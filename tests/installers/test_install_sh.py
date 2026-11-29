#!/usr/bin/env python3
"""Comprehensive end-to-end tests for the actual scripts/install.sh script.

Executes the real scripts/install.sh under sh, dash, and bash against synthetic
local archives, controlled local HTTP redirects, and fault-injected filesystem
failures inside an isolated disk-backed scratch directory (never /dev/shm and
never touching the caller's real HOME or shell profiles).
"""

from __future__ import annotations

import functools
import hashlib
import http.server
import io
import json
import os
import pathlib
import shutil
import signal
import socketserver
import stat
import struct
import subprocess
import sys
import tarfile
import tempfile
import threading
import time
import unittest


REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
INSTALL_SH = REPO_ROOT / "scripts" / "install.sh"


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: pathlib.Path) -> str:
    return sha256_bytes(path.read_bytes())


def detect_host_target() -> str:
    sys_name = os.uname().sysname
    mach = os.uname().machine
    os_part = {"Linux": "linux", "Darwin": "darwin"}.get(sys_name)
    arch_part = {"x86_64": "x64", "amd64": "x64", "aarch64": "arm64", "arm64": "arm64"}.get(mach)
    if not os_part or not arch_part:
        raise RuntimeError(f"Unsupported test host platform: {sys_name}/{mach}")
    return f"{os_part}-{arch_part}"


HOST_TARGET = detect_host_target()


def make_cli_script(
    version_label: str,
    expected_lib_token: str | None = None,
    version_exit: int = 0,
    empty_version: bool = False,
    setup_exit: int = 0,
    setup_marker: str | None = None,
) -> bytes:
    """Create a realistic fixture CLI executable that validates its companion ../lib/libfixture.so."""
    lines = ["#!/bin/sh", "set -eu"]
    if expected_lib_token is not None:
        lines.extend(
            [
                'SELF_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"',
                'LIB_FILE="$SELF_DIR/../lib/libfixture.so"',
                'if [ ! -f "$LIB_FILE" ]; then echo "missing companion libfixture.so" >&2; exit 41; fi',
                f'if ! grep -Fq "{expected_lib_token}" "$LIB_FILE"; then echo "libfixture ABI mismatch" >&2; exit 42; fi',
            ]
        )
    lines.append('case "${1:-}" in')
    lines.append("  --version)")
    if version_exit != 0:
        lines.append(f'    echo "simulated smoke failure for {version_label}" >&2')
        lines.append(f"    exit {version_exit}")
    elif empty_version:
        lines.append("    exit 0")
    else:
        lines.append(f'    printf "%s\\n" "lakeport {version_label}"')
        lines.append("    exit 0")
    lines.append("    ;;")
    lines.append("  setup)")
    if setup_marker is not None:
        lines.append(f'    printf "%s\\n" "$*" > "{setup_marker}"')
    lines.append(f'    echo "fixture setup args: $*"')
    lines.append(f"    exit {setup_exit}")
    lines.append("    ;;")
    lines.append("  *)")
    lines.append('    echo "usage: lakeport [--version|setup ...]"')
    lines.append("    exit 0")
    lines.append("    ;;")
    lines.append("esac")
    return ("\n".join(lines) + "\n").encode("utf-8")


def make_init_script(help_exit: int = 0) -> bytes:
    return (
        "#!/bin/sh\n"
        'if [ "${1:-}" = "--help" ]; then\n'
        f'  echo "lakeport-init fixture help"\n'
        f"  exit {help_exit}\n"
        "fi\n"
        "exit 0\n"
    ).encode("utf-8")


def build_tar_gz(dest: pathlib.Path, entries: list[tuple[str, bytes | None, dict]]) -> str:
    """Build a .tar.gz archive with explicit TarInfo control and return its SHA-256."""
    dest.parent.mkdir(parents=True, exist_ok=True)
    with tarfile.open(dest, "w:gz") as tf:
        for name, data, opts in entries:
            ti = tarfile.TarInfo(name=name)
            ttype = opts.get("type", tarfile.REGTYPE)
            ti.type = ttype
            ti.mode = opts.get("mode", 0o755 if ttype == tarfile.DIRTYPE else 0o644)
            if "linkname" in opts:
                ti.linkname = opts["linkname"]
            if ttype == tarfile.REGTYPE:
                payload = data if data is not None else b""
                ti.size = len(payload)
                tf.addfile(ti, io.BytesIO(payload))
            else:
                ti.size = 0
                tf.addfile(ti)
    return sha256_file(dest)


def write_valid_release(
    release_dir: pathlib.Path,
    version: str,
    target: str = HOST_TARGET,
    version_label: str = "1.0.0-fixture",
    lib_bytes: bytes = b"LIBFIXTURE-TOKEN-v1\n",
    expected_lib_token: str | None = "LIBFIXTURE-TOKEN-v1",
    include_init: bool = True,
    init_help_exit: int = 0,
    version_exit: int = 0,
    empty_version: bool = False,
    setup_exit: int = 0,
    setup_marker: str | None = None,
    also_latest_alias: bool = True,
    extra_entries: list[tuple[str, bytes | None, dict]] | None = None,
) -> dict[str, str]:
    """Create a valid release archive + SHA256SUMS.txt and return file hashes."""
    release_dir.mkdir(parents=True, exist_ok=True)
    cli_bytes = make_cli_script(
        version_label=version_label,
        expected_lib_token=expected_lib_token,
        version_exit=version_exit,
        empty_version=empty_version,
        setup_exit=setup_exit,
        setup_marker=setup_marker,
    )
    entries: list[tuple[str, bytes | None, dict]] = [
        ("bin", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
        ("bin/lakeport", cli_bytes, {"type": tarfile.REGTYPE, "mode": 0o755}),
        ("lib", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
        ("lib/libfixture.so", lib_bytes, {"type": tarfile.REGTYPE, "mode": 0o644}),
    ]
    if include_init:
        entries.append(("bin/lakeport-init", make_init_script(init_help_exit), {"type": tarfile.REGTYPE, "mode": 0o755}))
    if extra_entries:
        entries.extend(extra_entries)

    ver_name = f"lakeport-{version}-{target}.tar.gz"
    ver_path = release_dir / ver_name
    ver_sha = build_tar_gz(ver_path, entries)
    sums = [f"{ver_sha}  {ver_name}"]

    if also_latest_alias:
        latest_name = f"lakeport-{target}.tar.gz"
        latest_path = release_dir / latest_name
        shutil.copy2(ver_path, latest_path)
        sums.append(f"{ver_sha}  {latest_name}")

    (release_dir / "SHA256SUMS.txt").write_text("\n".join(sums) + "\n", encoding="utf-8")
    return {
        "archive_name": ver_name,
        "archive_sha": ver_sha,
        "cli_sha": sha256_bytes(cli_bytes),
        "lib_sha": sha256_bytes(lib_bytes),
    }


def make_fake_elf(machine_le: int) -> bytes:
    """Build a minimal 64-byte ELF64 little-endian header with a specific e_machine."""
    hdr = bytearray(64)
    hdr[0:4] = b"\x7fELF"
    hdr[4] = 2  # ELFCLASS64
    hdr[5] = 1  # ELFDATA2LSB
    hdr[6] = 1  # EV_CURRENT
    struct.pack_into("<H", hdr, 16, 2)  # ET_EXEC
    struct.pack_into("<H", hdr, 18, machine_le)
    return bytes(hdr)


def make_scratch_root() -> pathlib.Path:
    env_root = os.environ.get("LAKEPORT_TEST_SCRATCH")
    if env_root:
        base = pathlib.Path(env_root)
    else:
        base = pathlib.Path.home() / ".cache" / "lakeport" / "tasks" / "installer-tests"
    if str(base).startswith("/dev/shm"):
        raise RuntimeError(f"Refusing /dev/shm scratch path: {base}")
    base.mkdir(parents=True, exist_ok=True)
    return pathlib.Path(tempfile.mkdtemp(prefix="run-", dir=str(base)))


class InstallShTestCase(unittest.TestCase):
    def setUp(self) -> None:
        self.root = make_scratch_root()
        self.tmp_dir = self.root / "tmp"
        self.tmp_dir.mkdir(parents=True, exist_ok=True)
        self.iso_home = self.root / "isolated-home"
        self.iso_home.mkdir(parents=True, exist_ok=True)

    def tearDown(self) -> None:
        if self.root.exists():
            shutil.rmtree(self.root, ignore_errors=True)

    def _base_env(self, extra_env: dict[str, str] | None = None) -> dict[str, str]:
        env = {
            "PATH": os.environ.get("PATH", "/usr/bin:/bin"),
            "HOME": str(self.iso_home),
            "XDG_CACHE_HOME": str(self.root / "xdg-cache"),
            "TMPDIR": str(self.tmp_dir),
            "SHELL": "/bin/sh",
            "LC_ALL": "C",
        }
        if extra_env:
            env.update(extra_env)
        return env

    def run_installer(
        self,
        args: list[str],
        shell: str = "sh",
        extra_env: dict[str, str] | None = None,
        via_stdin: bool = False,
        cwd: pathlib.Path | None = None,
    ) -> subprocess.CompletedProcess[str]:
        env = self._base_env(extra_env)
        cwd_str = str(cwd) if cwd is not None else None
        if via_stdin:
            script_text = INSTALL_SH.read_text(encoding="utf-8")
            cmd = [shell, "-s", "--", *args]
            return subprocess.run(cmd, input=script_text, capture_output=True, text=True, env=env, cwd=cwd_str, timeout=30)
        cmd = [shell, str(INSTALL_SH), *args]
        return subprocess.run(cmd, capture_output=True, text=True, env=env, cwd=cwd_str, timeout=30)

    def assert_no_orphan_temps(self, prefix: pathlib.Path) -> None:
        leftovers = []
        if prefix.exists():
            for p in prefix.rglob("*"):
                name = p.name
                if (
                    name.startswith(".staging.")
                    or name.startswith(".current.next.")
                    or name.startswith(".previous.next.")
                    or name.startswith(".legacy-backup.")
                    or name.endswith(".tmp")
                    or name == ".tx-journal"
                    or name == ".install.lock"
                ):
                    leftovers.append(str(p))
        if self.tmp_dir.exists():
            for p in self.tmp_dir.iterdir():
                if p.name.startswith("lakeport-install."):
                    leftovers.append(str(p))
        self.assertEqual(leftovers, [], f"Orphan temp/lock/journal files remain: {leftovers}")

    def seed_legacy_prefix(self, prefix: pathlib.Path) -> tuple[str, str]:
        (prefix / "bin").mkdir(parents=True, exist_ok=True)
        (prefix / "lib").mkdir(parents=True, exist_ok=True)
        cli = prefix / "bin" / "lakeport"
        lib = prefix / "lib" / "libfixture.so"
        cli.write_bytes(make_cli_script("old-fixture", expected_lib_token="OLD-LIB-v0"))
        cli.chmod(0o755)
        lib.write_bytes(b"OLD-LIB-v0\n")
        return sha256_file(cli), sha256_file(lib)

    # 1. Shell syntax & advertised curl|sh compatibility
    def test_shell_syntax_and_stdin_pipe(self) -> None:
        for shell in ("sh", "dash", "bash"):
            if shutil.which(shell) is None:
                continue
            r = subprocess.run([shell, "-n", str(INSTALL_SH)], capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, f"{shell} -n failed: {r.stderr}")

        # Verify advertised `curl ... | sh -s -- --dry-run --no-modify-path` path
        r_pipe = self.run_installer(["--dry-run", "--no-modify-path"], shell="sh", via_stdin=True)
        self.assertEqual(r_pipe.returncode, 0, r_pipe.stderr)
        self.assertIn(
            f"https://github.com/lakeport/lakeport/releases/latest/download/lakeport-{HOST_TARGET}.tar.gz",
            r_pipe.stdout,
        )

    # 2. --dry-run no-mutation & URL construction
    def test_dry_run_no_mutation_and_urls(self) -> None:
        prefix = self.root / "never-created-prefix"
        # Default latest route
        r1 = self.run_installer(["--dir", str(prefix), "--dry-run", "--no-modify-path"])
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertIn(
            f"Archive URL:   https://github.com/lakeport/lakeport/releases/latest/download/lakeport-{HOST_TARGET}.tar.gz",
            r1.stdout,
        )
        self.assertIn(
            "Checksums URL: https://github.com/lakeport/lakeport/releases/latest/download/SHA256SUMS.txt",
            r1.stdout,
        )
        self.assertFalse(prefix.exists(), "--dry-run must not create install root")
        self.assertEqual(list(self.iso_home.iterdir()), [], "--dry-run must not touch HOME")

        # Explicit version route
        r2 = self.run_installer(["--version", "v1.4.2", "--dir", str(prefix), "--dry-run", "--no-modify-path"])
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertIn(
            f"Archive URL:   https://github.com/lakeport/lakeport/releases/download/v1.4.2/lakeport-v1.4.2-{HOST_TARGET}.tar.gz",
            r2.stdout,
        )
        self.assertFalse(prefix.exists())

        # Legacy base URL ending in /releases/download normalizes latest properly
        r3 = self.run_installer(
            [
                "--version",
                "latest",
                "--base-url",
                "https://github.com/lakeport/lakeport/releases/download",
                "--dir",
                str(prefix),
                "--dry-run",
                "--no-modify-path",
            ]
        )
        self.assertEqual(r3.returncode, 0, r3.stderr)
        self.assertIn(
            f"Archive URL:   https://github.com/lakeport/lakeport/releases/latest/download/lakeport-{HOST_TARGET}.tar.gz",
            r3.stdout,
        )

        # Invalid version token rejected even in dry-run
        r4 = self.run_installer(["--version", "../evil", "--dir", str(prefix), "--dry-run", "--no-modify-path"])
        self.assertNotEqual(r4.returncode, 0)
        self.assertFalse(prefix.exists())

    # 3. Platform & macOS Rosetta 2 detection
    def test_platform_and_rosetta_detection(self) -> None:
        mock_bin = self.root / "mock-bin"
        mock_bin.mkdir()

        def run_with_fake_uname(sys_s: str, mach_m: str, translated: str = "0") -> subprocess.CompletedProcess[str]:
            (mock_bin / "uname").write_text(
                f'#!/bin/sh\nif [ "$1" = "-s" ]; then echo "{sys_s}"; else echo "{mach_m}"; fi\n',
                encoding="utf-8",
            )
            (mock_bin / "uname").chmod(0o755)
            (mock_bin / "sysctl").write_text(
                f'#!/bin/sh\necho "{translated}"\n',
                encoding="utf-8",
            )
            (mock_bin / "sysctl").chmod(0o755)
            env = {"PATH": f"{mock_bin}:{os.environ.get('PATH', '/usr/bin:/bin')}"}
            return self.run_installer(["--dry-run", "--no-modify-path"], extra_env=env)

        r_ros = run_with_fake_uname("Darwin", "x86_64", translated="1")
        self.assertEqual(r_ros.returncode, 0, r_ros.stderr)
        self.assertIn("Platform:      darwin-arm64", r_ros.stdout)
        self.assertIn("Rosetta 2", r_ros.stderr)

        r_intel = run_with_fake_uname("Darwin", "x86_64", translated="0")
        self.assertEqual(r_intel.returncode, 0, r_intel.stderr)
        self.assertIn("Platform:      darwin-x64", r_intel.stdout)

        r_arm = run_with_fake_uname("Linux", "aarch64")
        self.assertEqual(r_arm.returncode, 0, r_arm.stderr)
        self.assertIn("Platform:      linux-arm64", r_arm.stdout)

        r_bad_os = run_with_fake_uname("FreeBSD", "x86_64")
        self.assertEqual(r_bad_os.returncode, 2)

        r_bad_arch = run_with_fake_uname("Linux", "riscv64")
        self.assertEqual(r_bad_arch.returncode, 2)

    # 4. Fresh valid install under sh, dash, bash + flat & versioned file:// layouts
    def test_fresh_valid_install_all_shells_and_flat_file_layout(self) -> None:
        rel_flat = self.root / "release-flat"
        info = write_valid_release(rel_flat, version="v1.0.0", version_label="1.0.0-fresh")

        for shell in ("sh", "dash", "bash"):
            if shutil.which(shell) is None:
                continue
            prefix = self.root / f"fresh-{shell}"
            r = self.run_installer(
                [
                    "--version",
                    "v1.0.0",
                    "--dir",
                    str(prefix),
                    "--base-url",
                    f"file://{rel_flat}",
                    "--no-modify-path",
                ],
                shell=shell,
            )
            self.assertEqual(r.returncode, 0, f"{shell} failed: {r.stdout}\n{r.stderr}")
            self.assertIn("Installed: lakeport 1.0.0-fresh", r.stdout)
            self.assertIn("publisher signature not verified", r.stdout)
            self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), info["cli_sha"])
            self.assertEqual(sha256_file(prefix / "lib" / "libfixture.so"), info["lib_sha"])
            self.assertTrue((prefix / "current").is_symlink())
            self.assertTrue((prefix / "bin").is_symlink())
            self.assertTrue((prefix / "lib").is_symlink())
            self.assert_no_orphan_temps(prefix)
            # Isolated profile must NOT be modified when --no-modify-path is passed
            self.assertFalse((self.iso_home / ".profile").exists())

    # 5. Valid upgrade (v1 -> v2) and explicit --rollback restoring exact v1 hashes
    def test_upgrade_and_explicit_rollback_exact_hashes(self) -> None:
        rel_root = self.root / "releases"
        v1 = write_valid_release(
            rel_root / "v1.0.0",
            version="v1.0.0",
            version_label="1.0.0",
            lib_bytes=b"LIBFIXTURE-TOKEN-v1\n",
            expected_lib_token="LIBFIXTURE-TOKEN-v1",
        )
        v2 = write_valid_release(
            rel_root / "v2.0.0",
            version="v2.0.0",
            version_label="2.0.0",
            lib_bytes=b"LIBFIXTURE-TOKEN-v2\n",
            expected_lib_token="LIBFIXTURE-TOKEN-v2",
        )

        prefix = self.root / "upgrade-prefix"
        r1 = self.run_installer(
            ["--version", "v1.0.0", "--dir", str(prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"]
        )
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), v1["cli_sha"])
        self.assertEqual(sha256_file(prefix / "lib" / "libfixture.so"), v1["lib_sha"])

        # Rollback before any upgrade must fail cleanly with no mutation
        r_rb_fail = self.run_installer(["--rollback", "--dir", str(prefix), "--no-modify-path"])
        self.assertNotEqual(r_rb_fail.returncode, 0)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), v1["cli_sha"])

        # Upgrade to v2
        r2 = self.run_installer(
            ["--version", "v2.0.0", "--dir", str(prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"]
        )
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertIn("Installed: lakeport 2.0.0", r2.stdout)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), v2["cli_sha"])
        self.assertEqual(sha256_file(prefix / "lib" / "libfixture.so"), v2["lib_sha"])
        self.assertTrue((prefix / "previous").is_symlink())
        self.assert_no_orphan_temps(prefix)

        # Rollback dry-run must not mutate active v2
        r_rb_dry = self.run_installer(["--rollback", "--dry-run", "--dir", str(prefix)])
        self.assertEqual(r_rb_dry.returncode, 0, r_rb_dry.stderr)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), v2["cli_sha"])

        # Explicit rollback restores EXACT v1 CLI and library hashes
        r_rb = self.run_installer(["--rollback", "--dir", str(prefix), "--no-modify-path"])
        self.assertEqual(r_rb.returncode, 0, r_rb.stderr)
        self.assertIn("Rolled back to: lakeport 1.0.0", r_rb.stdout)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), v1["cli_sha"])
        self.assertEqual(sha256_file(prefix / "lib" / "libfixture.so"), v1["lib_sha"])
        self.assert_no_orphan_temps(prefix)

    # 6. Legacy real-directory prefix upgrade + rollback back to exact legacy hashes
    def test_legacy_prefix_upgrade_and_rollback(self) -> None:
        prefix = self.root / "legacy-upgrade"
        old_cli_sha, old_lib_sha = self.seed_legacy_prefix(prefix)

        rel_root = self.root / "releases"
        v2 = write_valid_release(
            rel_root / "v2.0.0",
            version="v2.0.0",
            version_label="2.0.0-migrated",
            lib_bytes=b"LIBFIXTURE-TOKEN-v2\n",
            expected_lib_token="LIBFIXTURE-TOKEN-v2",
        )

        r = self.run_installer(
            ["--version", "v2.0.0", "--dir", str(prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"]
        )
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), v2["cli_sha"])
        self.assertEqual(sha256_file(prefix / "lib" / "libfixture.so"), v2["lib_sha"])
        self.assert_no_orphan_temps(prefix)

        # Rollback restores exact legacy binaries and libraries
        r_rb = self.run_installer(["--rollback", "--dir", str(prefix), "--no-modify-path"])
        self.assertEqual(r_rb.returncode, 0, r_rb.stderr)
        self.assertIn("Rolled back to: lakeport old-fixture", r_rb.stdout)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), old_cli_sha)
        self.assertEqual(sha256_file(prefix / "lib" / "libfixture.so"), old_lib_sha)
        self.assert_no_orphan_temps(prefix)

    # 7. Exact parent reproducer: checksum-valid archive with ONLY lib/libfixture.so and NO bin/lakeport
    def test_missing_cli_does_not_mutate_legacy_or_profile(self) -> None:
        prefix = self.root / "missing-cli-prefix"
        old_cli_sha, old_lib_sha = self.seed_legacy_prefix(prefix)

        profile = self.iso_home / ".profile"
        profile.write_text("# original profile\n", encoding="utf-8")
        orig_profile_sha = sha256_file(profile)

        rel_dir = self.root / "releases" / "vtest"
        arch = rel_dir / f"lakeport-vtest-{HOST_TARGET}.tar.gz"
        arch_sha = build_tar_gz(
            arch,
            [
                ("lib", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
                ("lib/libfixture.so", b"NEW-LIB-ONLY-NO-CLI\n", {"type": tarfile.REGTYPE, "mode": 0o644}),
            ],
        )
        (rel_dir / "SHA256SUMS.txt").write_text(f"{arch_sha}  {arch.name}\n", encoding="utf-8")

        # Deliberately omit --no-modify-path (using isolated fake HOME) to prove profile is untouched on failure
        r = self.run_installer(
            ["--version", "vtest", "--dir", str(prefix), "--base-url", f"file://{self.root}/releases"]
        )
        self.assertNotEqual(r.returncode, 0, "Missing bin/lakeport archive must fail")
        self.assertIn("bin/lakeport", r.stderr)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), old_cli_sha)
        self.assertEqual(sha256_file(prefix / "lib" / "libfixture.so"), old_lib_sha)
        self.assertEqual(sha256_file(profile), orig_profile_sha, "Shell profile must not be mutated on failure")
        # Old CLI must still execute cleanly with its old lib
        old_run = subprocess.run([str(prefix / "bin" / "lakeport"), "--version"], capture_output=True, text=True)
        self.assertEqual(old_run.returncode, 0)
        self.assertIn("old-fixture", old_run.stdout)
        self.assert_no_orphan_temps(prefix)

    # 8. Missing required library inventory & wrong platform/manifest checks
    def test_missing_library_inventory_and_wrong_platform(self) -> None:
        prefix = self.root / "inv-prefix"
        old_cli_sha, old_lib_sha = self.seed_legacy_prefix(prefix)

        # Case A: archive has bin/lakeport but lacks lib/ directory completely
        rel_a = self.root / "rel-no-lib-dir" / "v2"
        arch_a = rel_a / f"lakeport-v2-{HOST_TARGET}.tar.gz"
        sha_a = build_tar_gz(
            arch_a,
            [
                ("bin", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
                ("bin/lakeport", make_cli_script("2.0", expected_lib_token=None), {"type": tarfile.REGTYPE, "mode": 0o755}),
            ],
        )
        (rel_a / "SHA256SUMS.txt").write_text(f"{sha_a}  {arch_a.name}\n", encoding="utf-8")
        ra = self.run_installer(
            ["--version", "v2", "--dir", str(prefix), "--base-url", f"file://{self.root}/rel-no-lib-dir", "--no-modify-path"]
        )
        self.assertNotEqual(ra.returncode, 0)
        self.assertIn("lib/", ra.stderr)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), old_cli_sha)
        self.assertEqual(sha256_file(prefix / "lib" / "libfixture.so"), old_lib_sha)

        # Case B: archive with empty lib/ and a self-contained binary MUST succeed
        # (no arbitrary non-empty lib/*.so* heuristic; real dynamic deps are enforced by ldd/otool/smoke)
        empty_lib_prefix = self.root / "empty-lib-ok-prefix"
        rel_b = self.root / "rel-empty-lib" / "v2"
        arch_b = rel_b / f"lakeport-v2-{HOST_TARGET}.tar.gz"
        empty_cli = make_cli_script("2.0-empty-lib", expected_lib_token=None)
        sha_b = build_tar_gz(
            arch_b,
            [
                ("bin", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
                ("bin/lakeport", empty_cli, {"type": tarfile.REGTYPE, "mode": 0o755}),
                ("lib", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
            ],
        )
        (rel_b / "SHA256SUMS.txt").write_text(f"{sha_b}  {arch_b.name}\n", encoding="utf-8")
        rb = self.run_installer(
            ["--version", "v2", "--dir", str(empty_lib_prefix), "--base-url", f"file://{self.root}/rel-empty-lib", "--no-modify-path"]
        )
        self.assertEqual(rb.returncode, 0, rb.stderr)
        self.assertEqual(sha256_file(empty_lib_prefix / "bin" / "lakeport"), sha256_bytes(empty_cli))
        self.assert_no_orphan_temps(empty_lib_prefix)

        # Case C: MANIFEST.sha256 declares a missing required library
        rel_c = self.root / "rel-manifest-missing-lib" / "v2"
        cli_bytes = make_cli_script("2.0", expected_lib_token=None)
        lib_bytes = b"LIBFIXTURE-TOKEN-v2\n"
        manifest_txt = (
            f"{sha256_bytes(cli_bytes)}  bin/lakeport\n"
            f"{sha256_bytes(lib_bytes)}  lib/libfixture.so\n"
            f"{'a' * 64}  lib/librequired-missing.so\n"
        ).encode("utf-8")
        arch_c = rel_c / f"lakeport-v2-{HOST_TARGET}.tar.gz"
        sha_c = build_tar_gz(
            arch_c,
            [
                ("bin", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
                ("bin/lakeport", cli_bytes, {"type": tarfile.REGTYPE, "mode": 0o755}),
                ("lib", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
                ("lib/libfixture.so", lib_bytes, {"type": tarfile.REGTYPE, "mode": 0o644}),
                ("MANIFEST.sha256", manifest_txt, {"type": tarfile.REGTYPE, "mode": 0o644}),
            ],
        )
        (rel_c / "SHA256SUMS.txt").write_text(f"{sha_c}  {arch_c.name}\n", encoding="utf-8")
        rc = self.run_installer(
            ["--version", "v2", "--dir", str(prefix), "--base-url", f"file://{self.root}/rel-manifest-missing-lib", "--no-modify-path"]
        )
        self.assertNotEqual(rc.returncode, 0)
        self.assertIn("lib/librequired-missing.so", rc.stderr)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), old_cli_sha)
        self.assertEqual(sha256_file(prefix / "lib" / "libfixture.so"), old_lib_sha)

        # Case D: checksums.json with wrong target / status=unbuilt
        rel_d = self.root / "rel-unbuilt" / "v2"
        bad_csum = json.dumps(
            {
                "schema": "lakeport.cli-checksums/1",
                "target": HOST_TARGET,
                "status": "unbuilt",
                "files": {"bin/lakeport": sha256_bytes(cli_bytes)},
            },
            indent=2,
        ).encode("utf-8")
        arch_d = rel_d / f"lakeport-v2-{HOST_TARGET}.tar.gz"
        sha_d = build_tar_gz(
            arch_d,
            [
                ("bin", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
                ("bin/lakeport", cli_bytes, {"type": tarfile.REGTYPE, "mode": 0o755}),
                ("lib", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
                ("lib/libfixture.so", lib_bytes, {"type": tarfile.REGTYPE, "mode": 0o644}),
                ("checksums.json", bad_csum, {"type": tarfile.REGTYPE, "mode": 0o644}),
            ],
        )
        (rel_d / "SHA256SUMS.txt").write_text(f"{sha_d}  {arch_d.name}\n", encoding="utf-8")
        rd = self.run_installer(
            ["--version", "v2", "--dir", str(prefix), "--base-url", f"file://{self.root}/rel-unbuilt", "--no-modify-path"]
        )
        self.assertNotEqual(rd.returncode, 0)
        self.assertIn("unbuilt", rd.stderr)

        # Case E: wrong-architecture ELF binary (aarch64 on linux-x64 or x86_64 on linux-arm64)
        wrong_machine = 183 if HOST_TARGET == "linux-x64" else 62
        rel_e = self.root / "rel-wrong-elf" / "v2"
        arch_e = rel_e / f"lakeport-v2-{HOST_TARGET}.tar.gz"
        sha_e = build_tar_gz(
            arch_e,
            [
                ("bin", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
                ("bin/lakeport", make_fake_elf(wrong_machine), {"type": tarfile.REGTYPE, "mode": 0o755}),
                ("lib", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
                ("lib/libfixture.so", lib_bytes, {"type": tarfile.REGTYPE, "mode": 0o644}),
            ],
        )
        (rel_e / "SHA256SUMS.txt").write_text(f"{sha_e}  {arch_e.name}\n", encoding="utf-8")
        re_res = self.run_installer(
            ["--version", "v2", "--dir", str(prefix), "--base-url", f"file://{self.root}/rel-wrong-elf", "--no-modify-path"]
        )
        self.assertNotEqual(re_res.returncode, 0)
        self.assertIn("ELF", re_res.stderr)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), old_cli_sha)
        self.assertEqual(sha256_file(prefix / "lib" / "libfixture.so"), old_lib_sha)

        # Case F: unknown binary format garbage is rejected fail-closed before execution
        rel_f = self.root / "rel-unknown-bin" / "v2"
        arch_f = rel_f / f"lakeport-v2-{HOST_TARGET}.tar.gz"
        sha_f = build_tar_gz(
            arch_f,
            [
                ("bin", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
                ("bin/lakeport", b"NOT-A-VALID-BINARY-OR-SCRIPT-HEADER-0123456789\n", {"type": tarfile.REGTYPE, "mode": 0o755}),
                ("lib", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
            ],
        )
        (rel_f / "SHA256SUMS.txt").write_text(f"{sha_f}  {arch_f.name}\n", encoding="utf-8")
        rf_res = self.run_installer(
            ["--version", "v2", "--dir", str(prefix), "--base-url", f"file://{self.root}/rel-unknown-bin", "--no-modify-path"]
        )
        self.assertNotEqual(rf_res.returncode, 0)
        self.assertIn("unsupported or corrupt binary format", rf_res.stderr)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), old_cli_sha)
        self.assertEqual(sha256_file(prefix / "lib" / "libfixture.so"), old_lib_sha)
        self.assert_no_orphan_temps(prefix)

    # 9. Tampered hash, zero hash, conflicting duplicate hashes, and truncated archive
    def test_tampered_checksums_and_truncated_archive(self) -> None:
        prefix = self.root / "integrity-prefix"
        old_cli_sha, old_lib_sha = self.seed_legacy_prefix(prefix)

        # Tampered SHA-256
        rel_bad = self.root / "rel-tampered" / "v2"
        info = write_valid_release(rel_bad, version="v2", version_label="2.0")
        (rel_bad / "SHA256SUMS.txt").write_text(f"{'f' * 64}  {info['archive_name']}\n", encoding="utf-8")
        r1 = self.run_installer(
            ["--version", "v2", "--dir", str(prefix), "--base-url", f"file://{self.root}/rel-tampered", "--no-modify-path"]
        )
        self.assertNotEqual(r1.returncode, 0)
        self.assertIn("SHA-256 verification FAILED", r1.stderr)

        # All-zeros placeholder hash
        (rel_bad / "SHA256SUMS.txt").write_text(f"{'0' * 64}  {info['archive_name']}\n", encoding="utf-8")
        r2 = self.run_installer(
            ["--version", "v2", "--dir", str(prefix), "--base-url", f"file://{self.root}/rel-tampered", "--no-modify-path"]
        )
        self.assertNotEqual(r2.returncode, 0)

        # Conflicting duplicate SHA-256 entries
        (rel_bad / "SHA256SUMS.txt").write_text(
            f"{info['archive_sha']}  {info['archive_name']}\n{'a' * 64}  {info['archive_name']}\n",
            encoding="utf-8",
        )
        r3 = self.run_installer(
            ["--version", "v2", "--dir", str(prefix), "--base-url", f"file://{self.root}/rel-tampered", "--no-modify-path"]
        )
        self.assertNotEqual(r3.returncode, 0)
        self.assertIn("conflicting duplicate", r3.stderr)

        # Truncated archive WITH matching SHA-256 (proves tar integrity is still enforced!)
        rel_trunc = self.root / "rel-trunc" / "v2"
        info_t = write_valid_release(rel_trunc, version="v2", version_label="2.0")
        arch_path = rel_trunc / info_t["archive_name"]
        raw = arch_path.read_bytes()
        arch_path.write_bytes(raw[: max(10, len(raw) // 3)])
        trunc_sha = sha256_file(arch_path)
        (rel_trunc / "SHA256SUMS.txt").write_text(f"{trunc_sha}  {arch_path.name}\n", encoding="utf-8")
        r4 = self.run_installer(
            ["--version", "v2", "--dir", str(prefix), "--base-url", f"file://{self.root}/rel-trunc", "--no-modify-path"]
        )
        self.assertNotEqual(r4.returncode, 0)
        self.assertIn("corrupt or truncated", r4.stderr)

        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), old_cli_sha)
        self.assertEqual(sha256_file(prefix / "lib" / "libfixture.so"), old_lib_sha)
        self.assert_no_orphan_temps(prefix)

    # 10. Path traversal, symlink escape, hardlink escape, FIFO, setuid, and duplicate entries
    def test_archive_escape_and_malformed_entries_rejected(self) -> None:
        prefix = self.root / "escape-prefix"
        old_cli_sha, old_lib_sha = self.seed_legacy_prefix(prefix)
        escape_canary = self.root / "ESCAPE_CANARY.txt"
        base_entries: list[tuple[str, bytes | None, dict]] = [
            ("bin", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
            ("bin/lakeport", make_cli_script("2.0", expected_lib_token="T"), {"type": tarfile.REGTYPE, "mode": 0o755}),
            ("lib", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
            ("lib/libfixture.so", b"T\n", {"type": tarfile.REGTYPE, "mode": 0o644}),
        ]

        hostile_cases: list[tuple[str, list[tuple[str, bytes | None, dict]], str]] = [
            (
                "traversal",
                base_entries + [("bin/../../ESCAPE_CANARY.txt", b"pwn", {"type": tarfile.REGTYPE, "mode": 0o644})],
                "traversal",
            ),
            (
                "absolute-path",
                base_entries + [(str(escape_canary), b"pwn", {"type": tarfile.REGTYPE, "mode": 0o644})],
                "unsafe tar path",
            ),
            (
                "backslash-path",
                base_entries + [("lib\\evil.so", b"pwn", {"type": tarfile.REGTYPE, "mode": 0o644})],
                "unsafe tar path",
            ),
            (
                "symlink-escape",
                base_entries
                + [
                    ("lib/evil-link", None, {"type": tarfile.SYMTYPE, "linkname": str(escape_canary)}),
                ],
                "symlink",
            ),
            (
                "hardlink-escape",
                base_entries
                + [
                    ("lib/hard-link", None, {"type": tarfile.LNKTYPE, "linkname": "bin/lakeport"}),
                ],
                "hardlink",
            ),
            (
                "fifo-special",
                base_entries + [("lib/evil-fifo", None, {"type": tarfile.FIFOTYPE, "mode": 0o644})],
                "special-file",
            ),
            (
                "setuid-bit",
                [
                    ("bin", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
                    ("bin/lakeport", make_cli_script("2.0", expected_lib_token="T"), {"type": tarfile.REGTYPE, "mode": 0o4755}),
                    ("lib", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
                    ("lib/libfixture.so", b"T\n", {"type": tarfile.REGTYPE, "mode": 0o644}),
                ],
                "setuid",
            ),
            (
                "duplicate-normalized",
                base_entries
                + [("./bin/lakeport", make_cli_script("2.0-dup", expected_lib_token="T"), {"type": tarfile.REGTYPE, "mode": 0o755})],
                "duplicate",
            ),
            (
                "unexpected-top-level",
                base_entries + [("etc/passwd", b"x", {"type": tarfile.REGTYPE, "mode": 0o644})],
                "outside bin/ and lib/",
            ),
        ]

        for label, entries, expected_err in hostile_cases:
            with self.subTest(case=label):
                rel = self.root / f"hostile-{label}" / "v2"
                arch = rel / f"lakeport-v2-{HOST_TARGET}.tar.gz"
                sha = build_tar_gz(arch, entries)
                (rel / "SHA256SUMS.txt").write_text(f"{sha}  {arch.name}\n", encoding="utf-8")
                r = self.run_installer(
                    ["--version", "v2", "--dir", str(prefix), "--base-url", f"file://{self.root}/hostile-{label}", "--no-modify-path"]
                )
                self.assertNotEqual(r.returncode, 0, f"{label} should have been rejected")
                self.assertIn(expected_err, r.stderr, f"{label} stderr: {r.stderr}")
                self.assertFalse(escape_canary.exists(), f"{label} escaped staging!")
                self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), old_cli_sha)
                self.assertEqual(sha256_file(prefix / "lib" / "libfixture.so"), old_lib_sha)
                self.assert_no_orphan_temps(prefix)

    # 11. Failed candidate smoke test leaves old generation untouched
    def test_failed_candidate_smoke_preserves_old_generation(self) -> None:
        prefix = self.root / "smoke-fail-prefix"
        old_cli_sha, old_lib_sha = self.seed_legacy_prefix(prefix)

        # Case A: bin/lakeport --version exits non-zero
        rel_a = self.root / "rel-smoke-exit" / "v2"
        write_valid_release(rel_a, version="v2", version_label="2.0-bad", version_exit=7)
        ra = self.run_installer(
            ["--version", "v2", "--dir", str(prefix), "--base-url", f"file://{self.root}/rel-smoke-exit", "--no-modify-path"]
        )
        self.assertNotEqual(ra.returncode, 0)
        self.assertIn("candidate smoke test failed", ra.stderr)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), old_cli_sha)
        self.assertEqual(sha256_file(prefix / "lib" / "libfixture.so"), old_lib_sha)

        # Case B: bin/lakeport --version prints empty stdout
        rel_b = self.root / "rel-smoke-empty" / "v2"
        write_valid_release(rel_b, version="v2", version_label="2.0-empty", empty_version=True)
        rb = self.run_installer(
            ["--version", "v2", "--dir", str(prefix), "--base-url", f"file://{self.root}/rel-smoke-empty", "--no-modify-path"]
        )
        self.assertNotEqual(rb.returncode, 0)
        self.assertIn("empty output", rb.stderr)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), old_cli_sha)
        self.assertEqual(sha256_file(prefix / "lib" / "libfixture.so"), old_lib_sha)

        # Case C: bin/lakeport requires lib token v2, archive contains mismatched lib token v1 -> fails smoke before activation
        rel_c = self.root / "rel-smoke-abi" / "v2"
        write_valid_release(
            rel_c,
            version="v2",
            version_label="2.0-abi",
            lib_bytes=b"WRONG-ABI-TOKEN\n",
            expected_lib_token="EXPECTED-v2-ABI",
        )
        rc = self.run_installer(
            ["--version", "v2", "--dir", str(prefix), "--base-url", f"file://{self.root}/rel-smoke-abi", "--no-modify-path"]
        )
        self.assertNotEqual(rc.returncode, 0)
        self.assertIn("libfixture ABI mismatch", rc.stderr)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), old_cli_sha)
        self.assertEqual(sha256_file(prefix / "lib" / "libfixture.so"), old_lib_sha)

        # Case D: bin/lakeport-init --help fails
        rel_d = self.root / "rel-init-fail" / "v2"
        write_valid_release(rel_d, version="v2", version_label="2.0-init", init_help_exit=9)
        rd = self.run_installer(
            ["--version", "v2", "--dir", str(prefix), "--base-url", f"file://{self.root}/rel-init-fail", "--no-modify-path"]
        )
        self.assertNotEqual(rd.returncode, 0)
        self.assertIn("lakeport-init", rd.stderr)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), old_cli_sha)
        self.assertEqual(sha256_file(prefix / "lib" / "libfixture.so"), old_lib_sha)
        self.assert_no_orphan_temps(prefix)

    # 12. Fault-injected interrupted promotion + journal crash recovery + concurrency lock
    def test_interrupted_promotion_rollback_and_crash_recovery(self) -> None:
        rel_root = self.root / "releases"
        v1 = write_valid_release(
            rel_root / "v1.0.0",
            version="v1.0.0",
            version_label="1.0.0",
            lib_bytes=b"LIBFIXTURE-TOKEN-v1\n",
            expected_lib_token="LIBFIXTURE-TOKEN-v1",
        )
        v2 = write_valid_release(
            rel_root / "v2.0.0",
            version="v2.0.0",
            version_label="2.0.0",
            lib_bytes=b"LIBFIXTURE-TOKEN-v2\n",
            expected_lib_token="LIBFIXTURE-TOKEN-v2",
        )

        # Part A: Fault-inject mv failure mid-legacy-migration (fail when moving legacy lib aside, AFTER bin moved!)
        leg_prefix = self.root / "fault-legacy-prefix"
        old_cli_sha, old_lib_sha = self.seed_legacy_prefix(leg_prefix)
        fault_bin = self.root / "fault-bin-legacy"
        fault_bin.mkdir()
        real_mv = shutil.which("mv")
        assert real_mv is not None
        (fault_bin / "mv").write_text(
            f"#!/bin/sh\n"
            f'for a in "$@"; do\n'
            f'  case "$a" in\n'
            f'    *.legacy-backup.lib.*)\n'
            f'      echo "injected filesystem failure moving legacy lib" >&2\n'
            f'      exit 1\n'
            f'      ;;\n'
            f'  esac\n'
            f'done\n'
            f'exec "{real_mv}" "$@"\n',
            encoding="utf-8",
        )
        (fault_bin / "mv").chmod(0o755)
        r_fl = self.run_installer(
            ["--version", "v2.0.0", "--dir", str(leg_prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"],
            extra_env={"PATH": f"{fault_bin}:{os.environ.get('PATH', '/usr/bin:/bin')}"},
        )
        self.assertNotEqual(r_fl.returncode, 0)
        self.assertIn("rolling back failed activation", r_fl.stderr)
        # Legacy bin/ and lib/ MUST be restored as real directories with exact original hashes!
        self.assertFalse((leg_prefix / "bin").is_symlink())
        self.assertFalse((leg_prefix / "lib").is_symlink())
        self.assertEqual(sha256_file(leg_prefix / "bin" / "lakeport"), old_cli_sha)
        self.assertEqual(sha256_file(leg_prefix / "lib" / "libfixture.so"), old_lib_sha)
        self.assert_no_orphan_temps(leg_prefix)

        # Part B: Fault-inject atomic symlink swap failure during steady-state swap of `current`
        # Wrap mv (Linux GNU mv -T), perl, and python3 (Darwin/BSD rename(2)) so the fault fires on all POSIX OSes.
        steady_prefix = self.root / "fault-steady-prefix"
        r1 = self.run_installer(
            ["--version", "v1.0.0", "--dir", str(steady_prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"]
        )
        self.assertEqual(r1.returncode, 0, r1.stderr)
        fault_bin2 = self.root / "fault-bin-steady"
        fault_bin2.mkdir()
        for tool_name in ("mv", "perl", "python3"):
            real_tool = shutil.which(tool_name)
            if real_tool:
                (fault_bin2 / tool_name).write_text(
                    f"#!/bin/sh\n"
                    f'for a in "$@"; do\n'
                    f'  case "$a" in\n'
                    f'    *.current.next.*)\n'
                    f'      echo "injected failure swapping current symlink via {tool_name}" >&2\n'
                    f'      exit 1\n'
                    f'      ;;\n'
                    f'  esac\n'
                    f'done\n'
                    f'exec "{real_tool}" "$@"\n',
                    encoding="utf-8",
                )
                (fault_bin2 / tool_name).chmod(0o755)
        r_fs = self.run_installer(
            ["--version", "v2.0.0", "--dir", str(steady_prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"],
            extra_env={"PATH": f"{fault_bin2}:{os.environ.get('PATH', '/usr/bin:/bin')}"},
        )
        self.assertNotEqual(r_fs.returncode, 0)
        self.assertEqual(sha256_file(steady_prefix / "bin" / "lakeport"), v1["cli_sha"])
        self.assertEqual(sha256_file(steady_prefix / "lib" / "libfixture.so"), v1["lib_sha"])
        self.assert_no_orphan_temps(steady_prefix)

        # Part C: Simulated hard crash (SIGKILL) leaving .tx-journal + legacy backup on disk -> recovered by next run
        crash_prefix = self.root / "crash-recover-prefix"
        c_cli_sha, c_lib_sha = self.seed_legacy_prefix(crash_prefix)
        bak_bin = crash_prefix / ".legacy-backup.bin.999999"
        shutil.move(str(crash_prefix / "bin"), str(bak_bin))
        orphan_gen = crash_prefix / "releases" / "v2-orphan"
        orphan_gen.mkdir(parents=True)
        (crash_prefix / ".tx-journal").write_text(
            f"MODE=legacy-migration\nBACKUP_BIN={bak_bin}\nBACKUP_LIB=\nGEN_DIR={orphan_gen}\nLEGACY_SNAP=\nPREV_TARGET=\n",
            encoding="utf-8",
        )
        # Next install recovers the crashed legacy dir first, snapshots it, then upgrades cleanly to v2!
        r_rec = self.run_installer(
            ["--version", "v2.0.0", "--dir", str(crash_prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"]
        )
        self.assertEqual(r_rec.returncode, 0, r_rec.stderr)
        self.assertIn("recovering interrupted prior transaction", r_rec.stderr)
        self.assertEqual(sha256_file(crash_prefix / "bin" / "lakeport"), v2["cli_sha"])
        self.assertFalse(orphan_gen.exists())
        self.assert_no_orphan_temps(crash_prefix)
        # And rolling back after recovery restores the recovered legacy v0 hashes!
        r_rb = self.run_installer(["--rollback", "--dir", str(crash_prefix), "--no-modify-path"])
        self.assertEqual(r_rb.returncode, 0, r_rb.stderr)
        self.assertEqual(sha256_file(crash_prefix / "bin" / "lakeport"), c_cli_sha)
        self.assertEqual(sha256_file(crash_prefix / "lib" / "libfixture.so"), c_lib_sha)

    # 13. Concurrent lock contention & dead-PID stale lock recovery
    def test_concurrent_lock_and_stale_lock_recovery(self) -> None:
        rel_root = self.root / "releases"
        v1 = write_valid_release(rel_root / "v1.0.0", version="v1.0.0", version_label="1.0.0")
        prefix = self.root / "lock-prefix"
        old_cli_sha, old_lib_sha = self.seed_legacy_prefix(prefix)

        # Live holder PID -> second installer MUST fail closed without mutating anything
        holder = subprocess.Popen(["sleep", "30"])
        try:
            lock_dir = prefix / ".install.lock"
            lock_dir.mkdir(parents=True)
            (lock_dir / "pid").write_text(f"{holder.pid}\n", encoding="utf-8")

            r_busy = self.run_installer(
                ["--version", "v1.0.0", "--dir", str(prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"]
            )
            self.assertNotEqual(r_busy.returncode, 0)
            self.assertIn("another installation is in progress", r_busy.stderr)
            self.assertTrue(lock_dir.is_dir(), "Active lock must not be removed by rejected contender")
            self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), old_cli_sha)
            self.assertEqual(sha256_file(prefix / "lib" / "libfixture.so"), old_lib_sha)
        finally:
            holder.terminate()
            holder.wait(timeout=5)

        # Now holder is dead -> stale lock MUST be recovered cleanly and install succeeds
        r_stale = self.run_installer(
            ["--version", "v1.0.0", "--dir", str(prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"]
        )
        self.assertEqual(r_stale.returncode, 0, r_stale.stderr)
        self.assertIn("recovering stale lock", r_stale.stderr)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), v1["cli_sha"])
        self.assert_no_orphan_temps(prefix)

    # 14. Controlled local HTTP server with 302 redirect on /releases/latest/download/*
    def test_local_http_latest_redirect_and_explicit_version(self) -> None:
        http_root = self.root / "http-releases"
        dl_dir = http_root / "lakeport" / "lakeport" / "releases" / "download" / "v1.2.3"
        v123 = write_valid_release(
            dl_dir,
            version="v1.2.3",
            version_label="1.2.3-http",
            lib_bytes=b"LIBFIXTURE-TOKEN-HTTP\n",
            expected_lib_token="LIBFIXTURE-TOKEN-HTTP",
            also_latest_alias=True,
        )

        requested_paths: list[str] = []

        class RedirectHandler(http.server.SimpleHTTPRequestHandler):
            def do_GET(self) -> None:
                requested_paths.append(self.path)
                prefix_latest = "/lakeport/lakeport/releases/latest/download/"
                if self.path.startswith(prefix_latest):
                    asset = self.path[len(prefix_latest) :]
                    self.send_response(302)
                    self.send_header("Location", f"/lakeport/lakeport/releases/download/v1.2.3/{asset}")
                    self.end_headers()
                    return
                super().do_GET()

            def log_message(self, format: str, *args: object) -> None:
                pass

        handler = functools.partial(RedirectHandler, directory=str(http_root))

        class ReusableTCPServer(socketserver.TCPServer):
            allow_reuse_address = True

        with ReusableTCPServer(("127.0.0.1", 0), handler) as httpd:
            port = httpd.server_address[1]
            t = threading.Thread(target=httpd.serve_forever, daemon=True)
            t.start()
            try:
                base_url = f"http://127.0.0.1:{port}/lakeport/lakeport/releases"

                # Test `latest` following 302 redirect
                prefix_latest = self.root / "http-latest-prefix"
                r_lat = self.run_installer(
                    ["--version", "latest", "--dir", str(prefix_latest), "--base-url", base_url, "--no-modify-path"]
                )
                self.assertEqual(r_lat.returncode, 0, r_lat.stderr)
                self.assertIn("Installed: lakeport 1.2.3-http", r_lat.stdout)
                self.assertEqual(sha256_file(prefix_latest / "bin" / "lakeport"), v123["cli_sha"])
                self.assertIn("/lakeport/lakeport/releases/latest/download/SHA256SUMS.txt", requested_paths)
                self.assertIn(
                    f"/lakeport/lakeport/releases/latest/download/lakeport-{HOST_TARGET}.tar.gz",
                    requested_paths,
                )
                self.assertIn(
                    f"/lakeport/lakeport/releases/download/v1.2.3/lakeport-{HOST_TARGET}.tar.gz",
                    requested_paths,
                )

                # Test explicit version route
                requested_paths.clear()
                prefix_ver = self.root / "http-ver-prefix"
                r_ver = self.run_installer(
                    ["--version", "v1.2.3", "--dir", str(prefix_ver), "--base-url", base_url, "--no-modify-path"]
                )
                self.assertEqual(r_ver.returncode, 0, r_ver.stderr)
                self.assertEqual(sha256_file(prefix_ver / "bin" / "lakeport"), v123["cli_sha"])
                self.assertIn("/lakeport/lakeport/releases/download/v1.2.3/SHA256SUMS.txt", requested_paths)
                self.assertIn(
                    f"/lakeport/lakeport/releases/download/v1.2.3/lakeport-v1.2.3-{HOST_TARGET}.tar.gz",
                    requested_paths,
                )
                self.assertFalse(any("/latest/" in p for p in requested_paths))
            finally:
                httpd.shutdown()

    # 15. Custom / shared bin directory with foreign files (Mode B)
    def test_shared_bin_preserves_foreign_files(self) -> None:
        prefix = self.root / "shared-prefix"
        (prefix / "bin").mkdir(parents=True)
        foreign = prefix / "bin" / "unrelated-tool"
        foreign.write_text("#!/bin/sh\necho foreign-ok\n", encoding="utf-8")
        foreign.chmod(0o755)
        foreign_sha = sha256_file(foreign)

        rel_root = self.root / "releases"
        v1 = write_valid_release(rel_root / "v1.0.0", version="v1.0.0", version_label="1.0.0-shared")
        v2 = write_valid_release(
            rel_root / "v2.0.0",
            version="v2.0.0",
            version_label="2.0.0-shared",
            lib_bytes=b"LIBFIXTURE-TOKEN-v2\n",
            expected_lib_token="LIBFIXTURE-TOKEN-v2",
        )

        r1 = self.run_installer(
            ["--version", "v1.0.0", "--dir", str(prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"]
        )
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertFalse((prefix / "bin").is_symlink(), "Shared bin/ must not be replaced by a symlink")
        self.assertTrue((prefix / "bin" / "lakeport").is_symlink())
        self.assertEqual(sha256_file(foreign), foreign_sha)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), v1["cli_sha"])

        # Upgrade and rollback in Mode B
        r2 = self.run_installer(
            ["--version", "v2.0.0", "--dir", str(prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"]
        )
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertEqual(sha256_file(foreign), foreign_sha)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), v2["cli_sha"])

        r_rb = self.run_installer(["--rollback", "--dir", str(prefix), "--no-modify-path"])
        self.assertEqual(r_rb.returncode, 0, r_rb.stderr)
        self.assertEqual(sha256_file(foreign), foreign_sha)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), v1["cli_sha"])
        self.assert_no_orphan_temps(prefix)

    # 16. RUN_SETUP post-activation behavior (success & explicit failure preserving active CLI) + isolated profile update
    def test_run_setup_and_profile_update_post_activation(self) -> None:
        setup_marker = self.root / "setup-invoked.txt"
        rel_ok = self.root / "rel-setup-ok" / "v1"
        v_ok = write_valid_release(
            rel_ok,
            version="v1",
            version_label="1.0.0-setup-ok",
            setup_exit=0,
            setup_marker=str(setup_marker),
        )

        prefix_ok = self.root / "setup-ok-prefix"
        r_ok = self.run_installer(
            [
                "--version",
                "v1",
                "--dir",
                str(prefix_ok),
                "--base-url",
                f"file://{self.root}/rel-setup-ok",
                "--setup=--web --offline",
            ]
        )
        self.assertEqual(r_ok.returncode, 0, r_ok.stderr)
        self.assertTrue(setup_marker.exists())
        self.assertEqual(setup_marker.read_text(encoding="utf-8").strip(), "setup --web --offline")
        # Isolated fake HOME profile updated on success
        self.assertTrue((self.iso_home / ".profile").exists())
        self.assertIn(str(prefix_ok / "bin"), (self.iso_home / ".profile").read_text(encoding="utf-8"))
        self.assertEqual(sha256_file(prefix_ok / "bin" / "lakeport"), v_ok["cli_sha"])

        # Setup failure must return setup's exact exit code while keeping verified CLI active!
        rel_fail = self.root / "rel-setup-fail" / "v1"
        v_fail = write_valid_release(
            rel_fail,
            version="v1",
            version_label="1.0.0-setup-fail",
            setup_exit=23,
        )
        prefix_fail = self.root / "setup-fail-prefix"
        r_fail = self.run_installer(
            [
                "--version",
                "v1",
                "--dir",
                str(prefix_fail),
                "--base-url",
                f"file://{self.root}/rel-setup-fail",
                "--no-modify-path",
                "--setup",
            ]
        )
        self.assertEqual(r_fail.returncode, 23, f"Expected setup exit 23, got {r_fail.returncode}: {r_fail.stderr}")
        self.assertIn("CLI installation succeeded and remains active", r_fail.stderr)
        self.assertEqual(sha256_file(prefix_fail / "bin" / "lakeport"), v_fail["cli_sha"])
        # Active CLI works despite setup failure
        chk = subprocess.run([str(prefix_fail / "bin" / "lakeport"), "--version"], capture_output=True, text=True)
        self.assertEqual(chk.returncode, 0)
        self.assertIn("1.0.0-setup-fail", chk.stdout)
        self.assert_no_orphan_temps(prefix_fail)

    # 17. Fault AFTER current flips (before previous update) + rollback-failure safety & recovery
    def test_fault_after_current_before_previous_and_rollback_failure_safety(self) -> None:
        rel_root = self.root / "rel-post-cur"
        v1 = write_valid_release(
            rel_root / "v1.0.0",
            version="v1.0.0",
            version_label="1.0.0",
            lib_bytes=b"LIBFIXTURE-TOKEN-v1\n",
            expected_lib_token="LIBFIXTURE-TOKEN-v1",
        )
        v2 = write_valid_release(
            rel_root / "v2.0.0",
            version="v2.0.0",
            version_label="2.0.0",
            lib_bytes=b"LIBFIXTURE-TOKEN-v2\n",
            expected_lib_token="LIBFIXTURE-TOKEN-v2",
        )
        v3 = write_valid_release(
            rel_root / "v3.0.0",
            version="v3.0.0",
            version_label="3.0.0",
            lib_bytes=b"LIBFIXTURE-TOKEN-v3\n",
            expected_lib_token="LIBFIXTURE-TOKEN-v3",
        )

        prefix = self.root / "post-cur-prefix"
        self.assertEqual(
            self.run_installer(["--version", "v1.0.0", "--dir", str(prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"]).returncode,
            0,
        )
        self.assertEqual(
            self.run_installer(["--version", "v2.0.0", "--dir", str(prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"]).returncode,
            0,
        )
        orig_cur = os.readlink(prefix / "current")
        orig_prev = os.readlink(prefix / "previous")
        self.assertNotEqual(orig_cur, orig_prev)

        # Part A: Fail ONLY on `.previous.next.*` (AFTER `current` already flipped to v3!).
        # Rollback must restore BOTH `current` -> v2 AND `previous` -> v1 (not self-referential).
        fault_prev = self.root / "fault-prev-only"
        fault_prev.mkdir()
        for tool_name in ("mv", "perl", "python3"):
            real_tool = shutil.which(tool_name)
            if real_tool:
                (fault_prev / tool_name).write_text(
                    f"#!/bin/sh\n"
                    f'for a in "$@"; do\n'
                    f'  case "$a" in\n'
                    f'    *.previous.next.*)\n'
                    f'      if [ ! -f "{fault_prev}/fired" ]; then\n'
                    f'        : > "{fault_prev}/fired"\n'
                    f'        echo "injected failure updating previous after current flipped" >&2\n'
                    f'        exit 1\n'
                    f'      fi\n'
                    f'      ;;\n'
                    f'  esac\n'
                    f'done\n'
                    f'exec "{real_tool}" "$@"\n',
                    encoding="utf-8",
                )
                (fault_prev / tool_name).chmod(0o755)

        r_prev = self.run_installer(
            ["--version", "v3.0.0", "--dir", str(prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"],
            extra_env={"PATH": f"{fault_prev}:{os.environ.get('PATH', '/usr/bin:/bin')}"},
        )
        self.assertNotEqual(r_prev.returncode, 0)
        self.assertTrue((fault_prev / "fired").exists(), "Fault on .previous.next.* did not trigger")
        self.assertEqual(os.readlink(prefix / "current"), orig_cur, "current must roll back to v2")
        self.assertEqual(os.readlink(prefix / "previous"), orig_prev, "previous must remain v1 (not overwritten/removed)")
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), v2["cli_sha"])
        self.assertEqual(sha256_file(prefix / "lib" / "libfixture.so"), v2["lib_sha"])
        self.assert_no_orphan_temps(prefix)

        # Part B: Fail on `.previous.next.*` AND ALSO fail on the rollback attempt to flip `.current.restore.*`!
        # Installer must NOT delete TX_GEN_DIR while `current` still points to it and must keep `.tx-journal`
        # so the next invocation recovers cleanly.
        fault_rb = self.root / "fault-rb-fail"
        fault_rb.mkdir()
        for tool_name in ("mv", "perl", "python3"):
            real_tool = shutil.which(tool_name)
            if real_tool:
                (fault_rb / tool_name).write_text(
                    f"#!/bin/sh\n"
                    f'for a in "$@"; do\n'
                    f'  case "$a" in\n'
                    f'    *.previous.next.*)\n'
                    f'      : > "{fault_rb}/phase2"\n'
                    f'      echo "injected previous failure" >&2\n'
                    f'      exit 1\n'
                    f'      ;;\n'
                    f'    *.current.restore.*)\n'
                    f'      if [ -f "{fault_rb}/phase2" ]; then\n'
                    f'        echo "injected rollback failure on current" >&2\n'
                    f'        exit 1\n'
                    f'      fi\n'
                    f'      ;;\n'
                    f'  esac\n'
                    f'done\n'
                    f'exec "{real_tool}" "$@"\n',
                    encoding="utf-8",
                )
                (fault_rb / tool_name).chmod(0o755)

        r_rbf = self.run_installer(
            ["--version", "v3.0.0", "--dir", str(prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"],
            extra_env={"PATH": f"{fault_rb}:{os.environ.get('PATH', '/usr/bin:/bin')}"},
        )
        self.assertNotEqual(r_rbf.returncode, 0)
        self.assertIn("rollback was incomplete", r_rbf.stderr)
        self.assertTrue((prefix / ".tx-journal").is_file(), ".tx-journal must be preserved when rollback fails")
        # Critical invariant: `current` MUST NOT be dangling!
        self.assertTrue((prefix / "current" / "bin" / "lakeport").is_file(), "current became dangling after rollback failure!")

        # Next normal invocation (e.g. --rollback) recovers .tx-journal first (back to v2/v1), then rolls back to v1!
        r_rec = self.run_installer(["--rollback", "--dir", str(prefix), "--no-modify-path"])
        self.assertEqual(r_rec.returncode, 0, r_rec.stderr)
        self.assertIn("recovering interrupted prior transaction", r_rec.stderr)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), v1["cli_sha"])
        self.assertEqual(sha256_file(prefix / "lib" / "libfixture.so"), v1["lib_sha"])
        self.assert_no_orphan_temps(prefix)

    # 18. Mode B custom-dir fault injection, SIGKILL journal recovery, and relative --dir path
    def test_mode_b_custom_dir_fault_crash_and_relative_path(self) -> None:
        rel_root = self.root / "rel-mode-b"
        v1 = write_valid_release(
            rel_root / "v1.0.0",
            version="v1.0.0",
            version_label="1.0.0",
            lib_bytes=b"LIBFIXTURE-TOKEN-v1\n",
            expected_lib_token="LIBFIXTURE-TOKEN-v1",
        )
        v2 = write_valid_release(
            rel_root / "v2.0.0",
            version="v2.0.0",
            version_label="2.0.0",
            lib_bytes=b"LIBFIXTURE-TOKEN-v2\n",
            expected_lib_token="LIBFIXTURE-TOKEN-v2",
        )

        # Part A: Fault-inject Mode B replacement of a legacy real binary in a shared bin/ with a foreign file
        mig_prefix = self.root / "mode-b-legacy-fault"
        old_cli_sha, _ = self.seed_legacy_prefix(mig_prefix)
        mig_foreign = mig_prefix / "bin" / "keep-tool"
        mig_foreign.write_text("#!/bin/sh\necho keep\n", encoding="utf-8")
        mig_foreign.chmod(0o755)
        mig_foreign_sha = sha256_file(mig_foreign)

        fault_b = self.root / "fault-mode-b"
        fault_b.mkdir()
        for tool_name in ("mv", "perl", "python3"):
            real_tool = shutil.which(tool_name)
            if real_tool:
                (fault_b / tool_name).write_text(
                    f"#!/bin/sh\n"
                    f'for a in "$@"; do\n'
                    f'  case "$a" in\n'
                    f'    *.lakeport.next.*)\n'
                    f'      if [ ! -f "{fault_b}/fired" ]; then\n'
                    f'        : > "{fault_b}/fired"\n'
                    f'        echo "injected Mode B symlink failure" >&2\n'
                    f'        exit 1\n'
                    f'      fi\n'
                    f'      ;;\n'
                    f'  esac\n'
                    f'done\n'
                    f'exec "{real_tool}" "$@"\n',
                    encoding="utf-8",
                )
                (fault_b / tool_name).chmod(0o755)

        r_fb = self.run_installer(
            ["--version", "v2.0.0", "--dir", str(mig_prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"],
            extra_env={"PATH": f"{fault_b}:{os.environ.get('PATH', '/usr/bin:/bin')}"},
        )
        self.assertNotEqual(r_fb.returncode, 0)
        self.assertTrue((fault_b / "fired").exists(), "Mode B fault did not trigger")
        self.assertEqual(sha256_file(mig_foreign), mig_foreign_sha)
        self.assertEqual(sha256_file(mig_prefix / "bin" / "lakeport"), old_cli_sha)
        self.assert_no_orphan_temps(mig_prefix)

        # Part B: Relative --dir path with a foreign file in bin/
        prefix = self.root / "rel-custom-prefix"
        (prefix / "bin").mkdir(parents=True)
        foreign = prefix / "bin" / "foreign-tool"
        foreign.write_text("#!/bin/sh\necho foreign\n", encoding="utf-8")
        foreign.chmod(0o755)
        foreign_sha = sha256_file(foreign)

        r1 = self.run_installer(
            ["--version", "v1.0.0", "--dir", "./rel-custom-prefix", "--base-url", f"file://{rel_root}"],
            cwd=self.root,
        )
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertEqual(sha256_file(foreign), foreign_sha)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), v1["cli_sha"])
        # Profile must contain the resolved ABSOLUTE path, not "./rel-custom-prefix/bin"
        prof_txt = (self.iso_home / ".profile").read_text(encoding="utf-8")
        self.assertIn(str((prefix / "bin").resolve()), prof_txt)
        self.assertNotIn("./rel-custom-prefix", prof_txt)

        # Part C: Simulated SIGKILL leaving a custom-dir .tx-journal + orphan generation
        cur_v1 = os.readlink(prefix / "current")
        orphan_gen = prefix / "releases" / "v2-custom-orphan"
        orphan_gen.mkdir(parents=True)
        (prefix / ".tx-journal").write_text(
            f"MODE=custom-dir\nINSTALL_DIR={prefix / 'bin'}\nGEN_DIR={orphan_gen}\nPREV_TARGET={cur_v1}\nOLD_PREV_TARGET=\n"
            f"LEGACY_SNAP=\nBAK_LAKEPORT=\nBAK_INIT=\nCREATED_LAKEPORT=0\nCREATED_INIT=0\nCREATED_LIB_LINK=0\n",
            encoding="utf-8",
        )
        r_rec = self.run_installer(
            ["--version", "v2.0.0", "--dir", str(prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"]
        )
        self.assertEqual(r_rec.returncode, 0, r_rec.stderr)
        self.assertIn("recovering interrupted prior transaction", r_rec.stderr)
        self.assertFalse(orphan_gen.exists())
        self.assertEqual(sha256_file(foreign), foreign_sha)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), v2["cli_sha"])
        self.assert_no_orphan_temps(prefix)

    # 19. SIGTERM mid-activation rollback & stale-lock edge cases (foreign host, corrupt PID)
    def test_sigterm_and_stale_lock_edge_cases(self) -> None:
        rel_root = self.root / "rel-sigterm"
        v1 = write_valid_release(
            rel_root / "v1.0.0",
            version="v1.0.0",
            version_label="1.0.0",
            lib_bytes=b"LIBFIXTURE-TOKEN-v1\n",
            expected_lib_token="LIBFIXTURE-TOKEN-v1",
        )
        v2 = write_valid_release(
            rel_root / "v2.0.0",
            version="v2.0.0",
            version_label="2.0.0",
            lib_bytes=b"LIBFIXTURE-TOKEN-v2\n",
            expected_lib_token="LIBFIXTURE-TOKEN-v2",
        )
        prefix = self.root / "sigterm-prefix"
        self.assertEqual(
            self.run_installer(["--version", "v1.0.0", "--dir", str(prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"]).returncode,
            0,
        )

        # Edge case A: foreign-host lock MUST be refused (not stolen)
        lock_dir = prefix / ".install.lock"
        lock_dir.mkdir()
        (lock_dir / "pid").write_text("9999999\n", encoding="utf-8")
        (lock_dir / "host").write_text("other-host-xyz.invalid\n", encoding="utf-8")
        r_host = self.run_installer(
            ["--version", "v2.0.0", "--dir", str(prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"]
        )
        self.assertNotEqual(r_host.returncode, 0)
        self.assertIn("another host", r_host.stderr)
        self.assertTrue(lock_dir.is_dir())

        # Edge case B: corrupt non-numeric PID on same host MUST be refused safely
        (lock_dir / "host").unlink()
        (lock_dir / "pid").write_text("not-a-pid\n", encoding="utf-8")
        r_badpid = self.run_installer(
            ["--version", "v2.0.0", "--dir", str(prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"]
        )
        self.assertNotEqual(r_badpid.returncode, 0)
        self.assertIn("invalid lock PID", r_badpid.stderr)
        self.assertTrue(lock_dir.is_dir())
        shutil.rmtree(lock_dir)

        # Edge case C: SIGTERM delivered right as steady-swap is about to flip `current`
        slow_bin = self.root / "slow-sigterm-bin"
        slow_bin.mkdir()
        ready_flag = self.root / "sigterm-ready"
        for tool_name in ("mv", "perl", "python3"):
            real_tool = shutil.which(tool_name)
            if real_tool:
                (slow_bin / tool_name).write_text(
                    f"#!/bin/sh\n"
                    f'for a in "$@"; do\n'
                    f'  case "$a" in\n'
                    f'    *.current.next.*)\n'
                    f'      if [ ! -f "{ready_flag}" ]; then\n'
                    f'        : > "{ready_flag}"\n'
                    f'        sleep 5\n'
                    f'      fi\n'
                    f'      ;;\n'
                    f'  esac\n'
                    f'done\n'
                    f'exec "{real_tool}" "$@"\n',
                    encoding="utf-8",
                )
                (slow_bin / tool_name).chmod(0o755)

        env = self._base_env({"PATH": f"{slow_bin}:{os.environ.get('PATH', '/usr/bin:/bin')}"})
        proc = subprocess.Popen(
            ["sh", str(INSTALL_SH), "--version", "v2.0.0", "--dir", str(prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            env=env,
        )
        deadline = time.time() + 10.0
        while time.time() < deadline and not ready_flag.exists():
            time.sleep(0.05)
        self.assertTrue(ready_flag.exists(), "Installer did not reach activation window in time")
        proc.send_signal(signal.SIGTERM)
        _, err = proc.communicate(timeout=15)
        self.assertNotEqual(proc.returncode, 0)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), v1["cli_sha"], f"v1 CLI corrupted on SIGTERM: {err}")
        self.assertEqual(sha256_file(prefix / "lib" / "libfixture.so"), v1["lib_sha"])
        self.assert_no_orphan_temps(prefix)

    # 20. Fail-closed when no atomic symlink rename tool exists + CRLF SHA256SUMS & compact checksums.json
    def test_atomic_symlink_tool_fail_closed_crlf_and_compact_json(self) -> None:
        rel_root = self.root / "rel-crlf"
        rel_dir = rel_root / "v1.0.0"
        cli_bytes = make_cli_script("1.0.0-crlf", expected_lib_token="CRLF-LIB")
        lib_bytes = b"CRLF-LIB\n"
        compact_json = json.dumps(
            {
                "schema": "lakeport.cli-checksums/1",
                "target": HOST_TARGET,
                "status": "built",
                "files": {"bin/lakeport": sha256_bytes(cli_bytes), "lib/libfixture.so": sha256_bytes(lib_bytes)},
            },
            separators=(",", ":"),
        ).encode("utf-8")
        arch_name = f"lakeport-v1.0.0-{HOST_TARGET}.tar.gz"
        arch_sha = build_tar_gz(
            rel_dir / arch_name,
            [
                ("bin", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
                ("bin/lakeport", cli_bytes, {"type": tarfile.REGTYPE, "mode": 0o755}),
                ("lib", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
                ("lib/libfixture.so", lib_bytes, {"type": tarfile.REGTYPE, "mode": 0o644}),
                ("checksums.json", compact_json, {"type": tarfile.REGTYPE, "mode": 0o644}),
            ],
        )
        # Write SHA256SUMS.txt with Windows CRLF line endings
        (rel_dir / "SHA256SUMS.txt").write_bytes(f"{arch_sha}  {arch_name}\r\n".encode("utf-8"))

        # Part A: Restricted PATH with non-GNU mv (no --no-target-directory) and NO perl or python3 -> MUST fail closed preflight
        no_atomic_bin = self.root / "no-atomic-bin"
        no_atomic_bin.mkdir()
        for tool in (
            "sh", "tar", "gzip", "mkdir", "rm", "cp", "ln", "chmod", "awk", "sed", "grep", "sort",
            "od", "tr", "head", "cat", "wc", "dirname", "basename", "uname", "hostname",
            "readlink", "sha256sum", "shasum", "openssl", "mktemp", "pwd", "ls", "find",
        ):
            found = shutil.which(tool)
            if found:
                os.symlink(found, no_atomic_bin / tool)
        real_mv = shutil.which("mv")
        assert real_mv is not None
        (no_atomic_bin / "mv").write_text(
            f"#!/bin/sh\n"
            f'for a in "$@"; do\n'
            f'  case "$a" in\n'
            f'    --help) echo "usage: mv [-f | -i | -n] source target" >&2; exit 64 ;;\n'
            f'    -T|-Tf|-fT) exit 1 ;;\n'
            f'  esac\n'
            f'done\n'
            f'exec "{real_mv}" "$@"\n',
            encoding="utf-8",
        )
        (no_atomic_bin / "mv").chmod(0o755)

        uncreated_prefix = self.root / "no-atomic-prefix"
        r_noatom = self.run_installer(
            ["--version", "v1.0.0", "--dir", str(uncreated_prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"],
            extra_env={"PATH": str(no_atomic_bin)},
        )
        self.assertNotEqual(r_noatom.returncode, 0, "Installer must fail closed when no atomic symlink rename tool exists")
        self.assertIn("refusing non-atomic ln -sfn fallback", r_noatom.stderr)
        self.assertFalse(uncreated_prefix.exists(), "Preflight fail-closed must not create prefix")

        # Part B: Normal PATH installs CRLF SHA256SUMS.txt + compact single-line checksums.json cleanly
        ok_prefix = self.root / "crlf-ok-prefix"
        r_ok = self.run_installer(
            ["--version", "v1.0.0", "--dir", str(ok_prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"]
        )
        self.assertEqual(r_ok.returncode, 0, r_ok.stderr)
        self.assertEqual(sha256_file(ok_prefix / "bin" / "lakeport"), sha256_bytes(cli_bytes))
        self.assert_no_orphan_temps(ok_prefix)

    # 21. Real native compiled C dynamic-loader fixture ($ORIGIN/../lib ELF or @executable_path/../lib Mach-O):
    #     rejects missing dynamic dep via real ldd/otool AND proves concurrent v1/v2 generation isolation.
    def test_real_native_dynamic_loader_origin_missing_dep_and_concurrency(self) -> None:
        cc = shutil.which("cc")
        if cc is None:
            self.skipTest("cc compiler not available for native ELF/Mach-O loader fixture")

        is_darwin = HOST_TARGET.startswith("darwin-")
        lib_name = "libprobe.dylib" if is_darwin else "libprobe.so"
        build_dir = self.root / "native-fixture-build"
        build_dir.mkdir()

        main_c = build_dir / "main.c"
        main_c.write_text(
            '#include <stdio.h>\n'
            '#include <string.h>\n'
            '#include <unistd.h>\n'
            'extern const char* probe_token(void);\n'
            'int main(int argc, char** argv) {\n'
            '  if (argc >= 2 && strcmp(argv[1], "--version") == 0) {\n'
            '    printf("lakeport-native-fixture %s\\n", probe_token());\n'
            '    return 0;\n'
            '  }\n'
            '  if (argc >= 4 && strcmp(argv[1], "--hold") == 0) {\n'
            '    FILE* rf = fopen(argv[2], "w");\n'
            '    if (rf) { fprintf(rf, "%s\\n", probe_token()); fclose(rf); }\n'
            '    for (int i = 0; i < 200; ++i) {\n'
            '      if (access(argv[3], F_OK) == 0) break;\n'
            '      usleep(25000);\n'
            '    }\n'
            '    printf("held-done %s\\n", probe_token());\n'
            '    return 0;\n'
            '  }\n'
            '  return 1;\n'
            '}\n',
            encoding="utf-8",
        )

        def build_native_pair(tag: str) -> tuple[bytes, bytes]:
            sub = build_dir / tag
            sub.mkdir()
            (sub / "bin").mkdir()
            (sub / "lib").mkdir()
            lib_c = sub / "probe.c"
            lib_c.write_text(f'const char* probe_token(void) {{ return "probe-{tag}"; }}\n', encoding="utf-8")
            lib_out = sub / "lib" / lib_name
            bin_out = sub / "bin" / "lakeport"
            if is_darwin:
                subprocess.run(
                    [cc, "-shared", "-fPIC", "-install_name", f"@executable_path/../lib/{lib_name}", str(lib_c), "-o", str(lib_out)],
                    check=True,
                    capture_output=True,
                )
                subprocess.run(
                    [cc, str(main_c), str(lib_out), "-Wl,-rpath,@executable_path/../lib", "-o", str(bin_out)],
                    check=True,
                    capture_output=True,
                )
            else:
                subprocess.run(
                    [cc, "-shared", "-fPIC", "-Wl,-soname," + lib_name, str(lib_c), "-o", str(lib_out)],
                    check=True,
                    capture_output=True,
                )
                subprocess.run(
                    [cc, str(main_c), "-L", str(sub / "lib"), "-lprobe", "-Wl,-rpath,$ORIGIN/../lib", "-o", str(bin_out)],
                    check=True,
                    capture_output=True,
                )
            return bin_out.read_bytes(), lib_out.read_bytes()

        v1_bin, v1_lib = build_native_pair("v1")
        v2_bin, v2_lib = build_native_pair("v2")

        rel_root = self.root / "rel-native"
        for ver, b_bytes, l_bytes in (("v1.0.0", v1_bin, v1_lib), ("v2.0.0", v2_bin, v2_lib)):
            d = rel_root / ver
            a_name = f"lakeport-{ver}-{HOST_TARGET}.tar.gz"
            a_sha = build_tar_gz(
                d / a_name,
                [
                    ("bin", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
                    ("bin/lakeport", b_bytes, {"type": tarfile.REGTYPE, "mode": 0o755}),
                    ("lib", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
                    (f"lib/{lib_name}", l_bytes, {"type": tarfile.REGTYPE, "mode": 0o644}),
                ],
            )
            (d / "SHA256SUMS.txt").write_text(f"{a_sha}  {a_name}\n", encoding="utf-8")

        # Install v1 native fixture
        prefix = self.root / "native-prefix"
        r1 = self.run_installer(
            ["--version", "v1.0.0", "--dir", str(prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"]
        )
        self.assertEqual(r1.returncode, 0, r1.stderr)
        out1 = subprocess.run([str(prefix / "bin" / "lakeport"), "--version"], capture_output=True, text=True, check=True)
        self.assertIn("probe-v1", out1.stdout)

        # Missing dynamic dep archive (valid bin/lakeport ELF/Mach-O, empty lib/) MUST be rejected by real ldd/otool!
        rel_miss = self.root / "rel-native-missing-dep" / "v2.0.0"
        miss_name = f"lakeport-v2.0.0-{HOST_TARGET}.tar.gz"
        miss_sha = build_tar_gz(
            rel_miss / miss_name,
            [
                ("bin", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
                ("bin/lakeport", v2_bin, {"type": tarfile.REGTYPE, "mode": 0o755}),
                ("lib", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
            ],
        )
        (rel_miss / "SHA256SUMS.txt").write_text(f"{miss_sha}  {miss_name}\n", encoding="utf-8")
        r_miss = self.run_installer(
            ["--version", "v2.0.0", "--dir", str(prefix), "--base-url", f"file://{self.root}/rel-native-missing-dep", "--no-modify-path"]
        )
        self.assertNotEqual(r_miss.returncode, 0, "Binary missing dynamic library MUST fail loader verification")
        self.assertIn(lib_name, r_miss.stderr)
        # Existing v1 prefix must remain untouched!
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), sha256_bytes(v1_bin))
        self.assertEqual(sha256_file(prefix / "lib" / lib_name), sha256_bytes(v1_lib))

        # Concurrent process isolation: hold v1 process running while upgrading v1 -> v2!
        ready_p = self.root / "native-hold-ready"
        go_p = self.root / "native-hold-go"
        held = subprocess.Popen(
            [str(prefix / "bin" / "lakeport"), "--hold", str(ready_p), str(go_p)],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        try:
            deadline = time.time() + 5.0
            while time.time() < deadline and not ready_p.exists():
                time.sleep(0.02)
            self.assertTrue(ready_p.exists(), "Held v1 native process did not start")

            # Upgrade v1 -> v2 while v1 process is active
            r2 = self.run_installer(
                ["--version", "v2.0.0", "--dir", str(prefix), "--base-url", f"file://{rel_root}", "--no-modify-path"]
            )
            self.assertEqual(r2.returncode, 0, r2.stderr)
            out2 = subprocess.run([str(prefix / "bin" / "lakeport"), "--version"], capture_output=True, text=True, check=True)
            self.assertIn("probe-v2", out2.stdout)

            # Release held v1 process; it must complete cleanly with probe-v1
            go_p.write_text("go\n", encoding="utf-8")
            held_out, held_err = held.communicate(timeout=10)
            self.assertEqual(held.returncode, 0, held_err)
            self.assertIn("held-done probe-v1", held_out)
        finally:
            if held.poll() is None:
                held.kill()
                held.wait(timeout=5)

        # Rollback restores v1 cleanly
        r_rb = self.run_installer(["--rollback", "--dir", str(prefix), "--no-modify-path"])
        self.assertEqual(r_rb.returncode, 0, r_rb.stderr)
        out_rb = subprocess.run([str(prefix / "bin" / "lakeport"), "--version"], capture_output=True, text=True, check=True)
        self.assertIn("probe-v1", out_rb.stdout)
        self.assertEqual(sha256_file(prefix / "bin" / "lakeport"), sha256_bytes(v1_bin))
        self.assertEqual(sha256_file(prefix / "lib" / lib_name), sha256_bytes(v1_lib))
        self.assert_no_orphan_temps(prefix)

    # 22. Local-archive mode (--archive <file> verified against sibling SHA256SUMS.txt + share/ payload)
    def test_local_archive_flag_and_share_payload(self) -> None:
        rel_dir = self.root / "local-archive-rel"
        lock_bytes = b'{"schema":"lakeport.release-inputs/1"}\n'
        rt_bytes = b"fake-runtime-payload\n"
        info = write_valid_release(
            rel_dir,
            version="0.0.0-canary.1",
            version_label="0.0.0-canary.1",
            also_latest_alias=False,
            extra_entries=[
                ("share", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
                ("share/lakeport", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
                ("share/lakeport/release-inputs.lock.json", lock_bytes, {"type": tarfile.REGTYPE, "mode": 0o644}),
                ("share/lakeport/runtime", None, {"type": tarfile.DIRTYPE, "mode": 0o755}),
                ("share/lakeport/runtime/bundle.bin", rt_bytes, {"type": tarfile.REGTYPE, "mode": 0o644}),
            ],
        )
        archive_path = rel_dir / info["archive_name"]

        # Part A: valid --archive <file> install (with relative path) preserves bin/, lib/, and share/
        prefix_a = self.root / "archive-prefix-a"
        rel_archive_arg = f"./local-archive-rel/{info['archive_name']}"
        ra = self.run_installer(
            ["--archive", rel_archive_arg, "--dir", str(prefix_a), "--no-modify-path"],
            cwd=self.root,
        )
        self.assertEqual(ra.returncode, 0, f"--archive install failed: {ra.stdout}\n{ra.stderr}")
        self.assertIn("Installed: lakeport 0.0.0-canary.1", ra.stdout)
        self.assertEqual(sha256_file(prefix_a / "bin" / "lakeport"), info["cli_sha"])
        self.assertEqual(sha256_file(prefix_a / "lib" / "libfixture.so"), info["lib_sha"])
        installed_lock = prefix_a / "current" / "share" / "lakeport" / "release-inputs.lock.json"
        installed_rt = prefix_a / "current" / "share" / "lakeport" / "runtime" / "bundle.bin"
        self.assertTrue(installed_lock.is_file(), "share/lakeport/release-inputs.lock.json must be installed")
        self.assertEqual(sha256_file(installed_lock), sha256_bytes(lock_bytes))
        self.assertEqual(sha256_file(installed_rt), sha256_bytes(rt_bytes))
        self.assert_no_orphan_temps(prefix_a)

        # Part B: --archive=<file> form works identically
        prefix_b = self.root / "archive-prefix-b"
        rb = self.run_installer([f"--archive={archive_path}", "--dir", str(prefix_b), "--no-modify-path"])
        self.assertEqual(rb.returncode, 0, rb.stderr)
        self.assertEqual(sha256_file(prefix_b / "bin" / "lakeport"), info["cli_sha"])
        self.assert_no_orphan_temps(prefix_b)

        # Part C: tampered sibling SHA256SUMS.txt fails closed before creating prefix
        rel_bad = self.root / "local-archive-bad-sha"
        info_bad = write_valid_release(rel_bad, version="0.0.0-bad.1", version_label="0.0.0-bad.1", also_latest_alias=False)
        (rel_bad / "SHA256SUMS.txt").write_text(f"{'f' * 64}  {info_bad['archive_name']}\n", encoding="utf-8")
        prefix_bad = self.root / "archive-prefix-bad"
        rc = self.run_installer(["--archive", str(rel_bad / info_bad["archive_name"]), "--dir", str(prefix_bad), "--no-modify-path"])
        self.assertNotEqual(rc.returncode, 0)
        self.assertIn("SHA-256 verification FAILED", rc.stderr)
        self.assertFalse((prefix_bad / "bin" / "lakeport").exists())

        # Part D: missing sibling SHA256SUMS.txt fails closed
        rel_nosums = self.root / "local-archive-nosums"
        info_ns = write_valid_release(rel_nosums, version="0.0.0-ns.1", version_label="0.0.0-ns.1", also_latest_alias=False)
        (rel_nosums / "SHA256SUMS.txt").unlink()
        prefix_ns = self.root / "archive-prefix-nosums"
        rd = self.run_installer(["--archive", str(rel_nosums / info_ns["archive_name"]), "--dir", str(prefix_ns), "--no-modify-path"])
        self.assertNotEqual(rd.returncode, 0)
        self.assertIn("SHA256SUMS.txt", rd.stderr)
        self.assertFalse(prefix_ns.exists())

        # Part E: remote URL or missing file rejected by --archive
        re_url = self.run_installer(["--archive", "https://example.invalid/lakeport.tar.gz", "--dir", str(self.root / "never"), "--no-modify-path"])
        self.assertEqual(re_url.returncode, 2)
        re_missing = self.run_installer(["--archive", str(self.root / "does-not-exist.tar.gz"), "--dir", str(self.root / "never"), "--no-modify-path"])
        self.assertNotEqual(re_missing.returncode, 0)


if __name__ == "__main__":
    unittest.main(verbosity=2)
