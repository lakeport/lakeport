#!/usr/bin/env python3
"""
Local positive + negative canary tests for verify_windows_provenance.py.
Runs purely in Python (zero compilers, zero remote SSH, disk-backed scratch only).
"""
from __future__ import annotations

import copy
import hashlib
import json
import os
import shutil
import struct
import subprocess
import tempfile
import unittest
from pathlib import Path

import verify_windows_provenance as vp

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parents[3]
SCRATCH_PARENT = Path(
    os.environ.get(
        "LAKEPORT_WIN_CONFORMANCE_TEST_TMP",
        str(Path.home() / ".cache/lakeport/tasks/windows-conformance-test"),
    )
)
REAL_CLOSURE_DIR = Path(
    os.environ.get(
        "LAKEPORT_CLOSURE_DIR",
        "/home/ubuntu/.cache/lakeport/tasks/integration-validation-20261122/closure",
    )
)


def _sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def _make_coff_obj(machine: int = vp.COFF_MACHINE_AMD64, num_sections: int = 1, size_of_opt: int = 0) -> bytes:
    """Build a structurally valid minimal COFF object header + empty section table."""
    hdr = struct.pack("<HHIIIHH", machine, num_sections, 0, 0, 0, size_of_opt, 0)
    return hdr + (b"\x00" * (num_sections * 40))


def _make_coff_bigobj(
    machine: int = vp.COFF_MACHINE_AMD64,
    version: int = 2,
    class_id: bytes = vp.COFF_BIGOBJ_CLASS_ID,
    num_sections: int = 1,
) -> bytes:
    """Build a structurally valid minimal COFF ANON_OBJECT_HEADER_BIGOBJ + section table."""
    # sig1(2) sig2(2) version(2) machine(2) timestamp(4) class_id(16) size_of_data(4) flags(4) meta_sz(4) ptr_sym(4) num_sym(4) num_sec(4) pad(4) = 56 bytes
    hdr = (
        struct.pack("<HHHHI", 0x0000, 0xFFFF, version, machine, 0)
        + class_id
        + struct.pack("<IIIIIII", 0, 0, 0, 0, 0, num_sections, 0)
    )
    assert len(hdr) == 56
    return hdr + (b"\x00" * (num_sections * 40))


def _pack_gnu_ar(members: list[tuple[str, bytes]]) -> bytes:
    """Pack members into a standard GNU ar archive container (supporting long names `//`)."""
    long_table = bytearray()
    name_fields: list[bytes] = []
    for name, _ in members:
        raw = name.encode("utf-8") + b"/"
        if len(raw) <= 16:
            name_fields.append(raw.ljust(16, b" "))
        else:
            off = len(long_table)
            long_table.extend(raw + b"\n")
            name_fields.append(f"/{off}".encode("ascii").ljust(16, b" "))

    out = bytearray(b"!<arch>\n")
    if long_table:
        hdr = b"//".ljust(16, b" ") + b"0".ljust(12, b" ") + b"0".ljust(6, b" ") + b"0".ljust(6, b" ") + b"0".ljust(8, b" ") + str(len(long_table)).encode("ascii").ljust(10, b" ") + b"`\n"
        out.extend(hdr)
        out.extend(long_table)
        if len(long_table) & 1:
            out.extend(b"\n")
    for nf, (_, payload) in zip(name_fields, members):
        hdr = nf + b"0".ljust(12, b" ") + b"0".ljust(6, b" ") + b"0".ljust(6, b" ") + b"100644".ljust(8, b" ") + str(len(payload)).encode("ascii").ljust(10, b" ") + b"`\n"
        assert len(hdr) == 60
        out.extend(hdr)
        out.extend(payload)
        if len(payload) & 1:
            out.extend(b"\n")
    return bytes(out)


def _make_valid_remote_fixture(tmpdir: Path) -> tuple[dict, dict, Path]:
    """Synthetic 3-module closure + matching remote COFF/bigobj AMD64 archive (proves no hardcoded 177 freeze)."""
    lp_h_sha = _sha(b"lakeport.h-v1")
    lp_c_sha = _sha(b"lakeport_runtime.c-v1")
    c_entries = {
        "Lakeport.Core.c": _sha(b"core-c"),
        "Lakeport.View.c": _sha(b"view-c"),
        "LakeportWeb.Entry2.Root.c": _sha(b"root-c"),
    }
    local_prov = {
        "schema": "lakeport.windows-conformance-local-provenance/1",
        "module_count": 3,
        "lp_h_sha256": lp_h_sha,
        "lp_c_sha256": lp_c_sha,
        "c_entries": c_entries,
    }
    inputs_lines = [f"{c_entries[k]}  {k}" for k in sorted(c_entries.keys())]
    inputs_text = "\n".join(inputs_lines) + "\n"
    inputs_digest = _sha(inputs_text.encode("utf-8"))

    tc_libs = {k: _sha(f"tc-{k}".encode("utf-8")) for k in vp.EXPECTED_TOOLCHAIN_LIBS}
    tc_path = "C:/Users/russell/Lakeport/lean-4.35.0-windows"
    tc = {
        "toolchain_path": tc_path,
        "lean_version": "Lean (version 4.35.0, x86_64-w64-windows-gnu, Release)",
        "clang_version": "clang version 23.1.0",
        "clang_target": "x86_64-w64-windows-gnu",
        "clang_sha256": _sha(b"clang.exe"),
        "llvm_ar_sha256": _sha(b"llvm-ar.exe"),
        "toolchain_include_digest": _sha(b"includes"),
        "toolchain_archive_sha256": tc_libs,
    }
    excluded = ["ComponentEntry2Root"]
    cache_key = vp.compute_expected_cache_key(inputs_digest, excluded, tc)

    # Actual GNU ar containing 2 standard COFF AMD64 objects + 1 COFF bigobj AMD64 object
    arch_path = tmpdir / "libComponentEntry2Closure.a"
    arch_bytes = _pack_gnu_ar(
        [
            ("Lakeport.Core.o", _make_coff_obj(vp.COFF_MACHINE_AMD64, 2)),
            ("Lakeport.View.o", _make_coff_bigobj(vp.COFF_MACHINE_AMD64, 2)),
            ("LakeportWeb.Entry2.Root.o", _make_coff_obj(vp.COFF_MACHINE_AMD64, 1)),
        ]
    )
    arch_path.write_bytes(arch_bytes)
    member_insp = vp.inspect_coff_archive(arch_path)
    arch_sha = member_insp["archive_sha256"]
    libstd_sha = tc_libs["LIBSTD"]

    manifest = {
        "schema": "lakeport.windows-runtime-cache/1",
        "cache_key": cache_key,
        "created_utc": "2026-11-22T22:00:00Z",
        "toolchain_path": tc_path,
        "lean_version": tc["lean_version"],
        "clang_version": tc["clang_version"],
        "clang_target": tc["clang_target"],
        "clang_sha256": tc["clang_sha256"],
        "llvm_ar_sha256": tc["llvm_ar_sha256"],
        "toolchain_include_digest": tc["toolchain_include_digest"],
        "toolchain_archive_sha256": copy.deepcopy(tc_libs),
        "compile_flags": vp.LEAN_CFLAGS_TEMPLATE.replace("@TC@", tc_path).split(),
        "leanc_equivalence": "identical",
        "excluded_stems": excluded,
        "inputs_count": 3,
        "inputs_digest": inputs_digest,
        "inputs_list_sha256": inputs_digest,
        "closure_archive_sha256": arch_sha,
        "closure_archive_bytes": len(arch_bytes),
        "closure_archive_members": 3,
        "libstd_sha256": libstd_sha,
        "libstd_bytes": 123456,
        "public_header_sha256": lp_h_sha,
        "runtime_source_sha256": lp_c_sha,
    }
    remote_probe = {
        "manifest": manifest,
        "inputs_sha256_text": inputs_text,
        "closure_archive": {
            "exists": True,
            "bytes": len(arch_bytes),
            "sha256": arch_sha,
            "ar_magic_hex": vp.AR_CONTAINER_MAGIC_HEX,
            "members": [f"{k[:-2]}.o" for k in sorted(c_entries.keys())],
            "member_inspection": member_insp,
        },
        "libstd": {
            "exists": True,
            "bytes": 123456,
            "sha256": libstd_sha,
        },
        "toolchain": tc,
    }
    return local_prov, remote_probe, arch_path


class WindowsProvenanceTests(unittest.TestCase):
    def setUp(self) -> None:
        vp.reject_dev_shm(SCRATCH_PARENT, "test scratch")
        SCRATCH_PARENT.mkdir(parents=True, exist_ok=True)
        self.tmpdir = Path(tempfile.mkdtemp(prefix="case-", dir=SCRATCH_PARENT))

    def tearDown(self) -> None:
        shutil.rmtree(self.tmpdir, ignore_errors=True)

    def test_scratch_dir_rejects_dev_shm(self) -> None:
        with self.assertRaisesRegex(ValueError, "/dev/shm"):
            vp.reject_dev_shm(Path("/dev/shm"), "scratch")
        with self.assertRaisesRegex(ValueError, "/dev/shm"):
            vp.reject_dev_shm(Path("/dev/shm/lakeport-win"), "scratch")
        resolved = vp.reject_dev_shm(self.tmpdir, "scratch")
        self.assertEqual(resolved, Path(os.path.realpath(str(self.tmpdir))))

    def test_real_local_closure_receipt_olean_only_cannot_claim_emitted_c(self) -> None:
        receipt = REAL_CLOSURE_DIR / "receipt.json"
        if not receipt.is_file():
            self.skipTest(f"real closure receipt absent at {receipt}")
        res = vp.verify_local_closure(receipt, REPO_ROOT, REAL_CLOSURE_DIR, require_emitted_c_on_disk=False)
        self.assertGreater(res["module_count"], 0)
        self.assertEqual(res["olean_checked"], res["module_count"])
        self.assertGreater(res["tools_checked"], 0)
        self.assertGreater(res["upstream_oleans_checked"], 0)
        self.assertTrue(res["lean_tool_path"].endswith("/bin/lean"))
        self.assertFalse(res["emitted_c_complete"])
        with self.assertRaisesRegex(ValueError, "emitted C incomplete on disk"):
            vp.verify_local_closure(receipt, REPO_ROOT, REAL_CLOSURE_DIR, require_emitted_c_on_disk=True)

    def test_synthetic_local_closure_positive_and_negative_canaries(self) -> None:
        repo = self.tmpdir / "repo"
        closure = self.tmpdir / "closure"
        (repo / "packages/lakeport-web/host").mkdir(parents=True)
        (repo / "packages/lakeport-web/host/lakeport.h").write_bytes(b"/* h */\n")
        (repo / "packages/lakeport-web/host/lakeport_runtime.c").write_bytes(b"/* c */\n")

        mod_src = repo / "packages/lakeport-web/LakeportWeb/Entry2/Root.lean"
        mod_src.parent.mkdir(parents=True)
        mod_src.write_bytes(b"def root := 1\n")

        olean_path = closure / "lib/LakeportWeb/Entry2/Root.olean"
        olean_path.parent.mkdir(parents=True)
        olean_path.write_bytes(b"olean-bytes")

        c_path = closure / "c/LakeportWeb.Entry2.Root.c"
        c_path.parent.mkdir(parents=True)
        c_path.write_bytes(b"/* generated c */")

        tool_lean = self.tmpdir / "tc/bin/lean"
        tool_lean.parent.mkdir(parents=True)
        tool_lean.write_bytes(b"lean-bin")
        up_olean = self.tmpdir / "tc/lib/Init.olean"
        up_olean.parent.mkdir(parents=True)
        up_olean.write_bytes(b"init-olean")

        receipt_obj = {
            "schema": "lakeport.current-runtime-closure/1",
            "roots": ["LakeportWeb.Entry2.Root"],
            "tools_sha256": {str(tool_lean): _sha(b"lean-bin")},
            "upstream_olean_sha256": {str(up_olean): _sha(b"init-olean")},
            "modules": [
                {
                    "module": "LakeportWeb.Entry2.Root",
                    "source": f"/fake/prefix/packages/lakeport-web/LakeportWeb/Entry2/Root.lean",
                    "source_sha256": _sha(b"def root := 1\n"),
                    "artifacts": {
                        f"{closure}/lib/LakeportWeb/Entry2/Root.olean": _sha(b"olean-bytes"),
                        f"{closure}/c/LakeportWeb.Entry2.Root.c": _sha(b"/* generated c */"),
                    },
                }
            ],
        }
        receipt_path = closure / "receipt.json"
        receipt_path.write_text(json.dumps(receipt_obj), encoding="utf-8")

        ok = vp.verify_local_closure(receipt_path, repo, closure, require_emitted_c_on_disk=True)
        self.assertEqual(ok["module_count"], 1)
        self.assertTrue(ok["emitted_c_complete"])

        # Negative: tampered emitted C file
        c_path.write_bytes(b"/* tampered c */")
        with self.assertRaisesRegex(ValueError, "emitted C hash drift"):
            vp.verify_local_closure(receipt_path, repo, closure, require_emitted_c_on_disk=True)
        c_path.write_bytes(b"/* generated c */")

        # Negative: tampered olean
        olean_path.write_bytes(b"tampered-olean")
        with self.assertRaisesRegex(ValueError, "olean hash drift"):
            vp.verify_local_closure(receipt_path, repo, closure)
        olean_path.write_bytes(b"olean-bytes")

        # Negative: tampered source
        mod_src.write_bytes(b"def root := 2\n")
        with self.assertRaisesRegex(ValueError, "closure source drift"):
            vp.verify_local_closure(receipt_path, repo, closure)
        mod_src.write_bytes(b"def root := 1\n")

        # Negative: tampered tool binary
        tool_lean.write_bytes(b"tampered-lean")
        with self.assertRaisesRegex(ValueError, "tool/header drift"):
            vp.verify_local_closure(receipt_path, repo, closure)
        tool_lean.write_bytes(b"lean-bin")

        # Negative: tampered upstream olean
        up_olean.write_bytes(b"tampered-init")
        with self.assertRaisesRegex(ValueError, "upstream olean drift"):
            vp.verify_local_closure(receipt_path, repo, closure)
        up_olean.write_bytes(b"init-olean")

        # Negative: application module leaked into framework closure
        bad_receipt = copy.deepcopy(receipt_obj)
        bad_receipt["modules"].append(
            {
                "module": "App.Secret",
                "source": "/fake/packages/app/App/Secret.lean",
                "source_sha256": _sha(b"x"),
                "artifacts": {},
            }
        )
        receipt_path.write_text(json.dumps(bad_receipt), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "application module leaked"):
            vp.verify_local_closure(receipt_path, repo, closure)

    def test_remote_cache_positive_and_negative_canaries(self) -> None:
        local_prov, base_probe, _ = _make_valid_remote_fixture(self.tmpdir)
        res = vp.verify_remote_cache(local_prov, base_probe)
        self.assertEqual(res["status"], "CURRENT")
        self.assertEqual(res["modules"], 3)
        self.assertEqual(res["member_inspection"]["format_counts"], {"COFF": 2, "COFF_BIGOBJ": 1})

        cases: list[tuple[str, str, callable]] = [
            ("missing_manifest", "MISSING", lambda p: p.update({"manifest": None})),
            ("stale_header", "STALE_PUBLIC_HEADER", lambda p: p["manifest"].update({"public_header_sha256": "0" * 64})),
            ("stale_runtime", "STALE_RUNTIME_SOURCE", lambda p: p["manifest"].update({"runtime_source_sha256": "0" * 64})),
            ("non_coff_target", "NON_COFF_TARGET", lambda p: p["manifest"].update({"clang_target": "x86_64-unknown-linux-gnu"})),
            ("disallowed_exclude", "DISALLOWED_EXCLUDED_STEMS", lambda p: p["manifest"].update({"excluded_stems": ["Lakeport.Core"]})),
            ("stale_module_count", "STALE_MODULE_COUNT", lambda p: p["manifest"].update({"inputs_count": 2})),
            ("tampered_inputs_file", "CORRUPT_OR_STALE_INPUTS_FILE", lambda p: p.update({"inputs_sha256_text": "deadbeef  Lakeport.Core.c\n"})),
            ("missing_archive", "MISSING_CLOSURE_ARCHIVE", lambda p: p["closure_archive"].update({"exists": False})),
            ("corrupt_ar_magic_elf", "CORRUPT_AR_CONTAINER_MAGIC", lambda p: p["closure_archive"].update({"ar_magic_hex": "7f454c4602010100"})),
            ("corrupt_ar_magic_wasm", "CORRUPT_AR_CONTAINER_MAGIC", lambda p: p["closure_archive"].update({"ar_magic_hex": "0061736d01000000"})),
            ("tampered_archive_sha", "CORRUPT_CLOSURE_ARCHIVE", lambda p: p["closure_archive"].update({"sha256": "f" * 64})),
            ("archive_size_mismatch", "ARCHIVE_SIZE_MISMATCH", lambda p: p["closure_archive"].update({"bytes": 999999})),
            ("archive_member_missing", "ARCHIVE_MEMBER_MISMATCH", lambda p: p["closure_archive"].update({"members": ["Lakeport.Core.o", "Lakeport.View.o"]})),
            ("missing_member_inspection", "MISSING_MEMBER_INSPECTION", lambda p: p["closure_archive"].update({"member_inspection": None})),
            ("unbound_inspection_archive_sha", "MEMBER_INSPECTION_ARCHIVE_MISMATCH", lambda p: p["closure_archive"]["member_inspection"].update({"archive_sha256": "9" * 64})),
            ("missing_inspector_binary", "MISSING_INSPECTOR_BINARY", lambda p: p["closure_archive"]["member_inspection"].update({"inspector_binary": ""})),
            ("invalid_inspector_sha", "INVALID_INSPECTOR_SHA256", lambda p: p["closure_archive"]["member_inspection"].update({"inspector_sha256": "not-a-sha"})),
            ("inspected_member_missing", "INSPECTED_MEMBER_SET_MISMATCH", lambda p: p["closure_archive"]["member_inspection"]["members"].pop()),
            ("missing_libstd", "MISSING_LIBSTD", lambda p: p["libstd"].update({"exists": False})),
            ("corrupt_libstd", "CORRUPT_LIBSTD", lambda p: p["libstd"].update({"sha256": "e" * 64})),
            ("toolchain_clang_drift", "TOOLCHAIN_DRIFT_CLANG_SHA256", lambda p: p["toolchain"].update({"clang_sha256": "a" * 64})),
            ("toolchain_include_drift", "TOOLCHAIN_DRIFT_TOOLCHAIN_INCLUDE_DIGEST", lambda p: p["toolchain"].update({"toolchain_include_digest": "b" * 64})),
            ("toolchain_lib_drift", "TOOLCHAIN_ARCHIVE_DRIFT_LIBINIT", lambda p: p["toolchain"]["toolchain_archive_sha256"].update({"LIBINIT": "c" * 64})),
            ("compile_flags_drift", "COMPILE_FLAGS_MISMATCH", lambda p: p["manifest"].update({"compile_flags": ["-O0"]})),
            ("leanc_eq_differs", "LEANC_EQUIVALENCE_NOT_IDENTICAL", lambda p: p["manifest"].update({"leanc_equivalence": "differs"})),
            ("forged_cache_key", "CACHE_KEY_MISMATCH", lambda p: p["manifest"].update({"cache_key": "1" * 64})),
        ]
        for name, expected_err, mutate in cases:
            with self.subTest(canary=name):
                probe = copy.deepcopy(base_probe)
                mutate(probe)
                with self.assertRaisesRegex(ValueError, expected_err):
                    vp.verify_remote_cache(local_prov, probe)

    def test_actual_member_object_format_canaries(self) -> None:
        """Even when manifest clang_target/hash/size/member-names all match, non-COFF/non-AMD64
        or corrupt archive members MUST be rejected by actual member binary header inspection."""
        local_prov, base_probe, _ = _make_valid_remote_fixture(self.tmpdir)

        def probe_with_archive_bytes(arch_path: Path, arch_bytes: bytes) -> dict:
            arch_path.write_bytes(arch_bytes)
            insp = vp.inspect_coff_archive(arch_path)
            probe = copy.deepcopy(base_probe)
            probe["manifest"]["closure_archive_sha256"] = insp["archive_sha256"]
            probe["manifest"]["closure_archive_bytes"] = insp["archive_bytes"]
            probe["closure_archive"]["sha256"] = insp["archive_sha256"]
            probe["closure_archive"]["bytes"] = insp["archive_bytes"]
            probe["closure_archive"]["ar_magic_hex"] = insp["ar_magic_hex"]
            probe["closure_archive"]["member_inspection"] = insp
            return probe

        # Negative 1: Reproduce exact parent review canary with REAL GNU ar + REAL system ELF crt1.o
        crt1 = Path("/usr/lib/x86_64-linux-gnu/crt1.o")
        if crt1.is_file() and shutil.which("ar"):
            elf_dir = self.tmpdir / "elf-ar"
            elf_dir.mkdir()
            for fname in ("Lakeport.Core.o", "Lakeport.View.o", "LakeportWeb.Entry2.Root.o"):
                shutil.copy2(crt1, elf_dir / fname)
            elf_ar = elf_dir / "elf_disguised.a"
            subprocess.run(
                ["ar", "rcsD", str(elf_ar), "Lakeport.Core.o", "Lakeport.View.o", "LakeportWeb.Entry2.Root.o"],
                cwd=elf_dir,
                check=True,
                capture_output=True,
            )
            elf_probe = probe_with_archive_bytes(elf_ar, elf_ar.read_bytes())
            self.assertEqual(elf_probe["closure_archive"]["ar_magic_hex"], vp.AR_CONTAINER_MAGIC_HEX)
            with self.assertRaisesRegex(ValueError, r"NON_COFF_OR_WRONG_ARCH_MEMBER.*format=ELF"):
                vp.verify_remote_cache(local_prov, elf_probe)

        # Negative 2..10: Wasm, LLVM bitcode (raw + wrapper), Mach-O, ARM64 COFF, i386 COFF,
        # mixed COFF+ELF, COFF import object, anonymous v1 object, corrupt/truncated COFF & BigObj
        bad_member_sets: list[tuple[str, list[tuple[str, bytes]], str]] = [
            ("elf_header_members", [
                ("Lakeport.Core.o", b"\x7fELF" + b"\x02\x01\x01" + b"\x00" * 57),
                ("Lakeport.View.o", b"\x7fELF" + b"\x02\x01\x01" + b"\x00" * 57),
                ("LakeportWeb.Entry2.Root.o", b"\x7fELF" + b"\x02\x01\x01" + b"\x00" * 57),
            ], "format=ELF"),
            ("wasm_members", [
                ("Lakeport.Core.o", b"\x00asm\x01\x00\x00\x00" + b"\x00" * 32),
                ("Lakeport.View.o", b"\x00asm\x01\x00\x00\x00" + b"\x00" * 32),
                ("LakeportWeb.Entry2.Root.o", b"\x00asm\x01\x00\x00\x00" + b"\x00" * 32),
            ], "format=WASM"),
            ("llvm_bitcode_raw", [
                ("Lakeport.Core.o", b"BC\xc0\xde" + b"\x00" * 40),
                ("Lakeport.View.o", _make_coff_obj()),
                ("LakeportWeb.Entry2.Root.o", _make_coff_obj()),
            ], "format=LLVM_BITCODE"),
            ("llvm_bitcode_wrapper", [
                ("Lakeport.Core.o", b"\xde\xc0\x17\x0b" + b"\x00" * 40),
                ("Lakeport.View.o", _make_coff_obj()),
                ("LakeportWeb.Entry2.Root.o", _make_coff_obj()),
            ], "format=LLVM_BITCODE"),
            ("macho_member", [
                ("Lakeport.Core.o", b"\xcf\xfa\xed\xfe" + b"\x00" * 40),
                ("Lakeport.View.o", _make_coff_obj()),
                ("LakeportWeb.Entry2.Root.o", _make_coff_obj()),
            ], "format=MACH_O"),
            ("coff_arm64_member", [
                ("Lakeport.Core.o", _make_coff_obj(0xAA64, 1)),
                ("Lakeport.View.o", _make_coff_obj()),
                ("LakeportWeb.Entry2.Root.o", _make_coff_obj()),
            ], "machine=ARM64"),
            ("coff_i386_member", [
                ("Lakeport.Core.o", _make_coff_obj(0x014C, 1)),
                ("Lakeport.View.o", _make_coff_obj()),
                ("LakeportWeb.Entry2.Root.o", _make_coff_obj()),
            ], "machine=I386"),
            ("mixed_coff_and_elf", [
                ("Lakeport.Core.o", _make_coff_obj()),
                ("Lakeport.View.o", _make_coff_bigobj()),
                ("LakeportWeb.Entry2.Root.o", b"\x7fELF" + b"\x00" * 60),
            ], "format=ELF"),
            ("coff_import_object", [
                ("Lakeport.Core.o", struct.pack("<HHHHI", 0x0000, 0xFFFF, 0, vp.COFF_MACHINE_AMD64, 0) + b"\x00" * 24),
                ("Lakeport.View.o", _make_coff_obj()),
                ("LakeportWeb.Entry2.Root.o", _make_coff_obj()),
            ], "format=COFF_IMPORT"),
            ("coff_anon_v1_unsupported", [
                ("Lakeport.Core.o", _make_coff_bigobj(version=1, class_id=b"\x11" * 16)),
                ("Lakeport.View.o", _make_coff_obj()),
                ("LakeportWeb.Entry2.Root.o", _make_coff_obj()),
            ], "format=COFF_ANON_V1"),
            ("corrupt_truncated_coff", [
                ("Lakeport.Core.o", b"\x64\x86\x01\x00"),
                ("Lakeport.View.o", _make_coff_obj()),
                ("LakeportWeb.Entry2.Root.o", _make_coff_obj()),
            ], "format=CORRUPT_TRUNCATED"),
            ("corrupt_coff_sections_oob", [
                ("Lakeport.Core.o", struct.pack("<HHIIIHH", vp.COFF_MACHINE_AMD64, 99, 0, 0, 0, 0, 0)),
                ("Lakeport.View.o", _make_coff_obj()),
                ("LakeportWeb.Entry2.Root.o", _make_coff_obj()),
            ], "format=CORRUPT_COFF_SECTIONS"),
            ("corrupt_bigobj_sections_oob", [
                ("Lakeport.Core.o", _make_coff_bigobj(num_sections=1)[:64]),
                ("Lakeport.View.o", _make_coff_obj()),
                ("LakeportWeb.Entry2.Root.o", _make_coff_obj()),
            ], "format=CORRUPT_BIGOBJ_SECTIONS"),
        ]
        for name, members, expected_substr in bad_member_sets:
            with self.subTest(member_canary=name):
                p = self.tmpdir / f"{name}.a"
                probe = probe_with_archive_bytes(p, _pack_gnu_ar(members))
                with self.assertRaisesRegex(ValueError, f"NON_COFF_OR_WRONG_ARCH_MEMBER.*{expected_substr}"):
                    vp.verify_remote_cache(local_prov, probe)

    def test_external_inspector_parsers(self) -> None:
        arch_sha = "a" * 64
        insp_sha = "b" * 64
        readobj_ok = (
            "File: libClosure.a(A.o)\nFormat: COFF-x86-64\nArch: x86_64\n"
            "File: libClosure.a(B.o)\nFormat: COFF-bigobj-x86-64\nArch: x86_64\n"
        )
        r_ok = vp.parse_llvm_readobj_report(readobj_ok, archive_sha256=arch_sha, inspector_binary="llvm-readobj.exe", inspector_sha256=insp_sha)
        summary = vp.verify_archive_member_inspection(r_ok, expected_archive_sha256=arch_sha, expected_members=["A.o", "B.o"])
        self.assertEqual(summary["format_counts"], {"COFF": 1, "COFF_BIGOBJ": 1})

        readobj_elf = "File: libClosure.a(A.o)\nFormat: elf64-x86-64\nArch: x86_64\n"
        r_elf = vp.parse_llvm_readobj_report(readobj_elf, archive_sha256=arch_sha, inspector_binary="llvm-readobj.exe", inspector_sha256=insp_sha)
        with self.assertRaisesRegex(ValueError, "format=ELF"):
            vp.verify_archive_member_inspection(r_elf, expected_archive_sha256=arch_sha, expected_members=["A.o"])

        dumpbin_ok = (
            "Archive member name at 8: A.o/\nFile Type: COFF OBJECT\n  8664 machine (x64)\n"
            "Archive member name at 200: /0    B.o\nFile Type: ANONYMOUS OBJECT\n"
            "  8664 machine (x64)\n  ClassID: {D1BAA1C7-BAEE-4BA9-AF20-FAF66AA4DCB8}\n"
        )
        d_ok = vp.parse_dumpbin_headers_report(dumpbin_ok, archive_sha256=arch_sha, inspector_binary="dumpbin.exe", inspector_sha256=insp_sha)
        d_sum = vp.verify_archive_member_inspection(d_ok, expected_archive_sha256=arch_sha, expected_members=["A.o", "B.o"])
        self.assertEqual(d_sum["format_counts"], {"COFF": 1, "COFF_BIGOBJ": 1})

        dumpbin_non_bigobj_anon = (
            "Archive member name at 8: A.o/\nFile Type: ANONYMOUS OBJECT\n  8664 machine (x64)\n"
        )
        d_bad = vp.parse_dumpbin_headers_report(dumpbin_non_bigobj_anon, archive_sha256=arch_sha, inspector_binary="dumpbin.exe", inspector_sha256=insp_sha)
        with self.assertRaisesRegex(ValueError, "COFF_ANON_UNSUPPORTED"):
            vp.verify_archive_member_inspection(d_bad, expected_archive_sha256=arch_sha, expected_members=["A.o"])

    def test_axiom_audit_positive_and_negative_canaries(self) -> None:
        good_lines = [
            f"'{thm}' depends on axioms: [propext, Classical.choice, Quot.sound]"
            if i % 2 == 0
            else f"'{thm}' does not depend on any axioms"
            for i, thm in enumerate(vp.REQUIRED_THEOREMS)
        ]
        good_text = "\n".join(good_lines) + "\n"
        res = vp.verify_axiom_audit(good_text)
        self.assertEqual(res["status"], "CLEAN")
        self.assertEqual(res["theorems_verified"], len(vp.REQUIRED_THEOREMS))

        bad_cases = [
            ("sorryAx", good_lines[:-1] + [f"'{vp.REQUIRED_THEOREMS[-1]}' depends on axioms: [propext, sorryAx]"], "sorryAx"),
            ("ofReduceBool", good_lines[:-1] + [f"'{vp.REQUIRED_THEOREMS[-1]}' depends on axioms: [Lean.ofReduceBool]"], "ofReduceBool"),
            ("trustCompiler", good_lines[:-1] + [f"'{vp.REQUIRED_THEOREMS[-1]}' depends on axioms: [Lean.trustCompiler]"], "trustCompiler"),
            ("custom_axiom", good_lines[:-1] + [f"'{vp.REQUIRED_THEOREMS[-1]}' depends on axioms: [propext, WindowsConformance.fakeAxiom]"], "disallowed axiom"),
            ("compiler_error", good_lines + ["WindowsConformanceProofAudit.lean:1:0: error: unknown identifier"], "forbidden error"),
            ("missing_theorem", good_lines[:-1], "missing required theorem"),
            ("unexpected_line", good_lines + ["unexpected stray stdout"], "unrecognized line"),
        ]
        for name, lines, expected_err in bad_cases:
            with self.subTest(canary=name):
                with self.assertRaisesRegex(ValueError, expected_err):
                    vp.verify_axiom_audit("\n".join(lines) + "\n")


if __name__ == "__main__":
    unittest.main(verbosity=2)
