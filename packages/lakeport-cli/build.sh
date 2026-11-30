#!/usr/bin/env bash
set -euo pipefail

CLI_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$CLI_DIR/../.." && pwd)"

JOBS_ARG="${LAKEPORT_CLI_JOBS:-}"

usage() {
  cat <<'EOF'
Usage: packages/lakeport-cli/build.sh [options]

Options:
  --jobs <N>   Max concurrent Lean / C compiler workers (default: min(nproc/2, free_ram/2.5GB), min 1)
  --help, -h   Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --jobs) JOBS_ARG="${2:?missing value for --jobs}"; shift 2 ;;
    --jobs=*) JOBS_ARG="${1#*=}"; shift ;;
    --help|-h) usage; exit 0 ;;
    *) echo "build.sh: unknown option '$1'" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ -n "$JOBS_ARG" ]]; then
  if [[ ! "$JOBS_ARG" =~ ^[1-9][0-9]*$ ]]; then
    echo "build.sh: --jobs must be a positive integer (got '$JOBS_ARG')" >&2
    exit 2
  fi
fi

TC="${LAKEPORT_LEAN_TC:-}"
if [[ -z "$TC" ]]; then
  CONFIG="${LAKEPORT_TOOLCHAIN_CONFIG:-$REPO_ROOT/.lakeport/toolchain.json}"
  if [[ ! -f "$CONFIG" ]] && command -v git >/dev/null 2>&1; then
    GIT_COMMON="$(git -C "$REPO_ROOT" rev-parse --git-common-dir 2>/dev/null || true)"
    if [[ -n "$GIT_COMMON" ]]; then
      if [[ "$GIT_COMMON" == /* ]]; then
        COMMON_DIR="$GIT_COMMON"
      else
        COMMON_DIR="$REPO_ROOT/$GIT_COMMON"
      fi
      COMMON_ROOT="$(cd "$COMMON_DIR/.." 2>/dev/null && pwd || true)"
      if [[ -n "$COMMON_ROOT" && -f "$COMMON_ROOT/.lakeport/toolchain.json" ]]; then
        CONFIG="$COMMON_ROOT/.lakeport/toolchain.json"
      fi
    fi
  fi
  if [[ -f "$CONFIG" ]]; then
    TC="$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1])).get("leanTcDir", ""))' "$CONFIG")"
  fi
fi
if [[ -z "$TC" ]] && command -v lean >/dev/null 2>&1; then
  TC="$(lean --print-prefix)"
fi
if [[ -z "$TC" || ! -x "$TC/bin/lean" ]]; then
  echo "build.sh: Lean toolchain not found (set LAKEPORT_LEAN_TC or configure .lakeport/toolchain.json)" >&2
  exit 1
fi

canonicalize_path() {
  local raw="$1"
  if command -v python3 >/dev/null 2>&1; then
    python3 -I -c 'import os,sys; print(os.path.realpath(os.path.abspath(sys.argv[1])))' "$raw"
  elif command -v realpath >/dev/null 2>&1; then
    realpath -m "$raw"
  else
    printf '%s\n' "$raw"
  fi
}

assert_not_dev_shm() {
  local label="$1"
  local raw="$2"
  local resolved
  resolved="$(canonicalize_path "$raw")"
  if [[ "$raw" == "/dev/shm" || "$raw" == /dev/shm/* || "$resolved" == "/dev/shm" || "$resolved" == /dev/shm/* ]]; then
    echo "build.sh: refusing /dev/shm path for $label ($raw -> $resolved)" >&2
    exit 2
  fi
}

resolve_default_jobs() {
  python3 -I - <<'PY'
import os, pathlib, platform, subprocess

cpus = os.cpu_count() or 2
cpu_cap = max(1, cpus // 2)

mem_mib = None
if platform.system() == "Linux":
    try:
        for line in pathlib.Path("/proc/meminfo").read_text(encoding="utf-8").splitlines():
            if line.startswith("MemAvailable:"):
                kb = int(line.split()[1])
                mem_mib = kb // 1024
                break
    except OSError:
        pass
    try:
        cg_lines = pathlib.Path("/proc/self/cgroup").read_text(encoding="utf-8").splitlines()
        rel = next((l[3:].strip() for l in cg_lines if l.startswith("0::")), None)
        if rel is not None:
            segs = [s for s in rel.split("/") if s]
            cur = pathlib.Path("/sys/fs/cgroup")
            for depth in range(len(segs) + 1):
                d = cur.joinpath(*segs[:depth])
                mp = d / "memory.max"
                cp = d / "memory.current"
                if mp.is_file() and cp.is_file():
                    m_raw = mp.read_text(encoding="utf-8").strip()
                    c_raw = cp.read_text(encoding="utf-8").strip()
                    if m_raw.isdigit() and c_raw.isdigit():
                        headroom = max(0, (int(m_raw) - int(c_raw)) // (1024 * 1024))
                        mem_mib = headroom if mem_mib is None else min(mem_mib, headroom)
    except OSError:
        pass
elif platform.system() == "Darwin":
    try:
        out = subprocess.check_output(["sysctl", "-n", "hw.memsize"], text=True).strip()
        if out.isdigit():
            mem_mib = int(out) // (1024 * 1024)
    except (OSError, subprocess.SubprocessError):
        pass

if mem_mib is not None:
    ram_cap = max(1, mem_mib // 2560)  # ~2.5 GB per concurrent lean worker
    jobs = max(1, min(cpu_cap, ram_cap))
else:
    jobs = cpu_cap
print(jobs)
PY
}

JOBS="${JOBS_ARG:-$(resolve_default_jobs)}"

CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
assert_not_dev_shm "XDG_CACHE_HOME/CACHE_HOME" "$CACHE_HOME"
BUILD_DIR="${LAKEPORT_CLI_BUILD_DIR:-$CACHE_HOME/lakeport/tasks/lean-cli-v1/host-build}"
LOCK_DIR="$CACHE_HOME/lakeport/locks"
OUT_BIN="${LAKEPORT_CLI_OUT_BIN:-$CLI_DIR/bin/lakeport}"
export TMPDIR="${LAKEPORT_CLI_TMPDIR:-${TMPDIR:-$CACHE_HOME/lakeport/tasks/lean-cli-v1/tmp}}"
assert_not_dev_shm "LAKEPORT_CLI_BUILD_DIR/BUILD_DIR" "$BUILD_DIR"
assert_not_dev_shm "TMPDIR" "$TMPDIR"
assert_not_dev_shm "LOCK_DIR" "$LOCK_DIR"
assert_not_dev_shm "CLI_DIR" "$CLI_DIR"
assert_not_dev_shm "OUT_BIN" "$OUT_BIN"
if [[ -n "${LAKEPORT_CLI_BUILD_RECEIPT:-}" ]]; then
  assert_not_dev_shm "LAKEPORT_CLI_BUILD_RECEIPT" "$LAKEPORT_CLI_BUILD_RECEIPT"
fi
unset LEAN_SYSROOT LD_PRELOAD LD_AUDIT

mkdir -p "$BUILD_DIR/olean/LakeportCli" "$BUILD_DIR/c" "$BUILD_DIR/obj" "$TMPDIR" "$(dirname "$OUT_BIN")" "$LOCK_DIR"

HOST_OS="$(uname -s)"
CC_BIN="${CC:-cc}"

MODULES=(
  Ffi
  Types
  Toolchain
  Build/LeanScheduler
  InitSemanticSpec
  InitCParser
  InitObjectAudit
  InitArtifactBridge
  InitSemanticPlanner
  WasmCache
  NativeOpt
  SizeReport
  WasmSplit
  Doctor
  Setup
  SelfUpdate
  CssParser
  LpCss
  Utilities
  Toml
  Project
  Config
  Assets
  Tailwind
  PluginHooks
  Progress
  Pipeline
  LpTsx
  WasmNatLit
  ApiCheck
  NativeDeps/XmlMerge
  NativeDeps/AppleMerge
  NativeDeps/Schema
  NativeDeps/Lockfile
  NativeDeps/MavenResolver
  NativeDeps/AppleResolver
  NativeDeps/DesktopResolver
  NativeInputs
  ApkPackager
  IosPackager
  DesktopPackager
  VerifyStage3b
  Build/Common
  Build/ProofAudit
  Build/LeanCompile
  Build/WebBuild
  Build/NativeBuild
  Build
  Reachability
  CheckDaemon
  Mcp/Protocol
  Mcp/Registry
  Mcp/Inspect
  Mcp/Docs
  Mcp/DevEndpoint
  Mcp/Gateway
  Mcp
  NativeDev
  NativeAndroidDev
  DevServer
  TestMcp
  TestNativeInputs
  TestPipeline
  TestCompiler
  Init
  Cli
)

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    python3 -I -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$1"
  fi
}

run_build() {
  python3 -I - "$CLI_DIR" "$BUILD_DIR" "$TC" "$CC_BIN" "$JOBS" "${LAKEPORT_CLI_FORCE_REBUILD:-0}" "${MODULES[@]}" <<'PYDAG'
import concurrent.futures
import hashlib
import heapq
import json
import os
import pathlib
import re
import subprocess
import sys
import threading
import time

cli_dir = pathlib.Path(sys.argv[1]).resolve()
build_dir = pathlib.Path(sys.argv[2]).resolve()
tc_dir = pathlib.Path(sys.argv[3]).resolve()
cc_bin = sys.argv[4]
jobs = max(1, int(sys.argv[5]))
force_rebuild = sys.argv[6] == "1"
modules = sys.argv[7:]

def sha256_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

# Build node maps for all LakeportCli.<MOD> + Main
all_nodes = []
node_src = {}
node_olean = {}
node_c = {}
node_obj = {}
node_stamp = {}
mod_key_by_lean_name = {}

for mod in modules:
    lean_name = "LakeportCli." + mod.replace("/", ".")
    all_nodes.append(mod)
    mod_key_by_lean_name[lean_name] = mod
    node_src[mod] = cli_dir / "src" / "LakeportCli" / f"{mod}.lean"
    node_olean[mod] = build_dir / "olean" / "LakeportCli" / f"{mod}.olean"
    node_c[mod] = build_dir / "c" / f"{mod}.c"
    node_obj[mod] = build_dir / "obj" / f"{mod}.o"
    node_stamp[mod] = build_dir / "obj" / f"{mod}.sha"

all_nodes.append("Main")
mod_key_by_lean_name["Main"] = "Main"
node_src["Main"] = cli_dir / "src" / "Main.lean"
node_olean["Main"] = build_dir / "olean" / "Main.olean"
node_c["Main"] = build_dir / "c" / "Main.c"
node_obj["Main"] = build_dir / "obj" / "Main.o"
node_stamp["Main"] = build_dir / "obj" / "Main.sha"

for node in all_nodes:
    if not node_src[node].is_file():
        raise SystemExit(f"build.sh: missing Lean source: {node_src[node]}")
    node_olean[node].parent.mkdir(parents=True, exist_ok=True)
    node_c[node].parent.mkdir(parents=True, exist_ok=True)
    node_obj[node].parent.mkdir(parents=True, exist_ok=True)

def strip_lean_comments(text: str) -> str:
    text = re.sub(r"--[^\n]*", "", text)
    depth = 0
    i = 0
    n = len(text)
    out = []
    while i < n:
        if text[i:i+2] == "/-":
            depth += 1
            i += 2
        elif depth and text[i:i+2] == "-/":
            depth -= 1
            i += 2
        else:
            if not depth:
                out.append(text[i])
            elif text[i] == "\n":
                out.append("\n")
            i += 1
    return "".join(out)

def parse_internal_imports(path: pathlib.Path) -> list[str]:
    clean = strip_lean_comments(path.read_text(encoding="utf-8"))
    deps = []
    for line in clean.splitlines():
        m = re.match(r"\s*(?:(?:public|private|meta)\s+)*import\s+(.+)", line)
        if m:
            for tok in m.group(1).split():
                if tok in mod_key_by_lean_name:
                    deps.append(mod_key_by_lean_name[tok])
    return sorted(set(deps))

deps = {node: parse_internal_imports(node_src[node]) for node in all_nodes}
rdeps = {node: [] for node in all_nodes}
for node, ds in deps.items():
    for d in ds:
        rdeps[d].append(node)

# Verify acyclic & compute topological order
in_deg = {node: len(deps[node]) for node in all_nodes}
topo = []
q = [n for n in all_nodes if in_deg[n] == 0]
while q:
    cur = q.pop(0)
    topo.append(cur)
    for nxt in rdeps[cur]:
        in_deg[nxt] -= 1
        if in_deg[nxt] == 0:
            q.append(nxt)
if len(topo) != len(all_nodes):
    cyc = sorted(set(all_nodes) - set(topo))
    raise SystemExit(f"build.sh: import cycle detected among CLI modules: {cyc}")

# Critical-path height (longest chain to a sink) to schedule spine modules first
height = {}
for node in reversed(topo):
    height[node] = 1 + max((height[nxt] for nxt in rdeps[node]), default=0)

# Setup embeds runtime-bundle-contract.json at compile time
contract_path = cli_dir / "src" / "LakeportCli" / "runtime-bundle-contract.json"
contract_stamp = build_dir / "olean" / "LakeportCli" / "Setup.contract.sha256"
contract_sha = sha256_file(contract_path) if contract_path.is_file() else ""
contract_changed = (
    not contract_stamp.is_file()
    or contract_stamp.read_text(encoding="utf-8").strip() != contract_sha
)

# Determine dirty set using DAG dependencies (sound transitive invalidation)
dirty = set()
for node in topo:
    src = node_src[node]
    ol = node_olean[node]
    cf = node_c[node]
    need = (
        force_rebuild
        or (node == "Setup" and contract_changed)
        or not ol.is_file()
        or not cf.is_file()
        or src.stat().st_mtime > ol.stat().st_mtime
        or src.stat().st_mtime > cf.stat().st_mtime
        or any(d in dirty for d in deps[node])
    )
    if need:
        dirty.add(node)

# RSS sampler for active Lean worker PIDs (Linux /proc/<pid>/status)
active_pids = set()
pid_lock = threading.Lock()
peak_combined_rss_kb = 0
peak_single_rss_kb = 0
stop_sampler = threading.Event()

def read_vmrss_kb(pid: int) -> int:
    try:
        for line in pathlib.Path(f"/proc/{pid}/status").read_text(encoding="utf-8").splitlines():
            if line.startswith("VmRSS:"):
                return int(line.split()[1])
    except (OSError, ValueError):
        return 0
    return 0

def sampler_loop():
    global peak_combined_rss_kb, peak_single_rss_kb
    while not stop_sampler.is_set():
        with pid_lock:
            pids = list(active_pids)
        if pids:
            total = 0
            for p in pids:
                rss = read_vmrss_kb(p)
                if rss > peak_single_rss_kb:
                    peak_single_rss_kb = rss
                total += rss
            if total > peak_combined_rss_kb:
                peak_combined_rss_kb = total
        stop_sampler.wait(0.1)

sampler_thread = threading.Thread(target=sampler_loop, daemon=True)
sampler_thread.start()

lean_env = dict(os.environ, LEAN_PATH=str(build_dir / "olean"), LEAN_NUM_THREADS="1")
lean_bin = str(tc_dir / "bin" / "lean")
src_root_arg = f"--root={cli_dir / 'src'}"

def compile_lean_node(node: str):
    t0 = time.monotonic()
    cmd = [lean_bin, "-j1", src_root_arg, "-o", str(node_olean[node]), "-c", str(node_c[node]), str(node_src[node])]
    proc = subprocess.Popen(cmd, env=lean_env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    with pid_lock:
        active_pids.add(proc.pid)
    try:
        out, err = proc.communicate()
    finally:
        with pid_lock:
            active_pids.discard(proc.pid)
    dt = round(time.monotonic() - t0, 3)
    if proc.returncode != 0:
        return node, proc.returncode, dt, out, err
    if node == "Setup" and contract_sha:
        contract_stamp.write_text(contract_sha + "\n", encoding="utf-8")
    return node, 0, dt, out, err

# DAG-parallel Lean compilation
lean_t0 = time.monotonic()
per_module_s = {}
rem_deps = {node: len([d for d in deps[node] if d in dirty]) for node in dirty}
ready_heap = []
for node, cnt in rem_deps.items():
    if cnt == 0:
        heapq.heappush(ready_heap, (-height[node], node))

failed_lean = []
running = {}
if dirty:
    with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
        while ready_heap or running:
            while not failed_lean and ready_heap and len(running) < jobs:
                _, node = heapq.heappop(ready_heap)
                fut = pool.submit(compile_lean_node, node)
                running[fut] = node
            if not running:
                break
            done, _ = concurrent.futures.wait(running.keys(), return_when=concurrent.futures.FIRST_COMPLETED)
            for fut in done:
                running.pop(fut)
                node, rc, dt, out, err = fut.result()
                per_module_s[node] = dt
                if rc != 0:
                    failed_lean.append((node, rc, out, err))
                else:
                    for nxt in rdeps[node]:
                        if nxt in rem_deps:
                            rem_deps[nxt] -= 1
                            if rem_deps[nxt] == 0:
                                heapq.heappush(ready_heap, (-height[nxt], nxt))

stop_sampler.set()
sampler_thread.join(timeout=2.0)
lean_wall_s = round(time.monotonic() - lean_t0, 3)

if failed_lean:
    for node, rc, out, err in failed_lean:
        sys.stderr.write(f"build.sh: lean compile failed for {node} (exit {rc})\n")
        if out:
            sys.stderr.write(out)
        if err:
            sys.stderr.write(err)
    raise SystemExit(failed_lean[0][1] or 1)

# Parallel C compilation with sha256 stamp caching
cc_t0 = time.monotonic()
cc_tasks = []
for node in all_nodes:
    cf = node_c[node]
    of = node_obj[node]
    sf = node_stamp[node]
    sha = sha256_file(cf)
    if not of.is_file() or not sf.is_file() or sf.read_text(encoding="utf-8").strip() != sha:
        cc_tasks.append((node, cf, of, sf, sha))

ffi_c = cli_dir / "c" / "cli_ffi.c"
ffi_o = build_dir / "obj" / "cli_ffi.o"
ffi_sha = sha256_file(ffi_c)
ffi_stamp = build_dir / "obj" / "cli_ffi.sha"
cc_tasks.append(("cli_ffi", ffi_c, ffi_o, ffi_stamp, ffi_sha))

def compile_c_task(item):
    name, cf, of, sf, sha = item
    cmd = [cc_bin, "-O2", "-ffunction-sections", "-fdata-sections", f"-I{tc_dir / 'include'}", "-c", str(cf), "-o", str(of)]
    r = subprocess.run(cmd, text=True, capture_output=True)
    if r.returncode != 0:
        return name, r.returncode, r.stdout, r.stderr
    sf.write_text(sha + "\n", encoding="utf-8")
    return name, 0, r.stdout, r.stderr

failed_cc = []
if cc_tasks:
    with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
        futs = [pool.submit(compile_c_task, item) for item in cc_tasks]
        for fut in concurrent.futures.as_completed(futs):
            name, rc, out, err = fut.result()
            if rc != 0:
                failed_cc.append((name, rc, out, err))

cc_wall_s = round(time.monotonic() - cc_t0, 3)

if failed_cc:
    for name, rc, out, err in failed_cc:
        sys.stderr.write(f"build.sh: C compile failed for {name} (exit {rc})\n")
        if out:
            sys.stderr.write(out)
        if err:
            sys.stderr.write(err)
    raise SystemExit(failed_cc[0][1] or 1)

metrics = {
    "jobs": jobs,
    "modules_total": len(all_nodes),
    "modules_rebuilt": len(dirty),
    "c_compiled": len(cc_tasks),
    "lean_wall_s": lean_wall_s,
    "cc_wall_s": cc_wall_s,
    "peak_combined_rss_mib": round(peak_combined_rss_kb / 1024.0, 1),
    "peak_single_rss_mib": round(peak_single_rss_kb / 1024.0, 1),
    "per_module_s": dict(sorted(per_module_s.items())),
}
(build_dir / "dag-metrics.json").write_text(json.dumps(metrics, indent=2) + "\n", encoding="utf-8")
print(
    f"build.sh: DAG-parallel compile complete (jobs={jobs}, lean_rebuilt={len(dirty)}/{len(all_nodes)} "
    f"in {lean_wall_s}s, cc={len(cc_tasks)} in {cc_wall_s}s, "
    f"peak_rss={metrics['peak_combined_rss_mib']} MiB combined / {metrics['peak_single_rss_mib']} MiB single)",
    flush=True,
)
PYDAG

  O_FILES=()
  for MOD in "${MODULES[@]}" Main; do
    O_FILES+=("$BUILD_DIR/obj/$MOD.o")
  done
  O_FILES+=("$BUILD_DIR/obj/cli_ffi.o")

  if [[ "$HOST_OS" == "Darwin" ]]; then
    LEAN_CC="$CC_BIN" "$TC/bin/leanc" -O2 -Wl,-dead_strip \
      "${O_FILES[@]}" \
      -L"$TC/lib" -lz -lpthread \
      -Wl,-rpath,@loader_path/../lib \
      -Wl,-rpath,"$TC/lib/lean" -Wl,-rpath,"$TC/lib" \
      -o "${OUT_BIN}.new"
  else
    LEAN_CC="$CC_BIN" "$TC/bin/leanc" -O2 -Wl,--gc-sections \
      "${O_FILES[@]}" \
      -L"$TC/lib" -lz -lpthread \
      -Wl,-rpath,'$ORIGIN/../lib' \
      -Wl,-rpath,"$TC/lib/lean" -Wl,-rpath,"$TC/lib" \
      -o "${OUT_BIN}.new"
  fi
}

# Publish the binary, retained object manifest, and optional receipt before releasing build locks.
finalize_build() {
if [[ "$HOST_OS" == "Darwin" ]]; then
  strip -x "${OUT_BIN}.new" 2>/dev/null || true
else
  strip -s "${OUT_BIN}.new" 2>/dev/null || true
fi
mv -f "${OUT_BIN}.new" "$OUT_BIN"
chmod +x "$OUT_BIN"

if [[ "${KEEP_BUILD_DIR:-0}" == "1" ]]; then
  python3 -I - "$BUILD_DIR" "$CLI_DIR" "$OUT_BIN" "${MODULES[@]}" <<'PYOBJ'
import hashlib, json, pathlib, sys

build_dir = pathlib.Path(sys.argv[1]).resolve()
cli_dir = pathlib.Path(sys.argv[2]).resolve()
bin_path = pathlib.Path(sys.argv[3]).resolve()
modules = sys.argv[4:]

def sha256_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

mods = {}
for mod in modules:
    src = cli_dir / "src" / "LakeportCli" / f"{mod}.lean"
    olean = build_dir / "olean" / "LakeportCli" / f"{mod}.olean"
    cfile = build_dir / "c" / f"{mod}.c"
    ofile = build_dir / "obj" / f"{mod}.o"
    mods[mod] = {
        "source_sha256": sha256_file(src),
        "olean_sha256": sha256_file(olean),
        "c_sha256": sha256_file(cfile),
        "obj_sha256": sha256_file(ofile),
    }

receipt = {
    "schema": "lakeport.cli-build-objects/1",
    "cli_sha256": sha256_file(bin_path),
    "cli_ffi": {
        "source_sha256": sha256_file(cli_dir / "c" / "cli_ffi.c"),
        "obj_sha256": sha256_file(build_dir / "obj" / "cli_ffi.o"),
    },
    "modules": mods,
}
(build_dir / "build-objects-receipt.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
PYOBJ
fi

if [[ -n "${LAKEPORT_CLI_BUILD_RECEIPT:-}" ]]; then
  mkdir -p "$(dirname "$LAKEPORT_CLI_BUILD_RECEIPT")"
  python3 -I - "$LAKEPORT_CLI_BUILD_RECEIPT" "$CLI_DIR" "$REPO_ROOT" "$TC" "$CC_BIN" "$BUILD_DIR" "$TMPDIR" "$BUILD_START_EPOCH" "$OUT_BIN" "$JOBS" "${MODULES[@]}" <<'PY'
import hashlib, json, os, pathlib, platform, subprocess, sys, time

receipt_path = pathlib.Path(sys.argv[1])
cli_dir = pathlib.Path(sys.argv[2]).resolve()
repo_root = pathlib.Path(sys.argv[3]).resolve()
tc_dir = pathlib.Path(sys.argv[4]).resolve()
cc_bin = sys.argv[5]
build_dir = pathlib.Path(sys.argv[6]).resolve()
tmp_dir = pathlib.Path(sys.argv[7]).resolve()
start_epoch = float(sys.argv[8])
bin_path = pathlib.Path(sys.argv[9]).resolve()
jobs = int(sys.argv[10])
modules = sys.argv[11:]
elapsed_s = round(max(0.0, time.time() - start_epoch), 3)

def sha256_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

def run_out(argv, cwd=None):
    try:
        r = subprocess.run(argv, cwd=cwd, text=True, capture_output=True, check=False)
        return r.returncode, r.stdout.strip(), r.stderr.strip()
    except OSError as e:
        return 127, "", str(e)

bin_sha = sha256_file(bin_path)
bin_bytes = bin_path.stat().st_size

_, git_head, _ = run_out(["git", "rev-parse", "HEAD"], cwd=repo_root)
_, git_branch, _ = run_out(["git", "rev-parse", "--abbrev-ref", "HEAD"], cwd=repo_root)
st_res = subprocess.run(
    ["git", "status", "--porcelain=v1", "-uall"],
    cwd=repo_root,
    text=True,
    capture_output=True,
    check=False,
)
git_status_raw = st_res.stdout.rstrip("\r\n")
dirty_files = {}
for line in git_status_raw.splitlines():
    if len(line) < 4:
        continue
    rel = line[3:].split(" -> ")[-1].strip()
    fp = repo_root / rel
    if fp.is_file() and not fp.is_symlink():
        dirty_files[rel] = sha256_file(fp)
    else:
        dirty_files[rel] = "missing-or-nonregular"

source_closure = {}
for mod in modules:
    p = cli_dir / "src" / "LakeportCli" / f"{mod}.lean"
    source_closure[str(p.relative_to(repo_root))] = sha256_file(p)
for extra in [
    cli_dir / "src" / "Main.lean",
    cli_dir / "src" / "LakeportCli" / "runtime-bundle-contract.json",
    cli_dir / "c" / "cli_ffi.c",
    cli_dir / "build.sh",
    cli_dir / "build.ps1",
]:
    if extra.is_file():
        source_closure[str(extra.relative_to(repo_root))] = sha256_file(extra)

web_runtime_assets = {}
wr_dir = cli_dir / "web-runtime"
if wr_dir.is_dir():
    for fp in sorted(wr_dir.rglob("*")):
        if fp.is_file():
            web_runtime_assets[str(fp.relative_to(repo_root))] = sha256_file(fp)

_, lean_ver, _ = run_out([str(tc_dir / "bin" / "lean"), "--version"])
_, cc_ver, _ = run_out([cc_bin, "--version"])
toolchain_hashes = {}
for rel in [
    "bin/lean",
    "bin/leanc",
    "lib/lean/libleanshared.so",
    "lib/lean/libleanshared_1.so",
    "lib/lean/libleanshared_2.so",
    "lib/lean/libInit_shared.so",
]:
    fp = tc_dir / rel
    if fp.is_file():
        toolchain_hashes[str(fp)] = sha256_file(fp)

dag_metrics_path = build_dir / "dag-metrics.json"
dag_metrics = json.loads(dag_metrics_path.read_text(encoding="utf-8")) if dag_metrics_path.is_file() else None

receipt = {
    "schema": "lakeport.cli-build-receipt/1",
    "generated_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    "exit_status": 0,
    "wall_seconds": elapsed_s,
    "host": {
        "os": platform.system(),
        "machine": platform.machine(),
    },
    "binary": {
        "path": str(bin_path),
        "bytes": bin_bytes,
        "sha256": bin_sha,
    },
    "git": {
        "repo_root": str(repo_root),
        "head": git_head,
        "branch": git_branch,
        "dirty": bool(dirty_files),
        "dirty_files_sha256": dirty_files,
    },
    "build": {
        "script": str(cli_dir / "build.sh"),
        "lean_argv_template": [str(tc_dir / "bin" / "lean"), "-j1", f"--root={cli_dir / 'src'}", "-o", "<olean>", "-c", "<c>", "<src>"],
        "cc_argv_template": [cc_bin, "-O2", "-ffunction-sections", "-fdata-sections", f"-I{tc_dir / 'include'}", "-c", "<c>", "-o", "<o>"],
        "leanc_link_bin": str(tc_dir / "bin" / "leanc"),
        "build_dir": str(build_dir),
        "tmpdir": str(tmp_dir),
        "jobs": jobs,
        "keep_build_dir": os.environ.get("KEEP_BUILD_DIR", "0") == "1",
        "force_rebuild": os.environ.get("LAKEPORT_CLI_FORCE_REBUILD", "0") == "1",
        "module_count": len(modules) + 1,
    },
    "toolchain": {
        "dir": str(tc_dir),
        "lean_version": lean_ver,
        "cc_bin": cc_bin,
        "cc_version_first_line": cc_ver.splitlines()[0] if cc_ver else "",
        "files_sha256": toolchain_hashes,
    },
    "source_closure_sha256": source_closure,
    "web_runtime_assets_sha256": web_runtime_assets,
    "trust_boundary": {
        "note": "SHA-256 digests provide empirical build/source binding; Lean compiler, C compiler/linker, OS filesystem, and cryptographic hash collision resistance remain trusted.",
    },
}
if dag_metrics is not None:
    receipt["dag_metrics"] = dag_metrics
receipt_path.write_text(json.dumps(receipt, indent=2, sort_keys=False) + "\n")
PY
fi

if [[ "${KEEP_BUILD_DIR:-0}" != "1" ]]; then
  rm -rf "$BUILD_DIR"
fi
}

BUILD_START_EPOCH="$(python3 -I -c 'import time; print(f"{time.time():.6f}")' 2>/dev/null || date +%s)"
LOCK_PURE="$LOCK_DIR/pure-compile.lock"
LOCK_BUILD="$LOCK_DIR/lean-build.lock"

export LEAN_NUM_THREADS="${LEAN_NUM_THREADS:-1}"

if command -v flock >/dev/null 2>&1; then
  export CLI_DIR TC BUILD_DIR HOST_OS CC_BIN REPO_ROOT BUILD_START_EPOCH OUT_BIN JOBS
  export -f sha256_file run_build finalize_build
  # Pass MODULES via positional args so subshell has exact array.
  # Default: fail fast (75) if either canonical lock is busy; set LAKEPORT_CLI_LOCK_WAIT=1 to block until acquired.
  rc=0
  if [[ "${LAKEPORT_CLI_LOCK_WAIT:-0}" == "1" ]]; then
    flock "$LOCK_PURE" flock "$LOCK_BUILD" bash -euo pipefail -c '
      BUILD_START_EPOCH="$(python3 -I -c "import time; print(f\"{time.time():.6f}\")" 2>/dev/null || date +%s)"
      export BUILD_START_EPOCH
      MODULES=("$@")
      run_build
      finalize_build
    ' _ "${MODULES[@]}" || rc=$?
  else
    flock -n -E 75 "$LOCK_PURE" flock -n -E 75 "$LOCK_BUILD" bash -euo pipefail -c '
      BUILD_START_EPOCH="$(python3 -I -c "import time; print(f\"{time.time():.6f}\")" 2>/dev/null || date +%s)"
      export BUILD_START_EPOCH
      MODULES=("$@")
      run_build
      finalize_build
    ' _ "${MODULES[@]}" || rc=$?
  fi
  if [[ "$rc" -ne 0 ]]; then
    if [[ "$rc" -eq 75 ]]; then
      echo "build.sh: refusing concurrent compile; canonical lock busy ($LOCK_PURE / $LOCK_BUILD)" >&2
    fi
    exit "$rc"
  fi
else
  # Portable non-blocking mkdir-based locks for macOS / Windows without flock
  # (aligned with scripts/release/hermetic/lib.sh with_compile_locks).
  LOCK_PURE_DIR="$LOCK_DIR/pure-compile.lockdir"
  LOCK_BUILD_DIR="$LOCK_DIR/lean-build.lockdir"
  acquire_lockdir_nonblocking() {
    local ld="$1"
    if mkdir "$ld" 2>/dev/null; then
      printf '%s\n' "$$" > "$ld/.pid.$$.tmp" && mv -f "$ld/.pid.$$.tmp" "$ld/pid"
      return 0
    fi
    # Safe stale dead-PID recovery (never delete a lock held by a live PID or missing pid)
    local holder=""
    for _ in 1 2 3 4 5; do
      if [[ -f "$ld/pid" ]]; then
        holder="$(tr -d '[:space:]' < "$ld/pid" 2>/dev/null || true)"
        [[ -n "$holder" ]] && break
      fi
      sleep 0.02
    done
    if [[ "$holder" =~ ^[0-9]+$ ]] && ! kill -0 "$holder" 2>/dev/null; then
      local rec="${ld}.recover"
      if mkdir "$rec" 2>/dev/null; then
        local holder2=""
        [[ -f "$ld/pid" ]] && holder2="$(tr -d '[:space:]' < "$ld/pid" 2>/dev/null || true)"
        if [[ "$holder2" == "$holder" ]] && ! kill -0 "$holder" 2>/dev/null; then
          rm -rf "$ld"
          if mkdir "$ld" 2>/dev/null; then
            printf '%s\n' "$$" > "$ld/.pid.$$.tmp" && mv -f "$ld/.pid.$$.tmp" "$ld/pid"
            rmdir "$rec" 2>/dev/null || true
            return 0
          fi
        fi
        rmdir "$rec" 2>/dev/null || true
      fi
    fi
    return 1
  }
  release_lockdir_owned() {
    local ld="$1"
    [[ -d "$ld" ]] || return 0
    local holder=""
    [[ -f "$ld/pid" ]] && holder="$(tr -d '[:space:]' < "$ld/pid" 2>/dev/null || true)"
    if [[ -z "$holder" || "$holder" == "$$" ]]; then
      rm -rf "$ld" 2>/dev/null || true
    fi
  }
  if ! acquire_lockdir_nonblocking "$LOCK_PURE_DIR"; then
    echo "build.sh: refusing concurrent compile; lock sentinel busy ($LOCK_PURE_DIR)" >&2
    exit 75
  fi
  trap 'release_lockdir_owned "$LOCK_PURE_DIR"' EXIT
  if ! acquire_lockdir_nonblocking "$LOCK_BUILD_DIR"; then
    release_lockdir_owned "$LOCK_PURE_DIR"
    trap - EXIT
    echo "build.sh: refusing concurrent compile; lock sentinel busy ($LOCK_BUILD_DIR)" >&2
    exit 75
  fi
  cleanup_lock() { release_lockdir_owned "$LOCK_BUILD_DIR"; release_lockdir_owned "$LOCK_PURE_DIR"; }
  trap cleanup_lock EXIT
  run_build
  finalize_build
  cleanup_lock
  trap - EXIT
fi
