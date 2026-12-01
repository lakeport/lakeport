#!/usr/bin/env python3
"""Lightweight pure-Python negative & positive fixture tests for apple_archive_verifier.py.

Runs without any local C/Lean compilers; exercises ELF, COFF, Wasm, wrong-arch,
wrong-platform, mixed-platform, stale-closure, duplicate-member, /dev/shm path,
and secondary-archive linker-map rejections.
"""
from __future__ import annotations

import hashlib
import json
import os
import pathlib
import struct
import sys
import tempfile
import unittest

SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))
import apple_archive_verifier as av  # noqa: E402


def make_macho64_bytes(
    *,
    cputype: int = av.CPU_TYPE_X86_64,
    filetype: int = av.MH_OBJECT,
    platform_id: int = av.PLATFORM_MACOS,
    minos: int = (14 << 16),
    sdk: int = (26 << 16) | (5 << 8),
    include_build_version: bool = True,
) -> bytes:
    cmds = b""
    ncmds = 0
    if include_build_version:
        # LC_BUILD_VERSION: cmd(4), cmdsize(4)=24, platform(4), minos(4), sdk(4), ntools(4)=0
        cmds = struct.pack("<6I", av.LC_BUILD_VERSION, 24, platform_id, minos, sdk, 0)
        ncmds = 1
    hdr = struct.pack(
        "<8I",
        av.MH_MAGIC_64,
        cputype,
        3,  # CPU_SUBTYPE_X86_64_ALL
        filetype,
        ncmds,
        len(cmds),
        0,
        0,
    )
    return hdr + cmds + b"\x00" * 16


def make_bsd_ar(members: list[tuple[str, bytes]]) -> bytes:
    out = bytearray(av.AR_MAGIC)
    for name, payload in members:
        name_bytes = name.encode("utf-8")
        if len(name_bytes) > 16 or "/" in name or " " in name:
            # BSD #1/<len> extended name, null-padded to 4-byte boundary
            pad = (4 - (len(name_bytes) % 4)) % 4
            ext_name = name_bytes + (b"\x00" * pad)
            hdr_name = f"#1/{len(ext_name)}".ljust(16).encode("ascii")
            body = ext_name + payload
        else:
            hdr_name = name.ljust(16).encode("ascii")
            body = payload
        hdr = (
            hdr_name
            + b"0           "  # mtime (12)
            + b"0     "        # uid (6)
            + b"0     "        # gid (6)
            + b"100644  "      # mode (8)
            + f"{len(body):<10}".encode("ascii")
            + b"`\n"
        )
        assert len(hdr) == 60
        out.extend(hdr)
        out.extend(body)
        if len(body) % 2 == 1:
            out.extend(b"\n")
    return bytes(out)


class AppleArchiveVerifierTests(unittest.TestCase):
    def setUp(self) -> None:
        self._td = tempfile.TemporaryDirectory()
        self.tmp = pathlib.Path(self._td.name)

    def tearDown(self) -> None:
        self._td.cleanup()

    def _write_mini_closure(self, mods: list[str]) -> tuple[pathlib.Path, pathlib.Path, pathlib.Path]:
        repo = self.tmp / "repo"
        c_dir = self.tmp / "c"
        c_dir.mkdir(parents=True, exist_ok=True)
        rows = []
        for m in mods:
            rel = pathlib.Path("packages/lakeport-host") / (m.replace(".", "/") + ".lean")
            src = repo / rel
            src.parent.mkdir(parents=True, exist_ok=True)
            src.write_text(f"-- {m}\n")
            c_file = c_dir / f"{m}.c"
            c_file.write_text(f"/* {m} */\n")
            rows.append({
                "module": m,
                "source": str(src),
                "source_sha256": hashlib.sha256(src.read_bytes()).hexdigest(),
                "dependency_sha256": "0" * 64,
                "artifacts": {
                    f"/fake/closure/c/{m}.c": hashlib.sha256(c_file.read_bytes()).hexdigest(),
                },
            })
        receipt = self.tmp / "receipt.json"
        receipt.write_text(json.dumps({
            "schema": "lakeport.current-runtime-closure/1",
            "roots": ["LakeportWeb.Entry2.Root", "LakeportStyle"],
            "lean_imports": [],
            "modules": rows,
        }))
        return repo, c_dir, receipt

    def test_accepts_valid_macos_and_ios_sim_archives(self) -> None:
        mods = [
            "LakeportHost.Renderer.Diff.BaseIndex",
            "LakeportHost.Renderer.Diff.FastPlacement",
            "LakeportHost.Renderer.CompleteDiff",
            "LakeportWeb.Entry2.Root",
            "LakeportStyle",
        ]
        _, _, receipt = self._write_mini_closure(mods)
        mac_obj = make_macho64_bytes(platform_id=av.PLATFORM_MACOS)
        ios_obj = make_macho64_bytes(platform_id=av.PLATFORM_IOSSIMULATOR, minos=(17 << 16))
        mac_ar = self.tmp / "fw-macos.a"
        ios_ar = self.tmp / "fw-ios.a"
        mac_ar.write_bytes(make_bsd_ar([(f"{m}.o", mac_obj) for m in mods]))
        ios_ar.write_bytes(make_bsd_ar([(f"{m}.o", ios_obj) for m in mods]))

        res_mac = av.verify_archive(mac_ar, platform="macos", closure_receipt_path=receipt, require_bijection=True)
        self.assertEqual(res_mac["member_count"], 5)
        self.assertEqual(res_mac["platform"], "MACOS")
        self.assertTrue(res_mac["bijection"]["exact_bijection"])

        res_ios = av.verify_archive(ios_ar, platform="ios-sim", closure_receipt_path=receipt, require_bijection=True)
        self.assertEqual(res_ios["member_count"], 5)
        self.assertEqual(res_ios["platform"], "IOSSIMULATOR")
        self.assertTrue(res_ios["bijection"]["exact_bijection"])

    def test_rejects_elf_wasm_coff_and_arm64_objects(self) -> None:
        cases = [
            ("ELF", b"\x7fELF" + b"\x00" * 64),
            ("WebAssembly", b"\x00asm\x01\x00\x00\x00" + b"\x00" * 64),
            ("COFF", struct.pack("<H", 0x8664) + b"\x00" * 64),
            ("PE/MZ", b"MZ" + b"\x00" * 64),
            ("cputype", make_macho64_bytes(cputype=av.CPU_TYPE_ARM64, platform_id=av.PLATFORM_MACOS)),
        ]
        for label, payload in cases:
            ar_path = self.tmp / f"bad_{label.replace('/', '_')}.a"
            ar_path.write_bytes(make_bsd_ar([("Mod.o", payload)]))
            with self.assertRaises(av.VerificationError, msg=f"should reject {label}") as ctx:
                av.verify_archive(ar_path, platform="macos")
            self.assertIn(label, str(ctx.exception))

    def test_rejects_wrong_platform_and_mixed_platform_archive(self) -> None:
        mac_obj = make_macho64_bytes(platform_id=av.PLATFORM_MACOS)
        ios_obj = make_macho64_bytes(platform_id=av.PLATFORM_IOSSIMULATOR)

        wrong = self.tmp / "mac_claimed_as_ios.a"
        wrong.write_bytes(make_bsd_ar([("A.o", mac_obj)]))
        with self.assertRaises(av.VerificationError) as ctx:
            av.verify_archive(wrong, platform="ios-sim")
        self.assertIn("wrong Mach-O platform", str(ctx.exception))

        mixed = self.tmp / "mixed.a"
        mixed.write_bytes(make_bsd_ar([("A.o", mac_obj), ("B.o", ios_obj)]))
        with self.assertRaises(av.VerificationError) as ctx:
            av.verify_archive(mixed, platform="macos")
        self.assertIn("wrong Mach-O platform", str(ctx.exception))

    def test_rejects_stale_missing_extra_and_duplicate_members(self) -> None:
        mods = [
            "LakeportHost.Renderer.Diff.BaseIndex",
            "LakeportHost.Renderer.Diff.FastPlacement",
            "LakeportHost.Renderer.CompleteDiff",
            "LakeportWeb.Entry2.Root",
            "LakeportStyle",
        ]
        _, _, receipt = self._write_mini_closure(mods)
        mac_obj = make_macho64_bytes(platform_id=av.PLATFORM_MACOS)

        # Missing BaseIndex (stale archive)
        stale = self.tmp / "stale.a"
        stale.write_bytes(make_bsd_ar([(f"{m}.o", mac_obj) for m in mods[1:]]))
        with self.assertRaises(av.VerificationError) as ctx:
            av.verify_archive(stale, platform="macos", closure_receipt_path=receipt, require_bijection=True)
        self.assertIn("bijection failed", str(ctx.exception))

        # Extra unexpected member
        extra = self.tmp / "extra.a"
        extra.write_bytes(make_bsd_ar([(f"{m}.o", mac_obj) for m in mods] + [("StaleOldMod.o", mac_obj)]))
        with self.assertRaises(av.VerificationError) as ctx:
            av.verify_archive(extra, platform="macos", closure_receipt_path=receipt, require_bijection=True)
        self.assertIn("bijection failed", str(ctx.exception))

        # Duplicate member
        dup = self.tmp / "dup.a"
        dup.write_bytes(make_bsd_ar([("A.o", mac_obj), ("A.o", mac_obj)]))
        with self.assertRaises(av.VerificationError) as ctx:
            av.verify_archive(dup, platform="macos")
        self.assertIn("duplicate archive member", str(ctx.exception))

    def test_rejects_stale_source_root_in_closure_coherence(self) -> None:
        mods = [
            "LakeportHost.Renderer.Diff.BaseIndex",
            "LakeportHost.Renderer.Diff.FastPlacement",
            "LakeportHost.Renderer.CompleteDiff",
            "LakeportWeb.Entry2.Root",
            "LakeportStyle",
        ]
        repo, c_dir, receipt = self._write_mini_closure(mods)
        ok = av.verify_closure_coherence(
            closure_receipt_path=receipt,
            closure_c_dir=c_dir,
            source_root=repo,
            expected_module_count=5,
        )
        self.assertEqual(ok["module_count"], 5)

        # Mutate BaseIndex.lean to simulate pointing --closure-source-root at stale/old SDK
        base_idx = repo / "packages/lakeport-host/LakeportHost/Renderer/Diff/BaseIndex.lean"
        base_idx.write_text("-- stale older version\n")
        with self.assertRaises(av.VerificationError) as ctx:
            av.verify_closure_coherence(
                closure_receipt_path=receipt,
                closure_c_dir=c_dir,
                source_root=repo,
                expected_module_count=5,
            )
        self.assertIn("source SHA-256 mismatch", str(ctx.exception))

    def test_rejects_dev_shm_paths_symlinks_and_tmpdir(self) -> None:
        with self.assertRaises(av.VerificationError):
            av.assert_disk_backed_path("/dev/shm/lakeport-bad/out")
        link = self.tmp / "shm_link"
        link.symlink_to("/dev/shm")
        with self.assertRaises(av.VerificationError):
            av.assert_disk_backed_path(link / "nested/out")

        old_tmp = os.environ.get("TMPDIR")
        try:
            os.environ["TMPDIR"] = "/dev/shm/badtmp"
            with self.assertRaises(av.VerificationError):
                av.assert_disk_backed_path(self.tmp / "normal_out", check_tmpdir=True)
        finally:
            if old_tmp is None:
                os.environ.pop("TMPDIR", None)
            else:
                os.environ["TMPDIR"] = old_tmp

    def test_linker_map_rejects_secondary_old_framework_archive(self) -> None:
        exe = self.tmp / "AppleAppKitHybridConformance"
        exe.write_bytes(make_macho64_bytes(filetype=av.MH_EXECUTE, platform_id=av.PLATFORM_MACOS))
        fw = self.tmp / "fw-macos-221.a"
        fw.write_bytes(b"placeholder")
        syms = "\n".join(
            f"0000000100001000 T {s}"
            for s in (av.REQUIRED_BASE_SYMBOLS + av.REQUIRED_INDEXED_RENDERER_SYMBOLS)
        )
        # Map with forbidden secondary libComponentEntry2Closure_macos.a
        bad_map = self.tmp / "bad.map"
        bad_map.write_text(
            "# Object files:\n"
            f"[  1] {fw}(LakeportHost.Renderer.CompleteDiff.o)\n"
            "[  2] /Users/russell/lakeport-macos-runtime/x86_64/libComponentEntry2Closure_macos.a(OldMod.c.o)\n"
            "# Symbols:\n"
            + "\n".join(f"0x1000 0x10 [  1] {s}" for s in av.REQUIRED_INDEXED_RENDERER_SYMBOLS)
            + "\n0x2000 0x10 [  2] _l_OldMod_foo\n"
        )
        with self.assertRaises(av.VerificationError) as ctx:
            av.verify_linked_binary(
                binary_path=exe,
                platform="macos",
                label="appkit",
                link_map_path=bad_map,
                expected_fw_archive=fw,
                symbols_text=syms,
            )
        self.assertIn("forbidden/old framework archive", str(ctx.exception))

        # Clean map + valid disassembly passes
        good_map = self.tmp / "good.map"
        good_map.write_text(
            "# Object files:\n"
            f"[  1] {fw}(LakeportHost.Renderer.CompleteDiff.o)\n"
            "[  2] /Users/russell/lakeport-macos-runtime/x86_64/libInit_macos.a(Init.c.o)\n"
            "# Symbols:\n"
            + "\n".join(f"0x1000 0x10 [  1] {s}" for s in av.REQUIRED_INDEXED_RENDERER_SYMBOLS)
            + "\n0x2000 0x10 [  2] _initialize_Init\n"
        )
        disasm = (
            "_lakeport_step:\n"
            "  0000000100001000\tjmp\t_l_LakeportStyle_StyledApp_step___redArg\n"
            "_l_Lakeport_Host_Renderer_emitPresented___redArg:\n"
            "  0000000100002000\tcallq\t_l_Lakeport_Host_Renderer_Complete_emit\n"
            "_l_Lakeport_Host_Renderer_Complete_emit:\n"
            "  0000000100003000\tcallq\t_l_Lakeport_Host_Renderer_Complete_emitFastCore\n"
            "  0000000100003010\tcallq\t_l_Lakeport_Host_Renderer_placeFast\n"
            "_l_Lakeport_Host_Renderer_Complete_emitFastCore:\n"
            "  0000000100004000\tcallq\t_l_Lakeport_Host_Renderer_indexForest\n"
            "  0000000100004010\tcallq\t_l_Lakeport_Host_Renderer_trimCheckedIndexed\n"
            "  0000000100004020\tcallq\t_l_Lakeport_Host_Renderer_updatePropsIndexed\n"
            "  0000000100004030\tcallq\t_l_Lakeport_Host_Renderer_Complete_setKeptCheckedRev\n"
        )
        ok = av.verify_linked_binary(
            binary_path=exe,
            platform="macos",
            label="appkit",
            link_map_path=good_map,
            expected_fw_archive=fw,
            symbols_text=syms,
            disasm_text=disasm,
        )
        self.assertTrue(ok["indexed_renderer_symbols_ok"])
        self.assertFalse(ok["secondary_framework_archive_linked"])
        self.assertTrue(ok["callchain"]["verified"])


    def _link_fixture(self):
        exe = self.tmp / "fixture-executable"
        exe.write_bytes(make_macho64_bytes(filetype=av.MH_EXECUTE))
        fw = self.tmp / "fw-macos-221.a"
        fw.write_bytes(b"fixture archive identity")
        syms = "\n".join(f"0000000100001000 T {name}" for name in (av.REQUIRED_BASE_SYMBOLS + av.REQUIRED_INDEXED_RENDERER_SYMBOLS))
        link_map = self.tmp / "fixture.map"
        link_map.write_text("# Object files:\n" + f"[ 1] {fw}(CompleteDiff.o)\n" + "# Symbols:\n" +
                            "\n".join(f"0x1000 0x10 [ 1] {name}" for name in av.REQUIRED_INDEXED_RENDERER_SYMBOLS) + "\n")
        return exe, fw, syms, link_map

    def _check_fixture_link(self, exe, fw, syms, link_map):
        return av.verify_linked_binary(binary_path=exe, platform="macos", label="appkit",
                                       link_map_path=link_map, expected_fw_archive=fw, symbols_text=syms)

    def test_same_basename_at_wrong_archive_path_is_refused(self):
        exe, fw, syms, link_map = self._link_fixture()
        wrong = self.tmp / "wrong-directory" / fw.name
        link_map.write_text(link_map.read_text().replace(str(fw), str(wrong)))
        with self.assertRaises(av.VerificationError):
            self._check_fixture_link(exe, fw, syms, link_map)

    def test_undefined_nm_symbols_cannot_satisfy_required_definitions(self):
        exe, fw, syms, link_map = self._link_fixture()
        with self.assertRaises(av.VerificationError):
            self._check_fixture_link(exe, fw, syms.replace(" T ", " U "), link_map)

    def test_duplicate_linker_map_object_indices_are_refused(self):
        exe, fw, syms, link_map = self._link_fixture()
        link_map.write_text(link_map.read_text().replace("# Symbols:", f"[ 1] {fw}(Another.o)\n# Symbols:"))
        with self.assertRaises(av.VerificationError):
            self._check_fixture_link(exe, fw, syms, link_map)

    def test_duplicate_required_symbol_records_are_refused(self):
        exe, fw, syms, link_map = self._link_fixture()
        link_map.write_text(link_map.read_text() + f"0x2000 0x10 [ 1] {av.REQUIRED_INDEXED_RENDERER_SYMBOLS[0]}\n")
        with self.assertRaises(av.VerificationError):
            self._check_fixture_link(exe, fw, syms, link_map)


    def test_forbidden_undefined_symbols_still_refused(self):
        exe, fw, syms, link_map = self._link_fixture()
        with self.assertRaises(av.VerificationError):
            self._check_fixture_link(exe, fw, syms + "\n                 U _dlopen\n", link_map)

    def test_normalized_module_alias_cannot_fake_archive_bijection(self):
        _, _, receipt = self._write_mini_closure(["Module.A"])
        archive = self.tmp / "alias.a"
        payload = make_macho64_bytes()
        archive.write_bytes(make_bsd_ar([("Module.A.o", payload), ("Module.A.c.o", payload)]))
        with self.assertRaises(av.VerificationError):
            av.verify_archive(archive, platform="macos", closure_receipt_path=receipt, require_bijection=True)
        with self.assertRaises(av.VerificationError):
            av.verify_archive(archive, platform="macos", require_bijection=True)

    def test_resource_floors_and_archive_output_name_cannot_be_bypassed(self):
        for mem, disk in ((0, 10), (float("nan"), 10), (16, 0), (16, float("nan"))):
            with self.subTest(mem=mem, disk=disk), self.assertRaises(av.VerificationError):
                av.check_resources(min_mem_gib=mem, min_disk_gib=disk, disk_path=self.tmp)
        import build_apple_framework_archive as builder
        import contextlib, io
        out = self.tmp / "must-not-exist"
        args = ["--platform", "macos", "--closure-receipt", str(self.tmp / "missing.json"),
                "--closure-c-dir", str(self.tmp), "--lean-runtime-dir", str(self.tmp),
                "--out-dir", str(out)]
        for name in ("/dev/shm/escape.a", "../escape.a", "dir/archive.a"):
            with self.subTest(name=name), contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                builder.main(args + ["--archive-name", name])
            self.assertFalse(out.exists())
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            builder.main(args + ["--archive-name", "safe.a", "--rss-limit-mib", "nan"])
        self.assertFalse(out.exists())

    def test_rss_sampler_refuses_failed_or_malformed_observations(self) -> None:
        import subprocess
        from unittest.mock import patch

        for result in (
            subprocess.CompletedProcess([], 2, "", "ps failed"),
            subprocess.CompletedProcess([], 0, "bad row", ""),
            subprocess.CompletedProcess([], 0, "123 nope", ""),
            subprocess.CompletedProcess([], 0, "456 100", ""),
        ):
            with self.subTest(result=result), patch.object(av.subprocess, "run", return_value=result):
                with self.assertRaises(av.VerificationError):
                    av.read_pgid_rss_mib(123)
        with patch.object(av.subprocess, "run", side_effect=subprocess.TimeoutExpired("ps", 5)):
            with self.assertRaises(av.VerificationError):
                av.read_pgid_rss_mib(123)
        with patch.object(av.subprocess, "run", return_value=subprocess.CompletedProcess([], 1, "", "")):
            self.assertEqual(av.read_pgid_rss_mib(123), 0.0)

    def test_watchdog_observation_failure_kills_owned_child(self) -> None:
        from unittest.mock import patch

        real_popen = av.subprocess.Popen
        children = []

        def launch(*args, **kwargs):
            proc = real_popen(*args, **kwargs)
            children.append(proc)
            return proc

        with patch.object(av.subprocess, "Popen", side_effect=launch), patch.object(
            av, "read_pgid_rss_mib", side_effect=av.VerificationError("controlled RSS failure")
        ):
            with self.assertRaisesRegex(av.VerificationError, "controlled RSS failure"):
                av.run_bounded_child([sys.executable, "-c", "import time; time.sleep(30)"], spool_dir=self.tmp)
        self.assertEqual(len(children), 1)
        self.assertIsNotNone(children[0].returncode)
        self.assertNotEqual(children[0].returncode, 0)

    def test_darwin_transient_zero_rss_grace_and_persistent_zero_refusal(self) -> None:
        from unittest.mock import patch

        # 1. Transient zero RSS during posix_spawn / XNU exit1() VM teardown resolves cleanly.
        # The scripted samples apply only while the process group exists; once it is gone the
        # sampler reports 0.0 as the real one does. (A plain iterator made the post-exit recheck
        # depend on child timing: if the child exited early, the recheck consumed the scripted
        # 12.5 and was misread as a live descendant.)
        samples = iter([0.0, 0.0, 12.5])

        def scripted_rss(pgid: int) -> float:
            try:
                os.killpg(pgid, 0)
            except ProcessLookupError:
                return 0.0
            return next(samples, 12.5)

        with patch.object(av, "read_pgid_rss_mib", side_effect=scripted_rss):
            stats = av.run_bounded_child([sys.executable, "-c", "import time; time.sleep(0.3)"], spool_dir=self.tmp)
        self.assertEqual(stats["rc"], 0)

        # 2. Persistent zero RSS while child remains alive still fails closed and kills child
        with patch.object(av, "read_pgid_rss_mib", return_value=0.0):
            with self.assertRaisesRegex(av.VerificationError, "Process-group RSS unavailable while child is running"):
                av.run_bounded_child([sys.executable, "-c", "import time; time.sleep(30)"], spool_dir=self.tmp)

        # 3. Darwin zombie session-leader EPERM on killpg reaps zombie cleanly if group is gone,
        #    but re-raises PermissionError if live RSS remains in the group.
        dummy = av.subprocess.Popen([sys.executable, "-c", "pass"], start_new_session=True)
        with patch.object(av, "sys") as mock_sys, patch.object(
            av.os, "killpg", side_effect=PermissionError(1, "Operation not permitted")
        ), patch.object(av, "read_pgid_rss_mib", return_value=0.0):
            mock_sys.platform = "darwin"
            av._kill_owned_pgid(dummy, dummy.pid)
        self.assertEqual(dummy.returncode, 0)

        dummy2 = av.subprocess.Popen([sys.executable, "-c", "pass"], start_new_session=True)
        with patch.object(av, "sys") as mock_sys, patch.object(
            av.os, "killpg", side_effect=PermissionError(1, "Operation not permitted")
        ), patch.object(av, "read_pgid_rss_mib", return_value=8.0):
            mock_sys.platform = "darwin"
            with self.assertRaises(PermissionError):
                av._kill_owned_pgid(dummy2, dummy2.pid)

    def test_exited_leader_with_live_descendant_is_refused_and_cleaned(self) -> None:
        from unittest.mock import patch
        import signal
        import subprocess

        pid_file = self.tmp / "background.pid"
        script = (
            "import pathlib,subprocess,sys; "
            "p=subprocess.Popen([sys.executable,'-c','import time; time.sleep(30)']); "
            f"pathlib.Path({str(pid_file)!r}).write_text(str(p.pid))"
        )
        try:
            with patch.object(av, "_kill_owned_pgid", wraps=av._kill_owned_pgid) as cleanup:
                with self.assertRaisesRegex(av.VerificationError, "live process-group descendants"):
                    av.run_bounded_child([sys.executable, "-c", script], spool_dir=self.tmp, walltime_sec=5)
                self.assertEqual(cleanup.call_count, 1)
            self.assertTrue(pid_file.is_file())
            pid = int(pid_file.read_text())
            status = subprocess.run(["ps", "-p", str(pid), "-o", "stat="], capture_output=True, text=True, timeout=5)
            self.assertTrue(not status.stdout.strip() or status.stdout.strip().startswith("Z"), status.stdout)
        finally:
            if pid_file.is_file():
                try:
                    os.kill(int(pid_file.read_text()), signal.SIGKILL)
                except ProcessLookupError:
                    pass

    def test_runner_inline_python_snippets_parse(self) -> None:
        import ast
        import re

        runner = pathlib.Path(__file__).with_name("run_apple_hybrid_conformance.sh")
        snippets = re.findall(r"python3 -c '([^']+)'", runner.read_text())
        self.assertTrue(snippets)
        for snippet in snippets:
            with self.subTest(snippet=snippet):
                ast.parse(snippet)

    def test_run_bounded_child_spools_large_output_without_pipe_deadlock(self) -> None:
        import build_apple_framework_archive as builder

        out_log = self.tmp / "large.stdout.log"
        err_log = self.tmp / "large.stderr.log"
        # Write 512 KiB to stdout AND 512 KiB to stderr (far exceeding OS pipe buffers)
        script = (
            "import sys; "
            "sys.stdout.write('A' * 524288); sys.stdout.flush(); "
            "sys.stderr.write('B' * 524288); sys.stderr.flush()"
        )
        stats = builder.run_bounded_child(
            [sys.executable, "-c", script],
            walltime_sec=10.0,
            stdout_path=out_log,
            stderr_path=err_log,
        )
        self.assertEqual(stats["rc"], 0)
        self.assertEqual(stats["stdout_bytes"], 524288)
        self.assertEqual(stats["stderr_bytes"], 524288)
        self.assertEqual(out_log.stat().st_size, 524288)
        self.assertEqual(err_log.stat().st_size, 524288)

    def test_run_bounded_child_kills_owned_process_group_on_walltime(self) -> None:
        import time

        pid_file = self.tmp / "grandchild.pid"
        # Child spawns a grandchild in the same owned process group and both sleep
        script = (
            "import pathlib, subprocess, sys, time; "
            f"p = subprocess.Popen([sys.executable, '-c', 'import time; time.sleep(30)']); "
            f"pathlib.Path({str(pid_file)!r}).write_text(str(p.pid)); "
            "time.sleep(30)"
        )
        with self.assertRaises(av.VerificationError) as ctx:
            av.run_bounded_child(
                [sys.executable, "-c", script],
                walltime_sec=0.6,
                spool_dir=self.tmp,
            )
        self.assertIn("Walltime exceeded", str(ctx.exception))
        if pid_file.is_file():
            gc_pid = int(pid_file.read_text().strip())
            # Give the OS a brief moment to clean up the killed grandchild
            deadline = time.monotonic() + 2.0
            alive = True
            while time.monotonic() < deadline:
                try:
                    os.kill(gc_pid, 0)
                    time.sleep(0.05)
                except ProcessLookupError:
                    alive = False
                    break
            self.assertFalse(alive, f"grandchild {gc_pid} survived process-group SIGKILL")

    def test_run_bounded_child_enforces_rss_limit(self) -> None:
        # Allocate ~32 MiB touched in memory with a strict 2 MiB RSS cap
        script = "import time; buf = bytearray(32 * 1024 * 1024)\nfor i in range(0, len(buf), 4096): buf[i] = 1\ntime.sleep(5)"
        with self.assertRaises(av.VerificationError) as ctx:
            av.run_bounded_child(
                [sys.executable, "-c", script],
                rss_limit_mib=2.0,
                walltime_sec=10.0,
                spool_dir=self.tmp,
            )
        self.assertIn("Process-group RSS limit exceeded", str(ctx.exception))

    def test_run_bounded_child_refuses_dev_shm_and_invalid_bounds(self) -> None:
        for bad_rss in (0.0, -5.0, float("nan"), float("inf"), 4096.0):
            with self.subTest(rss=bad_rss), self.assertRaises(av.VerificationError):
                av.run_bounded_child([sys.executable, "-c", "pass"], rss_limit_mib=bad_rss, spool_dir=self.tmp)
        for bad_wall in (0.0, -1.0, float("nan"), float("inf")):
            with self.subTest(wall=bad_wall), self.assertRaises(av.VerificationError):
                av.run_bounded_child([sys.executable, "-c", "pass"], walltime_sec=bad_wall, spool_dir=self.tmp)
        with self.assertRaises(av.VerificationError):
            av.run_bounded_child([sys.executable, "-c", "pass"], stdout_path="/dev/shm/bad-stdout.log", spool_dir=self.tmp)
        with self.assertRaises(av.VerificationError):
            av.run_bounded_child([sys.executable, "-c", "pass"], spool_dir="/dev/shm/bad-spool")

    def test_streaming_disasm_path_and_offline_remote_canonical_path(self) -> None:
        exe = self.tmp / "AppleAppKitHybridConformance"
        exe.write_bytes(make_macho64_bytes(filetype=av.MH_EXECUTE, platform_id=av.PLATFORM_MACOS))
        remote_fw = pathlib.Path("/Users/russell/lakeport-tasks/apple-current221-acceptance-20261123/fw-macos-221/fw-macos-221.a")
        wrong_remote_fw = pathlib.Path("/Users/russell/lakeport-tasks/other/fw-macos-221.a")
        syms = "\n".join(
            f"0000000100001000 T {s}"
            for s in (av.REQUIRED_BASE_SYMBOLS + av.REQUIRED_INDEXED_RENDERER_SYMBOLS)
        )
        link_map = self.tmp / "offline.map"
        link_map.write_text(
            "# Object files:\n"
            f"[  1] {remote_fw}(LakeportHost.Renderer.CompleteDiff.o)\n"
            "# Symbols:\n"
            + "\n".join(f"0x1000 0x10 [  1] {s}" for s in av.REQUIRED_INDEXED_RENDERER_SYMBOLS)
            + "\n"
        )
        disasm_file = self.tmp / "offline-disasm.txt"
        disasm_file.write_text(
            "_unrelated_big_fn:\n"
            + ("  0000000100000000\tnop\n" * 200)
            + "_lakeport_step:\n"
            "  0000000100001000\tjmp\t_l_LakeportStyle_StyledApp_step___redArg\n"
            "_l_Lakeport_Host_Renderer_emitPresented___redArg:\n"
            "  0000000100002000\tcallq\t_l_Lakeport_Host_Renderer_Complete_emit\n"
            "_l_Lakeport_Host_Renderer_Complete_emit:\n"
            "  0000000100003000\tcallq\t_l_Lakeport_Host_Renderer_Complete_emitFastCore\n"
            "  0000000100003010\tcallq\t_l_Lakeport_Host_Renderer_placeFast\n"
            "_l_Lakeport_Host_Renderer_Complete_emitFastCore:\n"
            "  0000000100004000\tcallq\t_l_Lakeport_Host_Renderer_indexForest\n"
            "  0000000100004010\tcallq\t_l_Lakeport_Host_Renderer_trimCheckedIndexed\n"
            "  0000000100004020\tcallq\t_l_Lakeport_Host_Renderer_updatePropsIndexed\n"
            "  0000000100004030\tcallq\t_l_Lakeport_Host_Renderer_Complete_setKeptCheckedRev\n"
        )
        res = av.verify_linked_binary(
            binary_path=exe,
            platform="macos",
            label="appkit",
            link_map_path=link_map,
            expected_fw_archive=remote_fw,
            symbols_text=syms,
            disasm_path=disasm_file,
        )
        self.assertTrue(res["callchain"]["verified"])
        self.assertEqual(res["callchain"]["edge_count"], 8)
        with self.assertRaises(av.VerificationError):
            av.verify_linked_binary(
                binary_path=exe,
                platform="macos",
                label="appkit",
                link_map_path=link_map,
                expected_fw_archive=wrong_remote_fw,
                symbols_text=syms,
                disasm_path=disasm_file,
            )

    def test_conformance_runner_refuses_existing_out_dir_and_dev_shm(self) -> None:
        import subprocess

        runner = SCRIPT_DIR / "run_apple_hybrid_conformance.sh"
        existing = self.tmp / "already-exists"
        existing.mkdir()
        res_exist = subprocess.run(
            ["bash", str(runner), "--out", str(existing), "--unit-only"],
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertNotEqual(res_exist.returncode, 0)
        self.assertIn("must be a new directory", res_exist.stderr)

        res_shm = subprocess.run(
            ["bash", str(runner), "--out", "/dev/shm/lakeport-must-not-create", "--unit-only"],
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertNotEqual(res_shm.returncode, 0)
        self.assertIn("/dev/shm", res_shm.stderr)

    def test_expected_fw_archive_raw_cross_host_offline_replay_and_symlink_immunity(self) -> None:
        import contextlib
        import io

        exe = self.tmp / "AppleAppKitHybridConformance"
        exe.write_bytes(make_macho64_bytes(filetype=av.MH_EXECUTE, platform_id=av.PLATFORM_MACOS))
        syms_text = "\n".join(
            f"0000000100001000 T {s}"
            for s in (av.REQUIRED_BASE_SYMBOLS + av.REQUIRED_INDEXED_RENDERER_SYMBOLS)
        )
        syms_file = self.tmp / "symbols.txt"
        syms_file.write_text(syms_text + "\n")
        disasm_file = self.tmp / "disasm.txt"
        disasm_file.write_text(
            "_lakeport_step:\n"
            "  0000000100001000\tjmp\t_l_LakeportStyle_StyledApp_step___redArg\n"
            "_l_Lakeport_Host_Renderer_emitPresented___redArg:\n"
            "  0000000100002000\tcallq\t_l_Lakeport_Host_Renderer_Complete_emit\n"
            "_l_Lakeport_Host_Renderer_Complete_emit:\n"
            "  0000000100003000\tcallq\t_l_Lakeport_Host_Renderer_Complete_emitFastCore\n"
            "  0000000100003010\tcallq\t_l_Lakeport_Host_Renderer_placeFast\n"
            "_l_Lakeport_Host_Renderer_Complete_emitFastCore:\n"
            "  0000000100004000\tcallq\t_l_Lakeport_Host_Renderer_indexForest\n"
            "  0000000100004010\tcallq\t_l_Lakeport_Host_Renderer_trimCheckedIndexed\n"
            "  0000000100004020\tcallq\t_l_Lakeport_Host_Renderer_updatePropsIndexed\n"
            "  0000000100004030\tcallq\t_l_Lakeport_Host_Renderer_Complete_setKeptCheckedRev\n"
        )

        # 1. Cross-host offline CLI replay with exact raw macOS path
        remote_raw = "/Users/russell/lakeport-tasks/apple-current221-ssh-20261125/fw-macos-221/fw-macos-221.a"
        remote_map = self.tmp / "remote.map"
        remote_map.write_text(
            "# Object files:\n"
            f"[  1] {remote_raw}(LakeportHost.Renderer.CompleteDiff.o)\n"
            "# Symbols:\n"
            + "\n".join(f"0x1000 0x10 [  1] {s}" for s in av.REQUIRED_INDEXED_RENDERER_SYMBOLS)
            + "\n"
        )
        json_out = self.tmp / "offline-proof.json"
        stdout_buf = io.StringIO()
        with contextlib.redirect_stdout(stdout_buf):
            rc = av.main([
                "verify-linked-binary",
                "--binary", str(exe),
                "--platform", "macos",
                "--label", "appkit",
                "--link-map", str(remote_map),
                "--expected-fw-archive-raw", remote_raw,
                "--symbols-file", str(syms_file),
                "--disasm-file", str(disasm_file),
                "--json-out", str(json_out),
            ])
        self.assertEqual(rc, 0)
        proof = json.loads(json_out.read_text())
        self.assertEqual(proof["expected_fw_archive"], remote_raw)
        self.assertEqual(proof["expected_fw_archive_match_mode"], "raw")
        self.assertTrue(proof["callchain"]["verified"])

        # 2. Local symlink aliasing must NOT cause a false pass in raw mode
        real_dir = self.tmp / "real_dir"
        real_dir.mkdir()
        real_fw = real_dir / "fw-macos-221.a"
        real_fw.write_bytes(b"placeholder")
        alias_dir = self.tmp / "alias_dir"
        alias_dir.symlink_to(real_dir)
        alias_fw = alias_dir / "fw-macos-221.a"
        local_map = self.tmp / "local.map"
        local_map.write_text(
            "# Object files:\n"
            f"[  1] {real_fw.resolve()}(LakeportHost.Renderer.CompleteDiff.o)\n"
            "# Symbols:\n"
            + "\n".join(f"0x1000 0x10 [  1] {s}" for s in av.REQUIRED_INDEXED_RENDERER_SYMBOLS)
            + "\n"
        )
        # Same-host resolved mode accepts symlinked local path
        same_host = av.verify_linked_binary(
            binary_path=exe,
            platform="macos",
            label="appkit",
            link_map_path=local_map,
            expected_fw_archive=alias_fw,
            symbols_text=syms_text,
        )
        self.assertEqual(same_host["expected_fw_archive_match_mode"], "resolved")
        # Raw mode refuses aliased path because literal ld64 map path differs
        with self.assertRaises(av.VerificationError):
            av.verify_linked_binary(
                binary_path=exe,
                platform="macos",
                label="appkit",
                link_map_path=local_map,
                expected_fw_archive_raw=str(alias_fw),
                symbols_text=syms_text,
            )

        # 3. Non-canonical, relative, root, or ambiguous raw archive inputs are refused
        for bad_raw in (
            "",
            "/",
            "fw-macos-221.a",
            "./fw-macos-221.a",
            "/Users/russell/../other/fw-macos-221.a",
            "/Users/russell/./fw-macos-221.a",
            "/Users/russell//fw-macos-221.a",
            "/Users/russell/fw-macos-221.a/",
        ):
            with self.subTest(bad_raw=bad_raw), self.assertRaises(av.VerificationError):
                av.verify_linked_binary(
                    binary_path=exe,
                    platform="macos",
                    label="appkit",
                    link_map_path=remote_map,
                    expected_fw_archive_raw=bad_raw,
                    symbols_text=syms_text,
                )
        with self.assertRaises(av.VerificationError):
            av.verify_linked_binary(
                binary_path=exe,
                platform="macos",
                label="appkit",
                link_map_path=remote_map,
                symbols_text=syms_text,
            )
        with self.assertRaises(av.VerificationError):
            av.verify_linked_binary(
                binary_path=exe,
                platform="macos",
                label="appkit",
                link_map_path=remote_map,
                expected_fw_archive=real_fw,
                expected_fw_archive_raw=remote_raw,
                symbols_text=syms_text,
            )


if __name__ == "__main__":
    unittest.main(verbosity=2)
