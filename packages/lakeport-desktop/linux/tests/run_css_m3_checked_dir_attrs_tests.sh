#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:?Supply a fresh disk-backed task directory under /home/ubuntu/.cache/lakeport/tasks}
TW_LPCSS=${2:-}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use the disk-backed Lakeport task directory' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/obj-plain" "$TASK/obj-san"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
VECTORS="$L/tests/fixtures/css_canonical_attributes/vectors.pub"

PLAIN_FLAGS=(-std=c11 -O2 -Wall -Wextra -Werror -pthread)
for source in "$L/layout_native.c" "$L/lpcss_native.c" "$L/lp2_wire_native.c" "$L/lp_native_pure.c" "$N/native_text.c" "$N/json_mini.c"; do
  gcc "${PLAIN_FLAGS[@]}" -c "$source" -o "$TASK/obj-plain/$(basename "$source" .c).o"
done
gcc "${PLAIN_FLAGS[@]}" "$L/tests/css_m3_checked_dir_attrs_test.c" "$TASK/obj-plain/"*.o -lm -o "$TASK/test-plain"

SAN_FLAGS=(-std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer -pthread)
for source in "$L/layout_native.c" "$L/lpcss_native.c" "$L/lp2_wire_native.c" "$L/lp_native_pure.c" "$N/native_text.c" "$N/json_mini.c"; do
  gcc "${SAN_FLAGS[@]}" -c "$source" -o "$TASK/obj-san/$(basename "$source" .c).o"
done
gcc "${SAN_FLAGS[@]}" "$L/tests/css_m3_checked_dir_attrs_test.c" "$TASK/obj-san/"*.o -lm -o "$TASK/test-san"

if [[ -n "$TW_LPCSS" ]]; then
  "$TASK/test-plain" "$VECTORS" "$TW_LPCSS" >"$TASK/plain.log" 2>"$TASK/plain.err"
  ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
    "$TASK/test-san" "$VECTORS" "$TW_LPCSS" >"$TASK/san.log" 2>"$TASK/san.err"
else
  "$TASK/test-plain" "$VECTORS" >"$TASK/plain.log" 2>"$TASK/plain.err"
  ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
    "$TASK/test-san" "$VECTORS" >"$TASK/san.log" 2>"$TASK/san.err"
fi

echo "PLAIN: $(tail -n 1 "$TASK/plain.log")"
echo "SAN:   $(tail -n 1 "$TASK/san.log")"
echo "STDERR lines (invalid-dir negative control only): $(wc -l < "$TASK/san.err")"
