#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd -- "$SCRIPT_DIR/../.." && pwd)

TOOLCHAIN_ROOT="${LAKEPORT_LEAN_TOOLCHAIN:-${LAKEPORT_LEAN_TC:-}}"
if [[ -z "$TOOLCHAIN_ROOT" ]]; then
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
  if [[ -f "$CONFIG" ]] && command -v python3 >/dev/null 2>&1; then
    TOOLCHAIN_ROOT="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("leanTcDir", ""))' "$CONFIG")"
  fi
fi
if [[ -z "$TOOLCHAIN_ROOT" ]] && command -v lean >/dev/null 2>&1; then
  TOOLCHAIN_ROOT="$(lean --print-prefix)"
fi
if [[ -z "$TOOLCHAIN_ROOT" || ! -x "$TOOLCHAIN_ROOT/bin/lean" ]]; then
  echo "[lean-verify/build.sh] Lean toolchain not found (set LAKEPORT_LEAN_TOOLCHAIN or install lean)" >&2
  exit 1
fi

LEAN_BIN="$TOOLCHAIN_ROOT/bin/lean"
LEANC_BIN="$TOOLCHAIN_ROOT/bin/leanc"

CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
if [[ "$CACHE_HOME" == /dev/shm* ]]; then
  echo "[lean-verify/build.sh] refusing /dev/shm cache directory: $CACHE_HOME" >&2
  exit 2
fi
LOCK_DIR="$CACHE_HOME/lakeport/locks"
mkdir -p "$LOCK_DIR"
LOCK_PURE="$LOCK_DIR/pure-compile.lock"
LOCK_BUILD="$LOCK_DIR/lean-build.lock"
FLOCK_BIN="$(command -v flock || true)"
CC_BIN="${CC:-$(command -v cc)}"

SCRATCH_PARENT="${LAKEPORT_LEAN_VERIFY_SCRATCH_BASE:-$CACHE_HOME/lakeport/tasks/lean-verify}"
mkdir -p "$SCRATCH_PARENT"
df -h "$SCRATCH_PARENT"
BUILD_DIR="$SCRATCH_PARENT/build-$$"
TMP_DIR="$BUILD_DIR/tmp"
IR_DIR="$BUILD_DIR/ir"
OUT_BIN_DIR="${LAKEPORT_LEAN_VERIFY_OUT_DIR:-$SCRIPT_DIR/bin}"

cleanup() {
  rm -rf "$BUILD_DIR"
}
trap cleanup EXIT

mkdir -p "$TMP_DIR" "$IR_DIR" "$OUT_BIN_DIR"
export TMPDIR="$TMP_DIR"
export TEMP="$TMP_DIR"
export TMP="$TMP_DIR"

run_locked() {
  if [[ -n "$FLOCK_BIN" ]]; then
    "$FLOCK_BIN" "$LOCK_PURE" "$FLOCK_BIN" "$LOCK_BUILD" "$@"
  else
    "$@"
  fi
}

echo "[lean-verify/build.sh] Compiling C FFI helper (lean_verify_ffi.c)..."
run_locked "$CC_BIN" -std=c11 -O2 -fPIC -Wall -Wextra -Werror \
  -I"$TOOLCHAIN_ROOT/include" \
  -c -o "$IR_DIR/lean_verify_ffi.o" \
  "$SCRIPT_DIR/lean_verify_ffi.c"

echo "[lean-verify/build.sh] Compiling VerifyPackages.lean -> C -> bin/verify-packages..."
run_locked "$LEAN_BIN" -j1 \
  --root="$SCRIPT_DIR" \
  -o "$IR_DIR/VerifyPackages.olean" \
  -c "$IR_DIR/VerifyPackages.c" \
  "$SCRIPT_DIR/VerifyPackages.lean"

run_locked "$LEANC_BIN" -O2 \
  "-Wl,-rpath,$TOOLCHAIN_ROOT/lib/lean" \
  -o "$OUT_BIN_DIR/verify-packages.tmp.$$" \
  "$IR_DIR/VerifyPackages.c" \
  "$IR_DIR/lean_verify_ffi.o"
mv -f "$OUT_BIN_DIR/verify-packages.tmp.$$" "$OUT_BIN_DIR/verify-packages"
chmod +x "$OUT_BIN_DIR/verify-packages"

echo "[lean-verify/build.sh] Compiling RetirePython.lean -> C -> bin/retire-python..."
run_locked "$LEAN_BIN" -j1 \
  --root="$SCRIPT_DIR" \
  -o "$IR_DIR/RetirePython.olean" \
  -c "$IR_DIR/RetirePython.c" \
  "$SCRIPT_DIR/RetirePython.lean"

run_locked "$LEANC_BIN" -O2 \
  "-Wl,-rpath,$TOOLCHAIN_ROOT/lib/lean" \
  -o "$OUT_BIN_DIR/retire-python.tmp.$$" \
  "$IR_DIR/RetirePython.c" \
  "$IR_DIR/lean_verify_ffi.o"
mv -f "$OUT_BIN_DIR/retire-python.tmp.$$" "$OUT_BIN_DIR/retire-python"
chmod +x "$OUT_BIN_DIR/retire-python"

echo "[lean-verify/build.sh] Built standalone native Lean 4.35 binaries:"
echo "  $OUT_BIN_DIR/verify-packages"
echo "  $OUT_BIN_DIR/retire-python"
