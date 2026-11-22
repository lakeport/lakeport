#!/usr/bin/env bash
# CSS-owned public owning-frame regression. No production source edits or text/paint claims.
set -euo pipefail
if [[ $# != 4 ]]; then
  echo 'usage: run_css_animation_frame_limits_test.sh SOURCE_ROOT CSS_SNAPSHOT_ROOT TIMING.lpcss OUTPUT_DIR' >&2
  exit 2
fi
SOURCE_ROOT=$(realpath "$1")
CSS_ROOT=$(realpath "$2")
FIXTURE=$(realpath "$3")
OUTPUT_DIR=$(realpath -m "$4")
case "$OUTPUT_DIR" in
 /home/ubuntu/.cache/lakeport/tasks/*) ;;
 *) echo 'output must be a disk-backed Lakeport task directory' >&2;exit 2 ;;
esac
if [[ -e "$OUTPUT_DIR" ]]; then echo 'output exists; choose a fresh directory' >&2;exit 2;fi
SCRIPT_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
mkdir -p "$OUTPUT_DIR/tmp"
df -h "$OUTPUT_DIR" > "$OUTPUT_DIR/disk.txt"
export TMPDIR="$OUTPUT_DIR/tmp"
L="$OUTPUT_DIR/source/packages/lakeport-desktop/linux"
N="$OUTPUT_DIR/source/packages/lakeport-host/native"
mkdir -p "$L/tests" "$N"
cp "$SOURCE_ROOT"/packages/lakeport-desktop/linux/*.[ch] "$L/"
cp "$SOURCE_ROOT"/packages/lakeport-host/native/*.[ch] "$N/"
cp "$SOURCE_ROOT"/packages/lakeport-desktop/linux/tests/*.h "$L/tests/"
cp "$CSS_ROOT"/packages/lakeport-desktop/linux/lpcss_native.[ch] "$L/"
cp "$SCRIPT_ROOT/css_animation_frame_limits_test.c" "$L/tests/"
cp "$FIXTURE" "$OUTPUT_DIR/timing.lpcss"
cp "${BASH_SOURCE[0]}" "$OUTPUT_DIR/runner.sh"
printf '%s\n' "$SOURCE_ROOT" > "$OUTPUT_DIR/core-root.txt"
printf '%s\n' "$CSS_ROOT" > "$OUTPUT_DIR/css-snapshot.txt"
find "$OUTPUT_DIR/source" -type f -print0 | sort -z | xargs -0 sha256sum > "$OUTPUT_DIR/source-sha256.txt"
sha256sum "$OUTPUT_DIR/timing.lpcss" "$OUTPUT_DIR/runner.sh" > "$OUTPUT_DIR/input-sha256.txt"
SOURCES=("$L/tests/css_animation_frame_limits_test.c" "$N/native_style_engine.c" "$N/native_text.c"
 "$L/layout_native.c" "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c")
FAILED=0
for MODE in gcc clang sanitized; do
  FLAGS=(-std=c11 -g -Wall -Wextra -Werror -pthread)
  if [[ "$MODE" == sanitized ]]; then
    COMPILER=gcc
    FLAGS+=(-O1 -fsanitize=address,undefined -fno-omit-frame-pointer)
  else
    COMPILER="$MODE"
    FLAGS+=(-O2)
  fi
  COMMAND=("$COMPILER" "${FLAGS[@]}" "${SOURCES[@]}" -lm -o "$OUTPUT_DIR/$MODE")
  printf '%q ' "${COMMAND[@]}" >> "$OUTPUT_DIR/commands.txt"
  printf '\n' >> "$OUTPUT_DIR/commands.txt"
  set +e
  "${COMMAND[@]}" > "$OUTPUT_DIR/$MODE-build.log" 2>&1
  STATUS=$?
  printf '%s\n' "$STATUS" > "$OUTPUT_DIR/$MODE-build-exit.txt"
  if [[ "$STATUS" == 0 ]]; then
    ASAN_OPTIONS=detect_leaks=1:detect_stack_use_after_return=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
      "$OUTPUT_DIR/$MODE" "$OUTPUT_DIR/timing.lpcss" > "$OUTPUT_DIR/$MODE.tap" 2> "$OUTPUT_DIR/$MODE.stderr"
    STATUS=$?
    printf '%s\n' "$STATUS" > "$OUTPUT_DIR/$MODE-exit.txt"
  fi
  set -e
  if [[ "$STATUS" != 0 ]]; then FAILED=1;fi
  printf '%s: %s\n' "$MODE" "$STATUS"
done
find "$OUTPUT_DIR" -maxdepth 1 -type f ! -name artifact-sha256.txt -print0 | sort -z | xargs -0 sha256sum > "$OUTPUT_DIR/artifact-sha256.txt"
exit "$FAILED"
