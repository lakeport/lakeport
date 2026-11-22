#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${LAKEPORT_SPAN_TEST_TASK:-$HOME/.cache/lakeport/tasks/package-foundations-20261116/effect-spans}
case "$TASK" in "$HOME"/.cache/lakeport/tasks/*) ;; *) echo 'Tests require an owned task-cache path' >&2; exit 2;; esac
mkdir -p "$TASK/tmp"
export TMPDIR="$TASK/tmp"
TEST="$ROOT/packages/lakeport-desktop/linux/tests"
CODEC="$ROOT/packages/lakeport-desktop/linux/lp2_wire_native.c"
for host in linux windows; do
  dir="$TASK/$host"; mkdir -p "$dir"
  if [[ $host == linux ]]; then source="$ROOT/packages/lakeport-desktop/linux/lakeport_linux_host.c"; else source="$ROOT/packages/lakeport-desktop/windows/lakeport_windows_host.cpp"; fi
  sed -n '/^static void queue_effect_req(/,/^static void queue_timer(/p' "$source" | sed '$d' > "$dir/queue_under_test.inc"
  test -s "$dir/queue_under_test.inc"
  sha256sum "$source" "$dir/queue_under_test.inc" "$CODEC" "$TEST/effect_req_spans_test.c" "$TEST/effect_req_test_alloc.h" > "$dir/source-sha256.txt"
  cc -std=c11 -D_POSIX_C_SOURCE=200809L -Wall -Wextra -Werror -O1 -g \
     -fsanitize=address,undefined -fno-omit-frame-pointer -DLP_EFFECT_TEST_ALLOC_OVERRIDE \
     -include "$TEST/effect_req_test_alloc.h" -c "$CODEC" -o "$dir/codec.o"
  if [[ $host == linux ]]; then compiler=cc; standard=c11; language=c; else compiler=c++; standard=c++17; language=c++; fi
  "$compiler" -x "$language" -std="$standard" -Wall -Wextra -Werror -O1 -g \
     -fsanitize=address,undefined -fno-omit-frame-pointer -I "$dir" \
     -c "$TEST/effect_req_spans_test.c" -o "$dir/test.o"
  "$compiler" -fsanitize=address,undefined "$dir/test.o" "$dir/codec.o" -o "$dir/test"
  ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$dir/test" > "$dir/result.log" 2>&1
  cat "$dir/result.log"
done
