#!/usr/bin/env python3
"""Cross-plugin fail-closed capability & native-adapter integrity checker.

Audits every `packages/lakeport-plugin-*/lakefile.toml` manifest and its native
adapter tree (`native/**`, excluding `vendor/`) to enforce:
  1. Manifest integrity: `[lakeport.plugin]` declares a non-empty `id` and every
     declared platform source file (`webModule`, `iosSwift`, `macosSwift`,
     `androidJava`, `linuxC`, `windowsCpp`, plus optional `nativeInputs`) exists
     inside the plugin directory.
  2. Explicit capability & fail-closed refusal hooks: every declared platform
     adapter set exposes at least one capability/availability query method and
     at least one explicit fail-closed `UNAVAILABLE` (code 4) rejection path.
  3. Zero silent mock/fallback regressions: scans non-comment executable code in
     production native adapters for fabricated mock/fake/stub responses, silent
     catch-and-return-success blocks, and forbidden `localStorage` /
     `sessionStorage` fallbacks in storage/device/AI plugins (while surfacing
     non-storage `localStorage` usage as a visible audit warning).

Usage:
  python3 tools/ci/check_plugin_capabilities.py
  python3 tools/ci/check_plugin_capabilities.py --json
  python3 tools/ci/check_plugin_capabilities.py --root /path/to/repo --strict-warnings
"""

from __future__ import annotations

import argparse
import json
import re
import sys
import tomllib
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

PLATFORMS: tuple[tuple[str, str, bool], ...] = (
    # (platform_name, lakefile_toml_key, is_list)
    ("web", "webModule", False),
    ("ios", "iosSwift", True),
    ("macos", "macosSwift", True),
    ("android", "androidJava", True),
    ("linux", "linuxC", True),
    ("windows", "windowsCpp", True),
)

SOURCE_EXTENSIONS = {".mjs", ".js", ".ts", ".swift", ".java", ".kt", ".c", ".h", ".cpp", ".hpp"}

# Plugins where localStorage/sessionStorage in production native adapters is strictly forbidden
# (e.g. would break SQLite durability, credential isolation, or on-device AI honesty).
STRICT_NO_WEB_STORAGE_PLUGINS = {
    "dev.lakeport.storage",
    "dev.lakeport.device-platform",
    "dev.lakeport.on-device-ai",
    "dev.lakeport.media-device",
}

# Capability / availability probe method markers across JS, Swift, Java, C, C++.
CAPABILITY_METHOD_PATTERNS: tuple[re.Pattern[str], ...] = (
    re.compile(r"""['"][a-z0-9_.-]*capabilities(?:\.v\d+|\.[a-z0-9_.-]+)?['"]""", re.I),
    re.compile(r"""['"]availability['"]"""),
    re.compile(r"""\b(?:async\s+)?availability\s*\("""),
    re.compile(r"""==\s*["']availability["']"""),
)

# Explicit fail-closed UNAVAILABLE (code 4) rejection markers across JS, Swift, Java, C, C++.
UNAVAILABLE_REFUSAL_PATTERNS: tuple[re.Pattern[str], ...] = (
    re.compile(r"\bLAKEPORT_PLUGIN_ERR_UNAVAILABLE\b"),
    re.compile(r"\bLakeportPluginErrorCode\.UNAVAILABLE\b"),
    re.compile(r"\bcode\s*:\s*\.unavailable\b"),
    re.compile(r"\bcode\s*[:=]\s*4\b"),
    re.compile(r"\b(?:err|error|fail|pluginError|reject|Rejection)\s*\(\s*4\b"),
    re.compile(r"\b(?:settle|retireStream)\s*\([^)]*,\s*4\b"),
    re.compile(r"""["']unavailable["']""", re.I),
)

# Forbidden silent mock/fake/stub patterns in executable (non-comment) code.
FORBIDDEN_MOCK_PATTERNS: tuple[tuple[str, re.Pattern[str]], ...] = (
    (
        "forbidden-mock-response",
        re.compile(
            r"\b(?:mockResponse|fakeResponse|stubResponse|fakeCompletion|mockCompletion|"
            r"simulateSuccess|FAKE_SUCCESS|MOCK_RESULT|STUB_SUCCESS)\b"
        ),
    ),
    (
        "forbidden-silent-catch-success",
        re.compile(
            r"\bcatch\s*(?:\([^)]*\))?\s*\{\s*return\s+(?:true|'1'|\"1\"|\{\s*(?:ok|available|success)\s*:\s*true)"
        ),
    ),
)

WEB_STORAGE_RE = re.compile(r"\b(?:localStorage|sessionStorage)\b")


@dataclass
class Diagnostic:
    severity: str  # "error" | "warning"
    code: str
    plugin_id: str
    platform: str
    file: str
    line: int | None
    message: str

    def to_dict(self) -> dict[str, Any]:
        return {
            "severity": self.severity,
            "code": self.code,
            "pluginId": self.plugin_id,
            "platform": self.platform,
            "file": self.file,
            "line": self.line,
            "message": self.message,
        }


@dataclass
class PlatformAudit:
    platform: str
    status: str  # "declared" | "not_declared"
    declared_files: list[str] = field(default_factory=list)
    scanned_files: list[str] = field(default_factory=list)
    capability_probes: list[str] = field(default_factory=list)
    has_unavailable_refusal: bool = False

    def to_dict(self) -> dict[str, Any]:
        return {
            "platform": self.platform,
            "status": self.status,
            "declaredFiles": self.declared_files,
            "scannedFiles": self.scanned_files,
            "capabilityProbes": self.capability_probes,
            "hasUnavailableRefusal": self.has_unavailable_refusal,
        }


def strip_comments_preserve_lines(text: str) -> str:
    """Strip C/JS/Swift/Java `//` and `/* ... */` comments while preserving line numbers.

    String literals (`"..."`, `'...'`, `` `...` ``) are preserved so method names
    and URLs like `"https://..."` are never truncated at `//`.
    """
    out: list[str] = []
    i = 0
    n = len(text)
    in_str: str | None = None
    while i < n:
        ch = text[i]
        if in_str is not None:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(text[i + 1])
                i += 2
                continue
            if ch == in_str:
                in_str = None
            i += 1
            continue

        if ch in ('"', "'", "`"):
            in_str = ch
            out.append(ch)
            i += 1
            continue

        if ch == "/" and i + 1 < n and text[i + 1] == "/":
            while i < n and text[i] != "\n":
                i += 1
            continue

        if ch == "/" and i + 1 < n and text[i + 1] == "*":
            i += 2
            while i + 1 < n and not (text[i] == "*" and text[i + 1] == "/"):
                if text[i] == "\n":
                    out.append("\n")
                i += 1
            i = min(n, i + 2)
            continue

        out.append(ch)
        i += 1
    return "".join(out)


def strip_comments_and_strings_preserve_lines(text: str) -> str:
    """Strip comments and string literals while preserving line numbers.

    Used for forbidden-API scans (e.g. `localStorage`, `mockResponse`) so error
    messages documenting "no localStorage fallback" never trigger false positives,
    while executable identifier accesses (`globalThis.localStorage`,
    `localStorage.setItem(...)`, `mockResponse(...)`) are always caught.
    """
    out: list[str] = []
    i = 0
    n = len(text)
    in_str: str | None = None
    while i < n:
        ch = text[i]
        if in_str is not None:
            if ch == "\\" and i + 1 < n:
                if text[i + 1] == "\n":
                    out.append("\n")
                i += 2
                continue
            if ch == "\n":
                out.append("\n")
            if ch == in_str:
                in_str = None
                out.append(" ")
            i += 1
            continue

        if ch in ('"', "'", "`"):
            in_str = ch
            out.append(" ")
            i += 1
            continue

        if ch == "/" and i + 1 < n and text[i + 1] == "/":
            while i < n and text[i] != "\n":
                i += 1
            continue

        if ch == "/" and i + 1 < n and text[i + 1] == "*":
            i += 2
            while i + 1 < n and not (text[i] == "*" and text[i + 1] == "/"):
                if text[i] == "\n":
                    out.append("\n")
                i += 1
            i = min(n, i + 2)
            continue

        out.append(ch)
        i += 1
    return "".join(out)


def rel_posix(path: Path, root: Path) -> str:
    try:
        return path.resolve().relative_to(root.resolve()).as_posix()
    except ValueError:
        return path.as_posix()


def is_within(path: Path, parent: Path) -> bool:
    try:
        path.resolve().relative_to(parent.resolve())
        return True
    except ValueError:
        return False


def collect_platform_scan_files(plugin_dir: Path, declared_paths: list[Path]) -> list[Path]:
    """Include declared files plus sibling non-vendored helper files in the same native platform dir."""
    files: set[Path] = set()
    dirs: set[Path] = set()
    for p in declared_paths:
        if p.is_file():
            files.add(p.resolve())
            dirs.add(p.parent.resolve())

    for d in sorted(dirs):
        for candidate in sorted(d.rglob("*")):
            if not candidate.is_file():
                continue
            rel_parts = candidate.relative_to(d).parts
            if any(part == "vendor" for part in rel_parts):
                continue
            if candidate.suffix.lower() in SOURCE_EXTENSIONS:
                files.add(candidate.resolve())

    return sorted(files)


def extract_capability_probes(code: str) -> list[str]:
    probes: set[str] = set()
    for pat in CAPABILITY_METHOD_PATTERNS:
        for match in pat.finditer(code):
            token = match.group(0).strip()
            # Normalize quotes/syntax for compact reporting.
            cleaned = re.sub(r"""^['"]|['"]$""", "", token)
            cleaned = re.sub(r"""^(?:async\s+|==\s*['"]?)""", "", cleaned)
            cleaned = re.sub(r"""\($|['"]$""", "", cleaned)
            if cleaned:
                probes.add(cleaned)
    return sorted(probes)


def audit_plugin(plugin_dir: Path, root: Path) -> tuple[dict[str, Any], list[Diagnostic]]:
    diagnostics: list[Diagnostic] = []
    manifest_path = plugin_dir / "lakefile.toml"
    manifest_rel = rel_posix(manifest_path, root)

    try:
        with manifest_path.open("rb") as fh:
            manifest = tomllib.load(fh)
    except Exception as exc:  # noqa: BLE001
        diagnostics.append(
            Diagnostic(
                severity="error",
                code="manifest-parse-error",
                plugin_id=plugin_dir.name,
                platform="manifest",
                file=manifest_rel,
                line=None,
                message=f"Failed to parse {manifest_rel}: {exc}",
            )
        )
        return {
            "packageName": plugin_dir.name,
            "pluginId": plugin_dir.name,
            "manifest": manifest_rel,
            "platforms": {},
        }, diagnostics

    lakeport_cfg = manifest.get("lakeport", {})
    plugin_cfg = lakeport_cfg.get("plugin") if isinstance(lakeport_cfg, dict) else None
    if not isinstance(plugin_cfg, dict) or not isinstance(plugin_cfg.get("id"), str) or not plugin_cfg["id"].strip():
        diagnostics.append(
            Diagnostic(
                severity="error",
                code="manifest-missing-plugin-id",
                plugin_id=plugin_dir.name,
                platform="manifest",
                file=manifest_rel,
                line=None,
                message="Missing [lakeport.plugin].id string in lakefile.toml",
            )
        )
        plugin_id = plugin_dir.name
        plugin_cfg = plugin_cfg if isinstance(plugin_cfg, dict) else {}
    else:
        plugin_id = plugin_cfg["id"].strip()

    # Optional nativeInputs check.
    native_inputs = plugin_cfg.get("nativeInputs")
    native_inputs_rel: str | None = None
    if native_inputs is not None:
        if not isinstance(native_inputs, str) or not native_inputs.strip():
            diagnostics.append(
                Diagnostic(
                    severity="error",
                    code="manifest-invalid-native-inputs",
                    plugin_id=plugin_id,
                    platform="manifest",
                    file=manifest_rel,
                    line=None,
                    message="nativeInputs must be a non-empty relative path string",
                )
            )
        else:
            inputs_path = plugin_dir / native_inputs
            native_inputs_rel = rel_posix(inputs_path, root)
            if not is_within(inputs_path, plugin_dir) or not inputs_path.is_file():
                diagnostics.append(
                    Diagnostic(
                        severity="error",
                        code="manifest-missing-native-inputs",
                        plugin_id=plugin_id,
                        platform="manifest",
                        file=native_inputs_rel,
                        line=None,
                        message=f"Declared nativeInputs file does not exist inside plugin: {native_inputs}",
                    )
                )

    platforms_report: dict[str, Any] = {}
    scanned_code_files: set[Path] = set()
    declared_platform_count = 0

    for platform, key, is_list in PLATFORMS:
        raw_val = plugin_cfg.get(key)
        if raw_val is None:
            platforms_report[platform] = PlatformAudit(platform=platform, status="not_declared").to_dict()
            continue

        if is_list:
            if not isinstance(raw_val, list) or not raw_val or not all(isinstance(x, str) and x.strip() for x in raw_val):
                diagnostics.append(
                    Diagnostic(
                        severity="error",
                        code="manifest-invalid-platform-entry",
                        plugin_id=plugin_id,
                        platform=platform,
                        file=manifest_rel,
                        line=None,
                        message=f"[lakeport.plugin].{key} must be a non-empty list of path strings",
                    )
                )
                platforms_report[platform] = PlatformAudit(platform=platform, status="not_declared").to_dict()
                continue
            rel_entries = [x.strip() for x in raw_val]
        else:
            if not isinstance(raw_val, str) or not raw_val.strip():
                diagnostics.append(
                    Diagnostic(
                        severity="error",
                        code="manifest-invalid-platform-entry",
                        plugin_id=plugin_id,
                        platform=platform,
                        file=manifest_rel,
                        line=None,
                        message=f"[lakeport.plugin].{key} must be a non-empty path string",
                    )
                )
                platforms_report[platform] = PlatformAudit(platform=platform, status="not_declared").to_dict()
                continue
            rel_entries = [raw_val.strip()]

        declared_platform_count += 1
        declared_paths: list[Path] = []
        missing_any = False
        for rel_entry in rel_entries:
            target = plugin_dir / rel_entry
            if not is_within(target, plugin_dir):
                missing_any = True
                diagnostics.append(
                    Diagnostic(
                        severity="error",
                        code="manifest-path-traversal",
                        plugin_id=plugin_id,
                        platform=platform,
                        file=manifest_rel,
                        line=None,
                        message=f"Declared {key} path escapes plugin root: {rel_entry}",
                    )
                )
                continue
            if not target.is_file():
                missing_any = True
                diagnostics.append(
                    Diagnostic(
                        severity="error",
                        code="missing-declared-adapter",
                        plugin_id=plugin_id,
                        platform=platform,
                        file=rel_posix(target, root),
                        line=None,
                        message=f"Declared {key} adapter file is missing: {rel_entry}",
                    )
                )
                continue
            declared_paths.append(target)

        scan_files = collect_platform_scan_files(plugin_dir, declared_paths)
        probes: set[str] = set()
        has_refusal = False

        for src_path in scan_files:
            scanned_code_files.add(src_path)
            raw_text = src_path.read_text(encoding="utf-8", errors="replace")
            code_text = strip_comments_preserve_lines(raw_text)
            probes.update(extract_capability_probes(code_text))
            if any(p.search(code_text) for p in UNAVAILABLE_REFUSAL_PATTERNS):
                has_refusal = True

            src_rel = rel_posix(src_path, root)
            code_lines = code_text.splitlines()
            ident_lines = strip_comments_and_strings_preserve_lines(raw_text).splitlines()
            for lineno, (code_line, ident_line) in enumerate(zip(code_lines, ident_lines), start=1):
                for err_code, pat in FORBIDDEN_MOCK_PATTERNS:
                    target_line = code_line if err_code == "forbidden-silent-catch-success" else ident_line
                    if pat.search(target_line):
                        diagnostics.append(
                            Diagnostic(
                                severity="error",
                                code=err_code,
                                plugin_id=plugin_id,
                                platform=platform,
                                file=src_rel,
                                line=lineno,
                                message=f"Forbidden silent mock/fallback pattern ({err_code}) detected in production adapter",
                            )
                        )
                if WEB_STORAGE_RE.search(ident_line):
                    if plugin_id in STRICT_NO_WEB_STORAGE_PLUGINS:
                        diagnostics.append(
                            Diagnostic(
                                severity="error",
                                code="forbidden-web-storage-fallback",
                                plugin_id=plugin_id,
                                platform=platform,
                                file=src_rel,
                                line=lineno,
                                message=(
                                    f"Forbidden localStorage/sessionStorage usage in {plugin_id} production adapter; "
                                    "must fail closed instead of silently falling back to Web Storage"
                                ),
                            )
                        )
                    else:
                        diagnostics.append(
                            Diagnostic(
                                severity="warning",
                                code="web-storage-persistence-caveat",
                                plugin_id=plugin_id,
                                platform=platform,
                                file=src_rel,
                                line=lineno,
                                message=(
                                    f"Web Storage (localStorage/sessionStorage) referenced in {plugin_id}; "
                                    "verify non-persistence fail-closed disclosure when Web Storage is absent"
                                ),
                            )
                        )

        if not missing_any and scan_files:
            if not probes:
                diagnostics.append(
                    Diagnostic(
                        severity="error",
                        code="missing-capability-probe",
                        plugin_id=plugin_id,
                        platform=platform,
                        file=rel_posix(declared_paths[0], root),
                        line=None,
                        message=(
                            f"No explicit capability/availability probe method detected for {plugin_id} on {platform}"
                        ),
                    )
                )
            if not has_refusal:
                diagnostics.append(
                    Diagnostic(
                        severity="error",
                        code="missing-fail-closed-refusal",
                        plugin_id=plugin_id,
                        platform=platform,
                        file=rel_posix(declared_paths[0], root),
                        line=None,
                        message=(
                            f"No explicit fail-closed UNAVAILABLE (code 4) refusal hook detected for {plugin_id} on {platform}"
                        ),
                    )
                )

        platforms_report[platform] = PlatformAudit(
            platform=platform,
            status="declared",
            declared_files=[rel_posix(p, root) for p in declared_paths],
            scanned_files=[rel_posix(p, root) for p in scan_files],
            capability_probes=sorted(probes),
            has_unavailable_refusal=has_refusal,
        ).to_dict()

    if declared_platform_count == 0:
        diagnostics.append(
            Diagnostic(
                severity="error",
                code="no-platforms-declared",
                plugin_id=plugin_id,
                platform="manifest",
                file=manifest_rel,
                line=None,
                message="Plugin manifest declares zero platform adapters",
            )
        )

    plugin_report = {
        "packageName": manifest.get("name", plugin_dir.name),
        "pluginId": plugin_id,
        "manifest": manifest_rel,
        "nativeInputs": native_inputs_rel,
        "declaredPlatformCount": declared_platform_count,
        "platforms": platforms_report,
    }
    return plugin_report, diagnostics


def run_audit(root: Path) -> dict[str, Any]:
    packages_dir = root / "packages"
    plugin_dirs = sorted(
        p for p in packages_dir.glob("lakeport-plugin-*") if p.is_dir() and (p / "lakefile.toml").is_file()
    )

    plugins: list[dict[str, Any]] = []
    all_diagnostics: list[Diagnostic] = []

    if not plugin_dirs:
        all_diagnostics.append(
            Diagnostic(
                severity="error",
                code="no-plugins-found",
                plugin_id="*",
                platform="manifest",
                file=rel_posix(packages_dir, root),
                line=None,
                message="No packages/lakeport-plugin-*/lakefile.toml plugin manifests found",
            )
        )

    for plugin_dir in plugin_dirs:
        report, diags = audit_plugin(plugin_dir, root)
        plugins.append(report)
        all_diagnostics.extend(diags)

    errors = [d for d in all_diagnostics if d.severity == "error"]
    warnings = [d for d in all_diagnostics if d.severity == "warning"]

    return {
        "schema": "lakeport.plugin-capability-audit/1",
        "root": root.resolve().as_posix(),
        "pluginCount": len(plugins),
        "plugins": plugins,
        "errorCount": len(errors),
        "warningCount": len(warnings),
        "errors": [d.to_dict() for d in errors],
        "warnings": [d.to_dict() for d in warnings],
    }


def format_human_report(report: dict[str, Any]) -> str:
    lines: list[str] = []
    lines.append(
        f"Lakeport cross-plugin capability audit ({report['pluginCount']} plugins, "
        f"{report['errorCount']} errors, {report['warningCount']} warnings)"
    )
    lines.append("")
    header = f"{'Plugin ID':<34} {'web':<7} {'ios':<7} {'macos':<7} {'android':<8} {'linux':<7} {'windows':<7}"
    lines.append(header)
    lines.append("-" * len(header))
    for plugin in report["plugins"]:
        cells = []
        for plat, _, _ in PLATFORMS:
            info = plugin["platforms"].get(plat, {})
            if info.get("status") != "declared":
                cells.append("GAP")
            elif info.get("capabilityProbes") and info.get("hasUnavailableRefusal"):
                cells.append("OK")
            else:
                cells.append("FAIL")
        lines.append(
            f"{plugin['pluginId']:<34} {cells[0]:<7} {cells[1]:<7} {cells[2]:<7} "
            f"{cells[3]:<8} {cells[4]:<7} {cells[5]:<7}"
        )

    if report["warnings"]:
        lines.append("")
        lines.append("Audit warnings:")
        for w in report["warnings"]:
            loc = f"{w['file']}:{w['line']}" if w["line"] else w["file"]
            lines.append(f"  [WARN] {w['code']} ({w['pluginId']}/{w['platform']}) {loc}: {w['message']}")

    if report["errors"]:
        lines.append("")
        lines.append("Audit errors:")
        for e in report["errors"]:
            loc = f"{e['file']}:{e['line']}" if e["line"] else e["file"]
            lines.append(f"  [ERR]  {e['code']} ({e['pluginId']}/{e['platform']}) {loc}: {e['message']}")

    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Audit Lakeport plugin manifests and native adapters for fail-closed capability invariants."
    )
    parser.add_argument(
        "--root",
        type=Path,
        default=Path(__file__).resolve().parents[2],
        help="Repository root containing packages/lakeport-plugin-* (default: auto-detected repo root)",
    )
    parser.add_argument("--json", action="store_true", help="Emit JSON audit report to stdout")
    parser.add_argument(
        "--strict-warnings",
        action="store_true",
        help="Exit non-zero if any audit warnings are present in addition to errors",
    )
    args = parser.parse_args(argv)

    report = run_audit(args.root)
    if args.json:
        print(json.dumps(report, indent=2))
    else:
        print(format_human_report(report))

    if report["errorCount"] > 0:
        return 1
    if args.strict_warnings and report["warningCount"] > 0:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
