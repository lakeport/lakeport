#!/usr/bin/env python3
"""Guarded builder & runner for packages/lakeport-host/tests/RendererTailRecStress.lean.

Compiles and runs both native and Wasm (`-sSTACK_SIZE=1048576`) stress/regression binaries
against a freshly rebuilt 221-module runtime closure, enforcing:
- nonblocking compile lock (`tools/proof-audit/audit.py`),
- sequential `-j1` / `LEAN_NUM_THREADS=1` / `EMCC_CORES=1`,
- disk-only `TMPDIR` (never `/dev/shm`),
- memory/cgroup/disk admission (`packages/lakeport-plugin-storage/tests/runner_safety.py`),
- bounded RSS watchdog (default 3072 MiB) and per-step timeouts.

Use `--dry-run` to validate configuration and inspect the exact planned command sequence
without invoking Lean, C, Emscripten, Node, or acquiring compile locks.
"""

from __future__ import annotations

import argparse
import hashlib
import math
import json
import os
import pathlib
import re
import shlex
import shutil
import sys
from typing import Any, Callable

P = pathlib.Path
REPO_ROOT = P(__file__).resolve().parents[2]

WASM_DRIVER_C = """#include <lean/lean.h>
#include <stdint.h>
#include <stdio.h>

extern void lean_initialize_runtime_module(void);
extern lean_object* initialize_RendererTailRecStress(uint8_t builtin);
extern lean_object* bench_run_mode(uint32_t mode, uint32_t arg);

static int g_inited = 0;

int lp_bench_init(void) {
  if (g_inited) return 0;
  lean_initialize_runtime_module();
  lean_object* res = initialize_RendererTailRecStress(1);
  if (lean_io_result_is_error(res)) {
    lean_io_result_show_error(res);
    lean_dec_ref(res);
    return 1;
  }
  lean_dec_ref(res);
  lean_init_task_manager();
  g_inited = 1;
  return 0;
}

int lp_bench_run(uint32_t mode, uint32_t arg) {
  if (!g_inited && lp_bench_init() != 0) return 2;
  lean_object* res = bench_run_mode(mode, arg);
  if (lean_io_result_is_error(res)) {
    lean_io_result_show_error(res);
    lean_dec_ref(res);
    fflush(stdout);
    fflush(stderr);
    return 3;
  }
  uint32_t rc = lean_unbox_uint32(lean_io_result_get_value(res));
  lean_dec_ref(res);
  fflush(stdout);
  return (int)rc;
}
"""

WASM_NODE_RUNNER_MJS = """import createTailRecWasm from './tailrec_stress_wasm.mjs';
const mode = Number(process.argv[2] ?? 4);
const arg = Number(process.argv[3] ?? 0);
const mod = await createTailRecWasm();
const initRc = mod._lp_bench_init();
if (initRc !== 0) {
  console.error('lp_bench_init failed:', initRc);
  process.exit(initRc);
}
const rc = mod._lp_bench_run(mode, arg);
process.exit(rc);
"""


def parse_csv_ints(spec: str) -> list[int]:
    spec = spec.strip()
    parts = spec.split(",")
    if any(not part.strip() for part in parts):
        raise ValueError("workload lists must be nonempty and contain positive integers")
    values = [int(part.strip()) for part in parts]
    if any(value <= 0 or value > 0xFFFFFFFF for value in values):
        raise ValueError("workload sizes must fit positive UInt32")
    if len(set(values)) != len(values):
        raise ValueError("duplicate workload sizes")
    return values


def sha256(path: P) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def disk_path(path: P) -> P:
    resolved = path.resolve()
    if resolved == P("/dev/shm") or P("/dev/shm") in resolved.parents:
        raise ValueError("REFUSED: path resolves into /dev/shm")
    return resolved


def expected_marker(label: str) -> str:
    _, mode, *arg = label.split(":")
    if mode == "detach":
        return f"DETACH_TAIL_COMPLETE n={arg[0]}"
    if mode == "compare":
        return "MODE0_COMPARE_OK"
    if mode == "adversarial":
        return "MODE4_ADVERSARIAL_OK"
    prefix, field = {
        "flat": ("MODE1_FLAT_OK", "n"),
        "deep": ("MODE2_DEEP_OK", "depth"),
        "branch": ("MODE3_BRANCH_OK", "groups"),
        "flat-baseindex": ("MODE5_BASEINDEX_OK", "n"),
    }[mode]
    return f"{prefix}|{field}={arg[0]}"


def run_completed(label: str, result: dict[str, Any]) -> bool:
    lines = result["stdout"].splitlines()
    marker = expected_marker(label)
    if not result["ok"] or not lines or lines[-1] != marker or lines.count(marker) != 1:
        return False
    body = lines[:-1]
    mode = label.split(":")[1]
    expected = {
        "flat": ("STRESS_FLAT", "n", {"noop", "text-edit-1", "text-edit-10pct", "text-edit-100pct", "head-to-tail", "del+prepend-10pct", "root-rem-cre-upd-10pct"}),
        "deep": ("STRESS_DEEP", "depth", {"noop", "edit-1", "edit-gt4", "drop-tail-deep"}),
        "branch": ("STRESS_BRANCH", "groups", {"noop", "edit-gt4", "mixed-rem-cre-upd"}),
    }
    if mode == "detach":
        return body == []
    if mode in expected:
        prefix, field, cases = expected[mode]
        pattern = rf"{prefix}\|{field}={label.split(':')[2]}\|([^|]+)\|ok\|ops=[0-9]+\|us=[0-9]+"
        matches = [re.fullmatch(pattern, row) for row in body]
        return len(body) == len(cases) and all(matches) and {m[1] for m in matches} == cases
    if mode == "flat-baseindex":
        arg = label.split(":")[2]
        bi_cases = {"bi-noop", "bi-text-edit-10pct", "bi-text-edit-100pct", "bi-root-rem-cre-upd-10pct"}
        if len(body) != len(bi_cases) + 1:
            return False
        flat_pat = rf"STRESS_FLAT\|n={arg}\|([^|]+)\|ok\|ops=[0-9]+\|us=[0-9]+"
        flat_matches = [re.fullmatch(flat_pat, row) for row in body[:-1]]
        bi_match = re.fullmatch(
            rf"STRESS_BASEINDEX\|n={arg}\|upd_us=[0-9]+\|trim_us=[0-9]+\|abs_us=[0-9]+\|leaf_us=[0-9]+\|cat_us=[0-9]+",
            body[-1],
        )
        return all(flat_matches) and {m[1] for m in flat_matches} == bi_cases and bi_match is not None
    if mode == "compare":
        cases = {f"n={n}:{case}" for n in (100, 500, 1000)
                 for case in ("noop", "text-edit-1", "text-edit-10pct", "text-edit-100pct", "head-to-tail", "del+prepend-10pct")}
        cases |= {f"n={n}:{case}" for n in (100, 500) for case in ("reverse", "random-42")}
        if len(body) != len(cases):
            return False
        names = []
        for row in body:
            match = re.fullmatch(r"COMPARE\|([^|]+)\|ops=([0-9]+)\|prior_med_us=([0-9]+)\|opt_med_us=([0-9]+)\|samples=([0-9]+)\|checksum=([0-9]+)\|prior_us=(\[.*\])\|opt_us=(\[.*\])", row)
            if not match or int(match[5]) != int(label.split(":")[2]):
                return False
            try:
                samples = [json.loads(match[i]) for i in (7, 8)]
                if any(not isinstance(xs, list) or len(xs) != int(match[5]) or
                       any(type(x) is not int or x < 0 for x in xs) for xs in samples):
                    return False
                # The companion harness uses one warmup, two evaluators, and
                # adds (ops.length + 1) from each evaluation to the sink.
                if int(match[6]) != 2 * (int(match[5]) + 1) * (int(match[2]) + 1):
                    return False
                if any(sorted(xs)[len(xs) // 2] != int(match[i]) for xs, i in zip(samples, (3, 4))):
                    return False
            except (ValueError, TypeError, OverflowError):
                return False
            names.append(match[1])
        return len(names) == len(cases) and set(names) == cases
    # Adversarial checks throw on failure and emit one completion marker with no extra lines.
    # Unlike timed modes, that harness currently emits no per-case records.
    return mode == "adversarial" and body == []


def tree_hashes(root: P) -> dict[str, str]:
    """Snapshot regular files without following directory or file symlinks."""
    root = disk_path(root)
    if not root.is_dir():
        raise ValueError(f"missing input tree: {root}")
    files = {}
    for path in sorted(root.rglob("*")):
        if path.is_symlink() or not (path.is_file() or path.is_dir()):
            raise ValueError(f"unsupported input tree entry: {path}")
        if path.is_file():
            files[str(path.relative_to(root))] = sha256(path)
    if not files:
        raise ValueError(f"empty input tree: {root}")
    return files


def copy_private_cache(source: P, destination: P) -> dict[str, str]:
    source = disk_path(source)
    if destination.exists() or destination.is_symlink():
        raise ValueError("private cache destination must be new")
    destination = disk_path(destination)
    before = tree_hashes(source)
    size = sum((source / name).stat().st_size for name in before)
    probe = destination.parent
    while not probe.exists():
        probe = probe.parent
    if shutil.disk_usage(probe).free - size < 10 * 1024**3:
        raise ValueError("private cache copy would leave less than 10 GiB disk free")
    shutil.copytree(source, destination, symlinks=True)
    if tree_hashes(source) != before or tree_hashes(destination) != before:
        raise ValueError("cache changed during private copy")
    return before


SANITIZED_ENV_KEYS = (
    "LEAN_PATH",
    "LEAN_SRC_PATH",
    "LEAN_CC",
    "EMCC_CFLAGS",
    "EMMAKEN_CFLAGS",
    "EM_CONFIG",
    "EM_LLVM_ROOT",
    "EM_BINARYEN_ROOT",
    "EM_PORTS",
    "EMCC_FORCE_STDLIBS",
    "EMSDK_NODE",
    "EMSDK_PYTHON",
    "CPATH",
    "C_INCLUDE_PATH",
    "CPLUS_INCLUDE_PATH",
    "LIBRARY_PATH",
    "COMPILER_PATH",
    "GCC_EXEC_PREFIX",
    "LD_LIBRARY_PATH",
    "LD_PRELOAD",
    "NODE_OPTIONS",
    "NODE_PATH",
)


def build_execution_env(
    cfg: dict[str, Any], out_dir: P, repo: P, base_env: dict[str, str] | None = None
) -> dict[str, str]:
    tc = P(cfg["leanTcDir"])
    env = dict(os.environ if base_env is None else base_env)
    for key in SANITIZED_ENV_KEYS:
        env.pop(key, None)
    env["TMPDIR"] = str(out_dir / "tmp")
    env["EM_CACHE"] = str(out_dir / "em-cache")
    env["LC_ALL"] = "C"
    env["EMCC_CORES"] = "1"
    env["LEAN_NUM_THREADS"] = "1"
    env["LAKEPORT_LEAN_TC"] = str(tc)
    env["LAKEPORT_REPO"] = str(repo)
    env["PATH"] = execution_path(cfg, env.get("PATH", ""))
    return env


def execution_inputs(args: argparse.Namespace, cfg: dict[str, Any]) -> dict[str, Any]:
    tc = P(cfg["leanTcDir"])
    paths = [P(__file__), args.src or args.repo_root / "packages/lakeport-host/tests/RendererTailRecStress.lean",
             args.toolchain_config, tc / "bin/lean", tc / "include/lean/lean.h"]
    resolved_commands = {}
    for command in ("cc", "node") if not args.skip_wasm else ("cc",):
        resolved = shutil.which(command, path=execution_path(cfg))
        if not resolved:
            raise ValueError(f"missing executable: {command}")
        target = disk_path(P(resolved))
        resolved_commands[command] = str(target)
        paths.append(target)
    trees = {"lean_headers": tree_hashes(tc / "include")}
    # These are explicit selected inputs, not an attestation of all compiler/OS dependencies.
    native_runtime = sorted((tc / "lib/lean").glob("libleanshared*.so"))
    if not native_runtime:
        raise ValueError("missing native shared Lean runtime")
    paths.extend(native_runtime)
    if not args.skip_wasm:
        em = P(cfg["emsdkDir"]) / "upstream/emscripten"
        webrt = P(cfg["webrtDir"])
        paths.extend([args.closure_dir / "Lower.lean", P(cfg["stdArchive"]),
                      em / "emcc", em / "emcc.py", em / "em++", webrt / "build/init/cflags.txt",
                      webrt / "build/init/libInit.a", webrt / "build/leanrt/libleanrt.a", webrt / "build/libuv/libuv.a"])
        trees["cli_olean"] = tree_hashes(args.cli_olean_dir)
    return {"files": {str(disk_path(p)): sha256(disk_path(p)) for p in paths}, "trees": trees,
            "resolved_commands": resolved_commands,
            "scope": "selected direct tools, headers, CLI oleans and runtime inputs; unsigned consistency snapshot"}


def execution_path(cfg: dict[str, Any], base_path: str | None = None) -> str:
    tail = os.environ.get("PATH", "") if base_path is None else base_path
    return f"{P(cfg['leanTcDir']) / 'bin'}:{P(cfg['emsdkDir']) / 'node/16.20.0_64bit/bin'}:{tail}"


def _parse_symbol_map(path: P) -> list[tuple[int, str, str]]:
    if path.is_symlink() or not path.is_file():
        raise ValueError("invalid post-GC symbol map path")
    rows = path.read_text().splitlines()
    matches = [re.fullmatch(r"([0-9]+):(.+)", row) for row in rows]
    if not rows or not all(matches) or len({int(m[1]) for m in matches}) != len(rows):
        raise ValueError("invalid post-GC symbol map")
    return [(int(m[1]), m[2], m[0]) for m in matches]


def verify_repair_symbols(path: P) -> dict[str, Any]:
    entries = _parse_symbol_map(path)
    selected = {}
    for name in ("updatePropsLoop", "trimCheckedLoop"):
        found = [row for _, sym, row in entries if name in sym]
        if not found:
            raise ValueError(f"missing post-GC indexed repair symbol: {name}")
        selected[name] = found
    return {"path": str(path), "sha256": sha256(path), "matched_symbols": selected,
            "scope": "post-GC symbol presence; separate callgraph/codegen verification required"}


def is_recursive_reference_symbol(symbol: str, token: str) -> bool:
    # Lean records the specialization site after ___at___. A Std TreeMap get
    # specialized at updatePropsIndexedRef remains a TreeMap get, not the
    # recursive forest reference. Conversely, a specialized reference retains
    # that reference as the originating function before the delimiter.
    origin = symbol.split("___at___", 1)[0]
    return origin == token or re.search(rf"_{re.escape(token)}(?:___|$)", origin) is not None


def verify_linked_repair_codegen(symbol_path: P, wasm_path: P, wasm_dis_path: P,
                                 run_command: Callable[[str, list[str], int], dict[str, Any]] | None = None) -> dict[str, Any]:
    """Verify post-GC survival AND iterative Wasm loop codegen (no self-calls) in the linked binary.

    Under Emscripten `-O3`, LLVM/Binaryen may inline private `*Loop` helpers into their public
    `BaseIndex` entrypoints (e.g., `updatePropsLoop` -> `updatePropsIndexed`,
    `trimCheckedLoop` -> `trimCheckedIndexed`). This verifier requires each repaired family
    to be present post-GC (either as the direct helper or as its exact non-Ref entrypoint)
    and inspects the disassembled linked `.wasm` binary to confirm an actual Wasm `(loop ...)`
    with zero direct self-calls and zero calls to recursive `*Ref` baselines or erased
    termination measures.
    """
    entries = _parse_symbol_map(symbol_path)
    idx_to_sym = {idx: sym for idx, sym, _ in entries}
    wasm_path = disk_path(wasm_path)
    wasm_dis_path = disk_path(wasm_dis_path)
    if not wasm_path.is_file() or not wasm_dis_path.is_file():
        raise ValueError("missing linked wasm or wasm-dis binary")
    if run_command is None:
        raise ValueError("bounded command runner required for linked codegen inspection")
    result = run_command("inspect-linked-codegen", [str(wasm_dis_path), str(wasm_path)], 120)
    if not result["ok"]:
        raise ValueError(f"linked codegen inspection failed: {result.get('killed_reason') or result['rc']}")
    wat = result["stdout"]
    imports = re.findall(r"^\s*\(import\b.*\(func\s+(\$[^\s)]+)", wat, re.M)
    funcs = re.findall(r"^\s*\(func\s+(\$[^\s)]+)", wat, re.M)
    all_names = imports + funcs
    wat_to_idx = {wname: i for i, wname in enumerate(all_names)}

    targets = [
        ("updateProps", ("updatePropsLoop",), ("l_Lakeport_Host_Renderer_updatePropsIndexed",)),
        ("trimChecked", ("trimCheckedLoop",), ("l_Lakeport_Host_Renderer_trimCheckedIndexed",)),
        ("allAbsent", ("allAbsentLoop",), ("l_Lakeport_Host_Renderer_allAbsentIndexed",)),
        ("ofLeafList", ("ofLeafListRevAux",), ("l_Lakeport_Host_Renderer_ofLeafList",)),
        ("concatSiblings", ("collectSiblingsRev", "rebuildSiblings"), ("l_Lakeport_Host_Renderer_concatSiblings",)),
    ]
    forbidden_callee_tokens = (
        "updatePropsIndexedRef",
        "trimCheckedIndexedRef",
        "allAbsentIndexedRef",
        "concatSiblingsRef",
        "forestWeight",
        "trimMeasure",
        "updateMeasure",
    )

    matched_symbols: dict[str, list[str]] = {}
    verified_functions: dict[str, Any] = {}
    for family, helper_tokens, exact_entrypoints in targets:
        direct = [(idx, sym, row) for idx, sym, row in entries if any(tok in sym for tok in helper_tokens)]
        inlined = False
        chosen = direct
        if not chosen:
            chosen = [(idx, sym, row) for idx, sym, row in entries if sym in exact_entrypoints]
            inlined = bool(chosen)
        if not chosen:
            raise ValueError(f"missing post-GC indexed repair symbol for {family}")
        matched_symbols[family] = [row for _, _, row in chosen]
        family_checks = []
        for idx, sym, row in chosen:
            if idx >= len(all_names):
                raise ValueError(f"symbol index out of range in linked wasm: {row}")
            wname = all_names[idx]
            m = re.search(rf"^\s*\(func\s+{re.escape(wname)}\b.*?(?=^\s*\(func\s+|\Z)", wat, re.M | re.S)
            if not m:
                raise ValueError(f"unable to locate WAT body for {row} ({wname})")
            body = m.group(0)
            has_loop = "(loop" in body
            self_call = bool(re.search(rf"\bcall\s+{re.escape(wname)}\b", body))
            callees = sorted(set(re.findall(r"\bcall\s+(\$[^\s)]+)", body)))
            callee_syms = [idx_to_sym.get(wat_to_idx[c], c) for c in callees if c in wat_to_idx]
            bad_callees = [cs for cs in callee_syms
                           if any(is_recursive_reference_symbol(cs, tok) for tok in forbidden_callee_tokens)]
            if not has_loop or self_call or bad_callees:
                raise ValueError(
                    f"linked wasm loop verification failed for {row} ({wname}): "
                    f"has_loop={has_loop} self_call={self_call} bad_callees={bad_callees}"
                )
            family_checks.append({
                "symbol": row,
                "wat_func": wname,
                "inlined_into_entrypoint": inlined,
                "has_loop": has_loop,
                "self_call": self_call,
                "wat_lines": len(body.splitlines()),
                "renderer_callees": [cs for cs in callee_syms if "Renderer" in cs or "BaseIndex" in cs],
            })
        verified_functions[family] = family_checks
    return {
        "path": str(symbol_path),
        "sha256": sha256(symbol_path),
        "wasm_dis_path": str(wasm_dis_path),
        "wasm_dis_sha256": sha256(wasm_dis_path),
        "matched_symbols": matched_symbols,
        "verified_functions": verified_functions,
        "scope": "post-GC symbol survival plus linked wasm-dis iterative loop and zero-self-call verification",
    }


def _parse_wasm_globals_and_exports(path: P) -> tuple[list[tuple[bool, int]], list[tuple[bytes, int, int]]]:
    data = path.read_bytes()
    if data[:8] != b"\0asm\1\0\0\0":
        raise ValueError("expected Wasm v1 binary")
    def leb(buf: bytes, pos: int, signed: bool = False) -> tuple[int, int]:
        value = 0
        for shift in range(0, 35, 7):
            if pos >= len(buf):
                raise ValueError("truncated Wasm LEB")
            byte = buf[pos]; pos += 1
            if byte < 128:
                if shift == 28:
                    if signed:
                        if not (byte < 0x08 or 0x78 <= byte <= 0x7f):
                            raise ValueError("invalid i32 Wasm LEB")
                    elif byte >= 0x10:
                        raise ValueError("invalid u32 Wasm LEB")
                value |= (byte & 127) << shift
                if signed and byte & 64:
                    value -= 1 << (shift + 7)
                return value, pos
            value |= (byte & 127) << shift
        raise ValueError("oversized Wasm LEB")
    sections = {}; pos = 8
    while pos < len(data):
        kind = data[pos]; pos += 1
        if kind > 13:
            raise ValueError("invalid Wasm section")
        length, pos = leb(data, pos)
        end = pos + length
        if end > len(data) or (kind and kind in sections):
            raise ValueError("invalid Wasm section")
        if kind: sections[kind] = data[pos:end]
        pos = end
    # The standalone Emscripten stress target must not import globals. Parse
    # imports to distinguish imported function/memory/table entries from globals.
    imports = sections.get(2, b"\0"); count, pos = leb(imports, 0)
    for _ in range(count):
        for _ in range(2):
            length, pos = leb(imports, pos); pos += length
            if pos > len(imports): raise ValueError("truncated Wasm import")
        if pos >= len(imports): raise ValueError("truncated Wasm import kind")
        kind = imports[pos]; pos += 1
        if kind == 0: _, pos = leb(imports, pos)
        elif kind in (1, 2):
            if kind == 1:
                if pos >= len(imports) or imports[pos] not in (0x70, 0x6f):
                    raise ValueError("unsupported Wasm table import")
                pos += 1
            flags, pos = leb(imports, pos)
            valid_flags = (0, 1) if kind == 1 else (0, 1, 3)
            if flags not in valid_flags: raise ValueError("unsupported Wasm limits")
            _, pos = leb(imports, pos)
            if flags & 1: _, pos = leb(imports, pos)
        elif kind == 4:
            attribute, pos = leb(imports, pos); _, pos = leb(imports, pos)
            if attribute != 0: raise ValueError("unsupported Wasm tag")
        else: raise ValueError("imported globals or unsupported Wasm imports")
    if pos != len(imports): raise ValueError("invalid Wasm import section")
    globals_data = sections.get(6, b"\0"); count, pos = leb(globals_data, 0); globals_info = []
    for _ in range(count):
        head = globals_data[pos:pos+3]
        if head not in (b"\x7f\0\x41", b"\x7f\1\x41"):
            raise ValueError("unsupported Wasm global initializer")
        is_mutable = head[1] == 1
        pos += 3; value, pos = leb(globals_data, pos, signed=True)
        if globals_data[pos:pos+1] != b"\x0b": raise ValueError("invalid Wasm global expression")
        pos += 1; globals_info.append((is_mutable, value))
    if pos != len(globals_data): raise ValueError("invalid Wasm global section")
    exports = sections.get(7, b"\0"); count, pos = leb(exports, 0); export_list = []
    for _ in range(count):
        length, pos = leb(exports, pos); name = exports[pos:pos+length]; pos += length
        if pos >= len(exports): raise ValueError("truncated Wasm export")
        kind = exports[pos]; pos += 1; index, pos = leb(exports, pos)
        if kind not in (0, 1, 2, 3, 4):
            raise ValueError("invalid Wasm export kind")
        export_list.append((name, kind, index))
    if pos != len(exports):
        raise ValueError("missing or invalid Wasm stack bounds")
    return globals_info, export_list


def verify_wasm_stack(path: P, expected: int) -> dict[str, int]:
    """Read linked exported stack bounds; never infer stack size from linker flags."""
    if expected <= 0:
        raise ValueError("expected positive Wasm stack size")
    globals_info, export_list = _parse_wasm_globals_and_exports(path)
    bounds = {}
    for name, kind, index in export_list:
        if name in (b"__stack_low", b"__stack_high"):
            if kind != 3 or index >= len(globals_info) or name.decode() in bounds:
                raise ValueError("invalid Wasm stack export")
            is_mutable, value = globals_info[index]
            if is_mutable:
                raise ValueError("mutable Wasm stack bound refused")
            bounds[name.decode()] = value
    if set(bounds) != {"__stack_low", "__stack_high"}:
        raise ValueError("missing or invalid Wasm stack bounds")
    if bounds["__stack_low"] < 0 or bounds["__stack_high"] < bounds["__stack_low"] or bounds["__stack_high"] - bounds["__stack_low"] != expected:
        raise ValueError("linked Wasm stack size mismatch")
    return {**bounds, "verified_stack_size_bytes": expected}


def verify_linked_wasm_stack(wasm_path: P, mjs_path: P, expected: int, env: dict[str, str],
                             run_command: Callable[[str, list[str], int], dict[str, Any]] | None = None) -> dict[str, Any]:
    """Verify linked Wasm C-stack size from immutable global exports or Emscripten -O3 stack getters.

    Under Emscripten `-O3`, wasm-metadce / export minification strips unreferenced linker global
    exports (`__stack_low`, `__stack_high`). When those immutable global exports are absent from
    a valid linked Wasm module, this verifier cross-checks:
      1. Wasm global 0 (`__stack_pointer`) is a mutable i32 global initialized to `sp_init > 0`,
      2. Instantiating `mjs_path` in Node and calling Emscripten's linker-bound
         `_emscripten_stack_get_base()` and `_emscripten_stack_get_end()` yields
         `base == sp_init`, `end >= 0`, and `base - end == expected`.
    """
    if expected <= 0:
        raise ValueError("expected positive Wasm stack size")
    globals_info, export_list = _parse_wasm_globals_and_exports(wasm_path)
    has_bound_exports = any(name in (b"__stack_low", b"__stack_high") for name, _, _ in export_list)
    if has_bound_exports:
        return {**verify_wasm_stack(wasm_path, expected), "method": "immutable_wasm_global_exports"}
    if not globals_info:
        raise ValueError("missing Wasm stack pointer global")
    sp_mutable, sp_init = globals_info[0]
    if not sp_mutable or sp_init <= 0:
        raise ValueError("invalid Wasm stack pointer global")
    probe = (
        f"import create from {json.dumps(mjs_path.resolve().as_uri())};"
        "const mod = await create();"
        "if (typeof mod._emscripten_stack_get_base !== 'function' || typeof mod._emscripten_stack_get_end !== 'function') {"
        "  throw new Error('missing emscripten stack getters');"
        "}"
        "console.log(JSON.stringify({base: Number(mod._emscripten_stack_get_base()), end: Number(mod._emscripten_stack_get_end())}));"
    )
    if run_command is None:
        raise ValueError("bounded command runner required for linked stack getter probe")
    result = run_command("inspect-linked-stack", ["node", "--input-type=module", "-e", probe], 30)
    if not result["ok"]:
        raise ValueError(f"linked Wasm stack getter probe failed: {result.get('killed_reason') or result['rc']}")
    lines = [line for line in result["stdout"].splitlines() if line.strip()]
    if not lines:
        raise ValueError("empty Wasm stack getter probe output")
    parsed = json.loads(lines[-1])
    stack_high = parsed.get("base")
    stack_low = parsed.get("end")
    if type(stack_high) is not int or type(stack_low) is not int:
        raise ValueError("non-integer Wasm stack bounds")
    if stack_high != sp_init:
        raise ValueError(f"linked Wasm stack base mismatch with __stack_pointer init: base={stack_high} sp_init={sp_init}")
    if stack_low < 0 or stack_high < stack_low or stack_high - stack_low != expected:
        raise ValueError(f"linked Wasm stack size mismatch: base={stack_high} end={stack_low} expected={expected}")
    return {
        "__stack_low": stack_low,
        "__stack_high": stack_high,
        "stack_pointer_init": sp_init,
        "verified_stack_size_bytes": expected,
        "method": "emscripten_stack_getters_and_sp_global",
    }


def validate_closure(repo: P, closure: P, skip_wasm: bool) -> dict[str, Any]:
    """Bind this checkout and every retained artifact to the supplied local receipt.

    This is a local consistency check, not an authenticated compiler certificate.
    """
    receipt_path = closure / "receipt.json"
    receipt = json.loads(receipt_path.read_text())
    if receipt["schema"] != "lakeport.current-runtime-closure/1":
        raise ValueError("unsupported closure receipt schema")
    rows = receipt["modules"]
    if len(rows) != 221 or len({r["module"] for r in rows}) != 221:
        raise ValueError("expected exactly 221 distinct closure modules")
    if set(receipt["roots"]) != {"LakeportWeb.Entry2.Root", "LakeportStyle"} or receipt["lean_imports"]:
        raise ValueError("wrong closure roots or runtime Lean imports")
    source_hashes = {}
    artifact_hashes = {}
    for row in rows:
        _, separator, rel = row["source"].partition("/packages/")
        if not separator or ".." in P(rel).parts:
            raise ValueError("invalid closure source path")
        current = disk_path(repo / "packages" / rel)
        if (repo / "packages").resolve() not in current.parents:
            raise ValueError("closure source escapes repository packages")
        if sha256(current) != row["source_sha256"]:
            raise ValueError(f"STALE_SOURCE_SHA256: {current}")
        source_hashes[str(current)] = row["source_sha256"]
        olean = str(closure / "lib" / (row["module"].replace(".", "/") + ".olean"))
        if olean not in row["artifacts"]:
            raise ValueError(f"unbound imported olean: {olean}")
        artifact_hashes.update(row["artifacts"])
    for key in ("archives", "tools_sha256", "upstream_olean_sha256"):
        artifact_hashes.update(receipt[key])
    needed = [closure / "archives/libComponentEntry2Closure_linux.a"]
    if not skip_wasm:
        needed.append(closure / "archives/libComponentEntry2Closure.a")
    if any(str(path) not in receipt["archives"] for path in needed):
        raise ValueError("unbound linked closure archive")
    for path, wanted in artifact_hashes.items():
        if sha256(disk_path(P(path))) != wanted:
            raise ValueError(f"ARTIFACT_SHA256_MISMATCH: {path}")
    return {"receipt_sha256": sha256(receipt_path), "sources": source_hashes,
            "archives": receipt["archives"], "artifact_count": len(artifact_hashes),
            "trust_boundary": "unsigned_local_receipt_consistency_only"}


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    ap = argparse.ArgumentParser(
        description="Build and run native + Wasm (1 MiB stack) tail-recursive renderer stress harness."
    )
    ap.add_argument(
        "--repo-root",
        type=P,
        default=REPO_ROOT,
        help="Repository root containing packages/lakeport-host/tests/RendererTailRecStress.lean.",
    )
    ap.add_argument(
        "--src",
        type=P,
        default=None,
        help="Path to RendererTailRecStress.lean (defaults to <repo-root>/packages/lakeport-host/tests/RendererTailRecStress.lean).",
    )
    ap.add_argument(
        "--closure-dir",
        type=P,
        required=True,
        help="Rebuilt 221-module runtime closure output directory (containing lib/, archives/, Lower.lean, receipt.json).",
    )
    ap.add_argument(
        "--out-dir",
        type=P,
        required=True,
        help="Disk output directory for compiled harness artifacts, TMPDIR, and tailrec-stress-results.json.",
    )
    ap.add_argument(
        "--toolchain-config",
        type=P,
        required=True,
        help="JSON toolchain config with leanTcDir, emsdkDir, webrtDir, stdArchive, emCacheSource.",
    )
    ap.add_argument(
        "--cli-olean-dir",
        type=P,
        required=True,
        help="Fresh CLI olean directory containing WasmNatLit for Lower.lean.",
    )
    ap.add_argument(
        "--stack-size",
        type=int,
        default=1048576,
        help="Wasm C-stack size in bytes for -sSTACK_SIZE (default: 1048576 = 1 MiB).",
    )
    ap.add_argument("--compare-samples", type=int, default=10)
    ap.add_argument("--flat-sizes", default="1000,5000,10000")
    ap.add_argument("--baseindex-flat-sizes", default="10000,25000,50000")
    ap.add_argument("--deep-depths", default="50,500,1000,2000,4000,5000")
    ap.add_argument("--branch-groups", default="10,50,100")
    ap.add_argument("--compile-timeout", type=int, default=300)
    ap.add_argument("--run-timeout", type=int, default=120)
    ap.add_argument("--rss-limit-mb", type=float, default=3072.0)
    ap.add_argument(
        "--skip-wasm",
        action="store_true",
        help="Skip Wasm compilation and execution (native only).",
    )
    ap.add_argument(
        "--dry-run",
        action="store_true",
        help="Print resolved plan as JSON and exit 0 without running any compiler/runtime commands.",
    )
    args = ap.parse_args(argv)
    for name in ("stack_size", "compare_samples", "compile_timeout", "run_timeout"):
        if not 0 < getattr(args, name) <= 0xFFFFFFFF:
            ap.error(f"--{name.replace('_', '-')} must be positive UInt32")
    if not math.isfinite(args.rss_limit_mb) or not 0 < args.rss_limit_mb <= 3072:
        ap.error("--rss-limit-mb must be finite, positive and at most 3072")
    for name in ("flat_sizes", "baseindex_flat_sizes", "deep_depths", "branch_groups"):
        try:
            parse_csv_ints(getattr(args, name))
        except ValueError as error:
            ap.error(str(error))
    for name in ("repo_root", "src", "closure_dir", "out_dir", "toolchain_config", "cli_olean_dir"):
        path = getattr(args, name)
        if path is not None:
            disk_path(path)
    return args


def build_plan(args: argparse.Namespace, cfg: dict[str, Any]) -> dict[str, Any]:
    repo = args.repo_root.resolve()
    src = (args.src or (repo / "packages/lakeport-host/tests/RendererTailRecStress.lean")).resolve()
    closure = args.closure_dir.resolve()
    out_dir = args.out_dir.resolve()
    tc = P(cfg["leanTcDir"])
    em = P(cfg["emsdkDir"]) / "upstream/emscripten"
    webrt = P(cfg["webrtDir"])

    ole = out_dir / "RendererTailRecStress.olean"
    c_file = out_dir / "RendererTailRecStress.c"
    w_file = out_dir / "RendererTailRecStress.w32.c"
    drv_c = out_dir / "wasm_tailrec_driver.c"
    app_o = out_dir / "RendererTailRecStress.o"
    drv_o = out_dir / "wasm_tailrec_driver.o"
    nat_bin = out_dir / "tailrec_stress_native"
    wasm_mjs = out_dir / "tailrec_stress_wasm.mjs"
    node_runner = out_dir / "run_wasm_tailrec.mjs"

    cflags_path = webrt / "build/init/cflags.txt"
    cflags = (
        shlex.split(cflags_path.read_text().replace("/dev/shm/lakeport-web-runtime", str(webrt)))
        if cflags_path.exists()
        else ["<cflags-from-webrt>"]
    )

    base_libs = [
        str(closure / "archives/libComponentEntry2Closure.a"),
        str(P(cfg["stdArchive"])),
        str(webrt / "build/init/libInit.a"),
        str(webrt / "build/leanrt/libleanrt.a"),
        str(webrt / "build/libuv/libuv.a"),
    ]
    ldflags = [
        "-O3",
        "-fwasm-exceptions",
        "--no-entry",
        "-sMODULARIZE=1",
        "-sEXPORT_ES6=1",
        "-sEXPORT_NAME=createTailRecWasm",
        "-sENVIRONMENT=node",
        "-sALLOW_MEMORY_GROWTH=1",
        "-sINITIAL_MEMORY=33554432",
        f"-sSTACK_SIZE={args.stack_size}",
        "-sDYNAMIC_EXECUTION=0",
        "-sERROR_ON_UNDEFINED_SYMBOLS=1",
        "-Wl,--gc-sections",
        "-Wl,--export=__stack_low,--export=__stack_high",
        "-sEXPORTED_FUNCTIONS=_lp_bench_init,_lp_bench_run,_emscripten_stack_get_base,_emscripten_stack_get_end",
        "--emit-symbol-map",
    ]

    flat_sizes = parse_csv_ints(args.flat_sizes)
    bi_sizes = parse_csv_ints(args.baseindex_flat_sizes)
    deep_depths = parse_csv_ints(args.deep_depths)
    branch_groups = parse_csv_ints(args.branch_groups)

    compile_steps = [
        {
            "name": "lean",
            "cmd": [str(tc / "bin/lean"), "-j1", f"--root={src.parent}", "-o", str(ole), "-c", str(c_file), str(src)],
            "lean_path": str(closure / "lib"),
        },
        {
            "name": "cc-native",
            "cmd": [
                "cc",
                "-O2",
                f"-I{tc / 'include'}",
                str(c_file),
                str(closure / "archives/libComponentEntry2Closure_linux.a"),
                f"-L{tc / 'lib/lean'}",
                f"-Wl,-rpath,{tc / 'lib/lean'}",
                "-lleanshared",
                "-lm",
                "-lpthread",
                "-ldl",
                "-o",
                str(nat_bin),
            ],
            "lean_path": None,
        },
    ]
    if not args.skip_wasm:
        compile_steps.extend(
            [
                {
                    "name": "lower",
                    "cmd": [str(tc / "bin/lean"), "--run", str(closure / "Lower.lean"), str(c_file), str(w_file)],
                    "lean_path": str(args.cli_olean_dir.resolve()),
                },
                {
                    "name": "emcc-app",
                    "cmd": [str(em / "emcc"), *cflags, "-DLEAN_EMSCRIPTEN", "-c", str(w_file), "-o", str(app_o)],
                    "lean_path": None,
                },
                {
                    "name": "emcc-drv",
                    "cmd": [str(em / "emcc"), *cflags, "-DLEAN_EMSCRIPTEN", "-c", str(drv_c), "-o", str(drv_o)],
                    "lean_path": None,
                },
                {
                    "name": "em++-link",
                    "cmd": [str(em / "em++"), *ldflags, str(app_o), str(drv_o), *base_libs, "-o", str(wasm_mjs)],
                    "lean_path": None,
                },
            ]
        )

    native_runs = [
        {"label": "native:detach:10000", "cmd": [str(nat_bin), "detach", "10000"]},
        {"label": "native:adversarial", "cmd": [str(nat_bin), "adversarial"]},
        {"label": f"native:compare:{args.compare_samples}", "cmd": [str(nat_bin), "compare", str(args.compare_samples)]},
        *[{"label": f"native:flat:{n}", "cmd": [str(nat_bin), "flat", str(n)]} for n in flat_sizes],
        *[{"label": f"native:flat-baseindex:{n}", "cmd": [str(nat_bin), "flat-baseindex", str(n)]} for n in bi_sizes],
        *[{"label": f"native:deep:{d}", "cmd": [str(nat_bin), "deep", str(d)]} for d in deep_depths],
        *[{"label": f"native:branch:{g}", "cmd": [str(nat_bin), "branch", str(g)]} for g in branch_groups],
    ]

    wasm_runs = []
    if not args.skip_wasm:
        wasm_runs = [
            {"label": "wasm:detach:10000", "cmd": ["node", str(node_runner), "6", "10000"]},
            {"label": "wasm:adversarial", "cmd": ["node", str(node_runner), "4", "0"]},
            {"label": f"wasm:compare:{args.compare_samples}", "cmd": ["node", str(node_runner), "0", str(args.compare_samples)]},
            *[{"label": f"wasm:flat:{n}", "cmd": ["node", str(node_runner), "1", str(n)]} for n in flat_sizes],
            *[{"label": f"wasm:flat-baseindex:{n}", "cmd": ["node", str(node_runner), "5", str(n)]} for n in bi_sizes],
            *[{"label": f"wasm:deep:{d}", "cmd": ["node", str(node_runner), "2", str(d)]} for d in deep_depths],
            *[{"label": f"wasm:branch:{g}", "cmd": ["node", str(node_runner), "3", str(g)]} for g in branch_groups],
        ]

    return {
        "repo_root": str(repo),
        "src": str(src),
        "closure_dir": str(closure),
        "out_dir": str(out_dir),
        "stack_size_bytes": args.stack_size,
        "rss_limit_mb": args.rss_limit_mb,
        "compile_timeout_s": args.compile_timeout,
        "run_timeout_s": args.run_timeout,
        "driver_c": str(drv_c),
        "node_runner_mjs": str(node_runner),
        "results_json": str(out_dir / "tailrec-stress-results.json"),
        "compile_steps": compile_steps,
        "native_runs": native_runs,
        "wasm_runs": wasm_runs,
    }


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    if args.dry_run:
        cfg = (
            json.loads(args.toolchain_config.read_text(encoding="utf-8"))
            if args.toolchain_config.exists()
            else {
                "leanTcDir": "<leanTcDir>",
                "emsdkDir": "<emsdkDir>",
                "webrtDir": "<webrtDir>",
                "stdArchive": "<stdArchive>",
                "emCacheSource": "<emCacheSource>",
            }
        )
        plan = build_plan(args, cfg)
        print(json.dumps({"dry_run": True, "plan": plan}, indent=2))
        return 0

    repo = args.repo_root.resolve()
    sys.path.insert(0, str(repo / "tools/proof-audit"))
    sys.path.insert(0, str(repo / "packages/lakeport-plugin-storage/tests"))
    import audit as pa  # noqa: E402
    import runner_safety as rs  # noqa: E402

    cfg = json.loads(args.toolchain_config.read_text(encoding="utf-8"))
    plan = build_plan(args, cfg)
    src = P(plan["src"])
    if not src.exists():
        raise FileNotFoundError(
            f"Missing stress source (apply renderer_tailrec_repair.patch and renderer_tailrec_review_fixes.patch first): {src}"
        )
    if args.out_dir.is_symlink():
        raise ValueError("REFUSED: output directory must not be a symlink")
    out_dir = disk_path(P(plan["out_dir"]))
    task_root = P("/home/ubuntu/.cache/lakeport/tasks").resolve()
    if task_root not in out_dir.parents:
        raise ValueError("REFUSED: output must be under disk-backed Lakeport tasks")
    if out_dir.exists():
        raise ValueError("REFUSED: output directory must be new (preserve earlier results)")
    for key in ("leanTcDir", "emsdkDir", "webrtDir", "stdArchive", "emCacheSource"):
        disk_path(P(cfg[key]))
    baseline = rs.resources(out_dir)
    rs.admit(baseline)
    closure_binding = validate_closure(repo, P(plan["closure_dir"]), args.skip_wasm)
    input_binding = execution_inputs(args, cfg)
    stress_source_sha256 = sha256(src)
    (out_dir / "tmp").mkdir(parents=True, exist_ok=False)
    P(plan["driver_c"]).write_text(WASM_DRIVER_C, encoding="utf-8")
    P(plan["node_runner_mjs"]).write_text(WASM_NODE_RUNNER_MJS, encoding="utf-8")

    env = build_execution_env(cfg, out_dir, repo)

    def continuous_guard() -> bool:
        rs.admit(rs.resources(out_dir), baseline)
        return True

    def run_checked(name: str, cmd: list[str], step_env: dict[str, str], timeout_s: int, locked: bool) -> dict[str, Any]:
        cur = rs.resources(out_dir)
        rs.admit(cur, baseline)
        wrapped = pa._wrap_flock_nonblocking(cmd) if locked else cmd
        r = pa.run_bounded(
            wrapped,
            env=step_env,
            timeout_s=timeout_s,
            rss_limit_mb=args.rss_limit_mb,
            cwd=out_dir,
            flock_wrapped=locked,
            preserve_stack_limit=not locked,
            resource_guard=continuous_guard,
        )
        if r.get("lock_busy"):
            raise pa.LockBusyRefusal(f"LOCK_BUSY in {name}")
        log_name = name.replace(":", "-")
        (out_dir / f"{log_name}.stdout.log").write_text(r["stdout"])
        (out_dir / f"{log_name}.stderr.log").write_text(r["stderr"])
        return r

    compile_results = []
    cache_source_binding = None
    with pa.acquire_compile_locks_nonblocking("renderer_tailrec_stress_build"):
        if not args.skip_wasm:
            rs.admit(rs.resources(out_dir), baseline)
            cache_source_binding = copy_private_cache(disk_path(P(cfg["emCacheSource"])), out_dir / "em-cache")
        for step in plan["compile_steps"]:
            step_env = dict(env)
            if step["lean_path"]:
                step_env["LEAN_PATH"] = step["lean_path"]
            r = run_checked(step["name"], step["cmd"], step_env, args.compile_timeout, locked=True)
            compile_results.append(
                {
                    "name": step["name"],
                    "ok": r["ok"],
                    "rc": r["rc"],
                    "wall_s": r["wall_s"],
                    "peak_rss_mb": r["peak_rss_mb"],
                    "stderr_tail": r["stderr"].strip()[-1000:],
                }
            )
            if not r["ok"]:
                raise RuntimeError(f"compile step {step['name']} failed rc={r['rc']}: {(r['stderr'] or r['stdout'])[-2000:]}")
            print(f"  [compile:{step['name']}] ok ({r['wall_s']}s, {r['peak_rss_mb']}MB)", flush=True)

    linked_stack = None
    symbols = None
    if not args.skip_wasm:
        wasm_path = out_dir / "tailrec_stress_wasm.wasm"
        mjs_path = out_dir / "tailrec_stress_wasm.mjs"
        def inspect_command(name: str, cmd: list[str], timeout_s: int) -> dict[str, Any]:
            return run_checked(name, cmd, env, timeout_s, locked=False)
        linked_stack = verify_linked_wasm_stack(wasm_path, mjs_path, args.stack_size, env, inspect_command)
        symbol_path = out_dir / "tailrec_stress_wasm.mjs.symbols"
        wasm_dis_path = P(cfg["emsdkDir"]) / "upstream/bin/wasm-dis"
        symbols = verify_linked_repair_codegen(symbol_path, wasm_path, wasm_dis_path, inspect_command)
    products = [out_dir / "RendererTailRecStress.c", out_dir / "RendererTailRecStress.olean", out_dir / "tailrec_stress_native"]
    if not args.skip_wasm:
        products.extend([out_dir / "RendererTailRecStress.w32.c", out_dir / "RendererTailRecStress.o",
                         out_dir / "wasm_tailrec_driver.c", out_dir / "wasm_tailrec_driver.o", out_dir / "run_wasm_tailrec.mjs",
                         out_dir / "tailrec_stress_wasm.mjs", out_dir / "tailrec_stress_wasm.wasm", out_dir / "tailrec_stress_wasm.mjs.symbols"])
    products.extend(sorted(out_dir.glob("RendererTailRecStress.olean.*")))
    products.extend(sorted(out_dir.glob("RendererTailRecStress.ir*")))
    product_binding = {str(p): sha256(p) for p in products}

    def execute_runs(runs: list[dict[str, Any]]) -> list[dict[str, Any]]:
        results = []
        for item in runs:
            r = run_checked(item["label"], item["cmd"], env, args.run_timeout, locked=False)
            entry = {
                "label": item["label"],
                "ok": run_completed(item["label"], r),
                "process_ok": r["ok"],
                "expected_marker": expected_marker(item["label"]),
                "rc": r["rc"],
                "wall_s": r["wall_s"],
                "peak_rss_mb": r["peak_rss_mb"],
                "stdout": r["stdout"].strip().splitlines(),
                "stderr_tail": r["stderr"].strip()[-1000:],
            }
            results.append(entry)
            print(f"  [{item['label']}] ok={entry['ok']} rc={r['rc']} wall={r['wall_s']}s rss={r['peak_rss_mb']}MB", flush=True)
            if not r["ok"] and entry["stderr_tail"]:
                print("    ERR:", entry["stderr_tail"], flush=True)
        return results

    native_results = execute_runs(plan["native_runs"])
    wasm_results = execute_runs(plan["wasm_runs"])

    end_resources = rs.resources(out_dir)
    rs.admit(end_resources, baseline)
    if sha256(src) != stress_source_sha256 or validate_closure(repo, P(plan["closure_dir"]), args.skip_wasm) != closure_binding:
        raise ValueError("source or closure changed during execution")
    if execution_inputs(args, cfg) != input_binding or any(sha256(P(p)) != h for p, h in product_binding.items()):
        raise ValueError("execution input or compiled product changed during execution")
    if cache_source_binding is not None and tree_hashes(P(cfg["emCacheSource"])) != cache_source_binding:
        raise ValueError("shared cache source changed during execution; no stable binding claimed")
    all_ok = all(x["ok"] for x in compile_results + native_results + wasm_results)
    summary = {
        "ok": all_ok,
        "scope": "requested_workload_diagnostic_only_not_final_acceptance",
        "wasm_executed": not args.skip_wasm,
        "one_mib_wasm_stack": linked_stack is not None and linked_stack["verified_stack_size_bytes"] == 1048576,
        "linked_wasm_stack": linked_stack,
        "post_gc_symbols": symbols,
        "execution_inputs": input_binding,
        "compiled_products_sha256": product_binding,
        "raw_logs_sha256": {str(p.relative_to(out_dir)): sha256(p) for p in sorted(out_dir.glob("*.log"))},
        "cache_isolation": {"private_path": env["EM_CACHE"], "source_snapshot": cache_source_binding},
        "stress_source_sha256": stress_source_sha256,
        "closure_binding": closure_binding,
        "plan": plan,
        "stack_size_bytes": args.stack_size,
        "compile": compile_results,
        "native": native_results,
        "wasm": wasm_results,
        "end_resources": end_resources,
    }
    res_path = P(plan["results_json"])
    res_path.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print("Wrote results to", res_path, flush=True)
    return 0 if all_ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
