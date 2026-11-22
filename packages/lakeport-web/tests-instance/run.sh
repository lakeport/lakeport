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
CODEC_SOURCES=(
  packages/lakeport-web/host/lakeport_runtime.c
  packages/lakeport-web/tests-instance/codec_thread_safety.c
  packages/lakeport-host/native/web_codec.c
  packages/lakeport-host/native/web_codec_values.c
  packages/lakeport-host/native/web_host.c
  packages/lakeport-host/native/web_projection.c
  packages/lakeport-desktop/linux/lp2_wire_native.c
)
CODEC_INCLUDES=(-Ipackages/lakeport-web/host -Ipackages/lakeport-host/native -I"$TC/include")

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

 cc -std=c11 -g -Wall -Wextra -Werror -pthread "${flags[@]}" -DLP_WEB_HOST -DLP_TEST_HOOKS -DLP_ROOT_INIT=initialize_CodecThreadTest "${CODEC_INCLUDES[@]}" \
 "${CODEC_SOURCES[@]}" \
 -L"$TC/lib/lean" -Wl,-rpath,"$TC/lib/lean" -lleanshared -o "$TASK/codec-thread-safety-$flavor"
 ASAN_OPTIONS=detect_leaks=1:use_sigaltstack=0 "$TASK/codec-thread-safety-$flavor"
done

cc -std=c11 -g -Wall -Wextra -Werror -pthread -fsanitize=thread -DLP_TEST_HOOKS -DLP_ROOT_INIT=initialize_ThreadTest -Ipackages/lakeport-web/host -I"$TC/include" \
 packages/lakeport-web/host/lakeport_runtime.c packages/lakeport-web/tests-instance/thread_and_quarantine.c \
 -L"$TC/lib/lean" -Wl,-rpath,"$TC/lib/lean" -lleanshared -o "$TASK/thread-quarantine-tsan"
setarch "$(uname -m)" -R "$TASK/thread-quarantine-tsan"

cc -std=c11 -g -Wall -Wextra -Werror -pthread -fsanitize=thread -DLP_WEB_HOST -DLP_TEST_HOOKS -DLP_ROOT_INIT=initialize_CodecThreadTest "${CODEC_INCLUDES[@]}" \
 "${CODEC_SOURCES[@]}" \
 -L"$TC/lib/lean" -Wl,-rpath,"$TC/lib/lean" -lleanshared -o "$TASK/codec-thread-safety-tsan"
setarch "$(uname -m)" -R "$TASK/codec-thread-safety-tsan"

if [[ -n ${EMCC:-} ]] || command -v emcc >/dev/null 2>&1; then
  EMCC_BIN=${EMCC:-emcc}
  for flag in -pthread -sWASM_WORKERS=1 -sSHARED_MEMORY=1; do
    if "$EMCC_BIN" -c "$flag" -std=c11 -Wall -Wextra -DLP_ROOT_INIT=initialize_Test -DLP_WEB_HOST \
      "${CODEC_INCLUDES[@]}" packages/lakeport-web/host/lakeport_runtime.c -o "$TASK/emcc-failclosed.o" 2>"$TASK/emcc-failclosed.err"; then
      echo "FAIL: emcc $flag unexpectedly compiled lakeport_runtime.c" >&2
      exit 1
    fi
  done
fi

if [[ ${LAKEPORT_SKIP_HEAP_STABILITY:-0} != 1 ]]; then
  LAKEPORT_LEAN_TC="$TC" bash packages/lakeport-web/tests-instance/run_heap_stability.sh
fi

