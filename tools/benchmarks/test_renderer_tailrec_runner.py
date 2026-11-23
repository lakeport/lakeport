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
            rows = [f"STRESS_BASEINDEX|n={label.split(':')[2]}|upd_us=1|trim_us=2|abs_us=3|leaf_us=4|cat_us=5"]
        elif mode == "compare":
            for n in (100, 500, 1000):
                for case in ["noop", "text-edit-1", "text-edit-10pct", "text-edit-100pct", "head-to-tail", "del+prepend-10pct"] + (["reverse", "random-42"] if n <= 500 else []):
                    rows.append(f"COMPARE|n={n}:{case}|ops=1|prior_med_us=10|opt_med_us=2|samples=10|checksum=44|prior_us={json.dumps([10]*10)}|opt_us={json.dumps([2]*10)}")
        return "\n".join(rows + [runner.expected_marker(label)]) + "\n"

    def test_sizes_cannot_omit_or_duplicate_workloads(self):
        self.assertEqual(runner.parse_csv_ints("1000, 5000,10000"), [1000, 5000, 10000])
        for bad in ("", " ", "1,", ",1", "0", "-1", "4294967296", "1,1"):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                runner.parse_csv_ints(bad)

    def test_zero_exit_without_exact_completion_is_rejected(self):
        for label in ("native:adversarial", "wasm:compare:10", "wasm:flat:10000",
                      "native:flat-baseindex:50000", "wasm:deep:5000", "wasm:branch:50"):
            marker = runner.expected_marker(label)
            self.assertTrue(runner.run_completed(label, {"ok": True, "stdout": self.output_for(label)}))
            for result in ({"ok": True, "stdout": ""},
                           {"ok": True, "stdout": marker + "-wrong"},
                           {"ok": True, "stdout": marker + "\n" + marker},
                           {"ok": False, "stdout": marker}):
                with self.subTest(label=label, result=result):
                    self.assertFalse(runner.run_completed(label, result))

    def test_workload_record_omission_duplicate_and_samples_are_rejected(self):
        for label in ("wasm:flat:10000", "wasm:deep:5000", "native:branch:50", "wasm:compare:10", "wasm:flat-baseindex:50000"):
            text = self.output_for(label); lines = text.splitlines()
            for bad in (runner.expected_marker(label), "\n".join(lines[1:]), text + lines[0] + "\n"):
                with self.subTest(label=label):
                    self.assertFalse(runner.run_completed(label, {"ok": True, "stdout": bad}))
        text = self.output_for("wasm:compare:10")
        for bad in (text.replace("samples=10", "samples=9", 1), text.replace("prior_us=[10", "prior_us=[-10", 1),
                    text.replace("opt_us=[2", "opt_us=[NaN", 1), text.replace("n=100:noop", "n=100:invented", 1),
                    text.replace("checksum=44", "checksum=0", 1), text.replace("prior_med_us=10", "prior_med_us=11", 1)):
            self.assertFalse(runner.run_completed("wasm:compare:10", {"ok": True, "stdout": bad}))

    def test_post_gc_symbols_must_include_both_repaired_loops(self):
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / "fixture.symbols"
            p.write_text("1:l_private_updatePropsLoop\n2:l_private_trimCheckedLoop\n")
            self.assertEqual(set(runner.verify_repair_symbols(p)["matched_symbols"]), {"updatePropsLoop", "trimCheckedLoop"})
            for bad in ("", "1:l_updatePropsLoop\n", "garbage updatePropsLoop trimCheckedLoop", "1:updatePropsLoop\n1:trimCheckedLoop\n"):
                p.write_text(bad)
                with self.assertRaises(ValueError): runner.verify_repair_symbols(p)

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
                for name in ("closure/Lower.lean", "cli/M.olean", "std.a", "tc/include/lean/lean.h", "compiler"):
                    p = root / name; p.write_bytes(b"changed")
                    self.assertNotEqual(before, runner.execution_inputs(args, cfg))
                    p.write_bytes(b"fixture input")
                self.assertEqual(before, runner.execution_inputs(args, cfg))
                (root / "cli/M.olean").unlink()
                with self.assertRaisesRegex(ValueError, "empty input tree"): runner.execution_inputs(args, cfg)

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
        def wasm(high=1049600, exports=True, imported=False):
            data = b"\0asm\1\0\0\0"
            if imported: data += section(2, b"\1\1m\1g\3\x7f\0")
            data += section(6, b"\2" + b"\x7f\0\x41" + leb(1024, True) + b"\x0b\x7f\0\x41" + leb(high, True) + b"\x0b")
            if exports:
                payload = b"\2"
                for i, name in enumerate((b"__stack_low", b"__stack_high")):
                    payload += leb(len(name)) + name + b"\3" + leb(i)
                data += section(7, payload)
            return data
        with tempfile.TemporaryDirectory() as td:
            path = Path(td) / "fixture.wasm"; path.write_bytes(wasm())
            self.assertEqual(runner.verify_wasm_stack(path, 1048576)["verified_stack_size_bytes"], 1048576)
            for bad in (wasm(high=1049599), wasm(exports=False), wasm(imported=True), wasm()[:-1], b"invalid"):
                path.write_bytes(bad)
                with self.subTest(bad=bad[-20:]), self.assertRaises(ValueError): runner.verify_wasm_stack(path, 1048576)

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


if __name__ == "__main__":
    unittest.main()
