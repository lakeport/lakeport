#!/usr/bin/env python3
"""Unit and regression tests for tools/ci/check_plugin_capabilities.py."""

from __future__ import annotations

import io
import json
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

TOOLS_CI_DIR = Path(__file__).resolve().parent
REPO_ROOT = TOOLS_CI_DIR.parents[1]
if str(TOOLS_CI_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_CI_DIR))

import check_plugin_capabilities as checker  # noqa: E402


def write_synthetic_plugin(
    root: Path,
    pkg_name: str,
    plugin_id: str,
    web_source: str | None = None,
    extra_manifest_lines: str = "",
    write_web_file: bool = True,
) -> Path:
    plugin_dir = root / "packages" / pkg_name
    plugin_dir.mkdir(parents=True, exist_ok=True)
    manifest = (
        f'name = "{pkg_name}"\n'
        'version = "0.1.0"\n\n'
        "[lakeport.plugin]\n"
        f'id = "{plugin_id}"\n'
        'webModule = "native/web/adapter.mjs"\n'
        f"{extra_manifest_lines}"
    )
    (plugin_dir / "lakefile.toml").write_text(manifest, encoding="utf-8")
    if write_web_file:
        web_file = plugin_dir / "native" / "web" / "adapter.mjs"
        web_file.parent.mkdir(parents=True, exist_ok=True)
        default_src = (
            "export default {\n"
            f"  id: '{plugin_id}',\n"
            "  methods: {\n"
            "    'v1.capabilities'() { return JSON.stringify({ available: false }); },\n"
            "    run() { throw { code: 4, message: 'honest unavailable (no localStorage fallback)' }; }\n"
            "  }\n"
            "};\n"
        )
        web_file.write_text(web_source if web_source is not None else default_src, encoding="utf-8")
    return plugin_dir


class PluginCapabilitiesCheckerTests(unittest.TestCase):
    def test_real_repository_audit_passes_and_reports_exact_matrix(self) -> None:
        report = checker.run_audit(REPO_ROOT)
        self.assertEqual(report["schema"], "lakeport.plugin-capability-audit/1")
        self.assertEqual(report["errorCount"], 0, f"Unexpected audit errors: {report['errors']}")
        self.assertEqual(report["pluginCount"], 5)

        by_id = {p["pluginId"]: p for p in report["plugins"]}
        expected_ids = {
            "dev.lakeport.device-platform",
            "dev.lakeport.media-device",
            "dev.lakeport.on-device-ai",
            "dev.lakeport.storage",
            "dev.lakeport.transport",
        }
        self.assertEqual(set(by_id.keys()), expected_ids)

        # on-device-ai honestly reports linux & windows as not_declared
        ai = by_id["dev.lakeport.on-device-ai"]
        self.assertEqual(ai["platforms"]["web"]["status"], "declared")
        self.assertEqual(ai["platforms"]["ios"]["status"], "declared")
        self.assertEqual(ai["platforms"]["macos"]["status"], "declared")
        self.assertEqual(ai["platforms"]["android"]["status"], "declared")
        self.assertEqual(ai["platforms"]["linux"]["status"], "not_declared")
        self.assertEqual(ai["platforms"]["windows"]["status"], "not_declared")

        # Other 4 plugins declare all 6 platforms with probes & fail-closed refusals
        for pid in expected_ids - {"dev.lakeport.on-device-ai"}:
            self.assertEqual(by_id[pid]["declaredPlatformCount"], 6, pid)
            for plat in ("web", "ios", "macos", "android", "linux", "windows"):
                pinfo = by_id[pid]["platforms"][plat]
                self.assertEqual(pinfo["status"], "declared", f"{pid}/{plat}")
                self.assertTrue(pinfo["capabilityProbes"], f"{pid}/{plat} probes")
                self.assertTrue(pinfo["hasUnavailableRefusal"], f"{pid}/{plat} refusal")

        # Transport transfer-v2.mjs localStorage persistence caveat is surfaced as warning
        warning_codes = {w["code"] for w in report["warnings"]}
        self.assertIn("web-storage-persistence-caveat", warning_codes)

    def test_missing_declared_adapter_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            write_synthetic_plugin(root, "lakeport-plugin-demo", "dev.lakeport.demo", write_web_file=False)
            report = checker.run_audit(root)
            self.assertGreater(report["errorCount"], 0)
            self.assertIn("missing-declared-adapter", {e["code"] for e in report["errors"]})

    def test_manifest_path_traversal_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            write_synthetic_plugin(
                root,
                "lakeport-plugin-demo",
                "dev.lakeport.demo",
                extra_manifest_lines='linuxC = ["../escape.c"]\n',
            )
            report = checker.run_audit(root)
            self.assertIn("manifest-path-traversal", {e["code"] for e in report["errors"]})

    def test_forbidden_web_storage_fallback_in_storage_plugin_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            bad_src = (
                "export default {\n"
                "  methods: {\n"
                "    'sqlite.capabilities.v2'() { return '{}'; },\n"
                "    open() {\n"
                "      if (!globalThis.__sqlite) return globalThis.localStorage.getItem('db');\n"
                "      throw { code: 4, message: 'unavailable' };\n"
                "    }\n"
                "  }\n"
                "};\n"
            )
            write_synthetic_plugin(root, "lakeport-plugin-storage", "dev.lakeport.storage", web_source=bad_src)
            report = checker.run_audit(root)
            self.assertIn("forbidden-web-storage-fallback", {e["code"] for e in report["errors"]})

    def test_diagnostic_string_mentioning_localstorage_does_not_false_positive(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            write_synthetic_plugin(root, "lakeport-plugin-storage", "dev.lakeport.storage")
            report = checker.run_audit(root)
            self.assertEqual(report["errorCount"], 0, report["errors"])

    def test_forbidden_mock_and_silent_catch_patterns_fail_closed(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            bad_src = (
                "export default {\n"
                "  methods: {\n"
                "    'v1.capabilities'() { return '{}'; },\n"
                "    infer() {\n"
                "      try { return mockResponse(); } catch (e) { return true; }\n"
                "      throw { code: 4, message: 'unavailable' };\n"
                "    }\n"
                "  }\n"
                "};\n"
            )
            write_synthetic_plugin(root, "lakeport-plugin-ai", "dev.lakeport.on-device-ai", web_source=bad_src)
            report = checker.run_audit(root)
            codes = {e["code"] for e in report["errors"]}
            self.assertIn("forbidden-mock-response", codes)
            self.assertIn("forbidden-silent-catch-success", codes)

    def test_missing_capability_probe_and_refusal_fail_closed(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            weak_src = (
                "export default {\n"
                "  methods: {\n"
                "    doWork() { return 'ok'; }\n"
                "  }\n"
                "};\n"
            )
            write_synthetic_plugin(root, "lakeport-plugin-weak", "dev.lakeport.weak", web_source=weak_src)
            report = checker.run_audit(root)
            codes = {e["code"] for e in report["errors"]}
            self.assertIn("missing-capability-probe", codes)
            self.assertIn("missing-fail-closed-refusal", codes)

    def test_cli_json_and_strict_warnings_exit_codes(self) -> None:
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = checker.main(["--root", str(REPO_ROOT), "--json"])
        self.assertEqual(rc, 0)
        parsed = json.loads(buf.getvalue())
        self.assertEqual(parsed["pluginCount"], 5)

        buf2 = io.StringIO()
        with redirect_stdout(buf2):
            rc_strict = checker.main(["--root", str(REPO_ROOT), "--strict-warnings"])
        # Because transport/web/transfer-v2.mjs has a surfaced warning, --strict-warnings exits 1
        self.assertEqual(rc_strict, 1)


if __name__ == "__main__":
    unittest.main()
