#!/usr/bin/env python3
"""Pre-check static inventory, classification, M7 trust/metaprogram scan, and source hash manifest
for all Lean packages in Lakeport.

Classification is strictly determined BEFORE running any compiler or proof checker.
Failing current proofs must NEVER be reclassified as archived or negative fixtures.
"""
from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import os
import pathlib
import re
import subprocess
import sys
from typing import Any

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
DEFAULT_TC = pathlib.Path(
    os.environ.get(
        "LAKEPORT_LEAN_TOOLCHAIN",
        "/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux",
    )
)

# Explicit pre-check rules for deliberate negative/canary fixtures (NEVER widened to hide real failures).
DELIBERATE_NEGATIVE_PREFIXES = (
    "packages/lakeport-context/prefreeze/",
    "packages/lakeport-context/tests/import-fixtures/",
)
DELIBERATE_NEGATIVE_PATTERNS = (
    re.compile(r"^packages/lakeport-app/tests/ConsumerNegative.*\.lean$"),
    re.compile(r"^packages/lakeport-app/tests/RuntimeNegatives.*\.lean$"),
    re.compile(r"^packages/lakeport-web/tests/.*Negative.*\.lean$"),
)

# Example-bound library modules that explicitly import examples/web-host/Consumers.lean
EXAMPLE_BOUND_MODULES = {
    "LakeportWeb.Entry",
    "LakeportWeb.Oracle",
}

# Packages included in Doc 263's historical 28-package theorem scan (packages with >=1 theorem at 850eee95)
DOC263_EXCLUDED_PACKAGES = {"lakeport-cli", "lakeport-shadcn"}


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def strip_lean_comments_and_strings(source: str) -> tuple[str, str]:
    """Return (code_without_comments_or_strings, header_code_without_comments).
    Handles `--` line comments, nested `/- ... -/` block comments, `"..."` strings,
    and `'...'` char literals (including `'\"'` and `'\\'`)."""
    n = len(source)
    i = 0
    out: list[str] = []
    no_comments: list[str] = []
    while i < n:
        c = source[i]
        if c == "-" and i + 1 < n and source[i + 1] == "-":
            j = source.find("\n", i + 2)
            if j == -1:
                i = n
            else:
                out.append("\n")
                no_comments.append("\n")
                i = j + 1
        elif c == "/" and i + 1 < n and source[i + 1] == "-":
            depth = 1
            i += 2
            while i < n and depth > 0:
                if source[i : i + 2] == "/-":
                    depth += 1
                    i += 2
                elif source[i : i + 2] == "-/":
                    depth -= 1
                    i += 2
                else:
                    if source[i] == "\n":
                        out.append("\n")
                        no_comments.append("\n")
                    i += 1
        elif c == '"':
            start = i
            i += 1
            while i < n:
                if source[i] == "\\":
                    i += 2
                elif source[i] == '"':
                    i += 1
                    break
                else:
                    if source[i] == "\n":
                        out.append("\n")
                    i += 1
            out.append('""')
            no_comments.append(source[start:i])
        elif c == "'" and i + 2 < n and source[i + 1] == "\\" and i + 3 < n and source[i + 3] == "'":
            out.append("''")
            no_comments.append(source[i : i + 4])
            i += 4
        elif c == "'" and i + 2 < n and source[i + 1] != "'" and source[i + 2] == "'":
            out.append("''")
            no_comments.append(source[i : i + 3])
            i += 3
        else:
            out.append(c)
            no_comments.append(c)
            i += 1
    return "".join(out), "".join(no_comments)


def parse_header_imports_and_module(code_no_comments: str) -> tuple[bool, list[str]]:
    """Approximate zero-compiler line scanner for static pre-check inventory statistics.

    This fallback intentionally avoids launching Lean during `inventory.py`.
    Before computing any build key or compiling any library module, `audit.py`
    unconditionally replaces these fields via the compiled Lean 4.35.0
    `inspect_module --headers` (`Lean.Parser.parseHeader`) reporter and verifies
    compiled `ModuleData.isModule` / `ModuleData.imports` before issuing receipts.
    """
    is_split = False
    imports: list[str] = []
    for raw_line in code_no_comments.splitlines():
        line = raw_line.strip()
        if not line:
            continue
        if line == "module":
            is_split = True
            continue
        if line == "prelude":
            continue
        m = re.match(r"^(?:(?:public|private|meta)\s+)*import\s+(.+)$", line)
        if m:
            for tok in m.group(1).split():
                if tok == "all":
                    continue
                if re.match(r"^[A-Za-z_][A-Za-z0-9_.'«»]*$", tok):
                    imports.append(tok)
            continue
        # Stop scanning imports once body declarations begin
        break
    return is_split, imports


THEOREM_RE = re.compile(
    r"(?m)^\s*(?:(?:@\[[^\]]*\]|private|protected|noncomputable|local|scoped|public)\s+)*theorem\s+([A-Za-z_«][A-Za-z0-9_.'»]*)"
)
PRIVATE_THEOREM_RE = re.compile(
    r"(?m)^\s*(?:(?:@\[[^\]]*\]|noncomputable|local|scoped)\s+)*private\s+(?:(?:@\[[^\]]*\]|noncomputable|local|scoped)\s+)*theorem\s+([A-Za-z_«][A-Za-z0-9_.'»]*)"
)


def scan_m7_flags(code_clean: str, imports: list[str]) -> dict[str, int]:
    """Scan comment/string-free Lean source for M7 trust, initializer, FFI, and metaprogram markers."""
    flags: dict[str, int] = {}
    lean_imports = [imp for imp in imports if imp == "Lean" or imp.startswith("Lean.")]
    if lean_imports:
        flags["import_lean"] = len(lean_imports)
    patterns = {
        "sorry": r"\bsorry\b",
        "axiom_decl": r"(?m)^\s*(?:(?:private|protected|public)\s+)*axiom\s+",
        "native_decide": r"\bnative_decide\b",
        "implemented_by": r"\bimplemented_by\b",
        "extern": r"\bextern\b",
        "unsafe": r"\bunsafe\b",
        "partial": r"\bpartial\b",
        "initialize": r"(?m)^\s*(?:builtin_)?initialize\b",
        "attr_init": r"@\[[^\]]*\binit\b",
        "macro_or_elab": r"(?m)^\s*(?:(?:local|scoped|private|protected|public)\s+)*(?:macro|macro_rules|elab|elab_rules|syntax|declare_syntax_cat)\b",
    }
    for key, pat in patterns.items():
        cnt = len(re.findall(pat, code_clean))
        if cnt:
            flags[key] = cnt
    return flags


def inspect_toolchain(tc_dir: pathlib.Path) -> dict[str, Any]:
    def run_text(cmd: list[str]) -> tuple[int, str, str]:
        p = subprocess.run(cmd, capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=15)
        return p.returncode, p.stdout.strip(), p.stderr.strip()

    pinned_files = [
        "bin/lean",
        "bin/lake",
        "bin/leanexport",
        "bin/leanchecker",
        "bin/leanchecker-paranoid",
        "bin/lean4lean",
        "bin/nanoda_bin",
        "bin/con-leche",
        "bin/con-ron",
        "lib/lean/libleanshared.so",
        "lib/lean/libleanshared_1.so",
        "lib/lean/libleanshared_2.so",
        "lib/lean/libInit_shared.so",
    ]
    binaries: dict[str, Any] = {}
    for rel in pinned_files:
        p = tc_dir / rel
        if p.exists():
            binaries[rel] = {
                "path": str(p),
                "sha256": sha256_file(p),
                "bytes": p.stat().st_size,
            }
        else:
            binaries[rel] = {"path": str(p), "missing": True}

    _, lean_ver, _ = run_text([str(tc_dir / "bin/lean"), "--version"])
    _, lake_ver, _ = run_text([str(tc_dir / "bin/lake"), "--version"])
    bwrap_path = pathlib.Path("/usr/bin/bwrap")
    bwrap_info: dict[str, Any] = {"path": str(bwrap_path), "exists": bwrap_path.exists()}
    if bwrap_path.exists():
        bwrap_info["sha256"] = sha256_file(bwrap_path)
        bwrap_info["mode_octal"] = oct(bwrap_path.stat().st_mode & 0o7777)
        _, bv, _ = run_text([str(bwrap_path), "--version"])
        bwrap_info["version"] = bv
        rc, out, err = run_text(
            [str(bwrap_path), "--unshare-user", "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc", "--", "/bin/true"]
        )
        bwrap_info["probe_unshare_user_rc"] = rc
        bwrap_info["probe_unshare_user_stderr"] = err
        rc2, out2, err2 = run_text(
            [str(bwrap_path), "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc", "--unshare-net", "--", "/bin/true"]
        )
        bwrap_info["probe_unshare_net_rc"] = rc2
        bwrap_info["probe_unshare_net_stderr"] = err2
        bwrap_info["sandbox_usable"] = (rc == 0 and rc2 == 0)
        sysctl_p = pathlib.Path("/proc/sys/kernel/apparmor_restrict_unprivileged_userns")
        if sysctl_p.exists():
            bwrap_info["apparmor_restrict_unprivileged_userns"] = sysctl_p.read_text().strip()
    return {
        "toolchain_dir": str(tc_dir),
        "lean_version": lean_ver,
        "lake_version": lake_ver,
        "binaries": binaries,
        "bwrap": bwrap_info,
    }


def classify_file(
    pkg_name: str,
    pkg_dir: pathlib.Path,
    file_path: pathlib.Path,
    rel_repo: str,
    rel_pkg: pathlib.Path,
) -> tuple[str, str | None, str | None]:
    """Return (category, module_name_or_none, src_root_rel_or_none) strictly BEFORE checking."""
    rel_pkg_str = str(rel_pkg)

    # 1. Build configs
    if rel_pkg_str == "lakefile.lean":
        return "build_config", None, None

    # 2. Pre-declared deliberate negative/canary fixtures
    for pref in DELIBERATE_NEGATIVE_PREFIXES:
        if rel_repo.startswith(pref):
            return "deliberate_negative_or_canary_fixture", None, None
    for pat in DELIBERATE_NEGATIVE_PATTERNS:
        if pat.match(rel_repo):
            return "deliberate_negative_or_canary_fixture", None, None

    # 3. Current test/audit/harness files
    top = rel_pkg.parts[0]
    if top in ("tests", "test", "scripts", "tooling", "tests-instance", "supervisor"):
        return "current_test_harness", None, None
    if pkg_name == "lakeport-desktop" and rel_pkg_str.startswith("linux/tests/"):
        return "current_test_harness", None, None
    if rel_pkg_str in ("Audit.lean", "IRAudit.lean", "Interfaces.lean"):
        return "current_test_harness", None, None

    # 4. Library modules
    if top == "src" and len(rel_pkg.parts) >= 2:
        inner = pathlib.Path(*rel_pkg.parts[1:])
        mod = ".".join(inner.with_suffix("").parts)
        src_root_rel = f"packages/{pkg_name}/src"
        if mod in EXAMPLE_BOUND_MODULES:
            return "example_bound_library", mod, src_root_rel
        return "public_proof_library", mod, src_root_rel

    if top.startswith("Lakeport"):
        mod = ".".join(rel_pkg.with_suffix("").parts)
        src_root_rel = f"packages/{pkg_name}"
        if mod in EXAMPLE_BOUND_MODULES:
            return "example_bound_library", mod, src_root_rel
        return "public_proof_library", mod, src_root_rel

    return "current_test_harness", None, None


def describe_default_lake_gap(pkg_name: str, pkg_dir: pathlib.Path, lib_mod_count: int) -> str:
    if pkg_name == "lakeport-cli":
        return "No lakefile; built by packages/lakeport-cli/build.sh (LeanScheduler is a standalone pure module)."
    if pkg_name == "lakeport-desktop":
        return "No lakefile; contains test/vector Lean files only."
    if pkg_name == "lakeport-host":
        return f"Default lake target `LakeportHost` imports only Reference + Protocol (2/{lib_mod_count} library modules), omitting all Renderer/CompleteDiff/FastPlacement/FastPlacementProof modules."
    if pkg_name == "lakeport-session":
        return f"Default lake target `LakeportSession` imports only Ids/Broker/Proofs (4/{lib_mod_count} library modules), omitting all 369 Supervisor/* modules."
    if pkg_name == "lakeport-web":
        return f"Default lake target `LakeportWeb` has root `LakeportWeb.Entry2.Root` only, omitting non-Entry2 Session/Wire/Guarantees/Entry/Oracle modules."
    if (pkg_dir / "lakefile.toml").exists() and not (pkg_dir / "lake-manifest.json").exists():
        return "Has lakefile.toml without lake-manifest.json; `lake check` refuses to start without lake-manifest.json."
    if (pkg_dir / "lakefile.lean").exists() and not (pkg_dir / "lake-manifest.json").exists():
        return "Has lakefile.lean without lake-manifest.json; `lake check` refuses to start without lake-manifest.json."
    if not (pkg_dir / "lakefile.lean").exists() and not (pkg_dir / "lakefile.toml").exists():
        return "No lakefile present."
    return "Has lakefile + lake-manifest.json; verify root coverage vs all package library modules explicitly."


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repo-root", default=str(REPO_ROOT))
    ap.add_argument("--toolchain", default=str(DEFAULT_TC))
    ap.add_argument("--out-dir", default=str(REPO_ROOT / "tools/proof-audit/evidence"))
    args = ap.parse_args()

    repo = pathlib.Path(args.repo_root).resolve()
    tc = pathlib.Path(args.toolchain).resolve()
    out_dir = pathlib.Path(args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    git_head = subprocess.check_output(["git", "-C", str(repo), "rev-parse", "HEAD"], text=True).strip()
    git_status = subprocess.check_output(["git", "-C", str(repo), "status", "--porcelain"], text=True).strip()

    tc_info = inspect_toolchain(tc)

    # First pass: collect all files and module map across all packages
    pkg_records: dict[str, dict[str, Any]] = {}
    module_map: dict[str, dict[str, Any]] = {}
    manifest_entries: dict[str, dict[str, Any]] = {}

    for pkg_dir in sorted((repo / "packages").iterdir()):
        if not pkg_dir.is_dir():
            continue
        lean_files = sorted(
            f for f in pkg_dir.rglob("*.lean") if ".lake" not in f.parts and ".lakeport" not in f.parts
        )
        if not lean_files:
            continue

        pkg_name = pkg_dir.name
        lake_meta: dict[str, str] = {}
        for lf in ("lakefile.toml", "lakefile.lean", "lean-toolchain", "lake-manifest.json"):
            lp = pkg_dir / lf
            if lp.exists():
                h = sha256_file(lp)
                lake_meta[lf] = h
                rel_lp = str(lp.relative_to(repo))
                manifest_entries[rel_lp] = {
                    "sha256": h,
                    "bytes": lp.stat().st_size,
                    "package": pkg_name,
                    "category": "package_config",
                    "module": None,
                }

        files_info: list[dict[str, Any]] = []
        for f in lean_files:
            rel_repo = str(f.relative_to(repo))
            rel_pkg = f.relative_to(pkg_dir)
            raw = f.read_text(encoding="utf-8", errors="replace")
            code_clean, code_no_comments = strip_lean_comments_and_strings(raw)
            is_split, imports = parse_header_imports_and_module(code_no_comments)
            all_thms = THEOREM_RE.findall(code_clean)
            priv_thms = PRIVATE_THEOREM_RE.findall(code_clean)
            m7 = scan_m7_flags(code_clean, imports)
            cat, mod_name, src_root_rel = classify_file(pkg_name, pkg_dir, f, rel_repo, rel_pkg)
            digest = sha256_file(f)
            fsize = f.stat().st_size
            rec = {
                "path": rel_repo,
                "module": mod_name,
                "src_root": src_root_rel,
                "category": cat,
                "sha256": digest,
                "bytes": fsize,
                "lines": raw.count("\n") + (0 if raw.endswith("\n") or not raw else 1),
                "is_split_module": is_split,
                "imports": imports,
                "theorems_total": len(all_thms),
                "theorems_private": len(priv_thms),
                "theorems_public": len(all_thms) - len(priv_thms),
                "theorem_names": all_thms,
                "m7_flags": m7,
            }
            files_info.append(rec)
            manifest_entries[rel_repo] = {
                "sha256": digest,
                "bytes": fsize,
                "package": pkg_name,
                "category": cat,
                "module": mod_name,
            }
            if mod_name is not None:
                module_map[mod_name] = {"package": pkg_name, "record": rec}

        pkg_records[pkg_name] = {
            "package": pkg_name,
            "in_doc263_historical_28": pkg_name not in DOC263_EXCLUDED_PACKAGES,
            "lakefiles": lake_meta,
            "files": files_info,
        }

    # Compute exact current runtime closure from LakeportWeb.Entry2.Root + LakeportStyle
    runtime_roots = ["LakeportWeb.Entry2.Root", "LakeportStyle"]
    runtime_order: list[str] = []
    visited: set[str] = set()
    runtime_lean_imports: list[str] = []

    def visit_runtime(m: str) -> None:
        if m in visited:
            return
        if m == "Lean" or m.startswith("Lean."):
            runtime_lean_imports.append(m)
            return
        if m in ("Init", "Std") or m.startswith(("Init.", "Std.")):
            return
        if m not in module_map:
            return
        visited.add(m)
        for dep in module_map[m]["record"]["imports"]:
            visit_runtime(dep)
        runtime_order.append(m)

    for r in runtime_roots:
        visit_runtime(r)

    runtime_set = set(runtime_order)

    # Upgrade category of runtime closure library modules
    for m in runtime_set:
        rec = module_map[m]["record"]
        if rec["category"] == "public_proof_library":
            rec["category"] = "runtime_closure_library"
            manifest_entries[rec["path"]]["category"] = "runtime_closure_library"

    # Compute per-package summaries and global totals
    totals: dict[str, Any] = {
        "lean_packages_total": len(pkg_records),
        "doc263_historical_28_packages": sum(1 for p in pkg_records.values() if p["in_doc263_historical_28"]),
        "files_total": 0,
        "theorems_total": 0,
        "theorems_public_total": 0,
        "theorems_private_total": 0,
        "doc263_28_theorems_total": 0,
        "runtime_closure_modules": len(runtime_order),
        "runtime_closure_theorems": 0,
        "runtime_closure_lean_imports": runtime_lean_imports,
        "by_category": {},
    }

    pkg_list: list[dict[str, Any]] = []
    for pkg_name, pdata in sorted(pkg_records.items()):
        cat_counts: dict[str, dict[str, int]] = {}
        m7_lib_summary: dict[str, list[str]] = {}
        lib_mod_count = 0
        for rec in pdata["files"]:
            c = rec["category"]
            cc = cat_counts.setdefault(c, {"files": 0, "theorems_total": 0, "theorems_public": 0, "theorems_private": 0})
            cc["files"] += 1
            cc["theorems_total"] += rec["theorems_total"]
            cc["theorems_public"] += rec["theorems_public"]
            cc["theorems_private"] += rec["theorems_private"]

            gc = totals["by_category"].setdefault(
                c, {"files": 0, "theorems_total": 0, "theorems_public": 0, "theorems_private": 0}
            )
            gc["files"] += 1
            gc["theorems_total"] += rec["theorems_total"]
            gc["theorems_public"] += rec["theorems_public"]
            gc["theorems_private"] += rec["theorems_private"]

            totals["files_total"] += 1
            totals["theorems_total"] += rec["theorems_total"]
            totals["theorems_public_total"] += rec["theorems_public"]
            totals["theorems_private_total"] += rec["theorems_private"]
            if pdata["in_doc263_historical_28"]:
                totals["doc263_28_theorems_total"] += rec["theorems_total"]
            if c == "runtime_closure_library":
                totals["runtime_closure_theorems"] += rec["theorems_total"]
            if c in ("runtime_closure_library", "public_proof_library", "example_bound_library"):
                lib_mod_count += 1
                for fk in rec["m7_flags"]:
                    m7_lib_summary.setdefault(fk, []).append(rec["path"])

        pdata["library_module_count"] = lib_mod_count
        pdata["default_lake_target_note"] = describe_default_lake_gap(pkg_name, repo / "packages" / pkg_name, lib_mod_count)
        pdata["counts_by_category"] = cat_counts
        pdata["m7_library_trust_inventory"] = m7_lib_summary
        pkg_list.append(pdata)

    # Highlight new priority obligations explicitly
    sched_rec = module_map["LakeportCli.Build.LeanScheduler"]["record"]
    fp_mods = [
        "LakeportHost.Renderer.Diff.FastPlacement",
        "LakeportHost.Renderer.Diff.FastPlacementProof",
        "LakeportHost.Renderer.Diff.Placement",
        "LakeportHost.Renderer.CompleteDiff",
    ]
    fp_reg_path = repo / "packages/lakeport-host/tests/FastPlacementRegression.lean"
    fp_reg_subjects = re.findall(r"(?m)^#print axioms\s+(\S+)", fp_reg_path.read_text())

    canonical_manifest_bytes = json.dumps(manifest_entries, sort_keys=True, separators=(",", ":")).encode("utf-8")
    manifest_digest = hashlib.sha256(canonical_manifest_bytes).hexdigest()

    inventory_doc = {
        "schema": "lakeport.proof-audit.inventory/1",
        "generated_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "git_head": git_head,
        "git_dirty": bool(git_status),
        "classification_policy": {
            "rule": "Pre-check deterministic classification; never reclassify a failing current proof as archived or negative fixture.",
            "deliberate_negative_prefixes": list(DELIBERATE_NEGATIVE_PREFIXES),
            "deliberate_negative_patterns": [p.pattern for p in DELIBERATE_NEGATIVE_PATTERNS],
            "example_bound_modules": sorted(EXAMPLE_BOUND_MODULES),
            "permitted_standard_axioms": ["propext", "Quot.sound", "Classical.choice"],
        },
        "toolchain": tc_info,
        "runtime_closure": {
            "roots": runtime_roots,
            "module_count": len(runtime_order),
            "lean_imports": runtime_lean_imports,
            "modules_topological": runtime_order,
        },
        "priority_new_obligations": {
            "scheduler": {
                "module": "LakeportCli.Build.LeanScheduler",
                "path": sched_rec["path"],
                "sha256": sched_rec["sha256"],
                "theorems_public": sched_rec["theorems_public"],
                "theorems_private": sched_rec["theorems_private"],
                "theorems_total": sched_rec["theorems_total"],
            },
            "renderer_fast_placement": {
                "changed_modules": [
                    {
                        "module": m,
                        "path": module_map[m]["record"]["path"],
                        "sha256": module_map[m]["record"]["sha256"],
                        "theorems_total": module_map[m]["record"]["theorems_total"],
                        "theorems_public": module_map[m]["record"]["theorems_public"],
                    }
                    for m in fp_mods
                ],
                "fast_placement_regression_subject_count": len(fp_reg_subjects),
                "fast_placement_regression_subjects": fp_reg_subjects,
            },
        },
        "totals": totals,
        "source_manifest_sha256": manifest_digest,
        "packages": pkg_list,
    }

    manifest_doc = {
        "schema": "lakeport.proof-audit.source-manifest/1",
        "generated_at_utc": inventory_doc["generated_at_utc"],
        "git_head": git_head,
        "entry_count": len(manifest_entries),
        "manifest_sha256": manifest_digest,
        "toolchain_pins": tc_info["binaries"],
        "entries": manifest_entries,
    }

    inv_path = out_dir / "inventory.json"
    man_path = out_dir / "source-manifest.json"
    inv_path.write_text(json.dumps(inventory_doc, indent=2) + "\n", encoding="utf-8")
    man_path.write_text(json.dumps(manifest_doc, indent=2) + "\n", encoding="utf-8")

    print(f"Wrote {inv_path} ({inv_path.stat().st_size} bytes)")
    print(f"Wrote {man_path} ({man_path.stat().st_size} bytes, {len(manifest_entries)} entries, sha256={manifest_digest})")
    print(json.dumps(totals, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
