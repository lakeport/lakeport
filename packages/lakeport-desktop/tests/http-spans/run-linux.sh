#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TEST="$ROOT/packages/lakeport-desktop/tests/http-spans"
TASK=${LAKEPORT_HTTP_TEST_TASK:-/home/ubuntu/.cache/lakeport/tasks/transport-http-spans}
case "$TASK/" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use an owned task directory' >&2; exit 2;; esac
mkdir -p "$TASK/tmp"
export TMPDIR="$TASK/tmp" LAKEPORT_HTTP_TEST_TASK="$TASK" PYTHONDONTWRITEBYTECODE=1
df -h "$TASK"
L="$ROOT/packages/lakeport-desktop/linux"
FLAGS=(-std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -I "$L" -I "$ROOT/packages/lakeport-web/host")
SOURCES=("$L/lp_native_pure.c" "$L/lpcss_native.c" "$L/layout_native.c" "$L/lp2_wire_native.c")
OBJECTS=()
for source in "${SOURCES[@]}"; do
  object="$TASK/$(basename "${source%.c}").o"
  cc "${FLAGS[@]}" $(pkg-config --cflags gtk4 pangocairo pangoft2 cairo fontconfig) -c "$source" -o "$object"
  OBJECTS+=("$object")
done
for pair in linux-redirect-probe:linux-redirect-probe linux-request-probe:linux-request-probe linux-probe:candidate-probe linux-stream-probe:linux-stream-probe linux-admission-probe:linux-admission-probe linux-flow-probe:linux-flow-probe linux-resource-probe:linux-resource-probe linux-thread-fault-probe:linux-thread-fault-probe linux-body-budget-probe:linux-body-budget-probe linux-file-budget-probe:linux-file-budget-probe linux-file-growth-probe:linux-file-growth-probe; do
  source=${pair%%:*}; output=${pair#*:}
  cc "${FLAGS[@]}" "$TEST/$source.c" "${OBJECTS[@]}" $(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig) -lm -pthread -o "$TASK/$output"
done
cc "${FLAGS[@]}" "$TEST/header-codec-unit.c" -lm -o "$TASK/header-codec-unit"
ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$TASK/header-codec-unit"
ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$TASK/linux-admission-probe"
ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$TASK/linux-thread-fault-probe"
python3 -B "$TEST/redirect.py" linux
REDIRECT_STREAM=1 python3 -B "$TEST/redirect.py" linux
python3 -B "$TEST/redirect-admission.py" linux
python3 -B "$TEST/request-policy.py" linux
REQUEST_POLICY_STREAM=1 python3 -B "$TEST/request-policy.py" linux
python3 -B "$TEST/framing.py" linux
python3 -B "$TEST/stream-framing.py" linux
python3 -B "$TEST/body-budget.py"
python3 -B "$TEST/file-budget.py"
python3 -B "$TEST/file-growth.py"
python3 -B "$TEST/admission.py" linux
python3 -B "$TEST/flow.py" linux
python3 -B "$TEST/buffered.py"
python3 -B "$TEST/async.py"
python3 -B "$TEST/stream.py" linux
python3 -B "$TEST/files.py" linux
python3 -B "$TEST/uri.py" linux
HTTP_URI_MODE=request python3 -B "$TEST/uri.py" linux
sha256sum "$L/lakeport_linux_host.c" "$L/native_http_buffered.h" "$L/lp2_wire_native.c" "$L/lp2_wire_native.h" "$TEST"/* > "$TASK/source-sha256.txt"
