#!/usr/bin/env python3
"""
Fail-closed provenance, cache integrity, and axiom-audit verifier for the
Windows compiled-Lean native host conformance suite.

Enforces:
  1. Local closure receipt integrity (dynamic module inventory from receipt.json,
     not a hardcoded module count): verifies schema, root (`LakeportWeb.Entry2.Root`),
     every repo source SHA-256, every `.olean` artifact SHA-256, tools/upstream
     digests, emitted C receipt digests, and local `lakeport.h`/`lakeport_runtime.c`.
  2. Remote Windows COFF runtime cache integrity (never trusts manifest.json alone):
     verifies actual on-disk bytes/SHA-256 of `libComponentEntry2Closure.a` (including
     COFF archive magic and exact `llvm-ar t` member set), `libStd.a`, `inputs.sha256`,
     live toolchain binary/include/archive hashes, `public_header_sha256` /
     `runtime_source_sha256`, and exact `cache_key` recomputation.
  3. Strict `#print axioms` allowlist audit (`propext`, `Classical.choice`, `Quot.sound`
     only) covering every theorem declared in `WindowsConformanceProofAudit.lean`.
  4. Disk-backed scratch guard refusing `/dev/shm`.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
from pathlib import Path
from typing import Any

ALLOWED_AXIOMS = frozenset({"propext", "Classical.choice", "Quot.sound"})
ALLOWED_EXCLUDED_STEMS = frozenset({"ComponentEntry2Root"})
LEAN_CFLAGS_TEMPLATE = (
    "--target=x86_64-w64-windows-gnu -O3 -DNDEBUG -w -nostdinc --sysroot=@TC@ "
    "-isystem @TC@/include/clang -I @TC@/include -pthread -fstack-clash-protection "
    "-ffp-contract=off -mno-incremental-linker-compatible -fdata-sections -ffunction-sections"
)
REQUIRED_THEOREMS = (
    "WindowsConformance.inc_adds_delta",
    "WindowsConformance.disabled_noop_preserves_state",
    "WindowsConformance.submit_enter_increments",
    "WindowsConformance.readonly_edit_preserves_state",
    "WindowsConformance.text_edit_preserves_secret_and_readonly",
    "WindowsConformance.secret_edit_isolates_plaintext_fields",
    "WindowsConformance.banner_independent_of_secret",
    "WindowsConformance.toggle_native_view_involutive",
    "WindowsConformance.decodeState_encodeState",
    "WindowsConformance.decodeState_rejects_empty",
    "WindowsConformance.decodeState_rejects_bad_magic",
)
EXPECTED_TOOLCHAIN_LIBS = (
    "LIBC__",
    "LIBC__ABI",
    "LIBGMP",
    "LIBINIT",
    "LIBLEANRT",
    "LIBPTHREAD",
    "LIBSTD",
    "LIBUNWIND",
    "LIBUV",
)


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def reject_dev_shm(path: Path, label: str = "path") -> Path:
    resolved = Path(os.path.realpath(str(path)))
    if resolved == Path("/dev/shm") or str(resolved).startswith("/dev/shm/"):
        raise ValueError(f"refusing /dev/shm for {label}: {resolved}")
    return resolved


def verify_local_closure(
    receipt_path: Path,
    repo_root: Path,
    closure_dir: Path,
    *,
    require_emitted_c_on_disk: bool = False,
    verify_tools: bool = True,
    verify_upstream_oleans: bool = True,
) -> dict[str, Any]:
    reject_dev_shm(closure_dir, "closure_dir")
    if not receipt_path.is_file():
        raise ValueError(f"missing closure receipt: {receipt_path}")

    lp_h = repo_root / "packages/lakeport-web/host/lakeport.h"
    lp_c = repo_root / "packages/lakeport-web/host/lakeport_runtime.c"
    if not lp_h.is_file() or not lp_c.is_file():
        raise ValueError("missing packages/lakeport-web/host/lakeport.h or lakeport_runtime.c")
    lp_h_sha = sha256_file(lp_h)
    lp_c_sha = sha256_file(lp_c)

    raw_receipt = receipt_path.read_bytes()
    data = json.loads(raw_receipt.decode("utf-8"))
    if data.get("schema") != "lakeport.current-runtime-closure/1":
        raise ValueError(f"unexpected closure receipt schema: {data.get('schema')!r}")

    roots = data.get("roots")
    if not isinstance(roots, list) or "LakeportWeb.Entry2.Root" not in roots:
        raise ValueError(f"closure receipt missing required root LakeportWeb.Entry2.Root: {roots!r}")

    modules = data.get("modules")
    if not isinstance(modules, list) or len(modules) == 0:
        raise ValueError("closure receipt contains no modules")

    seen_modules: set[str] = set()
    c_entries: dict[str, str] = {}
    olean_checked = 0
    emitted_c_on_disk = 0
    missing_sources: list[str] = []
    mismatched_sources: list[str] = []

    for mod in modules:
        mod_name = mod.get("module")
        if not isinstance(mod_name, str) or not mod_name:
            raise ValueError(f"invalid module entry: {mod!r}")
        if mod_name in seen_modules:
            raise ValueError(f"duplicate module in closure receipt: {mod_name}")
        if mod_name == "LakeportAppRoot" or mod_name == "App" or mod_name.startswith("App."):
            raise ValueError(f"application module leaked into framework closure: {mod_name}")
        seen_modules.add(mod_name)

        src_str = mod.get("source", "")
        marker = "/packages/"
        idx = src_str.find(marker)
        if idx < 0:
            raise ValueError(f"unexpected module source path: {src_str}")
        rel = src_str[idx + 1 :]
        local_src = repo_root / rel
        if not local_src.is_file():
            missing_sources.append(rel)
            continue
        actual_src_sha = sha256_file(local_src)
        if actual_src_sha != mod.get("source_sha256"):
            mismatched_sources.append(rel)

        artifacts = mod.get("artifacts", {})
        if not isinstance(artifacts, dict):
            raise ValueError(f"missing artifacts map for module {mod_name}")

        expected_olean_rel = Path(*mod_name.split(".")).with_suffix(".olean")
        expected_olean_path = closure_dir / "lib" / expected_olean_rel
        olean_sha = None
        c_sha = None
        c_artifact_path: Path | None = None
        for art_path_str, art_sha in artifacts.items():
            p = Path(art_path_str)
            if p.suffix == ".olean":
                olean_sha = art_sha
                if not expected_olean_path.is_file():
                    raise ValueError(f"missing local olean for {mod_name}: {expected_olean_path}")
                if sha256_file(expected_olean_path) != art_sha:
                    raise ValueError(f"olean hash drift for {mod_name}: {expected_olean_path}")
                olean_checked += 1
            elif p.name == f"{mod_name}.c" and "/c/" in art_path_str:
                c_sha = art_sha
                c_artifact_path = closure_dir / "c" / f"{mod_name}.c"

        if not olean_sha:
            raise ValueError(f"module {mod_name} has no receipted .olean artifact")
        if not c_sha:
            raise ValueError(f"module {mod_name} has no receipted emitted C artifact")
        c_entries[f"{mod_name}.c"] = c_sha

        if c_artifact_path is not None and c_artifact_path.is_file():
            if sha256_file(c_artifact_path) != c_sha:
                raise ValueError(f"emitted C hash drift on disk: {c_artifact_path}")
            emitted_c_on_disk += 1

    if "LakeportWeb.Entry2.Root" not in seen_modules:
        raise ValueError("LakeportWeb.Entry2.Root missing from closure receipt modules")
    if missing_sources or mismatched_sources:
        raise ValueError(
            f"closure source drift: missing={len(missing_sources)} mismatched={len(mismatched_sources)}"
        )
    if olean_checked != len(modules):
        raise ValueError(f"incomplete olean closure: {olean_checked}/{len(modules)}")
    if require_emitted_c_on_disk and emitted_c_on_disk != len(modules):
        raise ValueError(
            f"emitted C incomplete on disk: {emitted_c_on_disk}/{len(modules)} "
            f"(olean-only closure cannot regenerate Windows COFF archive)"
        )

    lean_tool_path = ""
    lean_tool_sha = ""
    tools_checked = 0
    if verify_tools:
        tools_map = data.get("tools_sha256", {})
        if not isinstance(tools_map, dict) or not tools_map:
            raise ValueError("closure receipt missing tools_sha256")
        for tpath_str, tsha in tools_map.items():
            tp = Path(tpath_str)
            if tpath_str.endswith("/bin/lean"):
                lean_tool_path = tpath_str
                lean_tool_sha = tsha
            if not tp.is_file():
                raise ValueError(f"missing receipted closure tool/header: {tp}")
            if sha256_file(tp) != tsha:
                raise ValueError(f"receipted closure tool/header drift: {tp}")
            tools_checked += 1
        if not lean_tool_path:
            raise ValueError("closure receipt tools_sha256 missing executed lean binary entry")

    upstream_checked = 0
    if verify_upstream_oleans:
        up_map = data.get("upstream_olean_sha256", {})
        if not isinstance(up_map, dict) or not up_map:
            raise ValueError("closure receipt missing upstream_olean_sha256")
        for upath_str, usha in up_map.items():
            up = Path(upath_str)
            if not up.is_file():
                raise ValueError(f"missing receipted upstream olean: {up}")
            if sha256_file(up) != usha:
                raise ValueError(f"receipted upstream olean drift: {up}")
            upstream_checked += 1

    return {
        "schema": "lakeport.windows-conformance-local-provenance/1",
        "receipt_path": str(receipt_path),
        "receipt_sha256": sha256_bytes(raw_receipt),
        "roots": roots,
        "module_count": len(modules),
        "olean_checked": olean_checked,
        "emitted_c_on_disk": emitted_c_on_disk,
        "emitted_c_complete": emitted_c_on_disk == len(modules),
        "tools_checked": tools_checked,
        "upstream_oleans_checked": upstream_checked,
        "lean_tool_path": lean_tool_path,
        "lean_tool_sha256": lean_tool_sha,
        "lp_h_sha256": lp_h_sha,
        "lp_c_sha256": lp_c_sha,
        "c_entries": dict(sorted(c_entries.items())),
    }


def compute_expected_cache_key(
    inputs_digest: str,
    excluded_sorted: list[str],
    tc_probe: dict[str, Any],
) -> str:
    identity_lines = [
        f"CLANG_SHA={tc_probe['clang_sha256']}",
        f"CLANG_TARGET={tc_probe['clang_target']}",
        f"CLANG_VERSION={tc_probe['clang_version']}",
        f"INCLUDE_DIGEST={tc_probe['toolchain_include_digest']}",
        f"LEAN_VERSION={tc_probe['lean_version']}",
        f"LLVM_AR_SHA={tc_probe['llvm_ar_sha256']}",
        f"TCW={tc_probe['toolchain_path']}",
    ]
    tc_libs = tc_probe.get("toolchain_archive_sha256", {})
    for key in sorted(tc_libs.keys()):
        identity_lines.append(f"SHA_{key}={tc_libs[key]}")
    identity_lines.sort()

    # Matches build_windows_runtime.sh: echo "excluded=$(tr '\n' ',' <<<"${EXCLUDES_SORTED}")"
    excluded_wire = ",".join(excluded_sorted) + ","
    payload_lines = [
        "schema=lakeport.windows-runtime-cache/1",
        f"inputs_digest={inputs_digest}",
        f"excluded={excluded_wire}",
        f"cflags={LEAN_CFLAGS_TEMPLATE}",
        *identity_lines,
    ]
    payload = ("\n".join(payload_lines) + "\n").encode("utf-8")
    return sha256_bytes(payload)


def verify_remote_cache(
    local_prov: dict[str, Any],
    remote_probe: dict[str, Any],
) -> dict[str, Any]:
    manifest = remote_probe.get("manifest")
    if not isinstance(manifest, dict):
        raise ValueError("MISSING: remote windows-runtime-cache manifest.json absent or invalid JSON")
    if manifest.get("schema") != "lakeport.windows-runtime-cache/1":
        raise ValueError(f"INVALID_SCHEMA: {manifest.get('schema')!r}")

    # 1. Verify runtime header & C source pins against HEAD
    if manifest.get("public_header_sha256") != local_prov["lp_h_sha256"]:
        raise ValueError(
            f"STALE_PUBLIC_HEADER: cache={manifest.get('public_header_sha256')} "
            f"head={local_prov['lp_h_sha256']}"
        )
    if manifest.get("runtime_source_sha256") != local_prov["lp_c_sha256"]:
        raise ValueError(
            f"STALE_RUNTIME_SOURCE: cache={manifest.get('runtime_source_sha256')} "
            f"head={local_prov['lp_c_sha256']}"
        )

    # 2. Verify Windows COFF target (never ELF or Wasm)
    if manifest.get("clang_target") != "x86_64-w64-windows-gnu":
        raise ValueError(f"NON_COFF_TARGET: manifest clang_target={manifest.get('clang_target')!r}")

    # 3. Verify excluded stems cannot drop framework modules
    excluded = manifest.get("excluded_stems", [])
    if not isinstance(excluded, list) or not all(isinstance(x, str) for x in excluded):
        raise ValueError(f"INVALID_EXCLUDED_STEMS: {excluded!r}")
    disallowed = set(excluded) - ALLOWED_EXCLUDED_STEMS
    if disallowed:
        raise ValueError(f"DISALLOWED_EXCLUDED_STEMS: {sorted(disallowed)}")
    excluded_sorted = sorted(set(excluded))

    # 4. Derive expected inputs.sha256 dynamically from local closure receipt
    c_entries: dict[str, str] = local_prov["c_entries"]
    expected_lines: list[str] = []
    expected_members: list[str] = []
    for fname in sorted(c_entries.keys()):
        stem = fname[:-2] if fname.endswith(".c") else fname
        if stem in excluded_sorted:
            continue
        expected_lines.append(f"{c_entries[fname]}  {fname}")
        expected_members.append(f"{stem}.o")
    expected_inputs_text = ("\n".join(expected_lines) + "\n") if expected_lines else ""
    expected_inputs_digest = sha256_bytes(expected_inputs_text.encode("utf-8"))
    expected_count = len(expected_lines)

    if manifest.get("inputs_count") != expected_count:
        raise ValueError(
            f"STALE_MODULE_COUNT: cache={manifest.get('inputs_count')} expected={expected_count}"
        )
    if manifest.get("inputs_digest") != expected_inputs_digest:
        raise ValueError(
            f"STALE_INPUTS_DIGEST: cache={manifest.get('inputs_digest')} expected={expected_inputs_digest}"
        )
    if manifest.get("inputs_list_sha256") != expected_inputs_digest:
        raise ValueError(
            f"STALE_INPUTS_LIST_SHA: cache={manifest.get('inputs_list_sha256')} expected={expected_inputs_digest}"
        )

    # 5. Verify actual on-disk remote inputs.sha256 content
    actual_inputs_text = remote_probe.get("inputs_sha256_text")
    if not isinstance(actual_inputs_text, str) or not actual_inputs_text:
        raise ValueError("MISSING_INPUTS_LIST: remote inputs.sha256 missing or empty")
    normalized_remote_inputs = actual_inputs_text.replace("\r\n", "\n")
    actual_inputs_sha = sha256_bytes(normalized_remote_inputs.encode("utf-8"))
    if actual_inputs_sha != expected_inputs_digest or normalized_remote_inputs != expected_inputs_text:
        raise ValueError(
            f"CORRUPT_OR_STALE_INPUTS_FILE: actual_sha={actual_inputs_sha} expected={expected_inputs_digest}"
        )

    # 6. Verify actual on-disk libComponentEntry2Closure.a bytes, COFF ar magic, sha256, and members
    arch = remote_probe.get("closure_archive")
    if not isinstance(arch, dict) or not arch.get("exists"):
        raise ValueError("MISSING_CLOSURE_ARCHIVE: remote libComponentEntry2Closure.a absent")
    if arch.get("ar_magic_hex") != "213c617263683e0a":
        raise ValueError(f"CORRUPT_ARCHIVE_MAGIC: got={arch.get('ar_magic_hex')!r} expected=!<arch>\\n")
    if arch.get("bytes") != manifest.get("closure_archive_bytes"):
        raise ValueError(
            f"ARCHIVE_SIZE_MISMATCH: disk={arch.get('bytes')} manifest={manifest.get('closure_archive_bytes')}"
        )
    if arch.get("sha256") != manifest.get("closure_archive_sha256"):
        raise ValueError(
            f"CORRUPT_CLOSURE_ARCHIVE: disk_sha={arch.get('sha256')} manifest={manifest.get('closure_archive_sha256')}"
        )
    actual_members = arch.get("members")
    if not isinstance(actual_members, list):
        raise ValueError("MISSING_ARCHIVE_MEMBERS: llvm-ar member listing unavailable")
    if len(actual_members) != expected_count or sorted(actual_members) != sorted(expected_members):
        raise ValueError(
            f"ARCHIVE_MEMBER_MISMATCH: disk_count={len(actual_members)} expected={expected_count}"
        )
    if manifest.get("closure_archive_members") != expected_count:
        raise ValueError(
            f"MANIFEST_MEMBER_COUNT_MISMATCH: manifest={manifest.get('closure_archive_members')} expected={expected_count}"
        )

    # 7. Verify actual on-disk libStd.a and live remote toolchain identity
    libstd = remote_probe.get("libstd")
    if not isinstance(libstd, dict) or not libstd.get("exists"):
        raise ValueError("MISSING_LIBSTD: remote cached libStd.a absent")
    if libstd.get("bytes") != manifest.get("libstd_bytes"):
        raise ValueError(
            f"LIBSTD_SIZE_MISMATCH: disk={libstd.get('bytes')} manifest={manifest.get('libstd_bytes')}"
        )
    if libstd.get("sha256") != manifest.get("libstd_sha256"):
        raise ValueError(
            f"CORRUPT_LIBSTD: disk_sha={libstd.get('sha256')} manifest={manifest.get('libstd_sha256')}"
        )

    tc = remote_probe.get("toolchain")
    if not isinstance(tc, dict):
        raise ValueError("MISSING_TOOLCHAIN_PROBE: live remote toolchain identity absent")
    for field in (
        "toolchain_path",
        "lean_version",
        "clang_version",
        "clang_target",
        "clang_sha256",
        "llvm_ar_sha256",
        "toolchain_include_digest",
    ):
        if tc.get(field) != manifest.get(field):
            raise ValueError(
                f"TOOLCHAIN_DRIFT_{field.upper()}: live={tc.get(field)!r} manifest={manifest.get(field)!r}"
            )

    live_libs = tc.get("toolchain_archive_sha256", {})
    man_libs = manifest.get("toolchain_archive_sha256", {})
    if not isinstance(live_libs, dict) or not isinstance(man_libs, dict):
        raise ValueError("MISSING_TOOLCHAIN_ARCHIVES")
    for lib_key in EXPECTED_TOOLCHAIN_LIBS:
        if lib_key not in live_libs or live_libs[lib_key] in ("", "missing"):
            raise ValueError(f"MISSING_TOOLCHAIN_ARCHIVE: {lib_key}")
        if live_libs[lib_key] != man_libs.get(lib_key):
            raise ValueError(
                f"TOOLCHAIN_ARCHIVE_DRIFT_{lib_key}: live={live_libs[lib_key]} manifest={man_libs.get(lib_key)}"
            )
    if live_libs["LIBSTD"] != libstd["sha256"]:
        raise ValueError(
            f"LIBSTD_TOOLCHAIN_DRIFT: cache={libstd['sha256']} toolchain={live_libs['LIBSTD']}"
        )

    expected_flags = LEAN_CFLAGS_TEMPLATE.replace("@TC@", tc["toolchain_path"]).split()
    if manifest.get("compile_flags") != expected_flags:
        raise ValueError(
            f"COMPILE_FLAGS_MISMATCH: manifest={manifest.get('compile_flags')!r} expected={expected_flags!r}"
        )
    if manifest.get("leanc_equivalence") != "identical":
        raise ValueError(
            f"LEANC_EQUIVALENCE_NOT_IDENTICAL: manifest={manifest.get('leanc_equivalence')!r}"
        )

    # 8. Recompute cache_key from live inputs + live toolchain identity
    recomputed_key = compute_expected_cache_key(expected_inputs_digest, excluded_sorted, tc)
    if manifest.get("cache_key") != recomputed_key:
        raise ValueError(
            f"CACHE_KEY_MISMATCH: manifest={manifest.get('cache_key')} recomputed={recomputed_key}"
        )

    return {
        "status": "CURRENT",
        "modules": expected_count,
        "cache_key": recomputed_key,
        "inputs_digest": expected_inputs_digest,
        "closure_archive_sha256": arch["sha256"],
        "closure_archive_bytes": arch["bytes"],
        "libstd_sha256": libstd["sha256"],
        "clang_target": tc["clang_target"],
        "lean_version": tc["lean_version"],
    }


def verify_axiom_audit(audit_text: str, required_theorems: tuple[str, ...] = REQUIRED_THEOREMS) -> dict[str, Any]:
    lines = [line.strip() for line in audit_text.replace("\r\n", "\n").splitlines() if line.strip()]
    found: dict[str, list[str]] = {}
    re_deps = re.compile(r"^'([^']+)'\s+depends on axioms:\s*\[([^\]]*)\]$")
    re_none = re.compile(r"^'([^']+)'\s+does not depend on any axioms$")

    for line in lines:
        if "error:" in line or "warning:" in line or "sorryAx" in line or "ofReduceBool" in line or "trustCompiler" in line:
            raise ValueError(f"forbidden error/warning/axiom in audit output: {line}")
        m_none = re_none.match(line)
        if m_none:
            found[m_none.group(1)] = []
            continue
        m_deps = re_deps.match(line)
        if m_deps:
            thm = m_deps.group(1)
            raw_ax = m_deps.group(2).strip()
            axioms = [a.strip() for a in raw_ax.split(",") if a.strip()] if raw_ax else []
            disallowed = [a for a in axioms if a not in ALLOWED_AXIOMS]
            if disallowed:
                raise ValueError(f"theorem {thm} uses disallowed axiom(s): {disallowed}")
            found[thm] = axioms
            continue
        raise ValueError(f"unrecognized line in axiom audit output: {line}")

    missing = [thm for thm in required_theorems if thm not in found]
    if missing:
        raise ValueError(f"missing required theorem(s) in axiom audit: {missing}")

    return {
        "status": "CLEAN",
        "theorems_verified": len(required_theorems),
        "axioms_by_theorem": found,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Windows compiled-Lean conformance provenance verifier")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_loc = sub.add_parser("verify-local-closure")
    p_loc.add_argument("--receipt", type=Path, required=True)
    p_loc.add_argument("--repo-root", type=Path, required=True)
    p_loc.add_argument("--closure-dir", type=Path, required=True)
    p_loc.add_argument("--require-emitted-c", action="store_true")
    p_loc.add_argument("--skip-tools", action="store_true")
    p_loc.add_argument("--skip-upstream-oleans", action="store_true")
    p_loc.add_argument("--out-json", type=Path)

    p_rem = sub.add_parser("verify-remote-cache")
    p_rem.add_argument("--local-prov", type=Path, required=True)
    p_rem.add_argument("--remote-probe", type=Path, required=True)

    p_ax = sub.add_parser("verify-axiom-audit")
    p_ax.add_argument("--audit-file", type=Path, required=True)

    p_shm = sub.add_parser("check-scratch-dir")
    p_shm.add_argument("--path", type=Path, required=True)

    args = parser.parse_args()
    try:
        if args.cmd == "verify-local-closure":
            res = verify_local_closure(
                args.receipt,
                args.repo_root,
                args.closure_dir,
                require_emitted_c_on_disk=args.require_emitted_c,
                verify_tools=not args.skip_tools,
                verify_upstream_oleans=not args.skip_upstream_oleans,
            )
            if args.out_json:
                reject_dev_shm(args.out_json, "out_json")
                args.out_json.parent.mkdir(parents=True, exist_ok=True)
                args.out_json.write_text(json.dumps(res, indent=2, sort_keys=True) + "\n", encoding="utf-8")
            print(
                f"PASS closure-receipt: modules={res['module_count']} olean_checked={res['olean_checked']} "
                f"emitted_c_on_disk={res['emitted_c_on_disk']} tools_checked={res['tools_checked']} "
                f"upstream_oleans_checked={res['upstream_oleans_checked']} "
                f"receipt_sha256={res['receipt_sha256']}"
            )
            return 0
        if args.cmd == "verify-remote-cache":
            local_prov = json.loads(args.local_prov.read_text(encoding="utf-8"))
            remote_probe = json.loads(args.remote_probe.read_text(encoding="utf-8"))
            res = verify_remote_cache(local_prov, remote_probe)
            print(
                f"CURRENT modules={res['modules']} cache_key={res['cache_key']} "
                f"archive_sha256={res['closure_archive_sha256']} bytes={res['closure_archive_bytes']} "
                f"target={res['clang_target']}"
            )
            return 0
        if args.cmd == "verify-axiom-audit":
            text = args.audit_file.read_text(encoding="utf-8")
            res = verify_axiom_audit(text)
            print(f"PASS axiom-audit: theorems={res['theorems_verified']} allowed_axioms={sorted(ALLOWED_AXIOMS)}")
            return 0
        if args.cmd == "check-scratch-dir":
            resolved = reject_dev_shm(args.path, "scratch")
            print(f"PASS scratch-dir: {resolved}")
            return 0
    except (ValueError, KeyError, OSError, json.JSONDecodeError) as exc:
        print(f"FAIL {args.cmd}: {exc}", file=sys.stderr)
        return 1
    return 2


if __name__ == "__main__":
    sys.exit(main())
