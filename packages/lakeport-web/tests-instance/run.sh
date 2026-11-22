#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
TASK=${LAKEPORT_RUNTIME_TEST_DIR:-${LAKEPORT_TASK_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks}/runtime-boundary}
if [[ $TASK == /dev/shm || $TASK == /dev/shm/* ]]; then
  echo 'runtime tests require disk-backed task storage' >&2
  exit 1
fi
if [[ -n ${LAKEPORT_LEAN_TC:-} ]]; then TC=$LAKEPORT_LEAN_TC; else TC=$(lean --print-prefix); fi
export TMPDIR=$TASK/tmp
mkdir -p "$TASK" "$TMPDIR"
cd "$ROOT"
for flavor in plain sanitized; do
 flags=()
 if [[ $flavor == sanitized ]]; then flags=(-fsanitize=address,undefined); fi
 cc -std=c11 -g -Wall -Wextra -Werror -pthread "${flags[@]}" -DLP_TEST_HOOKS -DLP_ROOT_INIT=initialize_Test -Ipackages/lakeport-web/host -I"$TC/include" \
 packages/lakeport-web/host/lakeport_runtime.c packages/lakeport-web/tests-instance/boundary.c \
 -L"$TC/lib/lean" -Wl,-rpath,"$TC/lib/lean" -lleanshared -o "$TASK/boundary-$flavor"
 ASAN_OPTIONS=detect_leaks=1 "$TASK/boundary-$flavor"

 cc -std=c11 -g -Wall -Wextra -Werror -pthread "${flags[@]}" -DLP_TEST_HOOKS -DLP_ROOT_INIT=initialize_ThreadTest -Ipackages/lakeport-web/host -I"$TC/include" \
 packages/lakeport-web/host/lakeport_runtime.c packages/lakeport-web/tests-instance/thread_and_quarantine.c \
 -L"$TC/lib/lean" -Wl,-rpath,"$TC/lib/lean" -lleanshared -o "$TASK/thread-quarantine-$flavor"
 # use_sigaltstack=0 avoids ASan munmap()ing Lean's malloc-backed sigaltstack when a worker thread wins module init.
 ASAN_OPTIONS=detect_leaks=1:use_sigaltstack=0 "$TASK/thread-quarantine-$flavor"
done
cc -std=c11 -g -Wall -Wextra -Werror -pthread -fsanitize=thread -DLP_TEST_HOOKS -DLP_ROOT_INIT=initialize_ThreadTest -Ipackages/lakeport-web/host -I"$TC/include" \
 packages/lakeport-web/host/lakeport_runtime.c packages/lakeport-web/tests-instance/thread_and_quarantine.c \
 -L"$TC/lib/lean" -Wl,-rpath,"$TC/lib/lean" -lleanshared -o "$TASK/thread-quarantine-tsan"
setarch "$(uname -m)" -R "$TASK/thread-quarantine-tsan"

LAKEPORT_LEAN_TC="$TC" bash packages/lakeport-web/tests-instance/run_heap_stability.sh
