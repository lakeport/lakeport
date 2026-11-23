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

import ast
import hashlib
import json
import os
import pathlib
import re
import shutil
import signal
import struct
import subprocess
import sys
import tarfile
import tempfile
import unittest
from unittest.mock import patch

REPO_ROOT = pathlib.Path(__file__).resolve().parents[3]
PKG_SH = REPO_ROOT / "scripts/release/package-cli.sh"
DEFAULT_OVERLAY_CFG = pathlib.Path("/home/ubuntu/.cache/lakeport/tasks/cli-acceptance-audit-20261122/toolchain.json")
DEFAULT_SDK_SOURCE = pathlib.Path("/home/ubuntu/.t3/worktrees/lakeport/t3-aad236e4")
TASK_BASE = pathlib.Path("/home/ubuntu/.cache/lakeport/tasks")
PACKAGE_TIMEOUT_SECONDS = 120


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def make_ar(members: list[tuple[str, bytes]]) -> bytes:
    """Build a GNU ar fixture, including its long-name table when necessary."""
    long_names = bytearray()
    offsets = {}
    encoded = []
    for name, data in members:
        if not isinstance(name, str) or not name or any(c in name for c in "\n\r\0"):
            raise ValueError("invalid archive fixture member name")
        if name not in ("/", "//") and "/" in name:
            raise ValueError("fixture members must be basenames")
        raw_name = name.encode("utf-8")
        short = name in ("/", "//") or (
            raw_name.isascii() and len(raw_name) <= 15 and name.strip() == name
        )
        if short:
            field = name if name in ("/", "//") else name + "/"
        else:
            if name not in offsets:
                offsets[name] = len(long_names)
                long_names.extend(raw_name + b"/\n")
            field = "/" + str(offsets[name])
        encoded.append((field, data))
    if long_names:
        if any(name == "//" for name, _ in members):
            raise ValueError("explicit and generated long-name tables cannot be combined")
        encoded.insert(0, ("//", bytes(long_names)))
    out = bytearray(b"!<arch>\n")
    for field, data in encoded:
        if len(field) > 16 or len(str(len(data))) > 10:
            raise ValueError("archive fixture header field overflow")
        hdr = f"{field:<16}{'0':<12}{'0':<6}{'0':<6}{'100644':<8}{len(data):<10}`\n".encode("ascii")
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


class ArchiveFixtureTests(unittest.TestCase):
    def test_long_unicode_and_duplicate_names_reach_production_inspector(self):
        blocks = re.findall(r"<<'PY'\n(.*?)\nPY", PKG_SH.read_text(), re.DOTALL)
        body = next(block for block in blocks if "def inspect_wasm_ar_archive" in block)
        parsed = ast.parse(body)
        selected = [node for node in parsed.body
                    if (isinstance(node, ast.FunctionDef) and node.name in {
                        "classify_non_wasm_member", "inspect_wasm_ar_archive"})
                    or (isinstance(node, ast.Assign) and any(
                        isinstance(t, ast.Name) and t.id in {"WASM_V1_MAGIC", "AR_SPECIAL_MEMBERS"}
                        for t in node.targets))]
        scope = {"pathlib": pathlib}
        exec(compile(ast.Module(body=selected, type_ignores=[]), str(PKG_SH), "exec"), scope)
        names = ["Short.o", "LakeportHost.Renderer.Diff.CompleteDiff.o", "秘密.module.o",
                 "LakeportHost.Renderer.Diff.CompleteDiff.o"]
        # Odd payload and odd long-name-table lengths exercise alignment, too.
        members = [(name, WASM_V1_OBJ + b"x") for name in names]
        payload = make_ar(members)
        self.assertEqual(payload, make_ar(members))
        self.assertIn(b"//              ", payload)
        TASK_BASE.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix="ar-fixture-", dir=TASK_BASE) as work:
            archive = pathlib.Path(work) / "fixture.a"
            archive.write_bytes(payload)
            self.assertEqual(scope["inspect_wasm_ar_archive"]("fixture.a", archive), names)

    def test_fixture_rejects_names_it_cannot_encode_unambiguously(self):
        for name in ["", "bad\nname.o", "bad\0name.o", "dir/member.o"]:
            with self.subTest(name=name), self.assertRaises(ValueError):
                make_ar([(name, WASM_V1_OBJ)])


class RuntimeBundlePackagerTests(unittest.TestCase):
    def setUp(self) -> None:
        TASK_BASE.mkdir(parents=True, exist_ok=True)
        self.work = pathlib.Path(tempfile.mkdtemp(prefix="pkg-review-test-", dir=str(TASK_BASE)))
        self.tmp = self.work / "tmp"
        self.tmp.mkdir(parents=True, exist_ok=True)
        self.env_base = {**os.environ, "TMPDIR": str(self.tmp)}
        self.resource_baseline_oom = None

    def tearDown(self) -> None:
        if self.work.exists():
            shutil.rmtree(self.work)

    def _run_pkg(self, extra_args: list[str], extra_env: dict[str, str] | None = None) -> subprocess.CompletedProcess:
        # SDK staging copies/compresses actual archives; recheck before every case.
        # Pure argument/path-refusal cases below do not stage the SDK.
        if "--sdk-source-dir" in extra_args:
            sys.path.insert(0, str(REPO_ROOT / "tools/proof-audit"))
            from audit import check_resource_guard
            resources = check_resource_guard(self.resource_baseline_oom, self.work)
            if self.resource_baseline_oom is None:
                self.resource_baseline_oom = resources["cgroup_oom_kill"]
        env = dict(self.env_base)
        if extra_env:
            env.update(extra_env)
        argv = ["bash", str(PKG_SH), *extra_args]
        proc = subprocess.Popen(argv, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                text=True, start_new_session=True)
        previous_term = signal.getsignal(signal.SIGTERM)
        def cancelled(signum, _frame):
            raise SystemExit(128 + signum)
        signal.signal(signal.SIGTERM, cancelled)
        try:
            stdout, stderr = proc.communicate(timeout=PACKAGE_TIMEOUT_SECONDS)
            return subprocess.CompletedProcess(argv, proc.returncode, stdout, stderr)
        except BaseException:
            # A killed shell can leave tar/gzip/Python descendants running. Own the whole group.
            try: os.killpg(proc.pid, signal.SIGTERM)
            except ProcessLookupError: pass
            try:
                proc.communicate(timeout=0.2)
            except subprocess.TimeoutExpired:
                try: os.killpg(proc.pid, signal.SIGKILL)
                except ProcessLookupError: pass
                proc.communicate(timeout=2)
            raise
        finally:
            signal.signal(signal.SIGTERM, previous_term)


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

    def test_timeout_stops_owned_child_group_and_propagates_error(self) -> None:
        fixture = self.work / 'timeout.sh'
        pid_file = self.work / 'child.pid'
        fixture.write_text("""trap 'kill "$child" 2>/dev/null || :; wait "$child" 2>/dev/null || :; exit 143' TERM
sleep 30 &
child=$!
printf '%s' "$child" > "$CHILD_PID_FILE"
wait "$child"
""")
        with patch.dict(globals(), {'PKG_SH': fixture, 'PACKAGE_TIMEOUT_SECONDS': 0.2}):
            with self.assertRaises(subprocess.TimeoutExpired):
                self._run_pkg([], {'CHILD_PID_FILE': str(pid_file)})
        self.assertTrue(pid_file.exists())
        child = int(pid_file.read_text())
        status = pathlib.Path(f'/proc/{child}/status')
        if status.exists():
            self.assertIn('State:\tZ', status.read_text(), 'timed-out child remains active')

    def test_missing_canonicalizers_fails_closed(self) -> None:
        script = PKG_SH.read_text()
        function = script[script.index("canonicalize_path() {"):script.index("\nassert_not_dev_shm() {")]
        # Override only discovery in the shell fixture, never the real tool PATH.
        proc = subprocess.run(["bash", "-c", function +
                               "\ncommand() { return 1; }\ncanonicalize_path /tmp/example\n"],
                              capture_output=True, text=True, timeout=5)
        self.assertEqual(proc.returncode, 2, proc.stderr)
        self.assertIn('required for canonical path checks', proc.stderr)
        self.assertEqual(proc.stdout, '')

    def test_exact_closure_membership_without_sdk_or_compilers(self) -> None:
        # Execute the production inspector AND coverage loop, not a copied predicate.
        blocks = re.findall(r"<<'PY'\n(.*?)\nPY", PKG_SH.read_text(), re.DOTALL)
        body = next(block for block in blocks if "def inspect_wasm_ar_archive" in block)
        parsed = ast.parse(body)
        names = {"WASM_V1_MAGIC", "AR_SPECIAL_MEMBERS", "required_archives", "wasm_archive_member_counts"}
        selected = [node for node in parsed.body
                    if (isinstance(node, ast.FunctionDef) and node.name in {"classify_non_wasm_member", "inspect_wasm_ar_archive"})
                    or (isinstance(node, ast.Assign) and any(isinstance(target, ast.Name) and target.id in names for target in node.targets))
                    or (isinstance(node, ast.For) and isinstance(node.target, ast.Name) and node.target.id == "req_arch")]
        self.assertEqual(len(selected), 7)
        program = compile(ast.Module(body=selected, type_ignores=[]), str(PKG_SH), 'exec')
        archive_rel = 'closure/archives/libComponentEntry2Closure.a'
        archive = self.work / archive_rel
        archive.parent.mkdir(parents=True)
        good = [("One.o", WASM_V1_OBJ), ("Two.o", WASM_V1_OBJ)]
        cases = [(good, None), (good + [good[0]], 'duplicate Wasm object member'),
                 (good + [("Unexpected.o", WASM_V1_OBJ)], 'unexpected Wasm object member'),
                 (good[:1], 'missing Wasm object member')]
        for members, error in cases:
            with self.subTest(error=error):
                archive.write_bytes(make_ar(members))
                scope = {"pathlib": pathlib, "rt_stage": self.work,
                         "contract": {"required_archive_files": [archive_rel], "required_files": []},
                         "manifest_files": {archive_rel: sha256_bytes(archive.read_bytes())},
                         "module_names": {"One", "Two"}}
                if error:
                    with self.assertRaisesRegex(SystemExit, error): exec(program, scope)
                else:
                    exec(program, scope)
                    self.assertEqual(scope['wasm_archive_member_counts'][archive_rel], 2)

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
        expected_closure_members = [(row["module"] + ".o", WASM_V1_OBJ) for row in orig_receipt["modules"]]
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
            ("incomplete_wasm_closure", "closure", make_ar(expected_closure_members[:-1]), "missing Wasm object member"),
            ("extra_wasm_closure", "closure", make_ar(expected_closure_members + [("Unexpected.o", WASM_V1_OBJ)]), "unexpected Wasm object members"),
            ("duplicate_wasm_closure", "closure", make_ar(expected_closure_members + [expected_closure_members[0]]), "duplicate Wasm object member names"),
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
