#!/usr/bin/env python3
"""Lightweight admission tests; never compile or execute Lean/C/Wasm."""
import contextlib
import importlib.util
import io
import json
from pathlib import Path
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("tailrec_runner", Path(__file__).with_name("run-renderer-tailrec-stress.py"))
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)


class TailrecRunnerTests(unittest.TestCase):
    def test_sizes_cannot_omit_or_duplicate_workloads(self):
        self.assertEqual(runner.parse_csv_ints("1000, 5000,10000"), [1000, 5000, 10000])
        for bad in ("", " ", "1,", ",1", "0", "-1", "4294967296", "1,1"):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                runner.parse_csv_ints(bad)

    def test_zero_exit_without_exact_completion_is_rejected(self):
        for label in ("native:adversarial", "wasm:compare:10", "wasm:flat:10000",
                      "native:flat-baseindex:50000", "wasm:deep:5000", "wasm:branch:50"):
            marker = runner.expected_marker(label)
            self.assertTrue(runner.run_completed(label, {"ok": True, "stdout": marker + "\n"}))
            for result in ({"ok": True, "stdout": ""},
                           {"ok": True, "stdout": marker + "-wrong"},
                           {"ok": True, "stdout": marker + "\n" + marker},
                           {"ok": False, "stdout": marker}):
                with self.subTest(label=label, result=result):
                    self.assertFalse(runner.run_completed(label, result))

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
