#!/usr/bin/env bash
# Guarded verification runner for the initializer-cache identity/corruption repair tranche.
#
# Modes:
#   --mode self-test  (DEFAULT; lightweight only — ZERO Lean/C/emcc/full-archive llvm-nm builds)
#   --mode full-wave  (FOR PARENT'S GUARDED COMPILE/CAPTURE/TEST WAVE ONLY — builds CLI, checks
#                      kernel proofs & axioms, runs Lean runtime IO tests, and runs the 7-case
#                      differential C corpus)
#
# Storage discipline: ALL outputs go under disk-backed TASK_DIR (never /dev/shm).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
MODE="self-test"
PATCH_PATH="/home/ubuntu/.cache/lakeport/tasks/initializer-cache-repair-20261123/initializer-cache-lean-repair.patch"
TASK_DIR="/home/ubuntu/.cache/lakeport/tasks/initializer-cache-repair-20261123"
APPLY_PATCH="0"

usage() {
  cat <<'EOF'
Usage: run_initializer_cache_wave.sh [options]
  --mode <self-test|full-wave>   Execution mode (default: self-test)
  --patch <path>                 Path to initializer-cache-lean-repair.patch
  --task-dir <disk-dir>          Disk-backed task directory (never /dev/shm)
  --apply-patch                  In full-wave mode, apply --patch before compiling
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode) MODE="$2"; shift 2 ;;
    --patch) PATCH_PATH="$2"; shift 2 ;;
    --task-dir) TASK_DIR="$2"; shift 2 ;;
    --apply-patch) APPLY_PATCH="1"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

case "$TASK_DIR" in
  /dev/shm|/dev/shm/*)
    echo "ERROR: TASK_DIR ($TASK_DIR) must be disk-backed, never /dev/shm" >&2
    exit 1
    ;;
esac

mkdir -p "$TASK_DIR"
REAL_TASK_DIR="$(cd "$TASK_DIR" && pwd -P)"
case "$REAL_TASK_DIR" in
  /dev/shm|/dev/shm/*)
    echo "ERROR: resolved TASK_DIR ($REAL_TASK_DIR) must not be under /dev/shm" >&2
    exit 1
    ;;
esac

if [[ "$MODE" == "self-test" ]]; then
  python3 "$SCRIPT_DIR/initializer_cache_fixtures.py" \
    --self-test \
    --repo-root "$REPO_ROOT" \
    --patch "$PATCH_PATH" \
    --out-dir "$REAL_TASK_DIR"
  exit 0
fi

if [[ "$MODE" != "full-wave" ]]; then
  echo "ERROR: invalid --mode '$MODE' (expected self-test or full-wave)" >&2
  exit 2
fi

# --- FULL GUARDED WAVE (run ONLY when local compiler wave is unlocked by parent) ---
export LAKEPORT_TASK_DIR="$REAL_TASK_DIR"
export XDG_CACHE_HOME="$REAL_TASK_DIR/xdg-cache"
mkdir -p "$XDG_CACHE_HOME"

if [[ "$APPLY_PATCH" == "1" ]]; then
  echo "[1/5] Checking and applying Lean patch: $PATCH_PATH"
  git -C "$REPO_ROOT" apply --check "$PATCH_PATH"
  git -C "$REPO_ROOT" apply "$PATCH_PATH"
fi

echo "[2/5] Building lakeport-cli via packages/lakeport-cli/build.sh (guarded single-wave build)"
"$REPO_ROOT/packages/lakeport-cli/build.sh"

LEAN_BIN="${LAKEPORT_LEAN_BIN:-$(command -v lean || true)}"
if [[ -z "$LEAN_BIN" && -n "${LAKEPORT_LEAN_TC:-}" ]]; then
  LEAN_BIN="$LAKEPORT_LEAN_TC/bin/lean"
fi
if [[ -z "$LEAN_BIN" ]]; then
  echo "ERROR: lean binary not found in PATH or LAKEPORT_LEAN_TC" >&2
  exit 1
fi

CLI_BUILD_LIB="$REPO_ROOT/packages/lakeport-cli/.build/lib"
echo "[3/5] Checking kernel proofs and auditing #print axioms"
AXIOM_LOG="$REAL_TASK_DIR/initializer_cache_proof_axioms.log"
LEAN_PATH="$CLI_BUILD_LIB:${LEAN_PATH:-}" \
  "$LEAN_BIN" -j1 "$REPO_ROOT/packages/lakeport-cli/tests/initializer_cache_admission_proofs.lean" \
  > "$AXIOM_LOG" 2>&1
cat "$AXIOM_LOG"
if grep -qE 'sorryAx|Lean\.ofReduceBool|Lean\.trustCompiler' "$AXIOM_LOG"; then
  echo "ERROR: forbidden axiom detected in initializer_cache_admission_proofs.lean!" >&2
  exit 1
fi

echo "[4/5] Compiling and executing Lean runtime tamper/drift IO test"
TEST_BIN="$REAL_TASK_DIR/initializer_cache_runtime_test"
TEST_C="$REAL_TASK_DIR/initializer_cache_runtime_test.c"
LEAN_PATH="$CLI_BUILD_LIB:${LEAN_PATH:-}" \
  "$LEAN_BIN" -j1 -c "$TEST_C" "$REPO_ROOT/packages/lakeport-cli/tests/initializer_cache_runtime_test.lean"
LEANC_BIN="$(dirname "$LEAN_BIN")/leanc"
"$LEANC_BIN" -O1 "$TEST_C" \
  "$REPO_ROOT/packages/lakeport-cli/.build/lib/liblakeport_cli.a" \
  "$REPO_ROOT/packages/lakeport-cli/.build/obj/lakeport_ffi.o" \
  -o "$TEST_BIN"
"$TEST_BIN"

echo "[5/5] Running 7-case C differential initializer corpus"
AWK_SCRIPT="$REAL_TASK_DIR/apple-awk-fixtures/treeshake.awk"
if [[ -f "$PATCH_PATH" ]]; then
  python3 "$SCRIPT_DIR/initializer_cache_fixtures.py" \
    --self-test --repo-root "$REPO_ROOT" --patch "$PATCH_PATH" --out-dir "$REAL_TASK_DIR"
fi
DIFF_ARGS=(--run-differential --cc "${CC:-cc}" --ar "${AR:-ar}" --nm "${NM:-nm}" --out-dir "$REAL_TASK_DIR")
if [[ -f "$AWK_SCRIPT" ]]; then
  DIFF_ARGS+=(--awk-script "$AWK_SCRIPT")
fi
python3 "$SCRIPT_DIR/initializer_cache_fixtures.py" "${DIFF_ARGS[@]}"

echo "PASS: full initializer-cache verification wave completed cleanly under $REAL_TASK_DIR"
