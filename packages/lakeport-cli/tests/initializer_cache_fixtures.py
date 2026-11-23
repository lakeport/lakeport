#!/usr/bin/env python3
"""
Initializer-cache identity/corruption repair fixtures & lightweight harness.

Modes:
  --self-test --patch <path> --out-dir <disk-dir>
      Lightweight verification ONLY (zero Lean/C/emcc/full-archive llvm-nm builds):
      1. Verifies Lean patch integrity (`git apply --check`, SHA-256, ownership boundary,
         zero forbidden proof shortcuts, zero `/dev/shm` targets).
      2. Extracts patched `NativeOpt.appleInitTreeshakeShellLines` in-memory, verifies
         POSIX shell syntax (`sh -n`), and runs standalone `/usr/bin/awk` against
         positive + negative synthetic `.nm` fixtures.
         NOTE: This exercises ONLY the extracted POSIX sh/awk boundary on Linux; it is
         NOT compiled Lean verification and NOT macOS/Mach-O acceptance.
      3. Materializes the 7-case differential initializer C fixture corpus and the
         cache-tamper binary/TSV fixture corpus under `<out-dir>` (uncompiled).
      4. Emits `<out-dir>/self-test-receipt.json` with explicit `UNRUN` gates.

  --run-differential --cc <cc> --ar <ar> --nm <nm> --out-dir <disk-dir> --awk-script <path>
      FOR FUTURE GUARDED COMPILE/TEST WAVE ONLY (never invoked by --self-test):
      Compiles and runs the 7 differential C initializer fixtures comparing pruned vs
      unpruned behavior (side effects, sibling order, reentrancy, error propagation,
      cycles, Lean 4.35 `runtime_initialize_*`, and documented boundary cases).
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Dict, List, Tuple


FORBIDDEN_PATCH_PATHS = (
    "packages/lakeport-cli/src/LakeportCli/Setup.lean",
    "packages/lakeport-cli/src/LakeportCli/Toolchain.lean",
    "packages/lakeport-cli/src/LakeportCli/ProofAudit.lean",
    "packages/lakeport-cli/src/LakeportCli/Build/LeanCompile.lean",
    "packages/lakeport-cli/build.sh",
    "runtime-bundle-contract.json",
)

ALLOWED_PATCH_PREFIXES = (
    "packages/lakeport-cli/src/LakeportCli/WasmCache.lean",
    "packages/lakeport-cli/src/LakeportCli/NativeOpt.lean",
    "packages/lakeport-cli/src/LakeportCli/DesktopPackager.lean",
    "packages/lakeport-cli/tests/",
)

FORBIDDEN_PROOF_TOKENS = (
    "axiom",
    "unsafe",
    "sorry",
    "sorryAx",
    "admit",
    "native_decide",
    "implemented_by",
    "trustCompiler",
    "ofReduceBool",
)


def lean_lexical_views(source: str) -> Tuple[str, str]:
    """Return code and comment-free text for supplementary source linting.

    Preserve positions/newlines, nested comments, and interpolation expressions.
    This is not Lean parsing, macro expansion, or kernel proof admission.
    """
    code, no_comments = list(source), list(source)
    n = len(source)

    def mask(start: int, end: int, *, comment: bool = False) -> None:
        for k in range(start, end):
            if source[k] != "\n":
                code[k] = " "
                if comment:
                    no_comments[k] = " "

    def walk(i: int, interpolation: bool = False) -> int:
        while i < n:
            if interpolation and source[i] == "}":
                return i + 1
            if source.startswith("--", i):
                end = source.find("\n", i)
                end = n if end < 0 else end
                mask(i, end, comment=True)
                i = end
            elif source.startswith("/-", i):
                start, depth = i, 1
                i += 2
                while i < n and depth:
                    if source.startswith("/-", i):
                        depth += 1
                        i += 2
                    elif source.startswith("-/", i):
                        depth -= 1
                        i += 2
                    else:
                        i += 1
                if depth:
                    raise AssertionError("Unterminated Lean block comment")
                mask(start, i, comment=True)
            elif source[i] == "r" and (i == 0 or not (source[i - 1].isalnum() or source[i - 1] == "_")) and (raw := re.match(r'r(#+)?"', source[i:])):
                marker = '"' + (raw.group(1) or "")
                end = source.find(marker, i + len(raw.group(0)))
                if end < 0:
                    raise AssertionError("Unterminated Lean raw string")
                end += len(marker)
                mask(i, end)
                i = end
            elif source[i] == '"':
                j = i - 1
                while j >= 0 and no_comments[j].isspace():
                    j -= 1
                interpolated = j >= 0 and no_comments[j] == "!"
                mask(i, i + 1)
                i += 1
                while i < n:
                    if source[i] == "\\":
                        mask(i, min(n, i + 2))
                        i += 2
                    elif source[i] == '"':
                        mask(i, i + 1)
                        i += 1
                        break
                    elif interpolated and source.startswith(("{{", "}}"), i):
                        mask(i, i + 2)
                        i += 2
                    elif interpolated and source[i] == "{":
                        i = walk(i + 1, True)
                    else:
                        mask(i, i + 1)
                        i += 1
                else:
                    raise AssertionError("Unterminated Lean string")
            elif source[i] == "'" and (char := re.match(r"'(?:\\(?:u\{[0-9a-fA-F]+\}|.)|[^'\\\n])'", source[i:])):
                end = i + len(char.group(0))
                mask(i, end)
                i = end
            elif interpolation and source[i] == "{":
                i = walk(i + 1, True)
            else:
                i += 1
        if interpolation:
            raise AssertionError("Unterminated Lean interpolation expression")
        return i

    walk(0)
    return "".join(code), "".join(no_comments)


def assert_not_dev_shm(path: Path) -> None:
    raw = str(path)
    resolved = str(path.resolve())
    for candidate in (raw, resolved):
        if candidate == "/dev/shm" or candidate.startswith("/dev/shm/"):
            raise ValueError(f"Refusing /dev/shm path: {path}")



def owned_output_path(root: Path, path: Path) -> Path:
    assert_not_dev_shm(path)
    resolved_root, resolved = root.resolve(), path.resolve()
    if resolved != resolved_root and resolved_root not in resolved.parents:
        raise ValueError("output escapes owned task directory: " + str(path))
    return path


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def parse_patch_files_and_added_lines(patch_text: str) -> Tuple[List[str], List[Tuple[str, str]]]:
    files: List[str] = []
    added: List[Tuple[str, str]] = []
    cur_file = ""
    for line in patch_text.splitlines():
        if line.startswith("diff --git "):
            m = re.match(r"^diff --git a/(.+?) b/(.+?)$", line)
            if not m or not all(re.fullmatch(r"[A-Za-z0-9_./-]+", p) for p in m.groups()):
                raise AssertionError("Unsupported patch filename syntax in scoped recipe audit")
            if m.group(1) != m.group(2):
                raise AssertionError("Patch renames/copies are unsupported in scoped recipe audit")
            cur_file = m.group(2)
            files.append(cur_file)
        elif line.startswith("+") and not line.startswith("+++ "):
            added.append((cur_file, line[1:]))
    return files, added


def audit_patch(repo_root: Path, patch_path: Path) -> Dict[str, object]:
    if not patch_path.is_file():
        raise FileNotFoundError(f"Patch file not found: {patch_path}")
    patch_text = patch_path.read_text(encoding="utf-8")
    patch_sha = sha256_file(patch_path)
    files, _added = parse_patch_files_and_added_lines(patch_text)

    if not files:
        raise AssertionError("Patch modifies zero files")

    for f in files:
        if Path(f).is_absolute() or ".." in Path(f).parts:
            raise AssertionError(f"Patch path escapes ownership boundary: {f}")
        for bad in FORBIDDEN_PATCH_PATHS:
            if f == bad or f.endswith("/" + bad):
                raise AssertionError(f"Patch touches forbidden path: {f}")
        if not any(f == p or (p.endswith("/") and f.startswith(p)) for p in ALLOWED_PATCH_PREFIXES):
            raise AssertionError(f"Patch touches path outside ownership boundary: {f}")

    # Reconstruct whole files: comment state must not leak across files/hunks.
    shortcut_hits: List[str] = []
    dev_shm_hits: List[str] = []
    for f in files:
        if not f.endswith(".lean"):
            continue
        path = repo_root.resolve() / f
        if path.resolve() != path.absolute():
            raise AssertionError(f"Symlinked patch source: {f}")
        base = path.read_text(encoding="utf-8") if path.exists() else ""
        reconstructed = apply_unified_diff_in_memory(base, patch_text, f)
        code_part, comment_free = lean_lexical_views(reconstructed)
        if "/dev/shm" in comment_free:
            dev_shm_hits.append(f)
        for tok in FORBIDDEN_PROOF_TOKENS:
            if re.search(rf"\b{re.escape(tok)}\b", code_part):
                shortcut_hits.append(f"{f}: {tok}")

    if shortcut_hits:
        raise AssertionError(f"Forbidden proof shortcuts found in patch: {shortcut_hits[:5]}")
    if dev_shm_hits:
        raise AssertionError(f"Forbidden /dev/shm reference found in patch: {dev_shm_hits[:5]}")

    check_proc = subprocess.run(
        ["git", "-C", str(repo_root), "apply", "--check", str(patch_path)],
        capture_output=True,
        text=True,
    )
    if check_proc.returncode != 0:
        raise AssertionError(f"git apply --check failed: {check_proc.stderr.strip()}")

    return {
        "patch_path": str(patch_path),
        "patch_sha256": patch_sha,
        "files": files,
        "git_apply_check": "PASS",
        "forbidden_proof_shortcuts": 0,
        "dev_shm_references": 0,
        "source_lint_scope": "Reconstructed Lean files; supplementary lexical check, not macro elaboration or kernel admission",
    }


def unescape_lean_string_literal(body: str) -> str:
    """Decode a single-line Lean string literal body (after stripping outer quotes)."""
    out: List[str] = []
    i = 0
    n = len(body)
    while i < n:
        ch = body[i]
        if ch == "\\" and i + 1 < n:
            nxt = body[i + 1]
            if nxt == '"':
                out.append('"')
            elif nxt == "\\":
                out.append("\\")
            elif nxt == "n":
                out.append("\n")
            elif nxt == "t":
                out.append("\t")
            elif nxt == "r":
                out.append("\r")
            elif nxt == "{":
                out.append("{")
            else:
                out.append("\\" + nxt)
            i += 2
        else:
            out.append(ch)
            i += 1
    return "".join(out)


def apply_unified_diff_in_memory(base_text: str, patch_text: str, target_relpath: str) -> str:
    """Apply all unified-diff hunks for `target_relpath` onto `base_text` purely in memory."""
    hunks: List[Tuple[int, int, List[str]]] = []
    in_target = False
    cur_hunk: Tuple[int, int, List[str]] | None = None

    for raw in patch_text.splitlines():
        if raw.startswith("diff --git "):
            if cur_hunk is not None:
                hunks.append(cur_hunk)
                cur_hunk = None
            in_target = raw.endswith(" b/" + target_relpath)
            continue
        if not in_target:
            continue
        if raw.startswith("@@ "):
            if cur_hunk is not None:
                hunks.append(cur_hunk)
            m = re.match(r"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@", raw)
            if not m:
                raise AssertionError(f"Malformed hunk header: {raw}")
            old_start = int(m.group(1))
            old_count = int(m.group(2)) if m.group(2) is not None else 1
            cur_hunk = (old_start, old_count, [])
            continue
        if cur_hunk is not None:
            if raw.startswith((" ", "+", "-")):
                cur_hunk[2].append(raw)
            elif raw == r"\ No newline at end of file":
                continue

    if cur_hunk is not None:
        hunks.append(cur_hunk)
    if not hunks:
        raise AssertionError(f"No patch hunks found for {target_relpath}")

    base_lines = base_text.splitlines()
    out_lines: List[str] = []
    cursor = 0  # 0-based index into base_lines
    for old_start, _old_count, hunk_lines in hunks:
        start_idx = max(0, old_start - 1)
        if start_idx < cursor:
            raise AssertionError(f"Overlapping hunks for {target_relpath}")
        out_lines.extend(base_lines[cursor:start_idx])
        idx = start_idx
        for hl in hunk_lines:
            tag = hl[0]
            body = hl[1:]
            if tag == " ":
                if idx >= len(base_lines) or base_lines[idx] != body:
                    raise AssertionError(f"Context mismatch at line {idx + 1} in {target_relpath}")
                out_lines.append(body)
                idx += 1
            elif tag == "-":
                if idx >= len(base_lines) or base_lines[idx] != body:
                    raise AssertionError(f"Delete mismatch at line {idx + 1} in {target_relpath}")
                idx += 1
            elif tag == "+":
                out_lines.append(body)
        cursor = idx
    out_lines.extend(base_lines[cursor:])
    return "\n".join(out_lines) + "\n"


def extract_patched_apple_shell_from_patch(repo_root: Path, patch_path: Path) -> Tuple[str, str]:
    """
    Reconstruct the complete patched `NativeOpt.lean` in memory and extract
    `appleInitTreeshakeShellLines` shell + AWK text (does not mutate repo or invoke Lean).
    """
    rel = "packages/lakeport-cli/src/LakeportCli/NativeOpt.lean"
    base_text = (repo_root / rel).read_text(encoding="utf-8")
    patch_text = patch_path.read_text(encoding="utf-8")
    patched_native_opt = apply_unified_diff_in_memory(base_text, patch_text, rel)

    return extract_apple_shell_from_source(patched_native_opt)


def extract_apple_shell_from_source(patched_native_opt: str) -> Tuple[str, str]:
    in_apple_fn = False
    shell_lines: List[str] = []

    for content in patched_native_opt.splitlines():
        if "def appleInitTreeshakeShellLines" in content:
            in_apple_fn = True
            continue
        if in_apple_fn:
            stripped = content.strip()
            if stripped == "]":
                break
            m_interp = re.match(r'^s!"(.*)",?$', stripped)
            m_plain = re.match(r'^"(.*)",?$', stripped)
            if m_interp:
                line = unescape_lean_string_literal(m_interp.group(1))
                line = line.replace("{i}", "  ").replace("{workVar}", "$WORK").replace("{cOptFlag}", "-Oz")
                shell_lines.append(line)
            elif m_plain:
                line = unescape_lean_string_literal(m_plain.group(1))
                shell_lines.append(line)

    if not shell_lines:
        raise AssertionError("Failed to extract appleInitTreeshakeShellLines from patched NativeOpt.lean")

    full_shell = (
        "#!/bin/sh\nset -eu\n"
        'WORK="/tmp/work"\nNM="nm"\nCLANG="clang"\nTARGET="arm64-apple-macos13"\n'
        'SDK_PATH="/sdk"\nLEAN_INC_FLAGS="-I/inc"\nCORE_OBJS="core.o"\nGEN_OBJS="gen.o"\n'
        'FW_ARCHIVE="fw.a"\nA_STD="std.a"\nA_INIT="init.a"\nA_LEANRT="leanrt.a"\n'
        + "\n".join(shell_lines)
        + "\n"
    )

    awk_lines: List[str] = []
    in_awk = False
    for ln in shell_lines:
        if "<<'AWKEOF'" in ln:
            in_awk = True
            continue
        if in_awk:
            if ln.strip() == "AWKEOF":
                break
            awk_lines.append(ln)

    if not awk_lines:
        raise AssertionError("Failed to extract embedded treeshake.awk from appleInitTreeshakeShellLines")

    return full_shell, "\n".join(awk_lines) + "\n"


def run_apple_awk_boundary_checks(repo_root: Path, patch_path: Path, out_dir: Path) -> Dict[str, object]:
    awk_dir = owned_output_path(out_dir, out_dir / "apple-awk-fixtures")
    if awk_dir.exists():
        shutil.rmtree(awk_dir)
    awk_dir.mkdir(parents=True)

    full_shell, awk_src = extract_patched_apple_shell_from_patch(repo_root, patch_path)
    sh_file = awk_dir / "apple_treeshake_extracted.sh"
    awk_file = awk_dir / "treeshake.awk"
    sh_file.write_text(full_shell, encoding="utf-8")
    awk_file.write_text(awk_src, encoding="utf-8")

    # 1. Verify POSIX sh syntax with `sh -n`
    sh_check = subprocess.run(["sh", "-n", str(sh_file)], capture_output=True, text=True)
    if sh_check.returncode != 0:
        raise AssertionError(f"Extracted Apple shell failed sh -n: {sh_check.stderr}")

    # Verify zero silent `|| true` in extracted shell
    if "|| true" in full_shell:
        raise AssertionError("Extracted Apple shell still contains silent `|| true`")

    def write_case(case_name: str, files: Dict[str, str]) -> Path:
        cdir = awk_dir / case_name
        cdir.mkdir(parents=True, exist_ok=True)
        for name, body in files.items():
            (cdir / name).write_text(body, encoding="utf-8")
        return cdir

    def run_awk(cdir: Path) -> subprocess.CompletedProcess[str]:
        env = dict(os.environ)
        env["LC_ALL"] = "C"
        return subprocess.run(
            ["awk", "-v", f"dir={cdir}", "-f", str(awk_file), "/dev/null"],
            capture_output=True,
            text=True,
            env=env,
        )

    # Case A: Valid Mach-O prefixed symbols, Lean 4.35 runtime_initialize_*, dead cycle -> live
    valid_files = {
        "leanrt.nm": "leanrt.o:\n_lean_mark_mt T 0 10\n",
        "init.nm": (
            "Init_Core.o:\n"
            "_initialize_Init_Core T 0 10\n"
            "_runtime_initialize_Init_Core T 10 10\n"
            "_lean_mark_mt U\n"
            "Init_Dead.o:\n"
            "_initialize_Init_Dead T 0 10\n"
            "_runtime_initialize_Init_Dead T 10 10\n"
            "_initialize_Init_Core U\n"
            "_runtime_initialize_Init_Core U\n"
            "Init.o:\n"
            "_initialize_Init T 0 10\n"
            "_runtime_initialize_Init T 10 10\n"
            "_initialize_Init_Dead U\n"
            "_runtime_initialize_Init_Dead U\n"
        ),
        "std.nm": (
            "Std_Live.o:\n"
            "_initialize_Std_Live T 0 10\n"
            "_l_std_live T 10 10\n"
            "Std.o:\n"
            "_initialize_Std T 0 10\n"
            "_initialize_Std_Live U\n"
        ),
        "fw.nm": (
            "Fw_LiveC.o:\n"
            "_runtime_initialize_Fw_LiveC T 0 10\n"
            "_l_fw_live_c T 10 10\n"
            "Fw_DeadA.o:\n"
            "_runtime_initialize_Fw_DeadA T 0 10\n"
            "_runtime_initialize_Fw_DeadB U\n"
            "Fw_DeadB.o:\n"
            "_runtime_initialize_Fw_DeadB T 0 10\n"
            "_runtime_initialize_Fw_DeadA U\n"
            "_runtime_initialize_Fw_LiveC U\n"
        ),
        "app.nm": (
            "app.o:\n"
            "_main T 0 10\n"
            "_l_std_live U\n"
            "_l_fw_live_c U\n"
            "_initialize_Init U\n"
            "_runtime_initialize_Init U\n"
            "_initialize_Std U\n"
            "_runtime_initialize_Fw_DeadA U\n"
        ),
    }
    c_valid = write_case("valid_four_prefix_and_cycle", valid_files)
    r1 = run_awk(c_valid)
    if r1.returncode != 0:
        raise AssertionError(f"Apple AWK failed on valid case: {r1.stderr}")
    r2 = run_awk(c_valid)
    if r1.stdout != r2.stdout:
        raise AssertionError("Apple AWK output is non-deterministic across runs")
    expected_snippets = [
        "res = runtime_initialize_Fw_LiveC(builtin);",
        "res = runtime_initialize_Init_Core(builtin);",
        "res = initialize_Init_Core(builtin);",
        "res = initialize_Std_Live(builtin);",
        "static uint8_t _G_lpts_runtime_initialize_Fw_DeadA = 0;",
    ]
    for snip in expected_snippets:
        if snip not in r1.stdout:
            raise AssertionError(f"Apple AWK output missing expected snippet {snip!r}:\n{r1.stdout}")
    if "Sound" in r1.stdout:
        raise AssertionError("Apple AWK output still contains unsupported 'Sound' claim")

    # Negative cases: all MUST fail closed with non-zero exit code
    neg_cases = {
        "rejects_malformed_symtype": {**valid_files, "init.nm": "Init_Core.o:\n_initialize_Init_Core 99 0 10\n"},
        "rejects_empty_nm_file": {**valid_files, "init.nm": "\n   \n"},
        "rejects_unsafe_c_ident": {**valid_files, "fw.nm": 'Fw_Bad.o:\n_initialize_evil;system("x") T 0 10\n'},
        "rejects_too_many_tokens": {**valid_files, "std.nm": "Std.o:\n_initialize_Std T 0 10 EXTRA_TOKEN\n"},
        "rejects_empty_member_header": {**valid_files, "app.nm": ":\n_main T 0 10\n"},
    }
    neg_results: Dict[str, int] = {}
    for name, files in neg_cases.items():
        cdir = write_case(name, files)
        res = run_awk(cdir)
        if res.returncode == 0:
            raise AssertionError(f"Apple AWK unexpectedly succeeded on negative case {name}:\n{res.stdout}")
        neg_results[name] = res.returncode

    return {
        "scope_warning": "Standalone Linux sh -n and POSIX awk harness ONLY; NOT compiled Lean and NOT macOS/Mach-O acceptance.",
        "sh_syntax_check": "PASS",
        "valid_four_prefix_and_cycle": "PASS",
        "determinism_repeat_check": "PASS",
        "negative_fail_closed_cases": neg_results,
        "generated_c_sha256": hashlib.sha256(r1.stdout.encode("utf-8")).hexdigest(),
    }


def materialize_differential_corpus(out_dir: Path) -> Dict[str, object]:
    """
    Write the 7 self-contained C differential fixture scenarios to `<out_dir>/differential-corpus/`.
    Pure file generation in --self-test mode (NO C compiler invoked).
    """
    corpus_dir = owned_output_path(out_dir, out_dir / "differential-corpus")
    if corpus_dir.exists():
        shutil.rmtree(corpus_dir)
    corpus_dir.mkdir(parents=True)

    # Minimal compatible mock lean.h for standalone C differential runs in future guarded wave
    mock_lean_h = """#ifndef LAKEPORT_DIFF_MOCK_LEAN_H
#define LAKEPORT_DIFF_MOCK_LEAN_H
#include <stdint.h>
#include <stdio.h>

typedef struct {
  int is_error;
  int code;
} lean_object;

static lean_object LP_OK_OBJ = {0, 0};
static lean_object LP_ERR_OBJ = {1, 42};

static inline lean_object* lean_box(uintptr_t v) { (void)v; return &LP_OK_OBJ; }
static inline lean_object* lean_io_result_mk_ok(lean_object* o) { (void)o; return &LP_OK_OBJ; }
static inline lean_object* lean_io_result_mk_error(int code) { LP_ERR_OBJ.code = code; return &LP_ERR_OBJ; }
static inline int lean_io_result_is_error(lean_object* r) { return r && r->is_error; }
static inline void lean_dec_ref(lean_object* r) { (void)r; }

void lp_trace(const char* event);
#endif
"""
    inc_dir = corpus_dir / "include" / "lean"
    inc_dir.mkdir(parents=True)
    (inc_dir / "lean.h").write_text(mock_lean_h, encoding="utf-8")

    # Common trace harness
    trace_c = """#include <stdio.h>
void lp_trace(const char* event) {
  printf("TRACE:%s\\n", event);
}
"""
    (corpus_dir / "trace_runtime.c").write_text(trace_c, encoding="utf-8")

    scenarios: List[Dict[str, object]] = [
        {
            "id": "01_live_closure_side_effect",
            "category": "must_match_pruned_vs_unpruned",
            "description": "Live module reached via non-init symbol runs initializer side effect identically in pruned and unpruned builds.",
            "files": {
                "lib_live.c": (
                    '#include <lean/lean.h>\n'
                    'static uint8_t _G = 0;\n'
                    'static int g_val = 0;\n'
                    'lean_object* initialize_Std_Live(uint8_t builtin) {\n'
                    '  (void)builtin; if (_G) return lean_io_result_mk_ok(lean_box(0)); _G = 1;\n'
                    '  g_val = 77; lp_trace("init:Std_Live");\n'
                    '  return lean_io_result_mk_ok(lean_box(0));\n'
                    '}\n'
                    'int l_std_live_read(void) { return g_val; }\n'
                ),
                "lib_dead.c": (
                    '#include <lean/lean.h>\n'
                    'lean_object* initialize_Std_Dead(uint8_t builtin) {\n'
                    '  (void)builtin; lp_trace("init:Std_Dead_SHOULD_BE_PRUNED");\n'
                    '  return lean_io_result_mk_ok(lean_box(0));\n'
                    '}\n'
                ),
                "lib_agg.c": (
                    '#include <lean/lean.h>\n'
                    'lean_object* initialize_Std_Live(uint8_t);\n'
                    'lean_object* initialize_Std_Dead(uint8_t);\n'
                    'lean_object* initialize_Std(uint8_t builtin) {\n'
                    '  lean_object* r = initialize_Std_Live(builtin);\n'
                    '  if (lean_io_result_is_error(r)) return r; lean_dec_ref(r);\n'
                    '  return initialize_Std_Dead(builtin);\n'
                    '}\n'
                ),
                "app.c": (
                    '#include <lean/lean.h>\n'
                    'lean_object* initialize_Std(uint8_t);\n'
                    'int l_std_live_read(void);\n'
                    'int main(void) {\n'
                    '  lean_object* r = initialize_Std(1);\n'
                    '  if (lean_io_result_is_error(r)) return 2;\n'
                    '  printf("VAL:%d\\n", l_std_live_read());\n'
                    '  return l_std_live_read() == 77 ? 0 : 1;\n'
                    '}\n'
                ),
            },
        },
        {
            "id": "02_initializer_only_dep_boundary",
            "category": "documented_soundness_boundary",
            "description": (
                "Explicit soundness boundary witness: module B has a side-effecting initializer referenced ONLY "
                "from dead aggregator A (zero non-init symbol reference from app). Unpruned runs B's side effect; "
                "symbol-liveness pruning omits B. Demonstrates why symbol-liveness alone is NOT a universal proof "
                "of arbitrary initializer side-effect equivalence."
            ),
            "files": {
                "lib_side_effect_only.c": (
                    '#include <lean/lean.h>\n'
                    'lean_object* initialize_Init_SideEffectOnly(uint8_t builtin) {\n'
                    '  (void)builtin; lp_trace("boundary:side_effect_only_init");\n'
                    '  return lean_io_result_mk_ok(lean_box(0));\n'
                    '}\n'
                ),
                "lib_agg.c": (
                    '#include <lean/lean.h>\n'
                    'lean_object* initialize_Init_SideEffectOnly(uint8_t);\n'
                    'lean_object* initialize_Init(uint8_t builtin) {\n'
                    '  return initialize_Init_SideEffectOnly(builtin);\n'
                    '}\n'
                ),
                "app.c": (
                    '#include <lean/lean.h>\n'
                    'lean_object* initialize_Init(uint8_t);\n'
                    'int main(void) {\n'
                    '  lean_object* r = initialize_Init(1);\n'
                    '  return lean_io_result_is_error(r) ? 1 : 0;\n'
                    '}\n'
                ),
            },
        },
        {
            "id": "03_sibling_order_and_reentrancy",
            "category": "must_match_idempotence_and_order_observation",
            "description": "Dead aggregator forwarding to two live siblings (LiveA, LiveB) called twice verifies _G_lpts_* reentrancy guard and records deterministic lexicographic sibling order vs source order.",
            "files": {
                "lib_live_a.c": (
                    '#include <lean/lean.h>\n'
                    'static uint8_t _G = 0;\n'
                    'lean_object* initialize_Std_LiveA(uint8_t b) {\n'
                    '  (void)b; if (_G) return lean_io_result_mk_ok(lean_box(0)); _G = 1;\n'
                    '  lp_trace("init:LiveA"); return lean_io_result_mk_ok(lean_box(0));\n'
                    '}\n'
                    'int l_live_a(void) { return 1; }\n'
                ),
                "lib_live_b.c": (
                    '#include <lean/lean.h>\n'
                    'static uint8_t _G = 0;\n'
                    'lean_object* initialize_Std_LiveB(uint8_t b) {\n'
                    '  (void)b; if (_G) return lean_io_result_mk_ok(lean_box(0)); _G = 1;\n'
                    '  lp_trace("init:LiveB"); return lean_io_result_mk_ok(lean_box(0));\n'
                    '}\n'
                    'int l_live_b(void) { return 2; }\n'
                ),
                "lib_agg.c": (
                    '#include <lean/lean.h>\n'
                    'lean_object* initialize_Std_LiveA(uint8_t);\n'
                    'lean_object* initialize_Std_LiveB(uint8_t);\n'
                    'lean_object* initialize_Std(uint8_t b) {\n'
                    '  lean_object* r = initialize_Std_LiveA(b);\n'
                    '  if (lean_io_result_is_error(r)) return r; lean_dec_ref(r);\n'
                    '  return initialize_Std_LiveB(b);\n'
                    '}\n'
                ),
                "app.c": (
                    '#include <lean/lean.h>\n'
                    'lean_object* initialize_Std(uint8_t);\n'
                    'int l_live_a(void); int l_live_b(void);\n'
                    'int main(void) {\n'
                    '  initialize_Std(1); initialize_Std(1);\n'
                    '  return (l_live_a() + l_live_b() == 3) ? 0 : 1;\n'
                    '}\n'
                ),
            },
        },
        {
            "id": "04_init_error_propagation",
            "category": "must_match_pruned_vs_unpruned",
            "description": "Error returned by live initializer behind dead forwarding aggregator must short-circuit and propagate identical error code.",
            "files": {
                "lib_fail.c": (
                    '#include <lean/lean.h>\n'
                    'lean_object* initialize_Std_A_Fail(uint8_t b) {\n'
                    '  (void)b; lp_trace("init:A_Fail"); return lean_io_result_mk_error(99);\n'
                    '}\n'
                    'int l_fail_sym(void) { return 1; }\n'
                ),
                "lib_after.c": (
                    '#include <lean/lean.h>\n'
                    'lean_object* initialize_Std_B_After(uint8_t b) {\n'
                    '  (void)b; lp_trace("init:B_After_UNREACHABLE"); return lean_io_result_mk_ok(lean_box(0));\n'
                    '}\n'
                    'int l_after_sym(void) { return 2; }\n'
                ),
                "lib_agg.c": (
                    '#include <lean/lean.h>\n'
                    'lean_object* initialize_Std_A_Fail(uint8_t);\n'
                    'lean_object* initialize_Std_B_After(uint8_t);\n'
                    'lean_object* initialize_Std(uint8_t b) {\n'
                    '  lean_object* r = initialize_Std_A_Fail(b);\n'
                    '  if (lean_io_result_is_error(r)) return r; lean_dec_ref(r);\n'
                    '  return initialize_Std_B_After(b);\n'
                    '}\n'
                ),
                "app.c": (
                    '#include <lean/lean.h>\n'
                    'lean_object* initialize_Std(uint8_t);\n'
                    'int l_fail_sym(void); int l_after_sym(void);\n'
                    'int main(void) {\n'
                    '  lean_object* r = initialize_Std(1);\n'
                    '  (void)l_fail_sym(); (void)l_after_sym();\n'
                    '  printf("ERR:%d:%d\\n", lean_io_result_is_error(r), r->code);\n'
                    '  return (lean_io_result_is_error(r) && r->code == 99) ? 0 : 1;\n'
                    '}\n'
                ),
            },
        },
        {
            "id": "05_shared_aggregator_cycle",
            "category": "must_match_pruned_vs_unpruned",
            "description": "Cyclic dead aggregators (AggA <-> AggB -> LiveX) terminate cleanly and run LiveX once.",
            "files": {
                "lib_live_x.c": (
                    '#include <lean/lean.h>\n'
                    'static uint8_t _G = 0;\n'
                    'lean_object* initialize_Closure_LiveX(uint8_t b) {\n'
                    '  (void)b; if (_G) return lean_io_result_mk_ok(lean_box(0)); _G = 1;\n'
                    '  lp_trace("init:LiveX"); return lean_io_result_mk_ok(lean_box(0));\n'
                    '}\n'
                    'int l_live_x(void) { return 5; }\n'
                ),
                "lib_agg_a.c": (
                    '#include <lean/lean.h>\n'
                    'static uint8_t _G = 0;\n'
                    'lean_object* initialize_Closure_AggB(uint8_t);\n'
                    'lean_object* initialize_Closure_AggA(uint8_t b) {\n'
                    '  if (_G) return lean_io_result_mk_ok(lean_box(0)); _G = 1;\n'
                    '  return initialize_Closure_AggB(b);\n'
                    '}\n'
                ),
                "lib_agg_b.c": (
                    '#include <lean/lean.h>\n'
                    'static uint8_t _G = 0;\n'
                    'lean_object* initialize_Closure_AggA(uint8_t);\n'
                    'lean_object* initialize_Closure_LiveX(uint8_t);\n'
                    'lean_object* initialize_Closure_AggB(uint8_t b) {\n'
                    '  if (_G) return lean_io_result_mk_ok(lean_box(0)); _G = 1;\n'
                    '  lean_object* r = initialize_Closure_AggA(b);\n'
                    '  if (lean_io_result_is_error(r)) return r; lean_dec_ref(r);\n'
                    '  return initialize_Closure_LiveX(b);\n'
                    '}\n'
                ),
                "app.c": (
                    '#include <lean/lean.h>\n'
                    'lean_object* initialize_Closure_AggA(uint8_t);\n'
                    'int l_live_x(void);\n'
                    'int main(void) {\n'
                    '  lean_object* r = initialize_Closure_AggA(1);\n'
                    '  return (!lean_io_result_is_error(r) && l_live_x() == 5) ? 0 : 1;\n'
                    '}\n'
                ),
            },
        },
        {
            "id": "06_lean435_module_runtime_init",
            "category": "must_match_pruned_vs_unpruned",
            "description": "Lean 4.35 `module`-system `runtime_initialize_*` chain verifies newly repaired 4-prefix forwarding.",
            "files": {
                "lib_rt_live.c": (
                    '#include <lean/lean.h>\n'
                    'static uint8_t _G = 0;\n'
                    'static int g_rt = 0;\n'
                    'lean_object* runtime_initialize_Closure_RtLive(uint8_t b) {\n'
                    '  (void)b; if (_G) return lean_io_result_mk_ok(lean_box(0)); _G = 1;\n'
                    '  g_rt = 123; lp_trace("rt_init:Closure_RtLive");\n'
                    '  return lean_io_result_mk_ok(lean_box(0));\n'
                    '}\n'
                    'int l_rt_live_read(void) { return g_rt; }\n'
                ),
                "lib_rt_agg.c": (
                    '#include <lean/lean.h>\n'
                    'lean_object* runtime_initialize_Closure_RtLive(uint8_t);\n'
                    'lean_object* runtime_initialize_Closure_RtAgg(uint8_t b) {\n'
                    '  return runtime_initialize_Closure_RtLive(b);\n'
                    '}\n'
                ),
                "app.c": (
                    '#include <lean/lean.h>\n'
                    'lean_object* runtime_initialize_Closure_RtAgg(uint8_t);\n'
                    'int l_rt_live_read(void);\n'
                    'int main(void) {\n'
                    '  lean_object* r = runtime_initialize_Closure_RtAgg(1);\n'
                    '  printf("RT:%d\\n", l_rt_live_read());\n'
                    '  return (!lean_io_result_is_error(r) && l_rt_live_read() == 123) ? 0 : 1;\n'
                    '}\n'
                ),
            },
        },
        {
            "id": "07_opaque_ffi_ctor_boundary",
            "category": "documented_soundness_boundary",
            "description": (
                "Explicit C/FFI boundary witness: global state mutated by a dead object's C FFI hook called only "
                "from its Lean module initializer. Documents that symbol-liveness pruning does NOT prove C/FFI "
                "side-effect equivalence and why LAKEPORT_NO_INIT_TREESHAKE=1 remains the unpruned oracle."
            ),
            "files": {
                "lib_ffi_hook.c": (
                    '#include <lean/lean.h>\n'
                    'extern void lp_ffi_register_hook(void);\n'
                    'lean_object* initialize_Closure_FfiHook(uint8_t b) {\n'
                    '  (void)b; lp_ffi_register_hook(); return lean_io_result_mk_ok(lean_box(0));\n'
                    '}\n'
                ),
                "lib_agg.c": (
                    '#include <lean/lean.h>\n'
                    'lean_object* initialize_Closure_FfiHook(uint8_t);\n'
                    'lean_object* initialize_Closure(uint8_t b) {\n'
                    '  return initialize_Closure_FfiHook(b);\n'
                    '}\n'
                ),
                "app.c": (
                    '#include <lean/lean.h>\n'
                    'static int g_hook_ran = 0;\n'
                    'void lp_ffi_register_hook(void) { g_hook_ran = 1; lp_trace("ffi:hook_ran"); }\n'
                    'lean_object* initialize_Closure(uint8_t);\n'
                    'int main(void) {\n'
                    '  initialize_Closure(1);\n'
                    '  printf("HOOK:%d\\n", g_hook_ran);\n'
                    '  return 0;\n'
                    '}\n'
                ),
            },
        },
    ]

    manifest_entries: List[Dict[str, object]] = []
    for sc in scenarios:
        sdir = corpus_dir / str(sc["id"])
        sdir.mkdir(parents=True)
        file_shas: Dict[str, str] = {}
        files_map = sc["files"]
        assert isinstance(files_map, dict)
        for fname, body in files_map.items():
            fpath = sdir / fname
            fpath.write_text(body, encoding="utf-8")
            file_shas[fname] = sha256_file(fpath)
        manifest_entries.append(
            {
                "id": sc["id"],
                "category": sc["category"],
                "description": sc["description"],
                "files": file_shas,
            }
        )

    manifest = {
        "schema": "lakeport.init-diff-corpus/1",
        "compiled_or_executed": False,
        "scenario_count": len(manifest_entries),
        "scenarios": manifest_entries,
    }
    (corpus_dir / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return {
        "corpus_dir": str(corpus_dir),
        "scenario_count": len(manifest_entries),
        "compiled_or_executed": False,
        "scenario_ids": [e["id"] for e in manifest_entries],
    }


def materialize_cache_tamper_corpus(out_dir: Path) -> Dict[str, object]:
    """Write synthetic corrupt/valid symgraph & object-header byte fixtures for future runtime/CLI waves."""
    tdir = owned_output_path(out_dir, out_dir / "cache-tamper-corpus")
    if tdir.exists():
        shutil.rmtree(tdir)
    tdir.mkdir(parents=True)

    text_fixtures = {
        "symgraph_v3_header_only.tsv": "lakeport-symgraph/3\n",
        "symgraph_v2_legacy.tsv": "lakeport-symgraph/2\nO\tInit\tCore.o\n",
        "symgraph_v3_truncated_no_end.tsv": (
            "lakeport-symgraph/3\n"
            f"M\t{'a'*64}\t/opt/bin/llvm-nm\t{'b'*64}\t-g -P\tC\n"
            f"A\t0\tInit\t/opt/libInit.a\t{'c'*64}\n"
            "O\tInit\tInit@0#1:Core.o\n"
        ),
        "symgraph_v3_malformed_row.tsv": (
            "lakeport-symgraph/3\n"
            f"M\t{'a'*64}\t/opt/bin/llvm-nm\t{'b'*64}\t-g -P\tC\n"
            "GARBAGE_ROW\tbad\n"
            f"END\t0\t0\t0\t0\t{'d'*64}\n"
        ),
    }
    bin_fixtures = {
        "valid_wasm32.o": bytes([0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00, 0x01, 0x04]),
        "valid_llvm_bitcode.o": bytes([0x42, 0x43, 0xC0, 0xDE, 0x35, 0x14]),
        "valid_elf64_x86_64_rel.o": bytes(
            [0x7F, 0x45, 0x4C, 0x46, 0x02, 0x01, 0x01, 0x00] + [0x00] * 8 + [0x01, 0x00, 0x3E, 0x00]
        ),
        "valid_elf64_aarch64_rel.o": bytes(
            [0x7F, 0x45, 0x4C, 0x46, 0x02, 0x01, 0x01, 0x00] + [0x00] * 8 + [0x01, 0x00, 0xB7, 0x00]
        ),
        "invalid_elf64_exec.o": bytes(
            [0x7F, 0x45, 0x4C, 0x46, 0x02, 0x01, 0x01, 0x00] + [0x00] * 8 + [0x02, 0x00, 0x3E, 0x00]
        ),
        "truncated_3bytes.o": bytes([0x00, 0x61, 0x73]),
    }

    written: Dict[str, str] = {}
    for name, body in text_fixtures.items():
        p = tdir / name
        p.write_text(body, encoding="utf-8")
        written[name] = sha256_file(p)
    for name, raw in bin_fixtures.items():
        p = tdir / name
        p.write_bytes(raw)
        written[name] = sha256_file(p)

    return {"tamper_corpus_dir": str(tdir), "fixture_count": len(written), "fixtures": written}


def run_self_test(args: argparse.Namespace) -> int:
    repo_root = Path(args.repo_root).resolve()
    patch_path = Path(args.patch).resolve()
    out_dir = Path(args.out_dir).resolve()
    assert_not_dev_shm(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    patch_audit = audit_patch(repo_root, patch_path)
    apple_awk = run_apple_awk_boundary_checks(repo_root, patch_path, out_dir)
    diff_corpus = materialize_differential_corpus(out_dir)
    tamper_corpus = materialize_cache_tamper_corpus(out_dir)

    receipt = {
        "schema": "lakeport.initializer-cache-selftest/1",
        "mode": "lightweight-source-and-fixture-only",
        "patch_audit": patch_audit,
        "apple_sh_awk_boundary_check": apple_awk,
        "differential_corpus": diff_corpus,
        "cache_tamper_corpus": tamper_corpus,
        "unrun_gates": {
            "lean_cli_compile": "UNRUN (deferred to parent guarded compile wave)",
            "lean_kernel_proof_and_axiom_audit": "UNRUN (deferred to parent guarded compile wave)",
            "lean_runtime_io_test": "UNRUN (deferred to parent guarded compile wave)",
            "wasm_and_native_differential_execution": "UNRUN (deferred to parent guarded compile wave)",
            "macos_macho_acceptance": "UNRUN (Linux host; no Mac acceptance claimed)",
        },
    }
    receipt_path = out_dir / "self-test-receipt.json"
    receipt_path.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(f"PASS: initializer_cache_fixtures --self-test (receipt: {receipt_path})")
    print(f"  patch_sha256: {patch_audit['patch_sha256']}")
    print(f"  apple_sh_awk_boundary_check: PASS (standalone Linux sh/awk ONLY; NOT Lean or macOS acceptance)")
    print(f"  differential_corpus: {diff_corpus['scenario_count']} scenarios materialized (UNCOMPILED)")
    print(f"  cache_tamper_corpus: {tamper_corpus['fixture_count']} fixtures materialized")
    return 0


def require_awk_script(raw):
    if not raw or not Path(raw).is_file():
        raise ValueError("differential execution requires an existing --awk-script; no comparison is not a pass")
    return Path(raw).resolve()


def trace_matches(reference, optimized):
    # Boundary labels explain a mismatch; they never exempt it from rejection.
    return reference.returncode == 0 and (reference.returncode, reference.stdout, reference.stderr) == (
        optimized.returncode, optimized.stdout, optimized.stderr)


_WAVE_GUARD = None
_WAVE_BASELINE = None
_WAVE_ENV = None


def guarded_run(cmd, *, check=False, capture_output=False, text=False):
    if _WAVE_GUARD is None:
        raise RuntimeError("compiler execution requires the guarded differential entry point")
    _WAVE_GUARD.check_resource_guard(baseline_oom_kill=_WAVE_BASELINE,
                                    disk_probe_dir=Path(_WAVE_ENV["TMPDIR"]))
    result = _WAVE_GUARD.run_bounded([str(x) for x in cmd], env=_WAVE_ENV,
                                    timeout_s=120, rss_limit_mb=2048)
    completed = subprocess.CompletedProcess(cmd, result["rc"], result["stdout"], result["stderr"])
    if result["killed_reason"]:
        raise RuntimeError("bounded compiler/runtime refused: " + result["killed_reason"])
    if check and completed.returncode:
        raise subprocess.CalledProcessError(completed.returncode, cmd,
                                            completed.stdout, completed.stderr)
    return completed


def run_differential_wave(args):
    global _WAVE_GUARD, _WAVE_BASELINE, _WAVE_ENV
    require_awk_script(args.awk_script)  # BEFORE any output creation or compiler launch.
    out = Path(args.out_dir).resolve()
    assert_not_dev_shm(out)
    sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tools/proof-audit"))
    import audit
    audit.require_disk_backed_path(out)
    resource = audit.check_resource_guard(baseline_oom_kill=None, disk_probe_dir=out)
    with audit.acquire_compile_locks_nonblocking("initializer synthetic differential corpus"):
        tmp = owned_output_path(out, out / "compiler-tmp")
        tmp.mkdir(parents=True, exist_ok=True)
        _WAVE_GUARD, _WAVE_BASELINE = audit, resource["cgroup_oom_kill"]
        _WAVE_ENV = dict(os.environ, TMPDIR=str(tmp))
        try:
            return _run_differential_locked(args)
        finally:
            _WAVE_GUARD = _WAVE_BASELINE = _WAVE_ENV = None


def _run_differential_locked(args: argparse.Namespace) -> int:
    """
    Execute the 7 differential C scenarios with a real host C compiler/ar/nm.
    INTENDED ONLY FOR THE PARENT'S FUTURE GUARDED COMPILE/TEST WAVE.
    """
    out_dir = Path(args.out_dir).resolve()
    assert_not_dev_shm(out_dir)
    awk_script = require_awk_script(args.awk_script)
    corpus_info = materialize_differential_corpus(out_dir)
    corpus_dir = Path(str(corpus_info["corpus_dir"]))
    inc_dir = corpus_dir / "include"
    trace_c = corpus_dir / "trace_runtime.c"

    results: List[Dict[str, object]] = []
    manifest = json.loads((corpus_dir / "manifest.json").read_text(encoding="utf-8"))
    for sc in manifest["scenarios"]:
        sid = sc["id"]
        sdir = corpus_dir / sid
        build_dir = owned_output_path(out_dir, out_dir / "diff-build" / sid)
        if build_dir.exists():
            shutil.rmtree(build_dir)
        build_dir.mkdir(parents=True)

        # Compile trace runtime + app + lib objects
        trace_o = build_dir / "trace_runtime.o"
        guarded_run([args.cc, "-O1", f"-I{inc_dir}", "-c", str(trace_c), "-o", str(trace_o)], check=True)
        app_o = build_dir / "app.o"
        guarded_run([args.cc, "-O1", f"-I{inc_dir}", "-c", str(sdir / "app.c"), "-o", str(app_o)], check=True)

        lib_objs: List[Path] = []
        for cfile in sorted(sdir.glob("lib_*.c")):
            ofile = build_dir / (cfile.stem + ".o")
            guarded_run([args.cc, "-O1", f"-I{inc_dir}", "-c", str(cfile), "-o", str(ofile)], check=True)
            lib_objs.append(ofile)

        lib_a = build_dir / "libfixture.a"
        guarded_run([args.ar, "rcs", str(lib_a)] + [str(o) for o in lib_objs], check=True)

        # Unpruned reference binary (equivalent to LAKEPORT_NO_INIT_TREESHAKE=1)
        unpruned_bin = build_dir / "unpruned"
        guarded_run(
            [args.cc, str(app_o), str(trace_o), str(lib_a), "-o", str(unpruned_bin)],
            check=True,
        )
        unpruned_run = guarded_run([str(unpruned_bin)], capture_output=True, text=True)

        entry: Dict[str, object] = {
            "id": sid,
            "category": sc["category"],
            "unpruned_exit": unpruned_run.returncode,
            "unpruned_stdout": unpruned_run.stdout,
            "unpruned_stderr": unpruned_run.stderr,
        }

        if awk_script.is_file():
            nm_dir = build_dir / "nm"
            nm_dir.mkdir()
            nm_app = guarded_run([args.nm, "-g", "-P", str(app_o), str(trace_o)], capture_output=True, text=True, check=True)
            nm_lib = guarded_run([args.nm, "-g", "-P", str(lib_a)], capture_output=True, text=True, check=True)
            (nm_dir / "app.nm").write_text(nm_app.stdout, encoding="utf-8")
            (nm_dir / "fw.nm").write_text(nm_lib.stdout, encoding="utf-8")
            (nm_dir / "std.nm").write_text("dummy_std.o:\n_dummy_std T 0 4\n", encoding="utf-8")
            (nm_dir / "init.nm").write_text("dummy_init.o:\n_initialize_Init_Core T 0 4\n", encoding="utf-8")
            (nm_dir / "leanrt.nm").write_text("dummy_rt.o:\n_lean_mark_mt T 0 4\n", encoding="utf-8")
            gen = guarded_run(
                ["awk", "-v", f"dir={nm_dir}", "-f", str(awk_script), "/dev/null"],
                capture_output=True,
                text=True,
                check=True,
            )
            stub_c = build_dir / "init_treeshake.c"
            stub_o = build_dir / "init_treeshake.o"
            stub_c.write_text(gen.stdout, encoding="utf-8")
            guarded_run([args.cc, "-O1", f"-I{inc_dir}", "-c", str(stub_c), "-o", str(stub_o)], check=True)
            pruned_bin = build_dir / "pruned"
            guarded_run(
                [args.cc, str(app_o), str(trace_o), str(stub_o), str(lib_a), "-o", str(pruned_bin)],
                check=True,
            )
            pruned_run = guarded_run([str(pruned_bin)], capture_output=True, text=True)
            entry["pruned_exit"] = pruned_run.returncode
            entry["pruned_stdout"] = pruned_run.stdout
            entry["pruned_stderr"] = pruned_run.stderr
            entry["exit_matches"] = pruned_run.returncode == unpruned_run.returncode
            entry["trace_matches"] = trace_matches(unpruned_run, pruned_run)
            entry["unpruned_sha256"] = sha256_file(unpruned_bin)
            entry["pruned_sha256"] = sha256_file(pruned_bin)

        results.append(entry)

    out_receipt = out_dir / "differential-wave-receipt.json"
    ok = len(results) == 7 and all(r.get("trace_matches") is True for r in results)
    out_receipt.write_text(json.dumps({"ok": ok, "scope": "synthetic C corpus via extracted Apple AWK, not production Lean planner/Wasm", "results": results}, indent=2) + "\n", encoding="utf-8")
    print(f"{'PASS' if ok else 'FAIL'}: differential wave compared {len(results)} scenarios; receipt: {out_receipt}")
    return 0 if ok else 1


def main() -> int:
    parser = argparse.ArgumentParser(description="Initializer-cache repair fixtures & lightweight harness")
    parser.add_argument("--self-test", action="store_true", help="Run lightweight non-compiler self-test")
    parser.add_argument("--run-differential", action="store_true", help="Compile & run 7-case differential C corpus (future guarded wave only)")
    parser.add_argument("--repo-root", default=str(Path(__file__).resolve().parents[3]), help="Repository root path")
    parser.add_argument("--patch", help="Path to initializer-cache-lean-repair.patch")
    parser.add_argument("--out-dir", required=True, help="Disk-backed output directory (never /dev/shm)")
    parser.add_argument("--cc", default="cc", help="C compiler for --run-differential")
    parser.add_argument("--ar", default="ar", help="Archiver for --run-differential")
    parser.add_argument("--nm", default="nm", help="Symbol lister for --run-differential")
    parser.add_argument("--awk-script", help="Required treeshake.awk path for --run-differential")
    args = parser.parse_args()

    if args.self_test:
        if not args.patch:
            parser.error("--self-test requires --patch")
        return run_self_test(args)
    if args.run_differential:
        return run_differential_wave(args)
    parser.error("Specify one of --self-test or --run-differential")
    return 2


if __name__ == "__main__":
    sys.exit(main())
