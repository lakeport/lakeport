#!/usr/bin/env bash
set -euo pipefail
[[ $# == 1 ]] || { echo 'usage: run_css_text_wrap_tests.sh NEW_TASK_DIRECTORY' >&2; exit 2; }
T=$(realpath -m "$1")
case "$T/" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use disk-backed Lakeport task storage' >&2; exit 2;; esac
[[ ! -e $T ]] || { echo 'Choose a new output directory' >&2; exit 2; }
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
L="$T/source/packages/lakeport-desktop/linux"
N="$T/source/packages/lakeport-host/native"
mkdir -p "$T/tmp" "$T/obj" "$L/tests" "$N"
export TMPDIR="$T/tmp"
cp "$ROOT/packages/lakeport-desktop/linux/"*.[ch] "$L/"
cp "$ROOT/packages/lakeport-host/native/"*.[ch] "$N/"
for name in css_text_wrap_test css_text_wrap_allocation_test css_white_space_test css_white_space_allocation_test supports_native_test; do
  cp "$ROOT/packages/lakeport-desktop/linux/tests/$name.c" "$L/tests/"
done
cp "$0" "$T/runner.sh"
find "$T/source" -type f -print0 | sort -z | xargs -0 sha256sum > "$T/source-sha256.txt"
flags=(-std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer -I "$L")
clang -std=c11 -Wall -Wextra -Werror -fsyntax-only -I "$L" "$L/lpcss_native.c" "$L/tests/css_white_space_test.c" "$L/tests/css_white_space_allocation_test.c" "$L/tests/css_text_wrap_test.c" "$L/tests/css_text_wrap_allocation_test.c" > "$T/clang.log" 2>&1
for unit in lpcss_native lp_native_pure lp2_wire_native; do
  gcc "${flags[@]}" -c "$L/$unit.c" -o "$T/obj/$unit.o" > "$T/$unit-compile.log" 2>&1
done
objects=("$T/obj/lpcss_native.o" "$T/obj/lp_native_pure.o" "$T/obj/lp2_wire_native.o")
for name in css_text_wrap_test css_text_wrap_allocation_test css_white_space_test css_white_space_allocation_test supports_native_test; do
  extra=()
  if [[ $name == *_allocation_test ]]; then extra+=(-Wl,--wrap=malloc -Wl,--wrap=calloc -Wl,--wrap=realloc -Wl,--wrap=free); fi
  if [[ $name == supports_native_test ]]; then extra+=("$N/json_mini.c"); fi
  gcc "${flags[@]}" "$L/tests/$name.c" "${objects[@]}" "${extra[@]}" -lm -o "$T/$name" > "$T/$name-compile.log" 2>&1
  rc=0
  ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$T/$name" > "$T/$name.log" 2> "$T/$name.stderr" || rc=$?
  printf '%s\n' "$rc" > "$T/$name.exit"
  [[ $rc == 0 ]] || exit "$rc"
done
