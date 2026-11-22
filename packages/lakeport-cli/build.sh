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

CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
if [[ "$CACHE_HOME" == /dev/shm* ]]; then
  echo "build.sh: refusing /dev/shm cache directory: $CACHE_HOME" >&2
  exit 2
fi
BUILD_DIR="${LAKEPORT_CLI_BUILD_DIR:-$CACHE_HOME/lakeport/tasks/lean-cli-v1/host-build}"
LOCK_DIR="$CACHE_HOME/lakeport/locks"
export TMPDIR="${LAKEPORT_CLI_TMPDIR:-${TMPDIR:-$CACHE_HOME/lakeport/tasks/lean-cli-v1/tmp}}"
if [[ "$BUILD_DIR" == /dev/shm* || "$TMPDIR" == /dev/shm* ]]; then
  echo "build.sh: refusing /dev/shm build/tmp directory (BUILD_DIR=$BUILD_DIR TMPDIR=$TMPDIR)" >&2
  exit 2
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
  WasmCache
  NativeOpt
  SizeReport
  WasmSplit
  Doctor
  Setup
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
    if [[ "$any_rebuilt" == "1" ]] || [[ ! -f "$olean" ]] || [[ ! -f "$cfile" ]] || [[ "$src" -nt "$olean" ]]; then
      LEAN_PATH="$BUILD_DIR/olean" "$TC/bin/lean" -j1 --root="$CLI_DIR/src" \
        -o "$olean" \
        -c "$cfile" \
        "$src"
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

LOCK_PURE="$LOCK_DIR/pure-compile.lock"
LOCK_BUILD="$LOCK_DIR/lean-build.lock"

if command -v flock >/dev/null 2>&1; then
  export CLI_DIR TC BUILD_DIR HOST_OS CC_BIN
  export -f sha256_file run_build
  # Pass MODULES via positional args so subshell has exact array
  flock "$LOCK_PURE" flock "$LOCK_BUILD" bash -euo pipefail -c '
    MODULES=("$@")
    run_build
  ' _ "${MODULES[@]}"
else
  # Portable mkdir-based lock for macOS / systems without flock
  LOCK_SENTINEL="$LOCK_DIR/lakeport-cli-build.lockdir"
  cleanup_lock() { rmdir "$LOCK_SENTINEL" 2>/dev/null || true; }
  trap cleanup_lock EXIT
  while ! mkdir "$LOCK_SENTINEL" 2>/dev/null; do
    sleep 0.2
  done
  run_build
  cleanup_lock
  trap - EXIT
fi

if [[ "$HOST_OS" == "Darwin" ]]; then
  strip -x "$CLI_DIR/bin/lakeport.new" 2>/dev/null || true
else
  strip -s "$CLI_DIR/bin/lakeport.new" 2>/dev/null || true
fi
mv -f "$CLI_DIR/bin/lakeport.new" "$CLI_DIR/bin/lakeport"
chmod +x "$CLI_DIR/bin/lakeport"

if [[ "${KEEP_BUILD_DIR:-0}" != "1" ]]; then
  rm -rf "$BUILD_DIR"
fi
