#!/usr/bin/env bash
# Source-bound metadata/ownership verification. No clocks or paint are exercised.
set -euo pipefail
if [[ $# != 7 ]]; then
  echo "usage: run_css_transition_tests.sh SOURCE_ROOT CASES.lpcss LIMITS.lpcss GUARDS.lpcss HONESTY.lpcss ALLOCATION_GUARDS.lpcss OUTPUT_DIR" >&2
  exit 2
fi
SOURCE_ROOT=$(realpath "$1")
CASES=$(realpath "$2")
LIMITS=$(realpath "$3")
GUARDS=$(realpath "$4")
HONESTY=$(realpath "$5")
ALLOCATION_GUARDS=$(realpath "$6")
OUTPUT_DIR=$(realpath -m "$7")
case "$OUTPUT_DIR" in
  /home/ubuntu/.cache/lakeport/tasks/*) ;;
  *) echo "output must be a disk-backed Lakeport task directory" >&2; exit 2 ;;
esac
if [[ -e "$OUTPUT_DIR" ]]; then
  echo "output exists; choose a new directory to preserve evidence" >&2
  exit 2
fi
SCRIPT_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
mkdir -p "$OUTPUT_DIR/source/packages/lakeport-desktop/linux/tests" "$OUTPUT_DIR/source/packages/lakeport-host/native" "$OUTPUT_DIR/obj" "$OUTPUT_DIR/tmp"
export TMPDIR="$OUTPUT_DIR/tmp"
CROOT="$OUTPUT_DIR/source/packages/lakeport-desktop/linux"
cp "$SOURCE_ROOT"/packages/lakeport-desktop/linux/*.[ch] "$CROOT/"
cp "$SOURCE_ROOT"/packages/lakeport-host/native/*.[ch] "$OUTPUT_DIR/source/packages/lakeport-host/native/"
for TEST in values limits guards honesty allocation; do
  cp "$SCRIPT_ROOT/css_transition_${TEST}_test.c" "$CROOT/tests/"
done
cp "$CASES" "$OUTPUT_DIR/cases.lpcss"
cp "$LIMITS" "$OUTPUT_DIR/limits.lpcss"
cp "$GUARDS" "$OUTPUT_DIR/guards.lpcss"
cp "$HONESTY" "$OUTPUT_DIR/honesty.lpcss"
cp "$ALLOCATION_GUARDS" "$OUTPUT_DIR/allocation-guards.lpcss"
cp "${BASH_SOURCE[0]}" "$OUTPUT_DIR/runner.sh"
find "$OUTPUT_DIR/source" -type f -print0 | sort -z | xargs -0 sha256sum > "$OUTPUT_DIR/source-sha256.txt"
sha256sum "$OUTPUT_DIR/"*.lpcss "$OUTPUT_DIR/runner.sh" > "$OUTPUT_DIR/input-sha256.txt"
gcc --version > "$OUTPUT_DIR/gcc-version.txt"
clang --version > "$OUTPUT_DIR/clang-version.txt"
FLAGS=(-std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer -I "$CROOT")
run_command() {
  printf '%q ' "$@" >> "$OUTPUT_DIR/commands.txt"
  printf '\n' >> "$OUTPUT_DIR/commands.txt"
  "$@"
}
run_command clang -std=c11 -O1 -g -Wall -Wextra -Werror -I "$CROOT" -c "$CROOT/lpcss_native.c" -o "$OUTPUT_DIR/obj/clang-css.o" > "$OUTPUT_DIR/clang-css-compile.log" 2>&1
for UNIT in lpcss_native lp_native_pure lp2_wire_native; do
  run_command gcc "${FLAGS[@]}" -c "$CROOT/$UNIT.c" -o "$OUTPUT_DIR/obj/$UNIT.o" > "$OUTPUT_DIR/$UNIT-compile.log" 2>&1
done
run_command gcc "${FLAGS[@]}" -c "$OUTPUT_DIR/source/packages/lakeport-host/native/json_mini.c" -o "$OUTPUT_DIR/obj/json_mini.o" > "$OUTPUT_DIR/json_mini-compile.log" 2>&1
OBJECTS=("$OUTPUT_DIR/obj/lpcss_native.o" "$OUTPUT_DIR/obj/lp_native_pure.o" "$OUTPUT_DIR/obj/lp2_wire_native.o" "$OUTPUT_DIR/obj/json_mini.o")
for TEST in values limits guards honesty allocation; do
  WRAPPERS=()
  if [[ "$TEST" == allocation ]]; then WRAPPERS=(-Wl,--wrap=malloc,--wrap=calloc,--wrap=realloc,--wrap=free); fi
  run_command gcc "${FLAGS[@]}" "$CROOT/tests/css_transition_${TEST}_test.c" "${OBJECTS[@]}" "${WRAPPERS[@]}" -lm -o "$OUTPUT_DIR/$TEST" > "$OUTPUT_DIR/$TEST-compile.log" 2>&1
done
set +e
RESULT=0
for TEST in values limits guards honesty allocation; do
  ARGUMENTS=("$OUTPUT_DIR/$TEST.lpcss")
  if [[ "$TEST" == values ]]; then ARGUMENTS=("$OUTPUT_DIR/cases.lpcss"); fi
  if [[ "$TEST" == allocation ]]; then ARGUMENTS=("$OUTPUT_DIR/cases.lpcss" "$OUTPUT_DIR/allocation-guards.lpcss"); fi
  ASAN_OPTIONS=detect_leaks=1:detect_stack_use_after_return=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
    run_command "$OUTPUT_DIR/$TEST" "${ARGUMENTS[@]}" > "$OUTPUT_DIR/$TEST.tap" 2> "$OUTPUT_DIR/$TEST.stderr"
  STATUS=$?
  printf '%s\n' "$STATUS" > "$OUTPUT_DIR/$TEST-exit.txt"
  if [[ "$STATUS" != 0 ]]; then RESULT=1; fi
done
exit "$RESULT"
