#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
TASK=${LAKEPORT_HEAP_TEST_DIR:-${LAKEPORT_TASK_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks}/heap-stability}
if [[ $TASK == /dev/shm || $TASK == /dev/shm/* ]]; then
  echo 'heap stability tests require disk-backed task storage' >&2
  exit 1
fi
if [[ -n ${LAKEPORT_LEAN_TC:-} ]]; then
  TC=$LAKEPORT_LEAN_TC
else
  TC=$(lean --print-prefix)
fi
LEAN="$TC/bin/lean"
LAKE="$TC/bin/lake"
export PATH="$TC/bin:$PATH"
export LAKEPORT_TASK_DIR="$TASK/lean-build"
export TMPDIR="$TASK/tmp"
mkdir -p "$LAKEPORT_TASK_DIR" "$TMPDIR" "$TASK/obj-plain" "$TASK/obj-asan"
cd "$ROOT"

JOBS=${LAKEPORT_BUILD_JOBS:-$(nproc 2>/dev/null || echo 4)}
if ! [[ "$JOBS" =~ ^[1-9][0-9]*$ ]]; then
  echo "invalid LAKEPORT_BUILD_JOBS: $JOBS" >&2
  exit 1
fi
if (( JOBS > 4 )); then
  JOBS=4
fi

LAKE_CMD=("$LAKE")
if command -v taskset >/dev/null 2>&1; then
  LAKE_CMD=(taskset -c "0-$((JOBS - 1))" "$LAKE")
fi

LEAN_NUM_THREADS="$JOBS" "${LAKE_CMD[@]}" --dir=packages/lakeport-host build LakeportHost.Renderer.Reconcile
LEAN_NUM_THREADS="$JOBS" "${LAKE_CMD[@]}" --dir=packages/lakeport-signals build

# Query Lake's actual resolved LEAN_PATH entries so cached lakefile buildDirs are respected.
HOST_LP=$("$LAKE" --dir=packages/lakeport-host env printenv LEAN_PATH)
SIG_LP=$("$LAKE" --dir=packages/lakeport-signals env printenv LEAN_PATH)

find_lean_dir() {
  local lp="$1" marker="$2"
  IFS=':' read -r -a parts <<< "$lp"
  for d in "${parts[@]}"; do
    if [[ -e "$d/$marker" ]]; then
      echo "$d"
      return 0
    fi
  done
  return 1
}

HOST_LIB=$(find_lean_dir "$HOST_LP" "LakeportHost/Renderer/Reconcile.olean")
CORE_LIB=$(find_lean_dir "$HOST_LP" "Lakeport/Core/Transition.olean")
SIG_LIB=$(find_lean_dir "$SIG_LP" "LakeportSignals/Handles.olean")

HOST_BUILD=$(cd "$HOST_LIB/../.." && pwd)
CORE_BUILD=$(cd "$CORE_LIB/../.." && pwd)
SIG_BUILD=$(cd "$SIG_LIB/../.." && pwd)

APP_OUT="$TASK/lakeport-app/lib/lean"
APP_IR="$TASK/lakeport-app/ir"
mkdir -p "$APP_OUT/Lakeport/App" "$APP_IR/Lakeport/App"
ln -sfn "$CORE_LIB/Lakeport/Core" "$APP_OUT/Lakeport/Core"
export LEAN_PATH="$APP_OUT:$SIG_LIB:$HOST_LIB"

for m in Identity Declaration Schema Project TxnM; do
  "$LEAN" -j "$JOBS" -R packages/lakeport-app "packages/lakeport-app/Lakeport/App/$m.lean" \
    -o "$APP_OUT/Lakeport/App/$m.olean" \
    -c "$APP_IR/Lakeport/App/$m.c"
done

"$LEAN" -j "$JOBS" -R packages/lakeport-web/tests-instance packages/lakeport-web/tests-instance/HeapStabilityLean.lean \
  -o "$TASK/HeapStabilityLean.olean" \
  -c "$TASK/HeapStabilityLean.c"

C_FILES=(
  "$TASK/HeapStabilityLean.c"
  "$APP_IR/Lakeport/App/Identity.c"
  "$APP_IR/Lakeport/App/Declaration.c"
  "$APP_IR/Lakeport/App/Schema.c"
  "$APP_IR/Lakeport/App/Project.c"
  "$APP_IR/Lakeport/App/TxnM.c"
  "$HOST_BUILD/ir/LakeportHost/Reference.c"
  "$HOST_BUILD/ir/LakeportHost/Renderer/Forest.c"
  "$HOST_BUILD/ir/LakeportHost/Renderer/Target.c"
  "$HOST_BUILD/ir/LakeportHost/Renderer/Reconcile.c"
)
for f in \
  "$CORE_BUILD"/ir/Lakeport/Core/*.c \
  "$CORE_BUILD"/ir/Lakeport/Core/*/*.c \
  "$SIG_BUILD"/ir/LakeportSignals/*.c; do
  [[ -f "$f" ]] && C_FILES+=("$f")
done

rm -f "$TASK"/obj-plain/*.o "$TASK"/obj-asan/*.o
printf '%s\n' "${C_FILES[@]}" | xargs -P "$JOBS" -I{} bash -c '
  f="$1"; base=$(echo "$f" | tr "/" "_")
  cc -O2 -g -I"'"$TC"'/include" -c "$f" -o "'"$TASK"'/obj-plain/${base}.o"
  cc -O1 -g -fsanitize=address,undefined -I"'"$TC"'/include" -c "$f" -o "'"$TASK"'/obj-asan/${base}.o"
' _ {}

cc -O2 -g -Wall -Wextra -Werror -I"$TC/include" \
  packages/lakeport-web/tests-instance/heap_stability_driver.c \
  "$TASK"/obj-plain/*.o \
  -L"$TC/lib/lean" -Wl,-rpath,"$TC/lib/lean" -lleanshared \
  -o "$TASK/heap_stability_plain"
"$TASK/heap_stability_plain"

cc -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -I"$TC/include" \
  packages/lakeport-web/tests-instance/heap_stability_driver.c \
  "$TASK"/obj-asan/*.o \
  -L"$TC/lib/lean" -Wl,-rpath,"$TC/lib/lean" -lleanshared \
  -o "$TASK/heap_stability_asan"
# Exact 0 B live-byte growth across toggles 40..160..200 is verified inside the binary via
# __sanitizer_get_current_allocated_bytes(); detect_leaks=0 avoids false positives from Lean's
# Init-time persistent GMP Nat constants stored in libleanshared's mmap-backed allocator pages.
ASAN_OPTIONS=detect_leaks=0 UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1 "$TASK/heap_stability_asan"
