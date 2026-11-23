#!/usr/bin/env python3
"""Lightweight pure-Python/bash verification of `scripts/release/package-cli.sh --runtime-only`.

Verifies without running Lean, C compilers, or emcc:
  1. Canonical `/dev/shm` refusal on `--out-dir` (lexical AND symlink escape before `mkdir -p`).
  2. Full `ar` container + per-member WebAssembly v1 (`\\x00asm\\x01\\x00\\x00\\x00`) inspection
     across all required runtime `.a` archives (including `em-cache/sysroot/lib/wasm32-emscripten/*.a`)
     plus closure archive module `.o` member coverage.
  3. Negative archive matrix: ELF, COFF, COFF-BigObj, LLVM bitcode, Mach-O, mixed Wasm+ELF,
     empty symbol-table-only archive, 9-byte `!<arch>\\nX`, truncated member payload, ELF `libc.a`,
     and Wasm closure archive missing receipt module `.o` members.
  4. Positive packaging coherence against a matching historical overlay when available.

Trust boundary:
  Passing Wasm v1 object-header inspection establishes archive container integrity and object
  target format; it does NOT replace isolated fresh-project `lakeport init -> check -> build web`
  linkability verification.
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

REPO_ROOT = pathlib.Path(__file__).resolve().parents[3]
PKG_SH = REPO_ROOT / "scripts/release/package-cli.sh"
DEFAULT_OVERLAY_CFG = pathlib.Path("/home/ubuntu/.cache/lakeport/tasks/cli-acceptance-audit-20261122/toolchain.json")
DEFAULT_SDK_SOURCE = pathlib.Path("/home/ubuntu/.t3/worktrees/lakeport/t3-aad236e4")
TASK_BASE = pathlib.Path("/home/ubuntu/.cache/lakeport/tasks")


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def make_ar(members: list[tuple[str, bytes]]) -> bytes:
    out = bytearray(b"!<arch>\n")
    for name, data in members:
        nm = name if name in ("/", "//") else (name + "/")
        hdr = f"{nm:<16}{'0':<12}{'0':<6}{'0':<6}{'100644':<8}{len(data):<10}`\n".encode("ascii")
        assert len(hdr) == 60
        out.extend(hdr)
        out.extend(data)
        if len(data) & 1:
            out.append(ord("\n"))
    return bytes(out)


def make_truncated_payload_ar() -> bytes:
    hdr = f"{'trunc.o/':<16}{'0':<12}{'0':<6}{'0':<6}{'100644':<8}{'128':<10}`\n".encode("ascii")
    return b"!<arch>\n" + hdr + b"\x00asm\x01\x00\x00\x00"


WASM_V1_OBJ = b"\x00asm\x01\x00\x00\x00" + b"\x00" * 16
ELF_OBJ = b"\x7fELF\x02\x01\x01\x00" + b"\x00" * 24
COFF_AMD64_OBJ = struct.pack("<HHIIIHH", 0x8664, 0, 0, 0, 0, 0, 0) + b"\x00" * 12
COFF_BIGOBJ_OBJ = struct.pack("<HHHH", 0x0000, 0xFFFF, 2, 0x8664) + b"\x00" * 48
LLVM_BITCODE_OBJ = b"BC\xc0\xde" + b"\x00" * 20
MACHO_OBJ = b"\xcf\xfa\xed\xfe" + b"\x00" * 20


class RuntimeBundlePackagerTests(unittest.TestCase):
    def setUp(self) -> None:
        TASK_BASE.mkdir(parents=True, exist_ok=True)
        self.work = pathlib.Path(tempfile.mkdtemp(prefix="pkg-review-test-", dir=str(TASK_BASE)))
        self.tmp = self.work / "tmp"
        self.tmp.mkdir(parents=True, exist_ok=True)
        self.env_base = {**os.environ, "TMPDIR": str(self.tmp)}

    def tearDown(self) -> None:
        if self.work.exists():
            shutil.rmtree(self.work)

    def _run_pkg(self, extra_args: list[str], extra_env: dict[str, str] | None = None) -> subprocess.CompletedProcess:
        env = dict(self.env_base)
        if extra_env:
            env.update(extra_env)
        return subprocess.run(
            ["bash", str(PKG_SH), *extra_args],
            env=env,
            capture_output=True,
            text=True,
            timeout=60,
            check=False,
        )

    def test_refuses_dev_shm_direct_and_via_symlink_without_creating_target(self) -> None:
        probe_target = pathlib.Path("/dev/shm/lakeport-pkg-review-must-not-exist")
        self.assertFalse(probe_target.exists(), "precondition: /dev/shm probe target must not exist")

        # 1. Direct lexical /dev/shm path
        p1 = self._run_pkg(["--runtime-only", "--target", "linux-x64", "--out-dir", str(probe_target)])
        self.assertEqual(p1.returncode, 2, p1.stderr)
        self.assertIn("/dev/shm", p1.stderr)
        self.assertFalse(probe_target.exists())

        # 2. Symlink pointing into /dev/shm (dangling target)
        link_parent = self.work / "shm-link"
        link_parent.symlink_to(probe_target)
        p2 = self._run_pkg(["--runtime-only", "--target", "linux-x64", "--out-dir", str(link_parent / "sub")])
        self.assertEqual(p2.returncode, 2, p2.stderr)
        self.assertIn("/dev/shm", p2.stderr)
        self.assertFalse(probe_target.exists())

    @unittest.skipUnless(
        DEFAULT_OVERLAY_CFG.is_file() and DEFAULT_SDK_SOURCE.is_dir(),
        "historical 220 overlay or read-only matching SDK source not present",
    )
    def test_positive_and_negative_wasm_archive_inspection(self) -> None:
        orig_cfg = json.loads(DEFAULT_OVERLAY_CFG.read_text(encoding="utf-8"))
        orig_closure_dir = pathlib.Path(orig_cfg["closureReleaseDir"])
        orig_receipt = json.loads((orig_closure_dir / "receipt.json").read_text(encoding="utf-8"))

        # Positive case: coherent 220 overlay + matching read-only SDK source passes all 9 Wasm archives
        pos_out = self.work / "pos-out"
        p_pos = self._run_pkg(
            [
                "--runtime-only",
                "--target", "linux-x64",
                "--version", "0.0.0-review.1",
                "--sdk-source-dir", str(DEFAULT_SDK_SOURCE),
                "--out-dir", str(pos_out),
            ],
            {"LAKEPORT_TOOLCHAIN_CONFIG": str(DEFAULT_OVERLAY_CFG)},
        )
        self.assertEqual(p_pos.returncode, 0, f"positive packaging failed:\n{p_pos.stdout}\n{p_pos.stderr}")
        tar_path = pos_out / "lakeport-runtime-0.0.0-review.1-linux-x64.tar.gz"
        self.assertTrue(tar_path.is_file())
        with tarfile.open(tar_path, "r:gz") as tf:
            reloc = json.loads(tf.extractfile("./closure/relocation-manifest.json").read().decode("utf-8"))
            self.assertEqual(reloc["sdk_git_dirty"], False)
            counts = reloc["wasm_v1_archive_member_counts"]
            self.assertEqual(len(counts), 9, counts)
            self.assertEqual(counts["closure/archives/libComponentEntry2Closure.a"], len(orig_receipt["modules"]))
            self.assertGreater(counts["em-cache/sysroot/lib/wasm32-emscripten/libc.a"], 0)
        shutil.rmtree(pos_out)

        # Negative matrix: every non-Wasm, mixed, empty, truncated, or incomplete archive MUST fail closed
        cases = [
            ("elf_closure", "closure", make_ar([("mod.o", ELF_OBJ)]), "detected ELF"),
            ("coff_closure", "closure", make_ar([("mod.o", COFF_AMD64_OBJ)]), "detected COFF"),
            ("coff_bigobj_std", "std", make_ar([("mod.o", COFF_BIGOBJ_OBJ)]), "COFF_ANON_OR_BIGOBJ"),
            ("bitcode_std", "std", make_ar([("mod.o", LLVM_BITCODE_OBJ)]), "LLVM_BITCODE"),
            ("macho_leanrt", "leanrt", make_ar([("mod.o", MACHO_OBJ)]), "MACH_O"),
            ("mixed_wasm_elf_leanrt", "leanrt", make_ar([("ok.o", WASM_V1_OBJ), ("bad.o", ELF_OBJ)]), "detected ELF"),
            ("empty_symtab_only_std", "std", make_ar([("/", b"\x00\x00\x00\x00")]), "zero Wasm object members"),
            ("truncated_9byte_std", "std", b"!<arch>\nX", "truncated ar member header"),
            ("truncated_payload_std", "std", make_truncated_payload_ar(), "truncated ar member payload"),
            ("elf_libc_emcache", "libc", make_ar([("libc.o", ELF_OBJ)]), "detected ELF"),
            ("incomplete_wasm_closure", "closure", make_ar([("OnlyOne.o", WASM_V1_OBJ)]), "missing Wasm object member"),
        ]

        for label, slot, payload, expected_err in cases:
            with self.subTest(case=label):
                case_dir = self.work / f"neg-{label}"
                out_dir = case_dir / "out"
                case_dir.mkdir(parents=True)
                cfg = dict(orig_cfg)
                if slot == "closure":
                    c_dir = case_dir / "closure"
                    c_dir.mkdir()
                    (c_dir / "lib").symlink_to(orig_closure_dir / "lib")
                    bad_arch = case_dir / "libComponentEntry2Closure.a"
                    bad_arch.write_bytes(payload)
                    bad_sha = sha256_bytes(payload)
                    rec = json.loads(json.dumps(orig_receipt))
                    for k in list(rec["archives"].keys()):
                        if k.endswith("/archives/libComponentEntry2Closure.a"):
                            rec["archives"][k] = bad_sha
                    (c_dir / "receipt.json").write_text(json.dumps(rec, indent=2) + "\n", encoding="utf-8")
                    cfg["closureReleaseDir"] = str(c_dir)
                    cfg["oleanBaseSource"] = str(orig_closure_dir / "lib")
                    cfg["closureArchive"] = str(bad_arch)
                elif slot == "std":
                    bad_std = case_dir / "libStd.a"
                    bad_std.write_bytes(payload)
                    cfg["stdArchive"] = str(bad_std)
                elif slot == "leanrt":
                    w_dir = case_dir / "webrt"
                    shutil.copytree(pathlib.Path(orig_cfg["webrtDir"]) / "build/init", w_dir / "build/init")
                    shutil.copytree(pathlib.Path(orig_cfg["webrtDir"]) / "build/libuv", w_dir / "build/libuv")
                    shutil.copytree(pathlib.Path(orig_cfg["webrtDir"]) / "build/include", w_dir / "build/include")
                    (w_dir / "build/leanrt").mkdir(parents=True)
                    (w_dir / "build/leanrt/libleanrt.a").write_bytes(payload)
                    cfg["webrtDir"] = str(w_dir)
                elif slot == "libc":
                    em_dir = case_dir / "em-cache"
                    shutil.copytree(pathlib.Path(orig_cfg["emCacheSource"]), em_dir)
                    (em_dir / "sysroot/lib/wasm32-emscripten/libc.a").write_bytes(payload)
                    cfg["emCacheSource"] = str(em_dir)

                cfg_file = case_dir / "toolchain.json"
                cfg_file.write_text(json.dumps(cfg, indent=2) + "\n", encoding="utf-8")
                proc = self._run_pkg(
                    [
                        "--runtime-only",
                        "--target", "linux-x64",
                        "--version", "0.0.0-review.1",
                        "--sdk-source-dir", str(DEFAULT_SDK_SOURCE),
                        "--out-dir", str(out_dir),
                    ],
                    {"LAKEPORT_TOOLCHAIN_CONFIG": str(cfg_file)},
                )
                self.assertNotEqual(proc.returncode, 0, f"{label} should be rejected")
                self.assertIn(expected_err, proc.stderr, f"{label}: stderr={proc.stderr}")
                self.assertFalse((out_dir / "lakeport-runtime-0.0.0-review.1-linux-x64.tar.gz").exists())
                shutil.rmtree(case_dir)


if __name__ == "__main__":
    unittest.main()
