#!/usr/bin/env python3
"""Lightweight admission tests; never compile or execute Lean/C/Wasm."""
import contextlib
import importlib.util
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest import mock

spec = importlib.util.spec_from_file_location("tailrec_runner", Path(__file__).with_name("run-renderer-tailrec-stress.py"))
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)


class TailrecRunnerTests(unittest.TestCase):
    def output_for(self, label):
        mode = label.split(":")[1]
        rows = []
        if mode in ("flat", "deep", "branch"):
            prefix, field, cases = {
                "flat": ("STRESS_FLAT", "n", ["noop", "text-edit-1", "text-edit-10pct", "text-edit-100pct", "head-to-tail", "del+prepend-10pct", "root-rem-cre-upd-10pct"]),
                "deep": ("STRESS_DEEP", "depth", ["noop", "edit-1", "edit-gt4", "drop-tail-deep"]),
                "branch": ("STRESS_BRANCH", "groups", ["noop", "edit-gt4", "mixed-rem-cre-upd"]),
            }[mode]
            rows = [f"{prefix}|{field}={label.split(':')[2]}|{case}|ok|ops=1|us=10" for case in cases]
        elif mode == "flat-baseindex":
            arg = label.split(":")[2]
            rows = [
                f"STRESS_FLAT|n={arg}|{case}|ok|ops=1|us=10"
                for case in ("bi-noop", "bi-text-edit-10pct", "bi-text-edit-100pct", "bi-root-rem-cre-upd-10pct")
            ] + [f"STRESS_BASEINDEX|n={arg}|upd_us=1|trim_us=2|abs_us=3|leaf_us=4|cat_us=5"]
        elif mode == "compare":
            for n in (100, 500, 1000):
                for case in ["noop", "text-edit-1", "text-edit-10pct", "text-edit-100pct", "head-to-tail", "del+prepend-10pct"] + (["reverse", "random-42"] if n <= 500 else []):
                    rows.append(f"COMPARE|n={n}:{case}|ops=1|prior_med_us=10|opt_med_us=2|samples=10|checksum=44|prior_us={json.dumps([10]*10)}|opt_us={json.dumps([2]*10)}")
        return "\n".join(rows + [runner.expected_marker(label)]) + "\n"

    def test_detach_requires_exact_single_marker(self):
        for label in ("native:detach:10000", "wasm:detach:10000"):
            good = runner.expected_marker(label) + "\n"
            self.assertTrue(runner.run_completed(label, {"ok": True, "stdout": good}))
            for bad in ("", good + good, "unexpected\n" + good, good.replace("10000", "9999")):
                self.assertFalse(runner.run_completed(label, {"ok": True, "stdout": bad}))
            self.assertFalse(runner.run_completed(label, {"ok": False, "stdout": good}))

    def test_sizes_cannot_omit_or_duplicate_workloads(self):
        self.assertEqual(runner.parse_csv_ints("1000, 5000,10000"), [1000, 5000, 10000])
        for bad in ("", " ", "1,", ",1", "0", "-1", "4294967296", "1,1"):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                runner.parse_csv_ints(bad)

    def test_zero_exit_without_exact_completion_is_rejected(self):
        for label in ("native:adversarial", "wasm:compare:10", "wasm:flat:10000",
                      "native:flat-baseindex:50000", "wasm:deep:5000", "wasm:branch:50"):
            marker = runner.expected_marker(label)
            valid = self.output_for(label)
            self.assertTrue(runner.run_completed(label, {"ok": True, "stdout": valid}))
            for result in ({"ok": True, "stdout": ""},
                           {"ok": True, "stdout": marker + "-wrong"},
                           {"ok": True, "stdout": marker + "\n" + marker},
                           {"ok": True, "stdout": "FAIL: injected error\n" + valid},
                           {"ok": True, "stdout": valid + "trailing garbage\n"},
                           {"ok": False, "stdout": valid}):
                with self.subTest(label=label, result=result):
                    self.assertFalse(runner.run_completed(label, result))

    def test_workload_record_omission_duplicate_and_samples_are_rejected(self):
        for label in ("wasm:flat:10000", "wasm:deep:5000", "native:branch:50", "wasm:compare:10", "wasm:flat-baseindex:50000"):
            text = self.output_for(label); lines = text.splitlines()
            for bad in (runner.expected_marker(label), "\n".join(lines[1:]), text + lines[0] + "\n", "\n".join([lines[0]] + lines) + "\n"):
                with self.subTest(label=label):
                    self.assertFalse(runner.run_completed(label, {"ok": True, "stdout": bad}))
        # Mode 5 must reject missing bi-* rows even when STRESS_BASEINDEX + marker are present.
        bi_lines = self.output_for("wasm:flat-baseindex:50000").splitlines()
        self.assertFalse(runner.run_completed("wasm:flat-baseindex:50000", {"ok": True, "stdout": "\n".join(bi_lines[-2:]) + "\n"}))
        # Mode 5 must reject swapped order where STRESS_BASEINDEX is not last before marker.
        swapped_bi = [bi_lines[-2]] + bi_lines[:-2] + [bi_lines[-1]]
        self.assertFalse(runner.run_completed("wasm:flat-baseindex:50000", {"ok": True, "stdout": "\n".join(swapped_bi) + "\n"}))
        text = self.output_for("wasm:compare:10")
        # ops=0 is valid for noop with checksum = 2*(10+1)*(0+1) = 22.
        noop_zero = text.replace("n=100:noop|ops=1|prior_med_us=10|opt_med_us=2|samples=10|checksum=44",
                                 "n=100:noop|ops=0|prior_med_us=10|opt_med_us=2|samples=10|checksum=22", 1)
        self.assertTrue(runner.run_completed("wasm:compare:10", {"ok": True, "stdout": noop_zero}))
        for bad in (text.replace("samples=10", "samples=9", 1), text.replace("prior_us=[10", "prior_us=[-10", 1),
                    text.replace("prior_us=[10", "prior_us=[10.0", 1), text.replace("opt_us=[2", "opt_us=[true", 1),
                    text.replace("opt_us=[2", "opt_us=[NaN", 1), text.replace("n=100:noop", "n=100:invented", 1),
                    text.replace("checksum=44", "checksum=0", 1), text.replace("prior_med_us=10", "prior_med_us=11", 1)):
            self.assertFalse(runner.run_completed("wasm:compare:10", {"ok": True, "stdout": bad}))

    def test_post_gc_symbols_must_include_both_repaired_loops(self):
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / "fixture.symbols"
            p.write_text("1:l_private_updatePropsLoop\n2:l_private_trimCheckedLoop\n")
            self.assertEqual(set(runner.verify_repair_symbols(p)["matched_symbols"]), {"updatePropsLoop", "trimCheckedLoop"})
            for bad in ("", "1:l_updatePropsLoop\n", "garbage updatePropsLoop trimCheckedLoop",
                        "1:updatePropsLoop\n1:trimCheckedLoop\n", "01:updatePropsLoop\n1:trimCheckedLoop\n"):
                p.write_text(bad)
                with self.assertRaises(ValueError): runner.verify_repair_symbols(p)
            p.write_text("1:l_private_updatePropsLoop\n2:l_private_trimCheckedLoop\n")
            sym = Path(td) / "link.symbols"
            sym.symlink_to(p)
            with self.assertRaises(ValueError): runner.verify_repair_symbols(sym)

    def test_execution_snapshot_binds_lowering_cli_oleans_and_runtime_files(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            files = ["tc/bin/lean", "tc/include/lean/lean.h", "tc/lib/lean/libleanshared.so", "compiler",
                     "repo/packages/lakeport-host/tests/RendererTailRecStress.lean", "closure/Lower.lean", "std.a", "config.json",
                     "emsdk/upstream/emscripten/emcc", "emsdk/upstream/emscripten/emcc.py", "emsdk/upstream/emscripten/em++",
                     "webrt/build/init/cflags.txt", "webrt/build/init/libInit.a", "webrt/build/leanrt/libleanrt.a",
                     "webrt/build/libuv/libuv.a", "cli/M.olean"]
            for name in files:
                p = root / name; p.parent.mkdir(parents=True, exist_ok=True); p.write_bytes(b"fixture input")
            args = runner.parse_args(["--repo-root", str(root / "repo"), "--closure-dir", str(root / "closure"),
                                      "--out-dir", str(root / "out"), "--toolchain-config", str(root / "config.json"),
                                      "--cli-olean-dir", str(root / "cli")])
            cfg = {"leanTcDir": str(root / "tc"), "emsdkDir": str(root / "emsdk"),
                   "webrtDir": str(root / "webrt"), "stdArchive": str(root / "std.a")}
            with mock.patch.object(runner.shutil, "which", return_value=str(root / "compiler")):
                before = runner.execution_inputs(args, cfg)
                self.assertEqual(before["resolved_commands"], {"cc": str((root / "compiler").resolve()), "node": str((root / "compiler").resolve())})
                for name in ("closure/Lower.lean", "cli/M.olean", "std.a", "tc/include/lean/lean.h", "compiler"):
                    p = root / name; p.write_bytes(b"changed")
                    self.assertNotEqual(before, runner.execution_inputs(args, cfg))
                    p.write_bytes(b"fixture input")
                self.assertEqual(before, runner.execution_inputs(args, cfg))
                (root / "cli/M.olean").unlink()
                with self.assertRaisesRegex(ValueError, "empty input tree"): runner.execution_inputs(args, cfg)

    def test_execution_env_strips_compiler_linker_loader_and_runtime_overrides(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            cfg = {"leanTcDir": str(root / "tc"), "emsdkDir": str(root / "emsdk")}
            dirty = {key: "poisoned" for key in runner.SANITIZED_ENV_KEYS}
            dirty["PATH"] = "/usr/bin"
            dirty["HOME"] = "/home/ubuntu"
            cleaned = runner.build_execution_env(cfg, root / "out", root / "repo", base_env=dirty)
            for key in runner.SANITIZED_ENV_KEYS:
                self.assertNotIn(key, cleaned)
            self.assertEqual(cleaned["EM_CACHE"], str(root / "out/em-cache"))
            self.assertEqual(cleaned["TMPDIR"], str(root / "out/tmp"))
            self.assertEqual(cleaned["EMCC_CORES"], "1")
            self.assertEqual(cleaned["LEAN_NUM_THREADS"], "1")
            self.assertEqual(cleaned["LC_ALL"], "C")
            self.assertTrue(cleaned["PATH"].startswith(f"{root / 'tc/bin'}:{root / 'emsdk/node/16.20.0_64bit/bin'}:"))

    def test_private_cache_never_writes_source_and_refuses_unsafe_inputs(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td); source = root / "source"; source.mkdir()
            (source / "cache.o").write_bytes(b"immutable cache input")
            plenty = type("Usage", (), {"free": 30 * 1024**3})()
            with mock.patch.object(runner.shutil, "disk_usage", return_value=plenty):
                snapshot = runner.copy_private_cache(source, root / "private")
                self.assertEqual(snapshot, runner.tree_hashes(source))
                (root / "private/cache.o").write_bytes(b"private compiler write")
                self.assertEqual(snapshot, runner.tree_hashes(source))
                with self.assertRaises(ValueError): runner.copy_private_cache(source, root / "private")
                shm_link = root / "shm-link"
                shm_link.symlink_to("/dev/shm")
                with self.assertRaisesRegex(ValueError, "/dev/shm"):
                    runner.copy_private_cache(source, shm_link / "private-cache")
            with mock.patch.object(runner.shutil, "disk_usage", return_value=type("Usage", (), {"free": 1})()):
                with self.assertRaisesRegex(ValueError, "10 GiB"): runner.copy_private_cache(source, root / "low-disk")
                self.assertFalse((root / "low-disk").exists())
            (source / "unsafe").symlink_to("/dev/shm")
            with self.assertRaisesRegex(ValueError, "unsupported input"): runner.tree_hashes(source)

    def test_wasm_stack_must_be_proved_by_linked_exports(self):
        def leb(n, signed=False):
            out = bytearray()
            while True:
                b = n & 127; n >>= 7
                done = n == 0 and (not signed or not b & 64)
                out.append(b if done else b | 128)
                if done: return bytes(out)
        def section(kind, payload): return bytes([kind]) + leb(len(payload)) + payload
        def wasm(high=1049600, exports=True, imported=False, mutable_bounds=False, include_mutable_sp_and_tag=False):
            data = b"\0asm\1\0\0\0"
            if imported: data += section(2, b"\1\1m\1g\3\x7f\0")
            mut = b"\1" if mutable_bounds else b"\0"
            if include_mutable_sp_and_tag:
                data += section(13, b"\1\0\0")
                globals_payload = (
                    b"\3"
                    + b"\x7f\1\x41" + leb(high, True) + b"\x0b"
                    + b"\x7f" + mut + b"\x41" + leb(1024, True) + b"\x0b"
                    + b"\x7f" + mut + b"\x41" + leb(high, True) + b"\x0b"
                )
                export_base = 1
            else:
                globals_payload = (
                    b"\2"
                    + b"\x7f" + mut + b"\x41" + leb(1024, True) + b"\x0b"
                    + b"\x7f" + mut + b"\x41" + leb(high, True) + b"\x0b"
                )
                export_base = 0
            data += section(6, globals_payload)
            if exports:
                payload = b"\2"
                for i, name in enumerate((b"__stack_low", b"__stack_high")):
                    payload += leb(len(name)) + name + b"\3" + leb(export_base + i)
                data += section(7, payload)
            return data
        with tempfile.TemporaryDirectory() as td:
            path = Path(td) / "fixture.wasm"; path.write_bytes(wasm())
            self.assertEqual(runner.verify_wasm_stack(path, 1048576)["verified_stack_size_bytes"], 1048576)
            # Realistic Emscripten shape: mutable __stack_pointer at global 0 + Tag section 13 + immutable bounds at 1,2.
            path.write_bytes(wasm(include_mutable_sp_and_tag=True))
            self.assertEqual(runner.verify_wasm_stack(path, 1048576)["verified_stack_size_bytes"], 1048576)
            # Non-positive expected stack size rejected.
            with self.assertRaises(ValueError): runner.verify_wasm_stack(path, 0)
            # Malformed/adversarial Wasm inputs must all fail closed.
            unknown_sec = wasm() + section(200, b"")
            bad_u32_leb = b"\0asm\1\0\0\0" + section(6, b"\x80\x80\x80\x80\x10")
            bad_i32_leb = (
                b"\0asm\1\0\0\0"
                + section(6, b"\2\x7f\0\x41\x80\x80\x80\x80\x08\x0b\x7f\0\x41" + leb(1049600, True) + b"\x0b")
                + section(7, b"\2\x0b__stack_low\3\0\x0c__stack_high\3\1")
            )
            bad_table_elem = b"\0asm\1\0\0\0" + section(2, b"\1\1m\1t\1\x7f\0\1") + wasm()[8:]
            bad_table_flags = b"\0asm\1\0\0\0" + section(2, b"\1\1m\1t\1\x70\3\1\2") + wasm()[8:]
            bad_export_kind = (
                b"\0asm\1\0\0\0"
                + section(6, b"\2\x7f\0\x41" + leb(1024, True) + b"\x0b\x7f\0\x41" + leb(1049600, True) + b"\x0b")
                + section(7, b"\3\1x\5\0\x0b__stack_low\3\0\x0c__stack_high\3\1")
            )
            for name, bad in (
                ("short-stack", wasm(high=1049599)),
                ("no-exports", wasm(exports=False)),
                ("imported-global", wasm(imported=True)),
                ("mutable-bounds", wasm(mutable_bounds=True)),
                ("truncated", wasm()[:-1]),
                ("invalid-magic", b"invalid"),
                ("unknown-section", unknown_sec),
                ("bad-u32-leb", bad_u32_leb),
                ("bad-i32-leb", bad_i32_leb),
                ("bad-table-elem", bad_table_elem),
                ("bad-table-flags", bad_table_flags),
                ("bad-export-kind", bad_export_kind),
            ):
                path.write_bytes(bad)
                with self.subTest(case=name), self.assertRaises(ValueError): runner.verify_wasm_stack(path, 1048576)

    def test_shared_memory_symlink_and_invalid_limits_refused_before_output(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            escape = root / "escape"
            escape.symlink_to("/dev/shm")
            output = root / "must-not-exist"
            base = ["--closure-dir", str(root), "--out-dir", str(output),
                    "--toolchain-config", str(root / "tc.json"), "--cli-olean-dir", str(root)]
            with self.assertRaises(ValueError):
                runner.parse_args(base + ["--src", str(escape / "new" / "Stress.lean")])
            for extra in (["--compare-samples", "0"], ["--flat-sizes", ""],
                          ["--rss-limit-mb", "nan"], ["--rss-limit-mb", "4096"],
                          ["--compile-timeout", "0"]):
                with self.subTest(extra=extra), contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                    runner.parse_args(base + extra)
            self.assertFalse(output.exists())

    def test_closure_binds_current_sources_imported_oleans_and_archives(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            repo, closure = root / "repo", root / "closure"
            source = repo / "packages/pkg/Module.lean"
            source.parent.mkdir(parents=True)
            source.write_text("-- fixture only\n")
            (closure / "lib").mkdir(parents=True)
            (closure / "archives").mkdir()
            modules = []
            for i in range(221):
                olean = closure / f"lib/M{i}.olean"
                olean.write_bytes(b"fixture-olean")
                modules.append({"module": f"M{i}", "source": str(source),
                                "source_sha256": runner.sha256(source),
                                "artifacts": {str(olean): runner.sha256(olean)}})
            archives = {}
            for name in ("libComponentEntry2Closure.a", "libComponentEntry2Closure_linux.a"):
                archive = closure / "archives" / name
                archive.write_bytes(b"fixture archive bytes")
                archives[str(archive)] = runner.sha256(archive)
            receipt = {"schema": "lakeport.current-runtime-closure/1", "modules": modules,
                       "roots": ["LakeportWeb.Entry2.Root", "LakeportStyle"], "lean_imports": [],
                       "archives": archives, "tools_sha256": {}, "upstream_olean_sha256": {}}
            receipt_path = closure / "receipt.json"
            receipt_path.write_text(json.dumps(receipt))
            self.assertEqual(runner.validate_closure(repo, closure, False)["artifact_count"], 223)
            source.write_text("-- changed current checkout\n")
            with self.assertRaisesRegex(ValueError, "STALE_SOURCE"):
                runner.validate_closure(repo, closure, False)
            source.write_text("-- fixture only\n")
            olean.write_bytes(b"corrupted")
            with self.assertRaisesRegex(ValueError, "ARTIFACT_SHA256"):
                runner.validate_closure(repo, closure, False)
            olean.write_bytes(b"fixture-olean")
            receipt["archives"] = {}
            receipt_path.write_text(json.dumps(receipt))
            with self.assertRaisesRegex(ValueError, "unbound linked"):
                runner.validate_closure(repo, closure, False)

    def test_linked_wasm_stack_accepts_emscripten_getters_and_rejects_mismatches(self):
        def leb(n, signed=False):
            out = bytearray()
            while True:
                b = n & 127; n >>= 7
                done = n == 0 and (not signed or not b & 64)
                out.append(b if done else b | 128)
                if done: return bytes(out)
        def section(kind, payload): return bytes([kind]) + leb(len(payload)) + payload
        def o3_wasm(sp_init=1259120, sp_mutable=True):
            mut = b"\1" if sp_mutable else b"\0"
            globals_payload = b"\1\x7f" + mut + b"\x41" + leb(sp_init, True) + b"\x0b"
            exports_payload = b"\1\1q\0\0"
            return b"\0asm\1\0\0\0" + section(6, globals_payload) + section(7, exports_payload)
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            wasm_path = root / "app.wasm"
            mjs_path = root / "app.mjs"
            mjs_path.write_text("// stub\n")
            wasm_path.write_bytes(o3_wasm(1259120))
            good = {"ok": True, "rc": 0, "stdout": '{"base": 1259120, "end": 210544}\n'}
            bounded = mock.Mock(return_value=good)
            info = runner.verify_linked_wasm_stack(wasm_path, mjs_path, 1048576, {}, bounded)
            self.assertEqual(info["verified_stack_size_bytes"], 1048576)
            self.assertEqual(info["method"], "emscripten_stack_getters_and_sp_global")
            self.assertEqual(info["stack_pointer_init"], 1259120)
            self.assertEqual(bounded.call_args.args[0], "inspect-linked-stack")
            self.assertEqual(bounded.call_args.args[2], 30)
            with self.assertRaisesRegex(ValueError, "bounded command runner required"):
                runner.verify_linked_wasm_stack(wasm_path, mjs_path, 1048576, {})
            for bad in (
                {"ok": True, "rc": 0, "stdout": '{"base": 1259124, "end": 210548}\n'},
                {"ok": True, "rc": 0, "stdout": '{"base": 1259120, "end": 210545}\n'},
                {"ok": False, "rc": -9, "stdout": "", "killed_reason": "resource_guard_refused"},
            ):
                with self.assertRaises(ValueError):
                    runner.verify_linked_wasm_stack(wasm_path, mjs_path, 1048576, {}, mock.Mock(return_value=bad))
            wasm_path.write_bytes(o3_wasm(1259120, sp_mutable=False))
            with self.assertRaises(ValueError):
                runner.verify_linked_wasm_stack(wasm_path, mjs_path, 1048576, {}, bounded)

    def test_linked_repair_codegen_verifies_inlined_loops_and_rejects_recursion(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            sym_path = root / "app.symbols"
            wasm_path = root / "app.wasm"
            wasm_dis = root / "wasm-dis"
            wasm_path.write_bytes(b"\0asm\1\0\0\0")
            wasm_dis.write_bytes(b"#!/bin/sh\n")
            # 1 imported func ($imp0 at index 0), 6 defined funcs ($0..$5 at indices 1..6)
            sym_path.write_text("\n".join([
                "1:l_Lakeport_Host_Renderer_updatePropsIndexed",
                "2:l_Lakeport_Host_Renderer_trimCheckedIndexed",
                "3:l___private_BaseIndex__allAbsentLoop",
                "4:l_Lakeport_Host_Renderer_ofLeafList",
                "5:l_Lakeport_Host_Renderer_concatSiblings",
                "6:l_Lakeport_Host_Renderer_updatePropsIndexedRef",
            ]) + "\n")
            good_wat = """(module
 (import "env" "f" (func $imp0))
 (func $0 (loop $l (br_if $l (i32.const 0))))
 (func $1 (loop $l (call $2) (br_if $l (i32.const 0))))
 (func $2 (loop $l (br_if $l (i32.const 0))))
 (func $3 (loop $l (br_if $l (i32.const 0))))
 (func $4 (loop $l (br_if $l (i32.const 0))))
 (func $5 (call $5))
)"""
            bounded = mock.Mock(return_value={"ok": True, "rc": 0, "stdout": good_wat})
            with self.assertRaisesRegex(ValueError, "bounded command runner required"):
                runner.verify_linked_repair_codegen(sym_path, wasm_path, wasm_dis)
            res = runner.verify_linked_repair_codegen(sym_path, wasm_path, wasm_dis, bounded)
            self.assertEqual(bounded.call_args.args[2], 120)
            self.assertTrue(res["verified_functions"]["updateProps"][0]["inlined_into_entrypoint"])
            self.assertFalse(res["verified_functions"]["allAbsent"][0]["inlined_into_entrypoint"])
            # A real Lean specialization name that caused a false refusal in
            # the current workspace Wasm. Its originating function is Std.get?.
            with sym_path.open("a") as stream:
                stream.write("7:l_Std_DTreeMap_Internal_Impl_Const_get_x3f___at___00Lakeport_Host_Renderer_updatePropsIndexedRef_spec__0___redArg\n")
            specialized_get_wat = good_wat.replace(
                "(func $0 (loop $l (br_if $l (i32.const 0))))",
                "(func $0 (loop $l (call $6) (br_if $l (i32.const 0))))",
            ).replace("\n)", "\n (func $6 (i32.const 0))\n)")
            runner.verify_linked_repair_codegen(
                sym_path, wasm_path, wasm_dis,
                mock.Mock(return_value={"ok": True, "rc": 0, "stdout": specialized_get_wat}),
            )
            for label, bad_wat in (
                ("self-call", good_wat.replace("(func $0 (loop $l (br_if $l (i32.const 0))))", "(func $0 (loop $l (call $0)))")),
                ("no-loop", good_wat.replace("(func $3 (loop $l (br_if $l (i32.const 0))))", "(func $3 (nop))")),
                ("calls-ref", good_wat.replace("(func $0 (loop $l (br_if $l (i32.const 0))))", "(func $0 (loop $l (call $5)))")),
            ):
                with self.subTest(case=label):
                    with self.assertRaises(ValueError):
                        runner.verify_linked_repair_codegen(sym_path, wasm_path, wasm_dis, mock.Mock(return_value={"ok": True, "rc": 0, "stdout": bad_wat}))

    def test_reference_matching_keeps_real_and_specialized_reference_refusals(self):
        token = "updatePropsIndexedRef"
        for symbol in (
            "l_Lakeport_Host_Renderer_updatePropsIndexedRef",
            "l_Lakeport_Host_Renderer_updatePropsIndexedRef___redArg",
            "l_Lakeport_Host_Renderer_updatePropsIndexedRef___at___Other_spec__0",
            "l___private_BaseIndex_0__updatePropsIndexedRef___lam__0",
        ):
            self.assertTrue(runner.is_recursive_reference_symbol(symbol, token), symbol)
        for symbol in (
            "l_Std_get_x3f___at___00Lakeport_Host_Renderer_updatePropsIndexedRef_spec__0",
            "l_List_reverse___at___updatePropsIndexedRef",
            "l_Lakeport_Host_Renderer_updatePropsIndexedRef_other",
        ):
            self.assertFalse(runner.is_recursive_reference_symbol(symbol, token), symbol)


if __name__ == "__main__":
    unittest.main()
