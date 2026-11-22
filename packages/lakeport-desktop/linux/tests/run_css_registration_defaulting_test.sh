#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 4 ]]; then
  echo "usage: run_css_registration_defaulting_test.sh SOURCE_ROOT TYPES.lpcss BROWSER.tsv OUTPUT_DIR" >&2
  exit 2
fi
SOURCE_ROOT=$(realpath "$1")
STYLESHEET=$(realpath "$2")
BROWSER=$(realpath "$3")
OUTPUT_DIR=$(realpath -m "$4")
case "$OUTPUT_DIR" in
  /home/ubuntu/.cache/lakeport/tasks/*) ;;
  *) echo "output must be a disk-backed Lakeport task directory" >&2;exit 2 ;;
esac
if [[ -e "$OUTPUT_DIR" ]]; then echo "output exists; choose a new directory" >&2;exit 2;fi
SCRIPT_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
L="$OUTPUT_DIR/source/packages/lakeport-desktop/linux"
N="$OUTPUT_DIR/source/packages/lakeport-host/native"
mkdir -p "$L/tests" "$N" "$OUTPUT_DIR/tmp" "$OUTPUT_DIR/obj"
export TMPDIR="$OUTPUT_DIR/tmp"
cp "$SOURCE_ROOT"/packages/lakeport-desktop/linux/*.[ch] "$L/"
cp "$SOURCE_ROOT"/packages/lakeport-host/native/*.[ch] "$N/"
cp "$SCRIPT_ROOT/css_registration_defaulting_test.c" "$SCRIPT_ROOT/css_registration_types_test.c" "$SCRIPT_ROOT/css_registration_defaulting_allocation_test.c" "$SCRIPT_ROOT/css_checked_allocation_test.c" "$L/tests/"
cp "$STYLESHEET" "$OUTPUT_DIR/registration-defaulting.lpcss"
cp "$BROWSER" "$OUTPUT_DIR/browser.tsv"
cp "${BASH_SOURCE[0]}" "$OUTPUT_DIR/runner.sh"
find "$OUTPUT_DIR/source" -type f -print0 | sort -z | xargs -0 sha256sum > "$OUTPUT_DIR/source-sha256.txt"
sha256sum "$OUTPUT_DIR/registration-defaulting.lpcss" "$OUTPUT_DIR/browser.tsv" "$OUTPUT_DIR/runner.sh" > "$OUTPUT_DIR/input-sha256.txt"
run_command() {
  printf '%q ' "$@" >> "$OUTPUT_DIR/commands.txt"
  printf '\n' >> "$OUTPUT_DIR/commands.txt"
  "$@"
}
run_command clang -std=c11 -O1 -g -Wall -Wextra -Werror -I "$L" -c "$L/lpcss_native.c" -o "$OUTPUT_DIR/obj/clang-css.o" > "$OUTPUT_DIR/clang.log" 2>&1
FLAGS=(-std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer -I "$L")
for UNIT in lpcss_native lp_native_pure lp2_wire_native; do
  run_command gcc "${FLAGS[@]}" -c "$L/$UNIT.c" -o "$OUTPUT_DIR/obj/$UNIT.o" > "$OUTPUT_DIR/$UNIT-compile.log" 2>&1
done
run_command gcc "${FLAGS[@]}" "$L/tests/css_registration_defaulting_test.c" "$OUTPUT_DIR/obj/lpcss_native.o" "$OUTPUT_DIR/obj/lp_native_pure.o" "$OUTPUT_DIR/obj/lp2_wire_native.o" -lm -o "$OUTPUT_DIR/test" > "$OUTPUT_DIR/test-compile.log" 2>&1
set +e
ASAN_OPTIONS=detect_leaks=1:detect_stack_use_after_return=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  run_command "$OUTPUT_DIR/test" "$OUTPUT_DIR/registration-defaulting.lpcss" "$OUTPUT_DIR/browser.tsv" > "$OUTPUT_DIR/test.tap" 2> "$OUTPUT_DIR/test.stderr"
STATUS=$?
printf '%s\n' "$STATUS" > "$OUTPUT_DIR/exit.txt"
set -e
run_command gcc "${FLAGS[@]}" -c "$N/json_mini.c" -o "$OUTPUT_DIR/obj/json_mini.o" > "$OUTPUT_DIR/json_mini-compile.log" 2>&1
run_command gcc "${FLAGS[@]}" "$L/tests/css_registration_defaulting_allocation_test.c" "$OUTPUT_DIR/obj/lpcss_native.o" "$OUTPUT_DIR/obj/lp_native_pure.o" "$OUTPUT_DIR/obj/lp2_wire_native.o" "$OUTPUT_DIR/obj/json_mini.o" -Wl,--wrap=malloc,--wrap=calloc,--wrap=realloc,--wrap=free -lm -o "$OUTPUT_DIR/allocation-test" > "$OUTPUT_DIR/allocation-test-compile.log" 2>&1
set +e
ASAN_OPTIONS=detect_leaks=1:detect_stack_use_after_return=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  run_command "$OUTPUT_DIR/allocation-test" "$OUTPUT_DIR/registration-defaulting.lpcss" "$OUTPUT_DIR/browser.tsv" > "$OUTPUT_DIR/allocation-test.tap" 2> "$OUTPUT_DIR/allocation-test.stderr"
ALLOCATION_STATUS=$?
printf '%s\n' "$ALLOCATION_STATUS" > "$OUTPUT_DIR/allocation-exit.txt"
if [[ "$STATUS" != 0 || "$ALLOCATION_STATUS" != 0 ]]; then exit 1;fi

