#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:?Supply a fresh disk-backed task directory under /home/ubuntu/.cache/lakeport/tasks}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use the disk-backed Lakeport task directory' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/obj"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
FLAGS=(-std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer -pthread)
for source in "$L/layout_native.c" "$L/lpcss_native.c" "$L/lp2_wire_native.c" "$L/lp_native_pure.c" "$N/native_text.c" "$N/json_mini.c"; do
  gcc "${FLAGS[@]}" -c "$source" -o "$TASK/obj/$(basename "$source" .c).o"
done
gcc "${FLAGS[@]}" "$L/tests/css_canonical_attributes_test.c" "$TASK/obj/"*.o -lm -o "$TASK/test"
F="$L/tests/fixtures/css_canonical_attributes"
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$TASK/test" "$F/vectors.pub" "$F/browser-reference.json" "$F/nul-svg.pub" >"$TASK/checks.log" 2>"$TASK/diagnostics.log"
tail -n 1 "$TASK/checks.log"
sha256sum "$L/layout_native.c" "$N/native_css_attributes.h" "$L/lpcss_native.c" "$L/lpcss_native.h" "$L/tests/css_canonical_attributes_test.c" >"$TASK/source-sha256.txt"
