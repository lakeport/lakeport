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

HOST_OS="$(uname -s)"
IS_WIN32=0
EXE_EXT=""
case "$HOST_OS" in
  MINGW*|MSYS*|CYGWIN*) IS_WIN32=1; EXE_EXT=".exe" ;;
esac

detect_py() {
  if [[ -n "${HERMETIC_PYTHON:-}" ]] && "$HERMETIC_PYTHON" -I -c 'import sys; assert sys.version_info >= (3, 8)' >/dev/null 2>&1; then
    printf '%s\n' "$HERMETIC_PYTHON"
    return 0
  fi
  local cand
  for cand in /usr/bin/python3 "$(command -v python3 2>/dev/null || true)" "$(command -v python 2>/dev/null || true)" \
              "/c/Program Files/Python313/python.exe" "/c/Program Files/Python312/python.exe" "/c/Program Files/Python311/python.exe"; do
    [[ -n "$cand" && -x "$cand" ]] || continue
    if "$cand" -I -c 'import sys; assert sys.version_info >= (3, 8)' >/dev/null 2>&1; then
      printf '%s\n' "$cand"
      return 0
    fi
  done
  echo "build.sh: python >= 3.8 not found" >&2
  return 1
}
PY_BIN="$(detect_py)"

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
    TC="$("$PY_BIN" -I -c 'import json,sys; print(json.load(open(sys.argv[1])).get("leanTcDir", ""))' "$CONFIG")"
  fi
fi
if [[ -z "$TC" ]] && command -v "lean${EXE_EXT}" >/dev/null 2>&1; then
  TC="$("lean${EXE_EXT}" --print-prefix | tr -d '\r')"
fi
if [[ "$IS_WIN32" -eq 1 && -n "$TC" ]] && command -v cygpath >/dev/null 2>&1; then
  TC="$(cygpath -u "$TC")"
fi
if [[ -z "$TC" || ! -x "$TC/bin/lean${EXE_EXT}" ]]; then
  echo "build.sh: Lean toolchain not found (set LAKEPORT_LEAN_TC or configure .lakeport/toolchain.json)" >&2
  exit 1
fi

canonicalize_path() {
  local raw="$1"
  local norm="$raw"
  if [[ "$IS_WIN32" -eq 1 ]] && command -v cygpath >/dev/null 2>&1; then
    norm="$(cygpath -m "$raw")"
  fi
  local resolved
  resolved="$("$PY_BIN" -I -c 'import os,sys; print(os.path.realpath(os.path.abspath(sys.argv[1])))' "$norm")"
  if [[ "$IS_WIN32" -eq 1 ]] && command -v cygpath >/dev/null 2>&1; then
    cygpath -u "$resolved"
  else
    printf '%s\n' "$resolved"
  fi
}

assert_not_dev_shm() {
  if [[ "$IS_WIN32" -eq 1 ]]; then
    return 0
  fi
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
  "$PY_BIN" -I - <<'PY'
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
OUT_BIN="${LAKEPORT_CLI_OUT_BIN:-$CLI_DIR/bin/lakeport${EXE_EXT}}"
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

if [[ "$IS_WIN32" -eq 1 ]]; then
  CC_BIN="${CC:-$TC/bin/clang.exe}"
else
  CC_BIN="${CC:-cc}"
fi

MODULES=(
  Ffi
  Types
  Progress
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
    "$PY_BIN" -I -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$1"
  fi
}

to_native_path() {
  if [[ "$IS_WIN32" -eq 1 ]] && command -v cygpath >/dev/null 2>&1; then
    cygpath -m "$1"
  else
    printf '%s\n' "$1"
  fi
}

run_build() {
  local cli_dir_arg build_dir_arg tc_arg cc_arg
  cli_dir_arg="$(to_native_path "$CLI_DIR")"
  build_dir_arg="$(to_native_path "$BUILD_DIR")"
  tc_arg="$(to_native_path "$TC")"
  cc_arg="$(to_native_path "$CC_BIN")"
  "$PY_BIN" -I - "$cli_dir_arg" "$build_dir_arg" "$tc_arg" "$cc_arg" "$JOBS" "${LAKEPORT_CLI_FORCE_REBUILD:-0}" "${MODULES[@]}" <<'PYDAG'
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

is_win = (os.name == "nt")
lean_env = dict(os.environ, LEAN_PATH=str(build_dir / "olean"), LEAN_NUM_THREADS="1")
lean_bin = str(tc_dir / "bin" / ("lean.exe" if is_win else "lean"))
leanc_bin = str(tc_dir / "bin" / ("leanc.exe" if is_win else "leanc"))
src_root_arg = f"--root={cli_dir / 'src'}"

def discover_win_sdk():
    sdk_json = os.environ.get("LAKEPORT_WIN_SDK_JSON", "")
    if sdk_json and pathlib.Path(sdk_json).is_file():
        return json.loads(pathlib.Path(sdk_json).read_text(encoding="utf-8"))
    def ver_key(name: str):
        return tuple(int(x) for x in re.findall(r"\d+", name))
    vs_root = None
    vswhere = pathlib.Path(os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)")) / "Microsoft Visual Studio/Installer/vswhere.exe"
    if vswhere.is_file():
        r = subprocess.run([str(vswhere), "-latest", "-products", "*", "-requires", "Microsoft.VisualStudio.Component.VC.Tools.x86.x64", "-property", "installationPath"], capture_output=True, text=True, check=False)
        if r.returncode == 0 and r.stdout.strip():
            vs_root = pathlib.Path(r.stdout.strip())
    if vs_root is None:
        for cand in (pathlib.Path(r"C:\BuildTools"), pathlib.Path(r"C:\Program Files\Microsoft Visual Studio\2022\BuildTools")):
            if (cand / "VC/Tools/MSVC").is_dir():
                vs_root = cand
                break
    if vs_root is None or not (vs_root / "VC/Tools/MSVC").is_dir():
        raise SystemExit("build.sh: Visual Studio BuildTools (VC/Tools/MSVC) not found for cli_ffi.c")
    msvc_vers = sorted([p for p in (vs_root / "VC/Tools/MSVC").iterdir() if p.is_dir() and (p / "include").is_dir() and (p / "lib/x64/libcmt.lib").is_file()], key=lambda p: ver_key(p.name))
    if not msvc_vers:
        raise SystemExit("build.sh: no MSVC version found under VC/Tools/MSVC")
    msvc_dir = msvc_vers[-1]
    kits_root = pathlib.Path(os.environ.get("WindowsSdkDir") or (pathlib.Path(os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)")) / "Windows Kits/10"))
    inc_root = kits_root / "Include"
    lib_root = kits_root / "Lib"
    sdk_vers = sorted([p.name for p in inc_root.iterdir() if p.is_dir() and (p / "ucrt").is_dir() and (p / "um").is_dir() and (lib_root / p.name / "ucrt/x64").is_dir()], key=ver_key)
    if not sdk_vers:
        raise SystemExit(f"build.sh: no Windows 10/11 SDK found under {kits_root}")
    sdk_ver = sdk_vers[-1]
    return {
        "msvc_include": str(msvc_dir / "include"),
        "msvc_lib": str(msvc_dir / "lib/x64"),
        "sdk_ucrt_include": str(inc_root / sdk_ver / "ucrt"),
        "sdk_um_include": str(inc_root / sdk_ver / "um"),
        "sdk_shared_include": str(inc_root / sdk_ver / "shared"),
        "sdk_ucrt_lib": str(lib_root / sdk_ver / "ucrt/x64"),
    }

win_sdk = discover_win_sdk() if is_win else None
zlib_inc = os.environ.get("LAKEPORT_ZLIB_INCLUDE") or os.environ.get("ZLIB_INCLUDE_DIR") or ""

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
    if is_win:
        if name == "cli_ffi":
            cmd = [
                cc_bin, "--target=x86_64-pc-windows-msvc", "-fms-runtime-lib=static",
                "-O2", "-ffunction-sections", "-fdata-sections",
                "-D_CRT_SECURE_NO_WARNINGS", "-D_CRT_NONSTDC_NO_DEPRECATE",
                f"-I{tc_dir / 'include'}",
                "-isystem", win_sdk["msvc_include"],
                "-isystem", win_sdk["sdk_ucrt_include"],
                "-isystem", win_sdk["sdk_um_include"],
                "-isystem", win_sdk["sdk_shared_include"],
            ]
            if zlib_inc:
                cmd.extend(["-isystem", zlib_inc])
            cmd.extend(["-c", str(cf), "-o", str(of)])
        else:
            cmd = [leanc_bin, "-O2", "-ffunction-sections", "-fdata-sections", "-c", str(cf), "-o", str(of)]
    else:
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
    O_FILES+=("$(to_native_path "$BUILD_DIR/obj/$MOD.o")")
  done
  O_FILES+=("$(to_native_path "$BUILD_DIR/obj/cli_ffi.o")")

  if [[ "$IS_WIN32" -eq 1 ]]; then
    local zlib_link_args=()
    if [[ -n "${LAKEPORT_ZLIB_LIB:-}" && -f "$LAKEPORT_ZLIB_LIB" ]]; then
      zlib_link_args=("$(to_native_path "$LAKEPORT_ZLIB_LIB")")
    elif [[ -n "${ZLIB_LIB_DIR:-}" && -f "$ZLIB_LIB_DIR/libz.a" ]]; then
      zlib_link_args=("$(to_native_path "$ZLIB_LIB_DIR/libz.a")")
    else
      zlib_link_args=(-lz)
    fi
    local win_lib_args=()
    while IFS= read -r ldir; do
      # Native Windows Python prints CRLF; a trailing CR makes every -L directory invalid and the
      # MSVC-target objects' /DEFAULTLIB:libcmt then fails to resolve (liblibcmt.a not found).
      ldir="${ldir%$'\r'}"
      [[ -n "$ldir" ]] && win_lib_args+=(-L "$ldir")
    done < <("$PY_BIN" -I - <<'PYWINLIB'
import json, os, pathlib, re, subprocess
sdk_json = os.environ.get("LAKEPORT_WIN_SDK_JSON", "")
if sdk_json and pathlib.Path(sdk_json).is_file():
    d = json.loads(pathlib.Path(sdk_json).read_text(encoding="utf-8"))
    for k in ("msvc_lib", "sdk_ucrt_lib"):
        if d.get(k):
            print(pathlib.Path(d[k]).as_posix())
    raise SystemExit(0)
def ver_key(s): return tuple(int(x) for x in re.findall(r"\d+", s))
pf86 = pathlib.Path(os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)"))
vs_root = None
vswhere = pf86 / "Microsoft Visual Studio/Installer/vswhere.exe"
if vswhere.is_file():
    r = subprocess.run([str(vswhere), "-latest", "-products", "*", "-requires", "Microsoft.VisualStudio.Component.VC.Tools.x86.x64", "-property", "installationPath"], capture_output=True, text=True, check=False)
    if r.returncode == 0 and r.stdout.strip():
        vs_root = pathlib.Path(r.stdout.strip())
if vs_root is None:
    for c in (pathlib.Path(r"C:\BuildTools"), pathlib.Path(r"C:\Program Files\Microsoft Visual Studio\2022\BuildTools")):
        if (c / "VC/Tools/MSVC").is_dir():
            vs_root = c; break
if vs_root and (vs_root / "VC/Tools/MSVC").is_dir():
    vs = sorted([p for p in (vs_root / "VC/Tools/MSVC").iterdir() if p.is_dir() and (p / "lib/x64/libcmt.lib").is_file()], key=lambda p: ver_key(p.name))
    if vs:
        print((vs[-1] / "lib/x64").as_posix())
kits = pathlib.Path(os.environ.get("WindowsSdkDir") or (pf86 / "Windows Kits/10"))
if (kits / "Lib").is_dir():
    sv = sorted([p.name for p in (kits / "Lib").iterdir() if p.is_dir() and (p / "ucrt/x64").is_dir()], key=ver_key)
    if sv:
        print((kits / "Lib" / sv[-1] / "ucrt/x64").as_posix())
PYWINLIB
)
    # cli_ffi.o and the pinned libz.a are MSVC-target objects (static CRT): their /DEFAULTLIB
    # directives (libcmt, oldnames) must resolve from an MSVC lib/x64 dir passed with -L.
    echo "build.sh: win32 link library dirs: ${win_lib_args[*]:-<none>}" >&2
    local have_libcmt=0 i
    for ((i = 1; i < ${#win_lib_args[@]}; i += 2)); do
      [[ -f "${win_lib_args[i]}/libcmt.lib" ]] && have_libcmt=1
    done
    if [[ "$have_libcmt" -ne 1 ]]; then
      echo "build.sh: no MSVC lib/x64 directory with libcmt.lib among the link library dirs; install the VC++ x64 build tools or set LAKEPORT_WIN_SDK_JSON" >&2
      exit 1
    fi
    "$TC/bin/leanc.exe" -O2 -Wl,--gc-sections \
      "${O_FILES[@]}" \
      "${zlib_link_args[@]}" "${win_lib_args[@]}" -lws2_32 \
      -o "$(to_native_path "${OUT_BIN}.new")"
  elif [[ "$HOST_OS" == "Darwin" ]]; then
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
elif [[ "$IS_WIN32" -eq 0 ]]; then
  strip -s "${OUT_BIN}.new" 2>/dev/null || true
fi
mv -f "${OUT_BIN}.new" "$OUT_BIN"
chmod +x "$OUT_BIN"

if [[ "${KEEP_BUILD_DIR:-0}" == "1" ]]; then
  "$PY_BIN" -I - "$(to_native_path "$BUILD_DIR")" "$(to_native_path "$CLI_DIR")" "$(to_native_path "$OUT_BIN")" "${MODULES[@]}" <<'PYOBJ'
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
  "$PY_BIN" -I - "$(to_native_path "$LAKEPORT_CLI_BUILD_RECEIPT")" "$(to_native_path "$CLI_DIR")" "$(to_native_path "$REPO_ROOT")" "$(to_native_path "$TC")" "$(to_native_path "$CC_BIN")" "$(to_native_path "$BUILD_DIR")" "$(to_native_path "$TMPDIR")" "$BUILD_START_EPOCH" "$(to_native_path "$OUT_BIN")" "$JOBS" "${MODULES[@]}" <<'PY'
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

exe_sfx = ".exe" if os.name == "nt" else ""
_, lean_ver, _ = run_out([str(tc_dir / "bin" / f"lean{exe_sfx}"), "--version"])
_, cc_ver, _ = run_out([cc_bin, "--version"])
toolchain_hashes = {}
for rel in [
    f"bin/lean{exe_sfx}",
    f"bin/leanc{exe_sfx}",
    "bin/clang.exe",
    "bin/libleanshared.dll",
    "bin/libleanshared_1.dll",
    "bin/libleanshared_2.dll",
    "bin/libInit_shared.dll",
    "lib/lean/libleanshared.so",
    "lib/lean/libleanshared_1.so",
    "lib/lean/libleanshared_2.so",
    "lib/lean/libInit_shared.so",
    "lib/lean/libleanshared.dylib",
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

BUILD_START_EPOCH=""
LOCK_PURE="$LOCK_DIR/pure-compile.lock"
LOCK_BUILD="$LOCK_DIR/lean-build.lock"
LOCK_PURE_DIR="$LOCK_DIR/pure-compile.lockdir"
LOCK_BUILD_DIR="$LOCK_DIR/lean-build.lockdir"
LOCK_WAIT_SEC="${LAKEPORT_COMPILE_LOCK_WAIT_SEC:-900}"
LOCK_REPORT_SEC="${LAKEPORT_COMPILE_LOCK_REPORT_WAIT_SEC:-10}"
if ! [[ "$LOCK_WAIT_SEC" =~ ^[0-9]+$ ]]; then
  echo "build.sh: invalid LAKEPORT_COMPILE_LOCK_WAIT_SEC='$LOCK_WAIT_SEC' (expected non-negative integer)" >&2
  exit 2
fi
if ! [[ "$LOCK_REPORT_SEC" =~ ^[0-9]+$ ]]; then
  LOCK_REPORT_SEC=10
fi

export LEAN_NUM_THREADS="${LEAN_NUM_THREADS:-1}"

lp_uname_s() {
  if [[ -n "${LAKEPORT_TEST_UNAME_S:-}" ]]; then
    printf '%s\n' "$LAKEPORT_TEST_UNAME_S"
  else
    uname -s 2>/dev/null || true
  fi
}

lp_is_msys() {
  case "$(lp_uname_s)" in
    MINGW*|MSYS*|CYGWIN*) return 0 ;;
    *) return 1 ;;
  esac
}

LP_PY_INIT=0
LP_PY_BIN=""
LP_PY_ARG=""

lp_init_python() {
  if [[ "${LP_PY_INIT:-0}" -eq 1 ]]; then
    [[ -n "${LP_PY_BIN:-}" ]]
    return $?
  fi
  LP_PY_INIT=1
  LP_PY_BIN=""
  LP_PY_ARG=""
  local name cand
  for name in python3 python py; do
    while IFS= read -r cand; do
      [[ -n "$cand" ]] || continue
      case "$cand" in
        *WindowsApps*|*windowsapps*|*WINDOWSAPPS*) continue ;;
      esac
      if [[ "$name" == "py" ]]; then
        if "$cand" -3 -c 'import sys' >/dev/null 2>&1; then
          LP_PY_BIN="$cand"
          LP_PY_ARG="-3"
          return 0
        fi
      else
        if "$cand" -c 'import sys' >/dev/null 2>&1; then
          LP_PY_BIN="$cand"
          LP_PY_ARG=""
          return 0
        fi
      fi
    done < <(type -a -P "$name" 2>/dev/null || true)
  done
  return 1
}

lp_run_py() {
  lp_init_python || return 127
  if [[ -n "${LP_PY_ARG:-}" ]]; then
    "$LP_PY_BIN" "$LP_PY_ARG" "$@"
  else
    "$LP_PY_BIN" "$@"
  fi
}

lp_find_powershell() {
  local cand found
  for cand in pwsh powershell.exe powershell; do
    found="$(type -P "$cand" 2>/dev/null || true)"
    if [[ -n "$found" ]]; then
      printf '%s\n' "$found"
      return 0
    fi
  done
  return 1
}

lp_msys_win32_probe() {
  local pid="$1"
  if ! [[ "$pid" =~ ^[0-9]+$ ]] || [[ "$pid" -le 0 ]]; then
    printf 'UNKNOWN\n'
    return 0
  fi
  local py_raw="" out=""
  if lp_init_python; then
    if py_raw="$(lp_run_py - "$pid" <<'PYW32' 2>/dev/null
import ctypes, json, os, sys
pid = int(sys.argv[1])
if os.name == "nt":
    class FILETIME(ctypes.Structure):
        _fields_ = [("dwLowDateTime", ctypes.c_uint32), ("dwHighDateTime", ctypes.c_uint32)]
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.OpenProcess.argtypes = [ctypes.c_uint32, ctypes.c_int, ctypes.c_uint32]
    k32.OpenProcess.restype = ctypes.c_void_p
    k32.GetExitCodeProcess.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_uint32)]
    k32.GetExitCodeProcess.restype = ctypes.c_int
    k32.GetProcessTimes.argtypes = [
        ctypes.c_void_p,
        ctypes.POINTER(FILETIME), ctypes.POINTER(FILETIME),
        ctypes.POINTER(FILETIME), ctypes.POINTER(FILETIME),
    ]
    k32.GetProcessTimes.restype = ctypes.c_int
    k32.CloseHandle.argtypes = [ctypes.c_void_p]
    k32.CloseHandle.restype = ctypes.c_int
    h = k32.OpenProcess(0x1000, 0, pid)
    if not h:
        print("DEAD" if ctypes.get_last_error() == 87 else "UNKNOWN")
        sys.exit(0)
    try:
        code = ctypes.c_uint32(0)
        if not k32.GetExitCodeProcess(h, ctypes.byref(code)):
            print("UNKNOWN")
            sys.exit(0)
        if code.value != 259:
            print("DEAD")
            sys.exit(0)
        ct, et, kt, ut = FILETIME(), FILETIME(), FILETIME(), FILETIME()
        if k32.GetProcessTimes(h, ctypes.byref(ct), ctypes.byref(et), ctypes.byref(kt), ctypes.byref(ut)):
            ticks = (ct.dwHighDateTime << 32) | ct.dwLowDateTime
            if ticks > 0:
                print(f"ALIVE:{ticks}")
                sys.exit(0)
        print("ALIVE:UNKNOWN")
        sys.exit(0)
    finally:
        k32.CloseHandle(h)
test_map = os.environ.get("LAKEPORT_TEST_WIN32_PROBE_JSON", "")
if test_map:
    data = json.loads(test_map)
    print(data.get(str(pid), data.get("*", "UNKNOWN")))
    sys.exit(0)
sys.exit(2)
PYW32
)"; then
      out="$(printf '%s\n' "$py_raw" | tr -d '\r' | head -n 1)"
      case "$out" in
        DEAD|ALIVE:*|UNKNOWN)
          printf '%s\n' "$out"
          return 0
          ;;
      esac
    fi
  fi
  local ps_bin ps_raw="" ps_out=""
  ps_bin="$(lp_find_powershell || true)"
  if [[ -n "$ps_bin" ]]; then
    if ps_raw="$("$ps_bin" -NoProfile -NonInteractive -Command "try { \$p = Get-Process -Id $pid -ErrorAction Stop; try { Write-Output ('ALIVE:' + \$p.StartTime.ToFileTimeUtc()) } catch { Write-Output 'ALIVE:UNKNOWN' } } catch [System.ArgumentException] { Write-Output 'DEAD' } catch { Write-Output 'UNKNOWN' }" 2>/dev/null)"; then
      ps_out="$(printf '%s\n' "$ps_raw" | tr -d '\r' | head -n 1)"
      case "$ps_out" in
        DEAD|ALIVE:*|UNKNOWN)
          printf '%s\n' "$ps_out"
          return 0
          ;;
      esac
    fi
  fi
  printf 'UNKNOWN\n'
}

lp_self_pid() {
  if lp_is_msys; then
    local wp_file="${LAKEPORT_TEST_WINPID_FILE:-/proc/$$/winpid}"
    if [[ -r "$wp_file" ]]; then
      local wp
      wp="$(tr -d '\r\n \t' < "$wp_file" 2>/dev/null || true)"
      if [[ "$wp" =~ ^[0-9]+$ && "$wp" -gt 0 ]]; then
        printf '%s\n' "$wp"
        return 0
      fi
    fi
    return 1
  fi
  printf '%s\n' "$$"
}

lp_init_python || true
BUILD_START_EPOCH="$(lp_run_py -c 'import time; print(f"{time.time():.6f}")' 2>/dev/null | tr -d '\r' | head -n 1 || true)"
if [[ -z "$BUILD_START_EPOCH" ]]; then
  BUILD_START_EPOCH="$(date +%s)"
fi

lp_now_ms() {
  local out=""
  if lp_init_python; then
    out="$(lp_run_py -c 'import time; print(int(time.monotonic() * 1000))' 2>/dev/null | tr -d '\r' | head -n 1 || true)"
  fi
  if [[ "$out" =~ ^[0-9]+$ ]]; then
    printf '%s\n' "$out"
  else
    printf '%s000\n' "$(date +%s)"
  fi
}

lp_flock_holder_info() {
  local p1="$1" p2="$2"
  if [[ -r /proc/locks ]] && lp_init_python; then
    lp_run_py - "$p1" "$p2" <<'PYH' 2>/dev/null || true
import os, sys
targets = set()
for p in sys.argv[1:]:
    try:
        st = os.stat(p)
        targets.add(f"{os.major(st.st_dev):02x}:{os.minor(st.st_dev):02x}:{st.st_ino}")
    except OSError:
        pass
if not targets:
    sys.exit(0)
try:
    with open("/proc/locks", "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            if "FLOCK" not in line:
                continue
            parts = line.split()
            if len(parts) < 6 or parts[5] not in targets:
                continue
            pid = parts[4]
            cmd = ""
            try:
                raw = open(f"/proc/{pid}/cmdline", "rb").read().rstrip(b"\x00")
                cmd = raw.replace(b"\x00", b" ").decode("utf-8", "replace").strip()[:200]
            except OSError:
                pass
            print(f"{pid} {cmd}".strip())
            sys.exit(0)
except OSError:
    pass
PYH
  fi
}

lp_proc_start_time() {
  local pid="$1"
  if lp_is_msys; then
    local mprobe mval
    mprobe="$(lp_msys_win32_probe "$pid")"
    case "$mprobe" in
      DEAD) printf 'DEAD\n' ;;
      ALIVE:*)
        mval="${mprobe#ALIVE:}"
        if [[ "$mval" =~ ^[0-9]+$ && "$mval" != "0" ]]; then
          printf 'OK:%s\n' "$mval"
        else
          printf 'UNKNOWN\n'
        fi
        ;;
      *) printf 'UNKNOWN\n' ;;
    esac
    return 0
  fi
  if [[ -r "/proc/$pid/stat" ]]; then
    awk -F') ' '{split($2, a, " "); print "OK:" a[20]}' "/proc/$pid/stat" 2>/dev/null || printf 'UNKNOWN\n'
  elif [[ -d /proc ]]; then
    if [[ ! -e "/proc/$pid" ]]; then
      printf 'DEAD\n'
    else
      printf 'UNKNOWN\n'
    fi
  else
    local lstart
    lstart="$(TZ=UTC LC_ALL=C ps -o lstart= -p "$pid" 2>/dev/null | tr -s ' ' | sed 's/^ //; s/ $//' || true)"
    if [[ -n "$lstart" ]]; then
      printf 'OK:%s\n' "$lstart"
    else
      printf 'UNKNOWN\n'
    fi
  fi
}

lp_norm_ws() {
  printf '%s' "$1" | tr '\t' ' ' | tr -s ' ' | sed 's/^ //; s/ $//'
}

lp_start_time_kind() {
  local s
  s="$(lp_norm_ws "$1")"
  if [[ -z "$s" ]]; then
    printf 'unknown\n'
  elif [[ "$s" =~ ^[0-9]+$ ]]; then
    printf 'digits\n'
  elif [[ "$s" =~ ^[0-9]+\.[0-9]+$ ]]; then
    printf 'sec_usec\n'
  elif [[ "$s" =~ ^[A-Za-z]{3}\ [A-Za-z]{3}\ [0-9]{1,2}\ [0-9]{2}:[0-9]{2}:[0-9]{2}\ [0-9]{4}$ ]]; then
    printf 'lstart\n'
  else
    printf 'unknown\n'
  fi
}

lp_start_time_indicates_reuse() {
  local r p kr kp
  r="$(lp_norm_ws "$1")"
  p="$(lp_norm_ws "$2")"
  kr="$(lp_start_time_kind "$r")"
  kp="$(lp_start_time_kind "$p")"
  [[ "$kr" != "unknown" && "$kr" == "$kp" && "$r" != "$p" ]]
}

lp_owner_is_verified_dead() {
  local owner_pid="$1" owner_start="$2" owner_pgids="${3:-}"
  if ! [[ "$owner_pid" =~ ^[0-9]+$ ]] || [[ "$owner_pid" -le 0 ]] || [[ -z "$owner_start" ]]; then
    return 1
  fi
  if lp_is_msys; then
    # On MSYS/Cygwin, lockdir owner PIDs are native Windows PIDs; never call MSYS
    # kill -0 or inspect /proc/<pid> (which only tracks MSYS PIDs).
    if [[ -n "$owner_pgids" ]]; then
      return 1
    fi
    local mprobe mval
    mprobe="$(lp_msys_win32_probe "$owner_pid")"
    case "$mprobe" in
      DEAD) return 0 ;;
      ALIVE:*)
        mval="${mprobe#ALIVE:}"
        if [[ "$mval" =~ ^[0-9]+$ && "$mval" != "0" ]]; then
          if lp_start_time_indicates_reuse "$owner_start" "$mval"; then
            return 0
          fi
        fi
        return 1
        ;;
      *) return 1 ;;
    esac
  fi
  if [[ -n "$owner_pgids" ]]; then
    if lp_init_python; then
      local pg_status
      pg_status="$(lp_run_py - "$owner_pgids" <<'PYPG' 2>/dev/null | tr -d '\r' | head -n 1 || echo UNKNOWN
import errno, os, sys
if os.name == "nt":
    print("UNKNOWN"); sys.exit(0)
for seg in sys.argv[1].split(','):
    s = seg.strip()
    if not s:
        continue
    try:
        pg = int(s)
        if pg <= 0:
            print("UNKNOWN"); sys.exit(0)
        os.kill(-pg, 0)
        print("ALIVE"); sys.exit(0)
    except ProcessLookupError:
        continue
    except PermissionError:
        print("UNKNOWN"); sys.exit(0)
    except ValueError:
        print("UNKNOWN"); sys.exit(0)
    except OSError as e:
        if e.errno == errno.ESRCH:
            continue
        print("UNKNOWN"); sys.exit(0)
print("DEAD")
PYPG
)"
      if [[ "$pg_status" != "DEAD" ]]; then
        return 1
      fi
    else
      return 1
    fi
  fi
  if lp_init_python; then
    local status
    status="$(lp_run_py - "$owner_pid" <<'PYP' 2>/dev/null | tr -d '\r' | head -n 1 || echo UNKNOWN
import errno, os, sys
pid = int(sys.argv[1])
if os.name == "nt":
    import ctypes
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    h = k32.OpenProcess(0x1000, False, pid)
    if not h:
        print("DEAD" if ctypes.get_last_error() == 87 else "UNKNOWN")
        sys.exit(0)
    code = ctypes.c_ulong(0)
    ok = k32.GetExitCodeProcess(h, ctypes.byref(code))
    k32.CloseHandle(h)
    if not ok:
        print("UNKNOWN")
    else:
        print("ALIVE" if code.value == 259 else "DEAD")
    sys.exit(0)
try:
    os.kill(pid, 0)
    print("ALIVE")
except ProcessLookupError:
    print("DEAD")
except PermissionError:
    print("UNKNOWN")
except OSError as e:
    print("DEAD" if e.errno == errno.ESRCH else "UNKNOWN")
PYP
)"
    if [[ "$status" == "DEAD" ]]; then
      return 0
    elif [[ "$status" != "ALIVE" ]]; then
      return 1
    fi
  else
    local kerr
    kerr="$(kill -0 "$owner_pid" 2>&1 || true)"
    if [[ -n "$kerr" ]]; then
      case "$kerr" in
        *[Nn]o\ such\ process*|*ESRCH*) return 0 ;;
        *) return 1 ;;
      esac
    fi
  fi
  local cur_st
  cur_st="$(lp_proc_start_time "$owner_pid")"
  if [[ "$cur_st" == "DEAD" ]]; then
    return 0
  fi
  if [[ "$cur_st" == OK:* ]]; then
    local cur_val="${cur_st#OK:}"
    if lp_start_time_indicates_reuse "$owner_start" "$cur_val"; then
      return 0
    fi
  fi
  return 1
}

lp_lockdir_read_field() {
  local file="$1" key="$2"
  tr -d '\r' < "$file" 2>/dev/null | sed -n "s/^${key}=//p" | head -n 1 || true
}

lp_lockdir_remove_if_token() {
  local ld="$1" expected_tok="$2" is_release="${3:-0}"
  local owner_file="$ld/owner"
  local attempt=0
  if [[ "$is_release" == "1" ]]; then
    while [[ ! -f "$owner_file" && -d "$ld" && "$attempt" -lt 20 ]]; do
      sleep 0.01
      attempt=$((attempt + 1))
    done
  fi
  if [[ ! -f "$owner_file" ]]; then
    return 1
  fi
  local cur_tok
  cur_tok="$(lp_lockdir_read_field "$owner_file" "token")"
  if [[ "$cur_tok" != "$expected_tok" ]]; then
    return 1
  fi
  local cid="${lp_my_pid:-$$}-$(lp_now_ms)-${RANDOM:-0}"
  local claim_file="$ld/.owner.claim.$cid"
  if ! command mv "$owner_file" "$claim_file" 2>/dev/null; then
    return 1
  fi
  local claimed_tok
  claimed_tok="$(lp_lockdir_read_field "$claim_file" "token")"
  if [[ "$claimed_tok" != "$expected_tok" ]]; then
    command mv "$claim_file" "$owner_file" 2>/dev/null || true
    return 1
  fi
  local tomb="${ld}.tombstone.${cid}"
  if command mv "$ld" "$tomb" 2>/dev/null; then
    command rm -rf "$tomb" 2>/dev/null || true
    return 0
  fi
  return 1
}

lp_lockdir_try_acquire_once() {
  local ld="$1" tok="$2" my_start="$3" my_cmd="$4" my_pid="${5:-$$}"
  if ! mkdir "$ld" 2>/dev/null; then
    return 1
  fi
  local tmp_owner="$ld/.owner.tmp.$tok"
  if printf 'pid=%s\nstart_time=%s\ntoken=%s\ncmd=%s\n' "$my_pid" "$my_start" "$tok" "$my_cmd" > "$tmp_owner" 2>/dev/null && \
     command mv "$tmp_owner" "$ld/owner" 2>/dev/null; then
    return 0
  fi
  command rm -rf "$ld" 2>/dev/null || true
  return 1
}

lp_use_flock=0
if ! lp_is_msys && [[ "${LAKEPORT_COMPILE_LOCK_BACKEND:-}" != "lockdir" ]] && command -v flock >/dev/null 2>&1; then
  lp_use_flock=1
fi

if [[ "$lp_use_flock" -eq 1 ]]; then
  lp_start_ms="$(lp_now_ms)"
  lp_deadline_ms=$((lp_start_ms + LOCK_WAIT_SEC * 1000))
  lp_holder=""
  (
    exec 9>"$LOCK_PURE"
    if ! flock -n -E 75 9 2>/dev/null; then
      lp_holder="$(lp_flock_holder_info "$LOCK_PURE" "$LOCK_BUILD")"
      if [[ "$LOCK_WAIT_SEC" -le 0 ]]; then
        echo "build.sh: blocked: compile lock timeout after 0s ($LOCK_PURE${lp_holder:+; holder: $lp_holder})" >&2
        exit 75
      fi
      if ! flock -w "$LOCK_WAIT_SEC" -E 75 9; then
        lp_waited_s=$(( ($(lp_now_ms) - lp_start_ms) / 1000 ))
        echo "build.sh: blocked: compile lock timeout after ${lp_waited_s}s ($LOCK_PURE${lp_holder:+; holder: $lp_holder})" >&2
        exit 75
      fi
    fi

    exec 8>"$LOCK_BUILD"
    if ! flock -n -E 75 8 2>/dev/null; then
      if [[ -z "$lp_holder" ]]; then
        lp_holder="$(lp_flock_holder_info "$LOCK_BUILD" "$LOCK_PURE")"
      fi
      lp_now="$(lp_now_ms)"
      lp_rem_ms=$((lp_deadline_ms - lp_now))
      if [[ "$lp_rem_ms" -le 0 ]]; then
        exec 8>&- 9>&-
        lp_waited_s=$(( (lp_now - lp_start_ms) / 1000 ))
        echo "build.sh: blocked: compile lock timeout after ${lp_waited_s}s ($LOCK_BUILD${lp_holder:+; holder: $lp_holder})" >&2
        exit 75
      fi
      lp_rem_arg="$(lp_run_py -c "print(f'{max(0.001, $lp_rem_ms / 1000.0):.3f}')" 2>/dev/null | tr -d '\r' | head -n 1 || true)"
      if [[ -z "$lp_rem_arg" ]]; then
        lp_rem_arg="$(( (lp_rem_ms + 999) / 1000 ))"
      fi
      if ! flock -w "$lp_rem_arg" -E 75 8; then
        exec 8>&- 9>&-
        lp_waited_s=$(( ($(lp_now_ms) - lp_start_ms) / 1000 ))
        echo "build.sh: blocked: compile lock timeout after ${lp_waited_s}s ($LOCK_BUILD${lp_holder:+; holder: $lp_holder})" >&2
        exit 75
      fi
    fi

    lp_waited_ms=$(( $(lp_now_ms) - lp_start_ms ))
    if [[ "$lp_waited_ms" -gt $((LOCK_REPORT_SEC * 1000)) ]]; then
      lp_waited_s=$((lp_waited_ms / 1000))
      if [[ -n "$lp_holder" ]]; then
        echo "waited ${lp_waited_s}s for compile locks (holder: $lp_holder)" >&2
      else
        echo "waited ${lp_waited_s}s for compile locks" >&2
      fi
    fi

    run_build
    finalize_build
  )
  exit $?
else
  # Race-safe mkdir lockdirs in canonical order: pure-compile.lockdir then lean-build.lockdir
  lp_start_ms="$(lp_now_ms)"
  lp_deadline_ms=$((lp_start_ms + LOCK_WAIT_SEC * 1000))
  lp_my_pid="$(lp_self_pid || true)"
  if [[ -z "$lp_my_pid" ]]; then
    echo "build.sh: cannot determine native Windows PID from /proc/$$/winpid on MSYS" >&2
    exit 1
  fi
  lp_my_start_raw="$(lp_proc_start_time "$lp_my_pid")"
  lp_my_start="${lp_my_start_raw#OK:}"
  if [[ "$lp_my_start_raw" != OK:* || -z "$lp_my_start" ]]; then
    if lp_is_msys; then
      lp_my_start="UNKNOWN"
    else
      lp_my_start="mono-${lp_start_ms}"
    fi
  fi
  lp_my_cmd="build.sh"
  lp_tok0="${lp_my_pid}-${lp_start_ms}-${RANDOM:-0}-0"
  lp_tok1="${lp_my_pid}-${lp_start_ms}-${RANDOM:-0}-1"
  lp_held0=0
  lp_held1=0
  lp_holder=""

  cleanup_lockdirs() {
    if [[ "$lp_held1" -eq 1 ]]; then
      lp_lockdir_remove_if_token "$LOCK_BUILD_DIR" "$lp_tok1" 1 || true
      lp_held1=0
    fi
    if [[ "$lp_held0" -eq 1 ]]; then
      lp_lockdir_remove_if_token "$LOCK_PURE_DIR" "$lp_tok0" 1 || true
      lp_held0=0
    fi
  }
  trap cleanup_lockdirs EXIT INT TERM

  lp_acquire_lockdir() {
    local ld="$1" tok="$2"
    local sleep_ms=200
    while true; do
      if lp_lockdir_try_acquire_once "$ld" "$tok" "$lp_my_start" "$lp_my_cmd" "$lp_my_pid"; then
        return 0
      fi
      if [[ -f "$ld/owner" ]]; then
        local opid ostart otok ocmd opgids
        opid="$(lp_lockdir_read_field "$ld/owner" "pid")"
        ostart="$(lp_lockdir_read_field "$ld/owner" "start_time")"
        otok="$(lp_lockdir_read_field "$ld/owner" "token")"
        ocmd="$(lp_lockdir_read_field "$ld/owner" "cmd")"
        opgids="$(lp_lockdir_read_field "$ld/owner" "pgids")"
        if [[ -n "$opid" ]]; then
          lp_holder="${opid}${ocmd:+ $ocmd}"
        fi
        if [[ -n "$opid" && -n "$ostart" && -n "$otok" ]] && lp_owner_is_verified_dead "$opid" "$ostart" "$opgids"; then
          if lp_lockdir_remove_if_token "$ld" "$otok" 0; then
            if lp_lockdir_try_acquire_once "$ld" "$tok" "$lp_my_start" "$lp_my_cmd" "$lp_my_pid"; then
              return 0
            fi
          fi
        fi
      fi
      local now_ms rem_ms step_ms sleep_s
      now_ms="$(lp_now_ms)"
      rem_ms=$((lp_deadline_ms - now_ms))
      if [[ "$rem_ms" -le 0 ]]; then
        local waited_s=$(( (now_ms - lp_start_ms) / 1000 ))
        echo "build.sh: blocked: compile lock timeout after ${waited_s}s ($ld${lp_holder:+; holder: $lp_holder})" >&2
        return 75
      fi
      step_ms="$sleep_ms"
      if [[ "$rem_ms" -lt "$step_ms" ]]; then
        step_ms="$rem_ms"
      fi
      sleep_s="$(lp_run_py -c "print(f'{$step_ms / 1000.0:.3f}')" 2>/dev/null | tr -d '\r' | head -n 1 || true)"
      if [[ -z "$sleep_s" ]]; then
        sleep_s="0.2"
      fi
      sleep "$sleep_s"
      if [[ "$sleep_ms" -lt 1000 ]]; then
        sleep_ms=$((sleep_ms + 100))
      fi
    done
  }

  lp_acquire_lockdir "$LOCK_PURE_DIR" "$lp_tok0" || exit $?
  lp_held0=1
  lp_acquire_lockdir "$LOCK_BUILD_DIR" "$lp_tok1" || { rc=$?; cleanup_lockdirs; trap - EXIT INT TERM; exit "$rc"; }
  lp_held1=1

  lp_waited_ms=$(( $(lp_now_ms) - lp_start_ms ))
  if [[ "$lp_waited_ms" -gt $((LOCK_REPORT_SEC * 1000)) ]]; then
    lp_waited_s=$((lp_waited_ms / 1000))
    if [[ -n "$lp_holder" ]]; then
      echo "waited ${lp_waited_s}s for compile locks (holder: $lp_holder)" >&2
    else
      echo "waited ${lp_waited_s}s for compile locks" >&2
    fi
  fi

  run_build
  finalize_build
  cleanup_lockdirs
  trap - EXIT INT TERM
fi
