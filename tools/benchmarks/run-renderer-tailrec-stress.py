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
import shlex
import sys
from typing import Any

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
    return bool(result["ok"] and result["stdout"].splitlines().count(expected_marker(label)) == 1)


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
        "-sEXPORTED_FUNCTIONS=_lp_bench_init,_lp_bench_run",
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
        raise FileNotFoundError(f"Missing stress source (apply renderer_tailrec_repair.patch first): {src}")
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
    stress_source_sha256 = sha256(src)
    (out_dir / "tmp").mkdir(parents=True, exist_ok=False)
    P(plan["driver_c"]).write_text(WASM_DRIVER_C, encoding="utf-8")
    P(plan["node_runner_mjs"]).write_text(WASM_NODE_RUNNER_MJS, encoding="utf-8")

    tc = P(cfg["leanTcDir"])
    env = os.environ.copy()
    env["TMPDIR"] = str(out_dir / "tmp")
    env["EM_CACHE"] = str(cfg["emCacheSource"])
    env["EMCC_CORES"] = "1"
    env["LEAN_NUM_THREADS"] = "1"
    env["LAKEPORT_LEAN_TC"] = str(tc)
    env["LAKEPORT_REPO"] = str(repo)
    env["PATH"] = f"{tc / 'bin'}:{P(cfg['emsdkDir']) / 'node/16.20.0_64bit/bin'}:{env.get('PATH', '')}"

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
        )
        if r.get("lock_busy"):
            raise pa.LockBusyRefusal(f"LOCK_BUSY in {name}")
        return r

    compile_results = []
    with pa.acquire_compile_locks_nonblocking("renderer_tailrec_stress_build"):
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
    all_ok = all(x["ok"] for x in compile_results + native_results + wasm_results)
    summary = {
        "ok": all_ok,
        "scope": "requested_workload_diagnostic_only_not_final_acceptance",
        "wasm_executed": not args.skip_wasm,
        "one_mib_wasm_stack": not args.skip_wasm and args.stack_size == 1048576,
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
