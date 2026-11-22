#!/usr/bin/env bash
# Run computed-value, ownership and deterministic allocator checks on a snapshot.
set -euo pipefail
if [[ $# != 4 ]]; then
  echo "usage: run_css_wide_keywords_tests.sh SOURCE_ROOT CASES.lpcss ANIMATION.lpcss OUTPUT_DIR" >&2
  exit 2
fi
SOURCE_ROOT=$(realpath "$1")
CASES=$(realpath "$2")
ANIMATION=$(realpath "$3")
OUTPUT_DIR=$(realpath -m "$4")
case "$OUTPUT_DIR" in
  /home/ubuntu/.cache/lakeport/tasks/*) ;;
  *) echo "output must be a disk-backed Lakeport task directory" >&2; exit 2 ;;
esac
if [[ -e "$OUTPUT_DIR" ]]; then
  echo "output exists; use a new directory to preserve evidence" >&2
  exit 2
fi
SCRIPT_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
mkdir -p "$OUTPUT_DIR/source/packages/lakeport-desktop/linux/tests" "$OUTPUT_DIR/source/packages/lakeport-host/native" "$OUTPUT_DIR/obj" "$OUTPUT_DIR/tmp"
export TMPDIR="$OUTPUT_DIR/tmp"
CROOT="$OUTPUT_DIR/source/packages/lakeport-desktop/linux"
cp "$SOURCE_ROOT"/packages/lakeport-desktop/linux/*.[ch] "$CROOT/"
cp "$SOURCE_ROOT"/packages/lakeport-host/native/*.[ch] "$OUTPUT_DIR/source/packages/lakeport-host/native/"
for TEST in css_wide_keywords_test css_wide_animation_inherit_test css_wide_keywords_allocation_test; do
  cp "$SCRIPT_ROOT/$TEST.c" "$CROOT/tests/"
done
cp "$CASES" "$OUTPUT_DIR/cases.lpcss"
cp "$ANIMATION" "$OUTPUT_DIR/animation.lpcss"
cp "${BASH_SOURCE[0]}" "$OUTPUT_DIR/runner.sh"
find "$OUTPUT_DIR/source" -type f -print0 | sort -z | xargs -0 sha256sum > "$OUTPUT_DIR/source-sha256.txt"
sha256sum "$OUTPUT_DIR/cases.lpcss" "$OUTPUT_DIR/animation.lpcss" "$OUTPUT_DIR/runner.sh" > "$OUTPUT_DIR/input-sha256.txt"
FLAGS=(-std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer -I "$CROOT")
run_command() {
  printf '%q ' "$@" >> "$OUTPUT_DIR/commands.txt"
  printf '\n' >> "$OUTPUT_DIR/commands.txt"
  "$@"
}
for UNIT in lpcss_native lp_native_pure lp2_wire_native; do
  run_command gcc "${FLAGS[@]}" -c "$CROOT/$UNIT.c" -o "$OUTPUT_DIR/obj/$UNIT.o" > "$OUTPUT_DIR/$UNIT-compile.log" 2>&1
done
OBJECTS=("$OUTPUT_DIR/obj/lpcss_native.o" "$OUTPUT_DIR/obj/lp_native_pure.o" "$OUTPUT_DIR/obj/lp2_wire_native.o")
for TEST in css_wide_keywords_test css_wide_animation_inherit_test css_wide_keywords_allocation_test; do
  WRAPPERS=()
  EXTRA_SOURCES=()
  if [[ "$TEST" == css_wide_keywords_allocation_test ]]; then
    WRAPPERS=(-Wl,--wrap=malloc,--wrap=calloc,--wrap=realloc,--wrap=free)
    EXTRA_SOURCES=("$OUTPUT_DIR/source/packages/lakeport-host/native/json_mini.c")
  fi
  run_command gcc "${FLAGS[@]}" "$CROOT/tests/$TEST.c" "${OBJECTS[@]}" "${EXTRA_SOURCES[@]}" "${WRAPPERS[@]}" -lm -o "$OUTPUT_DIR/$TEST" > "$OUTPUT_DIR/$TEST-compile.log" 2>&1
done
set +e
RESULT=0
for TEST in css_wide_keywords_test css_wide_animation_inherit_test css_wide_keywords_allocation_test; do
  INPUT="$OUTPUT_DIR/cases.lpcss"
  if [[ "$TEST" == css_wide_animation_inherit_test ]]; then INPUT="$OUTPUT_DIR/animation.lpcss"; fi
  ASAN_OPTIONS=detect_leaks=1:detect_stack_use_after_return=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
    run_command "$OUTPUT_DIR/$TEST" "$INPUT" > "$OUTPUT_DIR/$TEST.tap" 2> "$OUTPUT_DIR/$TEST.stderr"
  STATUS=$?
  printf '%s\n' "$STATUS" > "$OUTPUT_DIR/$TEST-exit.txt"
  if [[ "$STATUS" != 0 ]]; then RESULT=1; fi
done
exit "$RESULT"
