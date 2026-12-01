#!/usr/bin/env bash
set -euo pipefail

CLI_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$CLI_DIR/../.." && pwd)"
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

TC="${LAKEPORT_LEAN_TC:-}"
if [[ -z "$TC" && -f "$CONFIG" ]]; then
  TC="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("leanTcDir", ""))' "$CONFIG")"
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
    python3 -c 'import os,sys; print(os.path.realpath(os.path.abspath(sys.argv[1])))' "$raw"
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

CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
assert_not_dev_shm "XDG_CACHE_HOME/CACHE_HOME" "$CACHE_HOME"
BUILD_DIR="${LAKEPORT_CLI_BUILD_DIR:-$CACHE_HOME/lakeport/tasks/lean-cli-v1/host-build}"
LOCK_DIR="$CACHE_HOME/lakeport/locks"
export TMPDIR="${LAKEPORT_CLI_TMPDIR:-${TMPDIR:-$CACHE_HOME/lakeport/tasks/lean-cli-v1/tmp}}"
assert_not_dev_shm "LAKEPORT_CLI_BUILD_DIR/BUILD_DIR" "$BUILD_DIR"
assert_not_dev_shm "TMPDIR" "$TMPDIR"
assert_not_dev_shm "LOCK_DIR" "$LOCK_DIR"
assert_not_dev_shm "CLI_DIR" "$CLI_DIR"
if [[ -n "${LAKEPORT_CLI_BUILD_RECEIPT:-}" ]]; then
  assert_not_dev_shm "LAKEPORT_CLI_BUILD_RECEIPT" "$LAKEPORT_CLI_BUILD_RECEIPT"
fi
unset LEAN_SYSROOT LD_PRELOAD LD_AUDIT

mkdir -p "$BUILD_DIR/olean/LakeportCli" "$BUILD_DIR/c" "$BUILD_DIR/obj" "$TMPDIR" "$CLI_DIR/bin" "$LOCK_DIR"

HOST_OS="$(uname -s)"
CC_BIN="${CC:-cc}"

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
    python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$1"
  fi
}

run_build() {
  local any_rebuilt="${LAKEPORT_CLI_FORCE_REBUILD:-0}"
  for MOD in "${MODULES[@]}"; do
    local src="$CLI_DIR/src/LakeportCli/$MOD.lean"
    local olean="$BUILD_DIR/olean/LakeportCli/$MOD.olean"
    local cfile="$BUILD_DIR/c/$MOD.c"
    mkdir -p "$(dirname "$olean")" "$(dirname "$cfile")" "$(dirname "$BUILD_DIR/obj/$MOD.o")"
    # Setup embeds this JSON at compile time; its bytes are a build input too.
    local contract_changed=0
    local contract_sha=""
    local contract_stamp="$BUILD_DIR/olean/LakeportCli/Setup.contract.sha256"
    if [[ "$MOD" == "Setup" ]]; then
      contract_sha=$(sha256_file "$CLI_DIR/src/LakeportCli/runtime-bundle-contract.json")
      if [[ ! -f "$contract_stamp" ]] || [[ "$(cat "$contract_stamp")" != "$contract_sha" ]]; then
        contract_changed=1
      fi
    fi
    if [[ "$any_rebuilt" == "1" ]] || [[ "$contract_changed" == "1" ]] || [[ ! -f "$olean" ]] || [[ ! -f "$cfile" ]] || [[ "$src" -nt "$olean" ]]; then
      LEAN_PATH="$BUILD_DIR/olean" "$TC/bin/lean" -j1 --root="$CLI_DIR/src" \
        -o "$olean" \
        -c "$cfile" \
        "$src"
      if [[ "$MOD" == "Setup" ]]; then
        printf '%s\n' "$contract_sha" > "$contract_stamp"
      fi
      any_rebuilt=1
    fi
  done
  local main_src="$CLI_DIR/src/Main.lean"
  local main_olean="$BUILD_DIR/olean/Main.olean"
  local main_c="$BUILD_DIR/c/Main.c"
  if [[ "$any_rebuilt" == "1" ]] || [[ ! -f "$main_olean" ]] || [[ ! -f "$main_c" ]] || [[ "$main_src" -nt "$main_olean" ]]; then
    LEAN_PATH="$BUILD_DIR/olean" "$TC/bin/lean" -j1 --root="$CLI_DIR/src" \
      -o "$main_olean" \
      -c "$main_c" \
      "$main_src"
  fi

  O_FILES=()
  for MOD in "${MODULES[@]}" Main; do
    mkdir -p "$(dirname "$BUILD_DIR/obj/$MOD.o")"
    SHA="$(sha256_file "$BUILD_DIR/c/$MOD.c")"
    STAMP="$BUILD_DIR/obj/$MOD.sha"
    if [[ ! -f "$BUILD_DIR/obj/$MOD.o" ]] || [[ "$(cat "$STAMP" 2>/dev/null || true)" != "$SHA" ]]; then
      "$CC_BIN" -O2 -ffunction-sections -fdata-sections -I"$TC/include" \
        -c "$BUILD_DIR/c/$MOD.c" -o "$BUILD_DIR/obj/$MOD.o"
      echo "$SHA" > "$STAMP"
    fi
    O_FILES+=("$BUILD_DIR/obj/$MOD.o")
  done
  "$CC_BIN" -O2 -ffunction-sections -fdata-sections -I"$TC/include" \
    -c "$CLI_DIR/c/cli_ffi.c" -o "$BUILD_DIR/obj/cli_ffi.o"
  O_FILES+=("$BUILD_DIR/obj/cli_ffi.o")

  if [[ "$HOST_OS" == "Darwin" ]]; then
    LEAN_CC="$CC_BIN" "$TC/bin/leanc" -O2 -Wl,-dead_strip \
      "${O_FILES[@]}" \
      -L"$TC/lib" -lz -lpthread \
      -Wl,-rpath,@loader_path/../lib \
      -Wl,-rpath,"$TC/lib/lean" -Wl,-rpath,"$TC/lib" \
      -o "$CLI_DIR/bin/lakeport.new"
  else
    LEAN_CC="$CC_BIN" "$TC/bin/leanc" -O2 -Wl,--gc-sections \
      "${O_FILES[@]}" \
      -L"$TC/lib" -lz -lpthread \
      -Wl,-rpath,'$ORIGIN/../lib' \
      -Wl,-rpath,"$TC/lib/lean" -Wl,-rpath,"$TC/lib" \
      -o "$CLI_DIR/bin/lakeport.new"
  fi
}

# Publish the binary, retained object manifest, and optional receipt before releasing build locks.
finalize_build() {
if [[ "$HOST_OS" == "Darwin" ]]; then
  strip -x "$CLI_DIR/bin/lakeport.new" 2>/dev/null || true
else
  strip -s "$CLI_DIR/bin/lakeport.new" 2>/dev/null || true
fi
mv -f "$CLI_DIR/bin/lakeport.new" "$CLI_DIR/bin/lakeport"
chmod +x "$CLI_DIR/bin/lakeport"

if [[ "${KEEP_BUILD_DIR:-0}" == "1" ]]; then
  python3 - "$BUILD_DIR" "$CLI_DIR" "${MODULES[@]}" <<'PYOBJ'
import hashlib, json, pathlib, sys

build_dir = pathlib.Path(sys.argv[1]).resolve()
cli_dir = pathlib.Path(sys.argv[2]).resolve()
modules = sys.argv[3:]

def sha256_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

bin_path = cli_dir / "bin" / "lakeport"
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
  python3 - "$LAKEPORT_CLI_BUILD_RECEIPT" "$CLI_DIR" "$REPO_ROOT" "$TC" "$CC_BIN" "$BUILD_DIR" "$TMPDIR" "$BUILD_START_EPOCH" "${MODULES[@]}" <<'PY'
import hashlib, json, os, pathlib, platform, subprocess, sys, time

receipt_path = pathlib.Path(sys.argv[1])
cli_dir = pathlib.Path(sys.argv[2]).resolve()
repo_root = pathlib.Path(sys.argv[3]).resolve()
tc_dir = pathlib.Path(sys.argv[4]).resolve()
cc_bin = sys.argv[5]
build_dir = pathlib.Path(sys.argv[6]).resolve()
tmp_dir = pathlib.Path(sys.argv[7]).resolve()
start_epoch = float(sys.argv[8])
modules = sys.argv[9:]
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

bin_path = cli_dir / "bin" / "lakeport"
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
