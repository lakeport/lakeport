#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TEST="$ROOT/packages/lakeport-desktop/tests/ws-spans"
LINUX="$ROOT/packages/lakeport-desktop/linux"
TASK=${LAKEPORT_WS_SPAN_TASK:-/home/ubuntu/.cache/lakeport/tasks/transport-ws-spans}
case "$TASK/" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use an owned task directory' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/logs" "$TASK/private-kv"
chmod 700 "$TASK/private-kv"
export TMPDIR="$TASK/tmp" LAKEPORT_WS_SPAN_TASK="$TASK" LAKEPORT_WS_TEST_DIR="$TASK" PYTHONDONTWRITEBYTECODE=1
python3 - "$LINUX/lakeport_linux_host.c" "$TASK/queue_under_test.inc" <<'PY'
import pathlib,sys
s=pathlib.Path(sys.argv[1]).read_text();start=s.index('static void queue_effect_req(');end=s.index('static void queue_timer(',start)
pathlib.Path(sys.argv[2]).write_text(s[start:end])
PY
FLAGS=(-std=c11 -D_XOPEN_SOURCE=700 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer -I "$LINUX" -I "$TASK")
cc "${FLAGS[@]}" "$TEST/test-response.c" "$LINUX/lp2_wire_native.c" -o "$TASK/test-response"
cc "${FLAGS[@]}" "$TEST/test-kv-path.c" -o "$TASK/test-kv-path"
ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$TASK/test-response"
ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$TASK/test-kv-path" "$TASK/private-kv" /home/ubuntu
cc "${FLAGS[@]}" "$TEST/test-admission.c" "$LINUX/lp2_wire_native.c" $(pkg-config --cflags --libs gtk4) -pthread -o "$TASK/test-admission"
ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$TASK/test-admission"
cc "${FLAGS[@]}" "$TEST/span-probe.c" "$LINUX/lp2_wire_native.c" $(pkg-config --cflags --libs gtk4) -pthread -o "$TASK/linux-span-probe"
python3 -B "$TEST/network.py" linux
sha256sum "$LINUX/lp2_wire_native.c" "$LINUX/lp2_wire_native.h" "$LINUX/native_ws.h" "$LINUX/lakeport_linux_host.c" "$LINUX/kv_task_path.h" "$TEST"/* > "$TASK/source-sha256.txt"
