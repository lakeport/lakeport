#!/usr/bin/env bash
# Guarded verification runner for the initializer-cache identity/corruption repair tranche.
#
# Modes:
#   --mode self-test  (DEFAULT; lightweight only — ZERO Lean/C/emcc/full-archive llvm-nm builds)
#   --mode full-wave  Refuses before mutation until the combined build/proof driver is verified.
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
  --apply-patch                  Reserved; full-wave currently refuses before mutation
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

if [[ "$MODE" == "self-test" && "$APPLY_PATCH" == "1" ]]; then
  echo "ERROR: self-test never applies the Lean patch" >&2
  exit 2
fi

if [[ "$MODE" == "full-wave" ]]; then
  echo "UNRUN: full-wave driver requires the combined observed CLI build and strict proof/object binding; use the parent compile wave. No build or patch application executed." >&2
  exit 2
fi
if [[ "$MODE" != "self-test" ]]; then
  echo "ERROR: invalid --mode '$MODE'" >&2
  exit 2
fi
# Resolve existing symlink parents before creating any target directory.
python3 - "$TASK_DIR" <<'PYGUARD'
from pathlib import Path
import sys
p = Path(sys.argv[1]).resolve()
if p == Path('/dev/shm') or Path('/dev/shm') in p.parents:
    raise SystemExit('REFUSED: task directory resolves into /dev/shm')
PYGUARD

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
