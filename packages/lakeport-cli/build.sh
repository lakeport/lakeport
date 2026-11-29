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
  Init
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

BUILD_START_EPOCH="$(python3 -c 'import time; print(f"{time.time():.6f}")' 2>/dev/null || date +%s)"
LOCK_PURE="$LOCK_DIR/pure-compile.lock"
LOCK_BUILD="$LOCK_DIR/lean-build.lock"

export LEAN_NUM_THREADS="${LEAN_NUM_THREADS:-1}"

if command -v flock >/dev/null 2>&1; then
  export CLI_DIR TC BUILD_DIR HOST_OS CC_BIN REPO_ROOT BUILD_START_EPOCH
  export -f sha256_file run_build finalize_build
  # Pass MODULES via positional args so subshell has exact array; fail fast (75) if either canonical lock is busy.
  rc=0
  flock -n -E 75 "$LOCK_PURE" flock -n -E 75 "$LOCK_BUILD" bash -euo pipefail -c '
    MODULES=("$@")
    run_build
    finalize_build
  ' _ "${MODULES[@]}" || rc=$?
  if [[ "$rc" -ne 0 ]]; then
    if [[ "$rc" -eq 75 ]]; then
      echo "build.sh: refusing concurrent compile; canonical lock busy ($LOCK_PURE / $LOCK_BUILD)" >&2
    fi
    exit "$rc"
  fi
else
  # Portable non-blocking mkdir-based locks for macOS / systems without flock,
  # aligned with scripts/release/hermetic/lib.sh (pure-compile.lockdir -> lean-build.lockdir).
  LOCK_PURE_DIR="$LOCK_DIR/pure-compile.lockdir"
  LOCK_BUILD_DIR="$LOCK_DIR/lean-build.lockdir"
  if ! mkdir "$LOCK_PURE_DIR" 2>/dev/null; then
    echo "build.sh: refusing concurrent compile; lock sentinel busy ($LOCK_PURE_DIR)" >&2
    exit 75
  fi
  trap 'rmdir "$LOCK_PURE_DIR" 2>/dev/null || true' EXIT
  if ! mkdir "$LOCK_BUILD_DIR" 2>/dev/null; then
    rmdir "$LOCK_PURE_DIR" 2>/dev/null || true
    trap - EXIT
    echo "build.sh: refusing concurrent compile; lock sentinel busy ($LOCK_BUILD_DIR)" >&2
    exit 75
  fi
  cleanup_lock() { rmdir "$LOCK_BUILD_DIR" "$LOCK_PURE_DIR" 2>/dev/null || true; }
  trap cleanup_lock EXIT
  run_build
  finalize_build
  cleanup_lock
  trap - EXIT
fi
