#!/usr/bin/env python3
"""End-to-end tests for `lakeport upgrade`, `lakeport rollback`, `scripts/install.sh`,
Linux `.deb` (`dpkg-deb` + `md5sum` + `sha256sum`) & portable `tarball`/`AppDir` packaging,
and fail-closed cross-OS `--package dmg|ipa|msix|aab` tool/credential validation.

Operational rules:
- All scratch, build, and temp-prefix directories live under disk-backed
  `/home/ubuntu/.cache/lakeport/tasks/...` (never `/dev/shm`).
"""

from __future__ import annotations

import hashlib
import json
import os
import pathlib
import shutil
import struct
import subprocess
import tarfile
import tempfile
import unittest
import zlib

REPO_ROOT = pathlib.Path(__file__).resolve().parents[3]
CLI_BIN = REPO_ROOT / "packages/lakeport-cli/bin/lakeport"
INSTALL_SH = REPO_ROOT / "scripts/install.sh"
DEFAULT_TASK_ROOT = pathlib.Path(
    os.environ.get(
        "LAKEPORT_WAVE6_TASK_DIR",
        "/home/ubuntu/.cache/lakeport/tasks/wave6-packaging-plugins-20261127/cli-pkg-tests",
    )
)


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def make_valid_1x1_png() -> bytes:
    """Construct a valid 1x1 RGBA PNG image with exact CRC32 checksums."""
    def chunk(tag: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(tag + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)

    sig = b"\x89PNG\r\n\x1a\n"
    ihdr = chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 6, 0, 0, 0))
    raw_row = b"\x00\x4f\x46\xe5\xff"  # filter=0 + indigo RGBA pixel
    idat = chunk(b"IDAT", zlib.compress(raw_row))
    iend = chunk(b"IEND", b"")
    return sig + ihdr + idat + iend


def compile_tiny_elf_binary(out_bin: pathlib.Path, version_banner: str, tmp_dir: pathlib.Path) -> None:
    c_src = tmp_dir / f"{out_bin.name}.c"
    c_src.write_text(
        f"""#include <stdio.h>
#include <string.h>
int main(int argc, char **argv) {{
    if (argc >= 2 && strcmp(argv[1], "--version") == 0) {{
        puts("{version_banner}");
        return 0;
    }}
    if (argc >= 2 && strcmp(argv[1], "--help") == 0) {{
        puts("usage: {out_bin.name}");
        return 0;
    }}
    puts("{version_banner} running");
    return 0;
}}
""",
        encoding="utf-8",
    )
    env = os.environ.copy()
    env["TMPDIR"] = str(tmp_dir)
    subprocess.run(
        ["cc", "-O2", "-std=c11", str(c_src), "-o", str(out_bin)],
        check=True,
        env=env,
    )
    out_bin.chmod(0o755)


def build_cli_release_dir(
    rel_dir: pathlib.Path,
    version: str,
    target: str,
    lakeport_bin: pathlib.Path,
    tmp_dir: pathlib.Path,
    bundle_shared_libs: bool = False,
) -> tuple[pathlib.Path, str, str]:
    """Create `<rel_dir>/<version>/lakeport-<version>-<target>.tar.gz` + `SHA256SUMS.txt`."""
    ver_dir = rel_dir / version
    stage = tmp_dir / f"stage-{version}"
    if stage.exists():
        shutil.rmtree(stage)
    (stage / "bin").mkdir(parents=True)
    (stage / "lib").mkdir(parents=True)
    ver_dir.mkdir(parents=True, exist_ok=True)

    dst_bin = stage / "bin/lakeport"
    shutil.copy2(lakeport_bin, dst_bin)
    dst_bin.chmod(0o755)
    bin_sha = sha256_file(dst_bin)

    files_map = {"bin/lakeport": bin_sha}
    if bundle_shared_libs:
        ldd = subprocess.run(["ldd", str(dst_bin)], capture_output=True, text=True, check=False)
        for line in ldd.stdout.splitlines():
            parts = line.split()
            if len(parts) >= 3 and parts[0] in ("libz.so.1", "libgcc_s.so.1", "libleanshared.so"):
                src_so = pathlib.Path(parts[2])
                if src_so.is_file():
                    dst_so = stage / "lib" / parts[0]
                    shutil.copyfile(src_so, dst_so)
                    dst_so.chmod(0o644)
                    files_map[f"lib/{parts[0]}"] = sha256_file(dst_so)

    manifest_lines = [f"{sha}  {rel}" for rel, sha in sorted(files_map.items())]
    (stage / "MANIFEST.sha256").write_text("\n".join(manifest_lines) + "\n", encoding="utf-8")
    (stage / "checksums.json").write_text(
        json.dumps(
            {
                "schema": "lakeport.cli-checksums/1",
                "target": target,
                "version": version,
                "status": "built",
                "files": files_map,
            },
            indent=2,
        )
        + "\n",
        encoding="utf-8",
    )

    arch_name = f"lakeport-{version}-{target}.tar.gz"
    arch_path = ver_dir / arch_name
    env = os.environ.copy()
    env["TMPDIR"] = str(tmp_dir)
    subprocess.run(
        [
            "tar",
            "--sort=name",
            "--mtime=UTC 2026-01-01",
            "--owner=0",
            "--group=0",
            "--numeric-owner",
            "-C",
            str(stage),
            "-czf",
            str(arch_path),
            "bin",
            "lib",
            "MANIFEST.sha256",
            "checksums.json",
        ],
        check=True,
        env=env,
    )
    arch_sha = sha256_file(arch_path)
    (ver_dir / "SHA256SUMS.txt").write_text(f"{arch_sha}  {arch_name}\n", encoding="utf-8")
    return arch_path, arch_sha, bin_sha


def detect_target() -> str:
    os_name = subprocess.check_output(["uname", "-s"], text=True).strip()
    arch_name = subprocess.check_output(["uname", "-m"], text=True).strip()
    os_tok = "linux" if os_name == "Linux" else "darwin"
    arch_tok = "x64" if arch_name in ("x86_64", "amd64") else "arm64"
    return f"{os_tok}-{arch_tok}"


class TestUpgradeRollbackAndPackaging(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        assert not str(DEFAULT_TASK_ROOT).startswith("/dev/shm"), "Refusing /dev/shm task root"
        assert CLI_BIN.is_file() and os.access(CLI_BIN, os.X_OK), f"Missing compiled CLI at {CLI_BIN}"
        DEFAULT_TASK_ROOT.mkdir(parents=True, exist_ok=True)
        cls.work_root = pathlib.Path(tempfile.mkdtemp(prefix="run-", dir=str(DEFAULT_TASK_ROOT)))
        cls.tmp_dir = cls.work_root / "tmp"
        cls.tmp_dir.mkdir(parents=True, exist_ok=True)
        cls.target = detect_target()

    @classmethod
    def tearDownClass(cls) -> None:
        if hasattr(cls, "work_root") and cls.work_root.exists():
            shutil.rmtree(cls.work_root, ignore_errors=True)

    def run_cmd(
        self, argv: list[str], extra_env: dict[str, str | None] | None = None
    ) -> subprocess.CompletedProcess[str]:
        env = os.environ.copy()
        env["TMPDIR"] = str(self.tmp_dir)
        env["LAKEPORT_TASK_DIR"] = str(self.work_root / "cli-tasks")
        if extra_env:
            for k, v in extra_env.items():
                if v is None:
                    env.pop(k, None)
                else:
                    env[k] = v
        return subprocess.run(argv, capture_output=True, text=True, env=env, check=False)

    def test_01_end_to_end_install_upgrade_corrupt_refusal_and_rollback(self) -> None:
        prefix = self.work_root / "managed-prefix"
        rel_repo = self.work_root / "releases-mirror"
        gen1_bin = self.work_root / "lakeport-gen1"
        compile_tiny_elf_binary(gen1_bin, "lakeport 0.9.0-gen1 (test-build)", self.tmp_dir)

        _, _, hash_v1 = build_cli_release_dir(
            rel_repo, "v0.9.0", self.target, gen1_bin, self.tmp_dir, bundle_shared_libs=False
        )
        arch_v2, _, hash_v2 = build_cli_release_dir(
            rel_repo, "v1.0.0", self.target, CLI_BIN, self.tmp_dir, bundle_shared_libs=True
        )
        self.assertNotEqual(hash_v1, hash_v2)

        # 1. Initial install into temp prefix via `scripts/install.sh --prefix ... --source ...`
        r_inst = self.run_cmd(
            [
                "sh",
                str(INSTALL_SH),
                "--version",
                "v0.9.0",
                "--prefix",
                str(prefix),
                "--source",
                str(rel_repo),
                "--no-modify-path",
            ]
        )
        self.assertEqual(r_inst.returncode, 0, msg=r_inst.stderr + "\n" + r_inst.stdout)
        self.assertTrue((prefix / "current").is_symlink())
        self.assertTrue((prefix / "bin").is_symlink())
        self.assertFalse((prefix / "previous").exists())
        self.assertEqual(sha256_file(prefix / "bin/lakeport"), hash_v1)

        # 2. Fail-closed rollback when no `previous` generation exists
        r_rb_missing = self.run_cmd([str(CLI_BIN), "rollback", "--prefix", str(prefix)])
        self.assertNotEqual(r_rb_missing.returncode, 0)
        self.assertIn("no previous generation", r_rb_missing.stderr)
        self.assertEqual(sha256_file(prefix / "bin/lakeport"), hash_v1)

        # 3. `--dry-run` on both `rollback` and `upgrade` mutates nothing
        r_rb_dry = self.run_cmd([str(CLI_BIN), "rollback", "--prefix", str(prefix), "--dry-run"])
        self.assertEqual(r_rb_dry.returncode, 0, msg=r_rb_dry.stderr)
        self.assertIn("dry-run", r_rb_dry.stdout)

        r_up_dry = self.run_cmd(
            [
                str(CLI_BIN),
                "upgrade",
                "--version",
                "v1.0.0",
                "--prefix",
                str(prefix),
                "--source",
                str(rel_repo),
                "--dry-run",
            ]
        )
        self.assertEqual(r_up_dry.returncode, 0, msg=r_up_dry.stderr)
        self.assertIn("dry-run", r_up_dry.stdout)
        self.assertEqual(sha256_file(prefix / "bin/lakeport"), hash_v1)
        self.assertFalse((prefix / "previous").exists())

        # 4. Fail-closed refusal on `/dev/shm` prefix
        r_shm = self.run_cmd(
            [str(CLI_BIN), "upgrade", "--version", "v1.0.0", "--prefix", "/dev/shm/lakeport-bad", "--dry-run"]
        )
        self.assertNotEqual(r_shm.returncode, 0)
        self.assertIn("/dev/shm", r_shm.stderr)

        # 5. Fail-closed refusal on corrupt/tampered archive (SHA-256 mismatch)
        corrupt_dir = self.work_root / "corrupt-mirror/v1.0.0"
        corrupt_dir.mkdir(parents=True, exist_ok=True)
        corrupt_arch = corrupt_dir / arch_v2.name
        raw_bytes = bytearray(arch_v2.read_bytes())
        raw_bytes[-1] ^= 0xFF
        corrupt_arch.write_bytes(bytes(raw_bytes))
        shutil.copy2(arch_v2.parent / "SHA256SUMS.txt", corrupt_dir / "SHA256SUMS.txt")

        r_corrupt = self.run_cmd(
            [
                str(CLI_BIN),
                "upgrade",
                "--version",
                "v1.0.0",
                "--prefix",
                str(prefix),
                "--source",
                str(corrupt_arch),
            ]
        )
        self.assertNotEqual(r_corrupt.returncode, 0)
        self.assertIn("SHA-256 verification FAILED", r_corrupt.stderr)
        self.assertEqual(sha256_file(prefix / "bin/lakeport"), hash_v1)
        self.assertFalse((prefix / "previous").exists())

        # 6. Live transactional `lakeport upgrade` to v1.0.0 (testing direct archive `--source`)
        r_up = self.run_cmd(
            [
                str(CLI_BIN),
                "upgrade",
                "--version",
                "v1.0.0",
                "--prefix",
                str(prefix),
                "--source",
                str(arch_v2),
            ]
        )
        self.assertEqual(r_up.returncode, 0, msg=r_up.stderr + "\n" + r_up.stdout)
        self.assertIn("SHA-256 verified", r_up.stdout)
        self.assertEqual(sha256_file(prefix / "bin/lakeport"), hash_v2)
        cur_after_up = os.readlink(prefix / "current")
        prev_after_up = os.readlink(prefix / "previous")
        self.assertTrue(cur_after_up.startswith("releases/v1.0.0-"))
        self.assertTrue(prev_after_up.startswith("releases/v0.9.0-"))

        # 7. Live transactional `lakeport rollback` invoked directly via the installed binary
        #    inside the temp prefix (testing enclosing-prefix auto-discovery + atomic swap!)
        r_rb = self.run_cmd(
            [str(prefix / "bin/lakeport"), "rollback"],
            extra_env={"LAKEPORT_INSTALL_ROOT": None},
        )
        self.assertEqual(r_rb.returncode, 0, msg=r_rb.stderr + "\n" + r_rb.stdout)
        self.assertIn("0.9.0-gen1", r_rb.stdout)
        # Exact binary SHA-256 restored!
        self.assertEqual(sha256_file(prefix / "bin/lakeport"), hash_v1)
        self.assertEqual(os.readlink(prefix / "current"), prev_after_up)
        self.assertEqual(os.readlink(prefix / "previous"), cur_after_up)

    def test_02_linux_deb_dpkg_deb_and_tarball_appdir_packaging(self) -> None:
        pkg_work = self.work_root / "linux-pkg"
        pkg_work.mkdir(parents=True, exist_ok=True)

        app_bin = pkg_work / "harbor-notes"
        compile_tiny_elf_binary(app_bin, "harbor-notes 1.2.3", self.tmp_dir)

        css_in = pkg_work / "app.css"
        css_in.write_text(".card { padding: 12px; color: #1e293b; }\n", encoding="utf-8")
        lpcss_out = pkg_work / "bundle.lpcss"
        r_css = self.run_cmd([str(CLI_BIN), "compile-lpcss", str(css_in), str(lpcss_out)])
        self.assertEqual(r_css.returncode, 0, msg=r_css.stderr)

        png_icon = pkg_work / "icon.png"
        png_icon.write_bytes(make_valid_1x1_png())
        svg_icon = pkg_work / "icon.svg"
        svg_icon.write_text(
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><circle cx="32" cy="32" r="28"/></svg>\n',
            encoding="utf-8",
        )

        # A. Build & verify `.deb` package
        deb_out = pkg_work / "harbor-notes_1.2.3_amd64.deb"
        r_deb = self.run_cmd(
            [
                str(CLI_BIN),
                "package",
                "deb",
                "--binary",
                str(app_bin),
                "--lpcss",
                str(lpcss_out),
                "--icon",
                str(png_icon),
                "--name",
                "harbor-notes",
                "--bundle-id",
                "dev.lakeport.harbornotes",
                "--version",
                "1.2.3",
                "--title",
                "Harbor Notes",
                "--description",
                "Verified Lakeport GTK4 desktop notes client",
                "--maintainer",
                "Lakeport Release <release@lakeport.dev>",
                "--out",
                str(deb_out),
                "--json",
            ]
        )
        self.assertEqual(r_deb.returncode, 0, msg=r_deb.stderr + "\n" + r_deb.stdout)
        receipt = json.loads(r_deb.stdout)
        self.assertEqual(receipt["schema"], "lakeport.linux-deb-receipt/1")
        self.assertTrue(receipt["dpkg_deb_verified"])
        self.assertEqual(receipt["signingStatus"], "unsigned")
        self.assertFalse(receipt["distributionVerified"])
        self.assertTrue(deb_out.is_file())

        # Verify `ar` member order
        ar_list = subprocess.check_output(["ar", "t", str(deb_out)], text=True).splitlines()
        self.assertEqual(ar_list, ["debian-binary", "control.tar.gz", "data.tar.gz"])

        # Independent `dpkg-deb --info` and `dpkg-deb --contents` verification
        info_out = subprocess.check_output(["dpkg-deb", "--info", str(deb_out)], text=True)
        self.assertIn("Package: harbor-notes", info_out)
        self.assertIn("Version: 1.2.3", info_out)
        self.assertIn("Maintainer: Lakeport Release <release@lakeport.dev>", info_out)

        contents_out = subprocess.check_output(["dpkg-deb", "--contents", str(deb_out)], text=True)
        self.assertIn("./usr/bin/harbor-notes", contents_out)
        self.assertIn("./usr/lib/harbor-notes/harbor-notes", contents_out)
        self.assertIn("./usr/lib/harbor-notes/bundle.lpcss", contents_out)
        self.assertIn("./usr/share/applications/dev.lakeport.harbornotes.desktop", contents_out)
        self.assertIn("./usr/share/icons/hicolor/256x256/apps/dev.lakeport.harbornotes.png", contents_out)
        self.assertIn("./usr/share/doc/harbor-notes/SHA256SUMS", contents_out)

        # Extract control + data and cross-verify BOTH `md5sums` and `sha256sums` with GNU coreutils!
        extracted_data = pkg_work / "deb-extracted-data"
        extracted_ctrl = pkg_work / "deb-extracted-ctrl"
        subprocess.run(["dpkg-deb", "-x", str(deb_out), str(extracted_data)], check=True)
        subprocess.run(["dpkg-deb", "-e", str(deb_out), str(extracted_ctrl)], check=True)

        md5_chk = subprocess.run(
            ["md5sum", "-c", str(extracted_ctrl / "md5sums")],
            cwd=str(extracted_data),
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(md5_chk.returncode, 0, msg=md5_chk.stderr + "\n" + md5_chk.stdout)

        sha_chk = subprocess.run(
            ["sha256sum", "-c", str(extracted_ctrl / "sha256sums")],
            cwd=str(extracted_data),
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(sha_chk.returncode, 0, msg=sha_chk.stderr + "\n" + sha_chk.stdout)

        # Verify wrapper in extracted `/usr/bin/harbor-notes` executes the underlying ELF binary
        run_wrap = self.run_cmd([str(extracted_data / "usr/bin/harbor-notes"), "--version"])
        self.assertEqual(run_wrap.returncode, 0, msg=run_wrap.stderr)
        self.assertEqual(run_wrap.stdout.strip(), "harbor-notes 1.2.3")

        # B. Build & verify portable Linux `tarball` (`AppDir` inside `.tar.gz`)
        tar_out = pkg_work / "harbor-notes_1.2.3_amd64.tar.gz"
        r_tar = self.run_cmd(
            [
                str(CLI_BIN),
                "package",
                "tarball",
                "--binary",
                str(app_bin),
                "--lpcss",
                str(lpcss_out),
                "--icon",
                str(svg_icon),
                "--name",
                "harbor-notes",
                "--bundle-id",
                "dev.lakeport.harbornotes",
                "--version",
                "1.2.3",
                "--title",
                "Harbor Notes",
                "--description",
                "Portable AppDir tarball",
                "--out",
                str(tar_out),
                "--json",
            ]
        )
        self.assertEqual(r_tar.returncode, 0, msg=r_tar.stderr)
        tar_receipt = json.loads(r_tar.stdout)
        self.assertEqual(tar_receipt["schema"], "lakeport.linux-tarball-receipt/1")
        with tarfile.open(tar_out, "r:gz") as tf:
            names = tf.getnames()
            self.assertIn("harbor-notes.AppDir/AppRun", names)
            self.assertIn("harbor-notes.AppDir/dev.lakeport.harbornotes.desktop", names)
            self.assertIn("harbor-notes.AppDir/dev.lakeport.harbornotes.svg", names)
            tf.extractall(pkg_work / "untar", filter="data")
        run_apprun = self.run_cmd([str(pkg_work / "untar/harbor-notes.AppDir/AppRun"), "--version"])
        self.assertEqual(run_apprun.returncode, 0)
        self.assertEqual(run_apprun.stdout.strip(), "harbor-notes 1.2.3")

        # C. Fail-closed Linux `.deb` negative tests (missing icon, corrupt icon, non-ELF binary, missing maintainer, --distribute)
        r_no_icon = self.run_cmd(
            [
                str(CLI_BIN), "package", "deb",
                "--binary", str(app_bin), "--lpcss", str(lpcss_out),
                "--icon", str(pkg_work / "nonexistent.png"),
                "--name", "harbor-notes", "--bundle-id", "dev.lakeport.harbornotes",
                "--version", "1.2.3", "--title", "Harbor", "--description", "Desc",
                "--maintainer", "Team <t@example.com>", "--out", str(pkg_work / "bad1.deb"),
            ]
        )
        self.assertNotEqual(r_no_icon.returncode, 0)
        self.assertIn("icon", r_no_icon.stderr.lower())

        bad_png = pkg_work / "corrupt.png"
        bad_png.write_bytes(b"NOT_A_PNG_HEADER_1234567890")
        r_bad_png = self.run_cmd(
            [
                str(CLI_BIN), "package", "deb",
                "--binary", str(app_bin), "--lpcss", str(lpcss_out),
                "--icon", str(bad_png),
                "--name", "harbor-notes", "--bundle-id", "dev.lakeport.harbornotes",
                "--version", "1.2.3", "--title", "Harbor", "--description", "Desc",
                "--maintainer", "Team <t@example.com>", "--out", str(pkg_work / "bad2.deb"),
            ]
        )
        self.assertNotEqual(r_bad_png.returncode, 0)
        self.assertIn("png", r_bad_png.stderr.lower())

        fake_bin = pkg_work / "script-not-elf"
        fake_bin.write_text("#!/bin/sh\necho fake\n", encoding="utf-8")
        r_non_elf = self.run_cmd(
            [
                str(CLI_BIN), "package", "deb",
                "--binary", str(fake_bin), "--lpcss", str(lpcss_out),
                "--icon", str(png_icon),
                "--name", "harbor-notes", "--bundle-id", "dev.lakeport.harbornotes",
                "--version", "1.2.3", "--title", "Harbor", "--description", "Desc",
                "--maintainer", "Team <t@example.com>", "--out", str(pkg_work / "bad3.deb"),
            ]
        )
        self.assertNotEqual(r_non_elf.returncode, 0)
        self.assertIn("elf", r_non_elf.stderr.lower())

        r_no_maint = self.run_cmd(
            [
                str(CLI_BIN), "package", "deb",
                "--binary", str(app_bin), "--lpcss", str(lpcss_out),
                "--icon", str(png_icon),
                "--name", "harbor-notes", "--bundle-id", "dev.lakeport.harbornotes",
                "--version", "1.2.3", "--title", "Harbor", "--description", "Desc",
                "--out", str(pkg_work / "bad4.deb"),
            ]
        )
        self.assertNotEqual(r_no_maint.returncode, 0)
        self.assertIn("maintainer", r_no_maint.stderr.lower())

        r_dist_deb = self.run_cmd(
            [
                str(CLI_BIN), "package", "deb", "--distribute",
                "--binary", str(app_bin), "--lpcss", str(lpcss_out),
                "--icon", str(png_icon),
                "--name", "harbor-notes", "--bundle-id", "dev.lakeport.harbornotes",
                "--version", "1.2.3", "--title", "Harbor", "--description", "Desc",
                "--maintainer", "Team <t@example.com>", "--out", str(pkg_work / "bad5.deb"),
            ],
            extra_env={"LAKEPORT_LINUX_SIGNER": None},
        )
        self.assertNotEqual(r_dist_deb.returncode, 0)
        self.assertIn("--distribute", r_dist_deb.stderr)

    def test_03_fail_closed_cross_os_formats_missing_tools_and_credentials(self) -> None:
        # Minimal project fixture for `lakeport build <target> <proj> --package <fmt>` preflight checks
        proj = self.work_root / "preflight-app"
        (proj / "src").mkdir(parents=True, exist_ok=True)
        (proj / "lakefile.toml").write_text(
            'name = "preflight-app"\nversion = "0.1.0"\n\n[[lean_lib]]\nname = "PreflightApp"\nsrcDir = "src"\n\n'
            '[lakeport]\nentry = "Main"\nbundleId = "dev.lakeport.preflight"\n',
            encoding="utf-8",
        )
        (proj / "src/Main.lean").write_text("def x : Nat := 1\n", encoding="utf-8")

        clean_signing_env = {
            "LAKEPORT_APPLE_REMOTE": None,
            "LAKEPORT_MACOS_SIGNING_IDENTITY": None,
            "LAKEPORT_IOS_SIGNING_IDENTITY": None,
            "LAKEPORT_IOS_PROVISIONING_PROFILE": None,
            "LAKEPORT_WINDOWS_CERT": None,
            "LAKEPORT_MAKEAPPX_BIN": None,
            "LAKEPORT_ANDROID_KEYSTORE": None,
            "LAKEPORT_ANDROID_KEY_ALIAS": None,
            "LAKEPORT_ANDROID_STORE_PASSWORD": None,
            "LAKEPORT_ANDROID_KEY_PASSWORD": None,
            "LAKEPORT_BUNDLETOOL_JAR": None,
        }

        # Target/format mismatch rejections on `lakeport build`
        r_mismatch1 = self.run_cmd([str(CLI_BIN), "build", "web", str(proj), "--package", "deb"], clean_signing_env)
        self.assertEqual(r_mismatch1.returncode, 2)
        self.assertIn("only to target 'linux'", r_mismatch1.stderr)

        r_mismatch2 = self.run_cmd([str(CLI_BIN), "build", "linux", str(proj), "--package", "dmg"], clean_signing_env)
        self.assertEqual(r_mismatch2.returncode, 2)
        self.assertIn("only to target 'macos'", r_mismatch2.stderr)

        # Linux `--package deb` preflight rejection when metadata/icon is absent in project
        r_linux_no_meta = self.run_cmd(
            [str(CLI_BIN), "build", "linux", str(proj), "--package", "deb"], clean_signing_env
        )
        self.assertNotEqual(r_linux_no_meta.returncode, 0)
        self.assertIn("description", r_linux_no_meta.stderr.lower())

        # macOS `dmg`: missing `hdiutil` AND missing `--distribute` signing identity
        r_dmg_tool = self.run_cmd([str(CLI_BIN), "build", "macos", str(proj), "--package", "dmg"], clean_signing_env)
        self.assertNotEqual(r_dmg_tool.returncode, 0)
        self.assertIn("hdiutil", r_dmg_tool.stderr)

        r_dmg_cred = self.run_cmd(
            [str(CLI_BIN), "build", "macos", str(proj), "--package", "dmg", "--distribute"], clean_signing_env
        )
        self.assertNotEqual(r_dmg_cred.returncode, 0)
        self.assertIn("LAKEPORT_MACOS_SIGNING_IDENTITY", r_dmg_cred.stderr)

        # iOS `ipa`: missing `xcodebuild` AND missing `--distribute` signing identity/profile
        r_ipa_tool = self.run_cmd([str(CLI_BIN), "build", "ios", str(proj), "--package", "ipa"], clean_signing_env)
        self.assertNotEqual(r_ipa_tool.returncode, 0)
        self.assertIn("xcodebuild", r_ipa_tool.stderr)

        r_ipa_cred = self.run_cmd(
            [str(CLI_BIN), "build", "ios", str(proj), "--package", "ipa", "--distribute"], clean_signing_env
        )
        self.assertNotEqual(r_ipa_cred.returncode, 0)
        self.assertIn("LAKEPORT_IOS_SIGNING_IDENTITY", r_ipa_cred.stderr)

        # Windows `msix`: missing `makeappx` AND missing `--distribute` Authenticode certificate
        r_msix_tool = self.run_cmd([str(CLI_BIN), "build", "windows", str(proj), "--package", "msix"], clean_signing_env)
        self.assertNotEqual(r_msix_tool.returncode, 0)
        self.assertIn("makeappx", r_msix_tool.stderr)

        r_msix_cred = self.run_cmd(
            [str(CLI_BIN), "build", "windows", str(proj), "--package", "msix", "--distribute"], clean_signing_env
        )
        self.assertNotEqual(r_msix_cred.returncode, 0)
        self.assertIn("LAKEPORT_WINDOWS_CERT", r_msix_cred.stderr)

        # Android `aab`: missing `bundletool` AND missing `--distribute` release keystore
        r_aab_tool = self.run_cmd([str(CLI_BIN), "build", "android", str(proj), "--package", "aab"], clean_signing_env)
        self.assertNotEqual(r_aab_tool.returncode, 0)
        self.assertIn("bundletool", r_aab_tool.stderr)

        r_aab_cred = self.run_cmd(
            [str(CLI_BIN), "build", "android", str(proj), "--package", "aab", "--distribute"], clean_signing_env
        )
        self.assertNotEqual(r_aab_cred.returncode, 0)
        self.assertIn("LAKEPORT_ANDROID_KEYSTORE", r_aab_cred.stderr)


if __name__ == "__main__":
    unittest.main()
