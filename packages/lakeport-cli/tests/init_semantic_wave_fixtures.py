#!/usr/bin/env python3
"""
Pure-Python source-tranche preflight, patch auditor, and compiled-wave differential C corpus
materializer for the Lakeport VD-NFIE (`vd-nfie/2`) initializer semantic admission repair.

Constraints:
- ZERO Lean/C/C++/clang/emcc/CLI/nm/ar/readobj/linker invocations in this source-only lane.
- Reuses parent `24ccfd1f` full-file lexical checker (`initializer_cache_fixtures.lean_lexical_views`)
  without modifying `initializer_cache_fixtures.py`.
- All materialized artifacts live strictly on persistent disk (never `/dev/shm`).
"""

from __future__ import annotations

import hashlib
import json
import os
import pathlib
import re
import subprocess
import sys
from typing import Dict, List, Optional, Sequence, Tuple

THIS_DIR = pathlib.Path(__file__).resolve().parent
if str(THIS_DIR) not in sys.path:
    sys.path.insert(0, str(THIS_DIR))

import initializer_cache_fixtures as icf  # noqa: E402
import init_semantic_repair_prototype as proto  # noqa: E402


OWNED_PRODUCTION_PATCH_FILES = frozenset({
    "packages/lakeport-cli/build.sh",
    "packages/lakeport-cli/src/LakeportCli/InitSemanticSpec.lean",
    "packages/lakeport-cli/src/LakeportCli/InitCParser.lean",
    "packages/lakeport-cli/src/LakeportCli/InitSemanticPlanner.lean",
    "packages/lakeport-cli/src/LakeportCli/WasmCache.lean",
    "packages/lakeport-cli/src/LakeportCli/NativeOpt.lean",
    "packages/lakeport-cli/src/LakeportCli/Build/WebBuild.lean",
    "packages/lakeport-cli/tests/init_semantic_admission_proofs.lean",
    "packages/lakeport-cli/tests/init_semantic_runtime_test.lean",
})

PURE_LEAN_FILES = frozenset({
    "packages/lakeport-cli/src/LakeportCli/InitSemanticSpec.lean",
    "packages/lakeport-cli/src/LakeportCli/InitCParser.lean",
    "packages/lakeport-cli/src/LakeportCli/InitSemanticPlanner.lean",
    "packages/lakeport-cli/tests/init_semantic_admission_proofs.lean",
})

EXTRA_FORBIDDEN_PURE_TOKENS = ("partial", "extern", "csimp")

FORBIDDEN_TRANCHE_PREFIXES = (
    "packages/lakeport-cli/src/LakeportCli/Setup.lean",
    "packages/lakeport-cli/src/LakeportCli/runtime-bundle-contract.json",
    "packages/lakeport-cli/package-cli.sh",
    "packages/lakeport-host/",
    "packages/lakeport-desktop/",
    "tools/proof-audit/",
)

# Historical frozen patch digests that MUST remain untouched
HISTORICAL_PATCH_DIGESTS: Dict[str, str] = {
    "/home/ubuntu/.cache/lakeport/tasks/init-semantic-review-20261123/init-semantic-interface-v2.patch":
        "540eb25b4ffd74c7cb5093f5d816722424099e11abc35eb4ad59703015bf6a7f",
    "/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/initializer-simulation-invariant-prep/init-semantic-interface-v3.patch":
        "0924470f029ec2b4052b4cbe06e75aa14d1be926e90c39d021a79fc09b2d75ec",
    "/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/native-env-prep/native-compiler-clean-env.patch":
        "596a1fb306069afec35ab1732e64f4c0011e22b48e920677e457cab84287815d",
}


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_str(text: str) -> str:
    return sha256_bytes(text.encode("utf-8"))


def decode_lean_string_line(raw: str) -> str:
    is_interp = raw.startswith('s!"')
    body = raw[3:-1] if is_interp else raw[1:-1]
    out: List[str] = []
    idx = 0
    while idx < len(body):
        ch = body[idx]
        if ch == "\\" and idx + 1 < len(body):
            nxt = body[idx + 1]
            if nxt in ('"', "\\", "{"):
                out.append(nxt)
            elif nxt == "n":
                out.append("\n")
            elif nxt == "t":
                out.append("\t")
            else:
                out.append("\\" + nxt)
            idx += 2
        else:
            out.append(ch)
            idx += 1
    decoded = "".join(out)
    if is_interp:
        decoded = decoded.replace("{i}", "").replace("{workVar}", "$WORK")
    return decoded


def extract_v2_apple_shell_lines(native_opt_source: str) -> List[str]:
    m = re.search(r"def appleInitTreeshakeShellLines[^\n]*\n(.*?)\n  \]", native_opt_source, re.S)
    if not m:
        raise AssertionError("appleInitTreeshakeShellLines definition not found in NativeOpt.lean")
    block = m.group(1)
    lines: List[str] = []
    for raw_line in block.splitlines():
        st = raw_line.strip().rstrip(",")
        if st.startswith('s!"') or st.startswith('"'):
            lines.append(decode_lean_string_line(st))
    if not lines:
        raise AssertionError("No shell lines extracted from appleInitTreeshakeShellLines")
    return lines


def parse_unified_patch_file_diffs(patch_text: str) -> Dict[str, str]:
    """Split a git unified patch into per-path patch chunks."""
    chunks: Dict[str, List[str]] = {}
    cur_path: Optional[str] = None
    for line in patch_text.splitlines(keepends=True):
        if line.startswith("diff --git "):
            m = re.match(r"diff --git a/(\S+) b/(\S+)", line)
            if not m:
                raise AssertionError(f"Malformed diff header: {line!r}")
            cur_path = m.group(2)
            chunks[cur_path] = [line]
        elif cur_path is not None:
            chunks[cur_path].append(line)
    return {k: "".join(v) for k, v in chunks.items()}


def reconstruct_patched_file(repo_root: pathlib.Path, rel_path: str, file_patch: str) -> str:
    """Reconstruct full post-patch file contents in memory without mutating the worktree."""
    is_new_file = "--- /dev/null" in file_patch
    if is_new_file:
        out_lines: List[str] = []
        in_hunk = False
        for line in file_patch.splitlines(keepends=True):
            if line.startswith("@@ "):
                in_hunk = True
                continue
            if in_hunk and line.startswith("+"):
                out_lines.append(line[1:])
        return "".join(out_lines)
    orig_text = (repo_root / rel_path).read_text(encoding="utf-8")
    return icf.apply_unified_diff_in_memory(orig_text, file_patch, rel_path)


def audit_production_tranche_patch(
    repo_root: pathlib.Path,
    patch_path: pathlib.Path,
    scratch_dir: pathlib.Path,
) -> Dict[str, object]:
    """
    Comprehensive pure-Python + POSIX sh/bash syntax preflight on the unapplied production patch:
    1. `git apply --check` against clean worktree.
    2. Strict owned-file scope check (zero forbidden paths, build.sh only edits MODULES list).
    3. Full-file `24ccfd1f` `lean_lexical_views` audit on every `.lean` file in the patch.
    4. `bash -n` on reconstructed patched `build.sh` (without executing any compiler).
    5. `sh -n` + 4-branch behavioral execution of extracted `appleInitTreeshakeShellLines`
       verifying legacy AWK deletion and refusal of unauthenticated Apple handoffs.
    """
    icf.assert_not_dev_shm(scratch_dir)
    icf.assert_not_dev_shm(patch_path)
    if not patch_path.is_file():
        raise FileNotFoundError(f"Missing production tranche patch: {patch_path}")

    patch_bytes = patch_path.read_bytes()
    patch_sha = sha256_bytes(patch_bytes)
    patch_text = patch_bytes.decode("utf-8")

    # 1. git apply --check on clean worktree
    chk = subprocess.run(
        ["git", "-C", str(repo_root), "apply", "--check", str(patch_path)],
        capture_output=True,
        text=True,
    )
    if chk.returncode != 0:
        raise AssertionError(f"git apply --check failed: {chk.stderr.strip()}")

    # 2. Scope check
    per_file = parse_unified_patch_file_diffs(patch_text)
    touched = set(per_file.keys())
    unexpected = sorted(touched - OWNED_PRODUCTION_PATCH_FILES)
    if unexpected:
        raise AssertionError(f"Patch touches unowned files: {unexpected}")
    for p in touched:
        for forb in FORBIDDEN_TRANCHE_PREFIXES:
            if p == forb or p.startswith(forb):
                raise AssertionError(f"Patch touches forbidden path: {p}")

    # Verify build.sh only adds the 3 pure Lean modules to MODULES and leaves finalize_build untouched
    if "packages/lakeport-cli/build.sh" in per_file:
        bdiff = per_file["packages/lakeport-cli/build.sh"]
        added_lines = [
            ln[1:].strip()
            for ln in bdiff.splitlines()
            if ln.startswith("+") and not ln.startswith("+++")
        ]
        removed_lines = [
            ln[1:].strip()
            for ln in bdiff.splitlines()
            if ln.startswith("-") and not ln.startswith("---")
        ]
        if removed_lines or added_lines != ["InitSemanticSpec", "InitCParser", "InitSemanticPlanner"]:
            raise AssertionError(
                f"build.sh diff must only add the 3 modules to MODULES; got +{added_lines} -{removed_lines}"
            )

    # 3. Full-file lexical audit on every .lean file in the patch
    reconstructed: Dict[str, str] = {}
    lexical_results: Dict[str, Dict[str, object]] = {}
    for rel, fpatch in sorted(per_file.items()):
        full_text = reconstruct_patched_file(repo_root, rel, fpatch)
        reconstructed[rel] = full_text
        if rel.endswith(".lean"):
            code_only, no_comments = icf.lean_lexical_views(full_text)
            hits: List[Tuple[str, int]] = []
            for tok in icf.FORBIDDEN_PROOF_TOKENS:
                for m in re.finditer(r"(?<![A-Za-z0-9_])" + re.escape(tok) + r"(?![A-Za-z0-9_])", code_only):
                    hits.append((tok, code_only[: m.start()].count("\n") + 1))
            if rel in PURE_LEAN_FILES:
                for tok in EXTRA_FORBIDDEN_PURE_TOKENS:
                    for m in re.finditer(r"(?<![A-Za-z0-9_])" + re.escape(tok) + r"(?![A-Za-z0-9_])", code_only):
                        hits.append((tok, code_only[: m.start()].count("\n") + 1))
            shm_hits = [
                i for i, ln in enumerate(no_comments.splitlines(), 1) if "/dev/shm" in ln
            ]
            if hits or shm_hits:
                raise AssertionError(f"Lexical audit failed for {rel}: tokens={hits} shm={shm_hits}")
            lexical_results[rel] = {
                "lines": len(full_text.splitlines()),
                "forbidden_token_hits": 0,
                "non_comment_dev_shm_hits": 0,
            }

    # 4. bash -n on reconstructed build.sh
    if "packages/lakeport-cli/build.sh" in reconstructed:
        r_bash = subprocess.run(
            ["bash", "-n"],
            input=reconstructed["packages/lakeport-cli/build.sh"],
            capture_output=True,
            text=True,
        )
        if r_bash.returncode != 0:
            raise AssertionError(f"Patched build.sh failed bash -n: {r_bash.stderr}")

    # 5. Extract and test Apple POSIX sh lines
    native_src = reconstructed["packages/lakeport-cli/src/LakeportCli/NativeOpt.lean"]
    apple_lines = extract_v2_apple_shell_lines(native_src)
    apple_script = "\n".join(apple_lines) + "\n"
    if "treeshake.awk" in apple_script or "lp_ts_noop" in apple_script:
        raise AssertionError("Legacy AWK planner or lp_ts_noop still present in Apple shell lines")
    r_sh = subprocess.run(
        ["sh", "-n"],
        input='WORK="/tmp/syntax-only"\n' + apple_script,
        capture_output=True,
        text=True,
    )
    if r_sh.returncode != 0:
        raise AssertionError(f"Apple POSIX sh failed sh -n: {r_sh.stderr}")

    # Run all 4 POSIX sh branches in disk scratch dir
    apple_dir = scratch_dir / "apple-sh-verify"
    apple_dir.mkdir(parents=True, exist_ok=True)
    apple_branches: Dict[str, Dict[str, object]] = {}

    def run_apple_branch(branch: str, extra_env: Dict[str, str]) -> Tuple[str, Dict[str, object]]:
        w = apple_dir / branch
        w.mkdir(parents=True, exist_ok=True)
        env = {"PATH": "/usr/bin:/bin", "WORK": str(w)}
        env.update(extra_env)
        full = 'set -eu\n' + apple_script + 'printf "TS_OBJ=%s\\n" "$TS_OBJ"\n'
        proc = subprocess.run(["sh"], input=full, capture_output=True, text=True, env=env)
        if proc.returncode != 0:
            raise AssertionError(f"Apple sh branch {branch} failed: {proc.stderr}")
        dec = json.loads((w / "treeshake" / "init_treeshake_decision.json").read_text(encoding="utf-8"))
        return proc.stdout.strip(), dec

    out_def, dec_def = run_apple_branch("default", {})
    assert out_def == "TS_OBJ=" and dec_def["decision"] == "fallback_reference"
    assert dec_def["reason_code"] == "unsupported_target_bridge"
    apple_branches["default"] = dec_def

    out_man, dec_man = run_apple_branch("manual_disable", {"LAKEPORT_NO_INIT_TREESHAKE": "1"})
    assert out_man == "TS_OBJ=" and dec_man["decision"] == "fallback_reference"
    assert dec_man["reason_code"] == "manual_disable_env"
    apple_branches["manual_disable"] = dec_man

    valid_obj = apple_dir / "forged_stub.o"
    valid_obj.write_bytes(b"UNVERIFIED_EXTERNAL_BYTES_WITH_MATCHING_CHECKSUM")
    valid_sha = sha256_bytes(valid_obj.read_bytes())
    valid_rcpt = apple_dir / "forged_stub.receipt.json"
    valid_rcpt.write_text(json.dumps({"schema": "lakeport-init-stub/3", "obj_sha256": valid_sha}), encoding="utf-8")
    out_ok, dec_ok = run_apple_branch(
        "forged_handoff",
        {
            "LAKEPORT_APPLE_VERIFIED_STUB_OBJ": str(valid_obj),
            "LAKEPORT_APPLE_VERIFIED_STUB_RECEIPT": str(valid_rcpt),
        },
    )
    assert out_ok == "TS_OBJ=" and dec_ok["decision"] == "fallback_reference", \
        "unverified Apple handoff was admitted"
    assert dec_ok["reason_code"] == "unsupported_target_bridge"
    assert not (apple_dir / "forged_handoff/treeshake/init_treeshake.o").exists()
    apple_branches["forged_handoff"] = dec_ok

    bad_rcpt = apple_dir / "tampered_stub.receipt.json"
    bad_rcpt.write_text(json.dumps({"schema": "lakeport-init-stub/3", "obj_sha256": "0" * 64}), encoding="utf-8")
    out_bad, dec_bad = run_apple_branch(
        "tampered_handoff",
        {
            "LAKEPORT_APPLE_VERIFIED_STUB_OBJ": str(valid_obj),
            "LAKEPORT_APPLE_VERIFIED_STUB_RECEIPT": str(bad_rcpt),
        },
    )
    assert out_bad == "TS_OBJ=" and dec_bad["decision"] == "fallback_reference"
    apple_branches["tampered_handoff"] = dec_bad

    # Verify zero hardcoded category bypasses in InitSemanticPlanner.lean
    planner_src = reconstructed["packages/lakeport-cli/src/LakeportCli/InitSemanticPlanner.lean"]
    for forbidden_bypass in ("initialize_Init_Core", "initialize_Init_Prelude", "initialize_Init_System_IO"):
        if forbidden_bypass in planner_src:
            raise AssertionError(f"Hardcoded category bypass {forbidden_bypass!r} found in InitSemanticPlanner.lean")

    return {
        "patch_path": str(patch_path),
        "patch_sha256": patch_sha,
        "git_apply_check": "ok",
        "touched_files": sorted(touched),
        "lexical_audit": lexical_results,
        "build_sh_bash_n": "ok",
        "apple_sh_n": "ok",
        "apple_branches_verified": sorted(apple_branches.keys()),
    }


def _mk_inert_c(sym: str, calls: Sequence[str], needs_rt_boot: bool = False) -> str:
    boot = "lean_initialize_runtime_module();\n" if needs_rt_boot else ""
    body = "".join(
        f"res = {c}(builtin);\nif (lean_io_result_is_error(res)) return res;\nlean_dec_ref(res);\n"
        for c in calls
    )
    return (
        "#include <lean/lean.h>\n"
        "static bool _G_initialized = false;\n"
        f"LEAN_EXPORT lean_object* {sym}(uint8_t builtin) {{\n"
        "lean_object * res;\n"
        "if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n"
        "_G_initialized = true;\n"
        f"{boot}{body}"
        "return lean_io_result_mk_ok(lean_box(0));\n"
        "}\n"
    )


def _mk_effectful_c(sym: str, helper: str, calls: Sequence[str], emit_tag: str, fail_code: int = 0) -> str:
    body = "".join(
        f"res = {c}(builtin);\nif (lean_io_result_is_error(res)) return res;\nlean_dec_ref(res);\n"
        for c in calls
    )
    helper_body = (
        f'static lean_object* {helper}(lean_object* w) {{ (void)w; lp_trace("{emit_tag}"); '
        + (f'return lean_io_result_mk_error(lean_box({fail_code})); }}' if fail_code else "return lean_io_result_mk_ok(lean_box(0)); }")
    )
    return (
        "#include <lean/lean.h>\n"
        "extern void lp_trace(const char* tag);\n"
        f"{helper_body}\n"
        "static bool _G_initialized = false;\n"
        f"LEAN_EXPORT lean_object* {sym}(uint8_t builtin) {{\n"
        "lean_object * res;\n"
        "if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n"
        "_G_initialized = true;\n"
        f"{body}"
        f"res = {helper}(lean_box(0));\n"
        "if (lean_io_result_is_error(res)) return res;\n"
        "lean_dec_ref(res);\n"
        "return lean_io_result_mk_ok(lean_box(0));\n"
        "}\n"
    )


def materialize_expanded_differential_corpus(out_dir: pathlib.Path) -> Dict[str, object]:
    """
    Materialize the 12-case compiled-wave C differential corpus onto persistent disk
    WITHOUT compiling or executing any C binaries in this source-only lane.

    In the subsequent serial compiled wave, every case is compiled twice (reference vs
    VD-NFIE pruned stub) and compared for EXACT stdout, stderr, and exit-code equality.
    """
    icf.assert_not_dev_shm(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    # Minimal mock <lean/lean.h> for standalone differential wave C execution
    inc_dir = out_dir / "include" / "lean"
    inc_dir.mkdir(parents=True, exist_ok=True)
    mock_lean_h = inc_dir / "lean.h"
    mock_lean_h.write_text(
        """#ifndef LAKEPORT_DIFF_MOCK_LEAN_H
#define LAKEPORT_DIFF_MOCK_LEAN_H
#include <stdint.h>
#include <stdbool.h>
#include <stdio.h>
#define LEAN_EXPORT
typedef struct lean_object { int is_err; int code; } lean_object;
static lean_object lp_ok_obj = {0, 0};
static lean_object lp_err_objs[8] = {{1,0},{1,1},{1,2},{1,3},{1,4},{1,5},{1,6},{1,7}};
static inline lean_object* lean_box(size_t n) { return (lean_object*)(uintptr_t)n; }
static inline lean_object* lean_io_result_mk_ok(lean_object* v) { (void)v; return &lp_ok_obj; }
static inline lean_object* lean_io_result_mk_error(lean_object* v) {
  size_t c = (uintptr_t)v; return &lp_err_objs[c < 8 ? c : 7];
}
static inline int lean_io_result_is_error(lean_object* r) { return r && r->is_err; }
static inline void lean_dec_ref(lean_object* r) { (void)r; }
extern void lean_initialize_runtime_module(void);
extern void lean_initialize(void);
#endif
""",
        encoding="utf-8",
    )

    runtime_c = out_dir / "lp_diff_runtime.c"
    runtime_c.write_text(
        """#include <stdio.h>
#include <stdint.h>
#include <lean/lean.h>
static int g_rt_boot = 0;
void lean_initialize_runtime_module(void) {
  if (!g_rt_boot) { g_rt_boot = 1; printf("BOOT:rt\\n"); }
}
void lean_initialize(void) {
  lean_initialize_runtime_module();
  printf("BOOT:full\\n");
}
void lp_trace(const char* tag) {
  printf("FX:%s:boot=%d\\n", tag, g_rt_boot);
}
""",
        encoding="utf-8",
    )

    cases: List[Dict[str, object]] = [
        {
            "id": "01_live_init_direct",
            "category": "baseline_live",
            "expected_decision": "admitted_pruned",
            "roots": ["initialize_App_01"],
            "units": {
                "App": _mk_inert_c("initialize_App_01", ["initialize_Init_Eff01", "initialize_Init_DeadPure01"]),
                "Init_Eff01": _mk_effectful_c("initialize_Init_Eff01", "lp_fx_01", [], "eff01"),
                "Init_DeadPure01": _mk_inert_c("initialize_Init_DeadPure01", []),
            },
            "expected_pruned_units": ["Init_DeadPure01"],
            "expected_stdout_lines": ["FX:eff01:boot=0"],
        },
        {
            "id": "02_dead_effectful_via_inert_hub",
            "category": "counterexample_02",
            "expected_decision": "admitted_pruned",
            "roots": ["initialize_App_02"],
            "units": {
                "App": _mk_inert_c("initialize_App_02", ["initialize_Init_Hub02"]),
                "Init_Hub02": _mk_inert_c("initialize_Init_Hub02", ["initialize_Init_HiddenEff02"]),
                "Init_HiddenEff02": _mk_effectful_c("initialize_Init_HiddenEff02", "lp_fx_02", [], "hidden02"),
            },
            "expected_pruned_units": ["Init_Hub02"],
            "expected_stdout_lines": ["FX:hidden02:boot=0"],
        },
        {
            "id": "03_order_preservation_Z_before_A",
            "category": "order_preservation",
            "expected_decision": "admitted_pruned",
            "roots": ["initialize_App_03"],
            "units": {
                "App": _mk_inert_c("initialize_App_03", ["initialize_Init_Hub03"]),
                "Init_Hub03": _mk_inert_c("initialize_Init_Hub03", ["initialize_Init_Z03", "initialize_Init_A03"]),
                "Init_Z03": _mk_effectful_c("initialize_Init_Z03", "lp_fx_z03", [], "Z"),
                "Init_A03": _mk_effectful_c("initialize_Init_A03", "lp_fx_a03", [], "A"),
            },
            "expected_pruned_units": ["Init_Hub03"],
            "expected_stdout_lines": ["FX:Z:boot=0", "FX:A:boot=0"],
        },
        {
            "id": "04_first_error_propagation",
            "category": "first_error",
            "expected_decision": "admitted_pruned",
            "roots": ["initialize_App_04"],
            "units": {
                "App": _mk_inert_c("initialize_App_04", ["initialize_Init_Hub04"]),
                "Init_Hub04": _mk_inert_c("initialize_Init_Hub04", ["initialize_Init_Fail04", "initialize_Init_After04"]),
                "Init_Fail04": _mk_effectful_c("initialize_Init_Fail04", "lp_fx_fail04", [], "fail_first", fail_code=3),
                "Init_After04": _mk_effectful_c("initialize_Init_After04", "lp_fx_after04", [], "must_not_run"),
            },
            "expected_pruned_units": ["Init_Hub04"],
            "expected_stdout_lines": ["FX:fail_first:boot=0"],
            "expected_exit_code": 3,
        },
        {
            "id": "05_shared_guard_repeated_roots",
            "category": "shared_guard",
            "expected_decision": "admitted_pruned",
            "roots": ["initialize_Init_Shared05", "initialize_Init_Shared05"],
            "units": {
                "App": _mk_inert_c("initialize_App_05", ["initialize_Init_Shared05"]),
                "Init_Shared05": _mk_inert_c("initialize_Init_Shared05", ["initialize_Init_Once05"]),
                "Init_Once05": _mk_effectful_c("initialize_Init_Once05", "lp_fx_once05", [], "once_only"),
            },
            "expected_pruned_units": ["Init_Shared05"],
            "expected_stdout_lines": ["FX:once_only:boot=0"],
        },
        {
            "id": "06_cycle_mutual_recursion_guard",
            "category": "cycle_guard",
            "expected_decision": "admitted_pruned",
            "roots": ["initialize_App_06"],
            "units": {
                "App": _mk_inert_c("initialize_App_06", ["initialize_Init_CycA06"]),
                "Init_CycA06": _mk_inert_c("initialize_Init_CycA06", ["initialize_Init_CycB06", "initialize_Init_Leaf06"]),
                "Init_CycB06": _mk_inert_c("initialize_Init_CycB06", ["initialize_Init_CycA06"]),
                "Init_Leaf06": _mk_effectful_c("initialize_Init_Leaf06", "lp_fx_leaf06", [], "cycle_leaf"),
            },
            "expected_pruned_units": ["Init_CycA06", "Init_CycB06"],
            "expected_stdout_lines": ["FX:cycle_leaf:boot=0"],
        },
        {
            "id": "07_inert_runtime_bootstrap",
            "category": "counterexample_07",
            "expected_decision": "admitted_pruned",
            "roots": ["initialize_App_07"],
            "units": {
                "App": _mk_inert_c("initialize_App_07", ["initialize_Init_Hub07"]),
                "Init_Hub07": _mk_inert_c("initialize_Init_Hub07", ["initialize_Init_Boot07", "initialize_Init_AfterBoot07"]),
                "Init_Boot07": _mk_inert_c("initialize_Init_Boot07", [], needs_rt_boot=True),
                "Init_AfterBoot07": _mk_effectful_c("initialize_Init_AfterBoot07", "lp_fx_07", [], "after_boot"),
            },
            "expected_pruned_units": ["Init_Hub07", "Init_Boot07"],
            "expected_stdout_lines": ["BOOT:rt", "FX:after_boot:boot=1"],
        },
        {
            "id": "08_four_phase_init_try",
            "category": "four_phase",
            "expected_decision": "admitted_pruned",
            "roots": ["initialize_App_08"],
            "units": {
                "App": _mk_inert_c("initialize_App_08", ["initialize_Init_Try08"]),
                "Init_Try08": (
                    _mk_inert_c("runtime_initialize_Init_Try08", [], needs_rt_boot=True)
                    + _mk_inert_c("builtin_initialize_Init_Try08", [])
                    + _mk_inert_c("meta_initialize_Init_Try08", [])
                    + _mk_inert_c(
                        "initialize_Init_Try08",
                        ["runtime_initialize_Init_Try08", "builtin_initialize_Init_Try08", "meta_initialize_Init_Try08"],
                    )
                ),
            },
            "expected_pruned_units": ["Init_Try08"],
            "expected_stdout_lines": ["BOOT:rt"],
        },
        {
            "id": "09_init_data_random_io_ref",
            "category": "io_ref_effectful",
            "expected_decision": "admitted_pruned",
            "roots": ["initialize_App_09"],
            "units": {
                "App": _mk_inert_c("initialize_App_09", ["initialize_Init_Data_Random09", "initialize_Init_Pure09"]),
                "Init_Data_Random09": _mk_effectful_c("initialize_Init_Data_Random09", "lp_init_rng09", [], "rng_ref"),
                "Init_Pure09": _mk_inert_c("initialize_Init_Pure09", []),
            },
            "expected_pruned_units": ["Init_Pure09"],
            "expected_stdout_lines": ["FX:rng_ref:boot=0"],
        },
        {
            "id": "10_ffi_extern_call_effectful",
            "category": "ffi_extern",
            "expected_decision": "admitted_pruned",
            "roots": ["initialize_App_10"],
            "units": {
                "App": _mk_inert_c("initialize_App_10", ["initialize_Init_Ffi10", "initialize_Init_Pure10"]),
                "Init_Ffi10": _mk_effectful_c("initialize_Init_Ffi10", "lp_ffi_init10", [], "ffi_ext"),
                "Init_Pure10": _mk_inert_c("initialize_Init_Pure10", []),
            },
            "expected_pruned_units": ["Init_Pure10"],
            "expected_stdout_lines": ["FX:ffi_ext:boot=0"],
        },
        {
            "id": "11_weak_common_whole_archive_lto",
            "category": "unsafe_link_modes",
            "expected_decision": "fallback_reference",
            "unsafe_modes": ["weak_def", "common_def", "whole_archive", "lto_bitcode"],
            "roots": ["initialize_App_11"],
            "units": {
                "App": _mk_inert_c("initialize_App_11", ["initialize_Init_Unsafe11"]),
                "Init_Unsafe11": _mk_inert_c("initialize_Init_Unsafe11", []),
            },
            "expected_pruned_units": [],
            "expected_stdout_lines": [],
        },
        {
            "id": "12_productive_inert_subset",
            "category": "productive_subset",
            "expected_decision": "admitted_pruned",
            "roots": ["initialize_App_12"],
            "units": {
                "App": _mk_inert_c("initialize_App_12", ["initialize_Init_Hub12"]),
                "Init_Hub12": _mk_inert_c(
                    "initialize_Init_Hub12",
                    ["initialize_Init_DeadA12", "initialize_Init_LiveEff12", "initialize_Init_DeadB12"],
                ),
                "Init_DeadA12": _mk_inert_c("initialize_Init_DeadA12", [], needs_rt_boot=True),
                "Init_DeadB12": _mk_inert_c("initialize_Init_DeadB12", []),
                "Init_LiveEff12": _mk_effectful_c("initialize_Init_LiveEff12", "lp_fx_12", [], "live12"),
            },
            "expected_pruned_units": ["Init_Hub12", "Init_DeadA12", "Init_DeadB12"],
            "expected_stdout_lines": ["BOOT:rt", "FX:live12:boot=1"],
        },
    ]

    manifest_cases: List[Dict[str, object]] = []
    for case in cases:
        cdir = out_dir / str(case["id"])
        cdir.mkdir(parents=True, exist_ok=True)
        unit_files: Dict[str, str] = {}
        for uname, utext in dict(case["units"]).items():  # type: ignore[arg-type]
            upath = cdir / f"{uname}.c"
            upath.write_text(str(utext), encoding="utf-8")
            unit_files[uname] = sha256_str(str(utext))

        # Write standalone driver main.c invoking roots in exact order
        roots = list(case["roots"])  # type: ignore[arg-type]
        decls = "\n".join(f"extern lean_object* {r}(uint8_t builtin);" for r in dict.fromkeys(roots))
        calls = "\n".join(
            f"  res = {r}(0);\n  if (lean_io_result_is_error(res)) return res->code ? res->code : 1;\n  lean_dec_ref(res);"
            for r in roots
        )
        driver_c = (
            "#include <lean/lean.h>\n"
            f"{decls}\n"
            "int main(void) {\n"
            "  lean_object* res;\n"
            f"{calls}\n"
            "  return 0;\n"
            "}\n"
        )
        (cdir / "driver.c").write_text(driver_c, encoding="utf-8")

        manifest_cases.append({
            "id": case["id"],
            "category": case["category"],
            "expected_decision": case["expected_decision"],
            "roots": roots,
            "unit_sha256s": unit_files,
            "expected_pruned_units": case["expected_pruned_units"],
            "expected_stdout_lines": case["expected_stdout_lines"],
            "expected_exit_code": case.get("expected_exit_code", 0),
        })

    manifest = {
        "schema": "lakeport-init-diff-corpus/2",
        "planner_version": "vd-nfie/2",
        "parser_version": "lean435-init-c-parser/3",
        "compiled_execution_status": "UNRUN_IN_SOURCE_ONLY_LANE",
        "case_count": len(manifest_cases),
        "cases": manifest_cases,
    }
    manifest_path = out_dir / "corpus_manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return manifest


def verify_prototype_agrees_with_corpus_cases(out_dir: pathlib.Path) -> Dict[str, str]:
    """
    Run the existing pure-Python prototype parser/3 over every materialized C unit in the
    12-case corpus to confirm parser classification parity (zero compiler invocations).
    """
    manifest = json.loads((out_dir / "corpus_manifest.json").read_text(encoding="utf-8"))
    summary: Dict[str, str] = {}
    for case in manifest["cases"]:
        cid = case["id"]
        cdir = out_dir / cid
        for uname in case["unit_sha256s"].keys():
            ctext = (cdir / f"{uname}.c").read_text(encoding="utf-8")
            parsed = proto.parse_generated_c_unit(ctext, f"{uname}.c")
            if parsed.has_forbidden_ctor_or_asm:
                raise AssertionError(
                    f"Corpus unit {cid}/{uname}.c unexpectedly failed parser/3: {parsed.forbidden_reason}"
                )
            if not parsed.inits:
                raise AssertionError(f"Corpus unit {cid}/{uname}.c parsed zero initializers")
        summary[cid] = f"parsed_{len(case['unit_sha256s'])}_units"
    return summary


def verify_historical_patches_untouched() -> Dict[str, str]:
    verified: Dict[str, str] = {}
    for path_str, expected_sha in HISTORICAL_PATCH_DIGESTS.items():
        p = pathlib.Path(path_str)
        if not p.is_file():
            raise FileNotFoundError(f"Historical patch missing: {p}")
        got = sha256_bytes(p.read_bytes())
        if got != expected_sha:
            raise AssertionError(f"Historical patch modified: {p} expected {expected_sha}, got {got}")
        verified[p.name] = got
    return verified
