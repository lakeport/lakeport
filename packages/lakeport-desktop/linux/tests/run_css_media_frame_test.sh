#!/usr/bin/env bash
# Actual canonical props -> checked frame geometry; empty divs, no font/paint claim.
set -euo pipefail
if [[ $# != 4 ]]; then
  echo "usage: run_css_media_frame_test.sh SOURCE_ROOT GALLERY.lpcss CHROMIUM_RECTS.tsv OUTPUT_DIR" >&2
  exit 2
fi
SOURCE_ROOT=$(realpath "$1")
STYLESHEET=$(realpath "$2")
GOLDENS=$(realpath "$3")
OUTPUT_DIR=$(realpath -m "$4")
case "$OUTPUT_DIR" in
  /home/ubuntu/.cache/lakeport/tasks/*) ;;
  *) echo "output must be a disk-backed Lakeport task directory" >&2;exit 2 ;;
esac
if [[ -e "$OUTPUT_DIR" ]]; then
  echo "output exists; choose a fresh directory" >&2;exit 2
fi
SCRIPT_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
L="$OUTPUT_DIR/source/packages/lakeport-desktop/linux"
N="$OUTPUT_DIR/source/packages/lakeport-host/native"
mkdir -p "$L/tests" "$N" "$OUTPUT_DIR/tmp"
export TMPDIR="$OUTPUT_DIR/tmp"
cp "$SOURCE_ROOT"/packages/lakeport-desktop/linux/*.[ch] "$L/"
cp "$SOURCE_ROOT"/packages/lakeport-desktop/linux/tests/*.h "$L/tests/"
cp "$SOURCE_ROOT"/packages/lakeport-host/native/*.[ch] "$N/"
cp "$SCRIPT_ROOT/css_media_frame_test.c" "$L/tests/"
cp "$STYLESHEET" "$OUTPUT_DIR/gallery.lpcss"
cp "$GOLDENS" "$OUTPUT_DIR/rects.tsv"
cp "${BASH_SOURCE[0]}" "$OUTPUT_DIR/runner.sh"
find "$OUTPUT_DIR/source" -type f -print0 | sort -z | xargs -0 sha256sum > "$OUTPUT_DIR/source-sha256.txt"
sha256sum "$OUTPUT_DIR/gallery.lpcss" "$OUTPUT_DIR/rects.tsv" "$OUTPUT_DIR/runner.sh" > "$OUTPUT_DIR/input-sha256.txt"
COMMAND=(gcc -std=c11 -O1 -g -Wall -Wextra -Werror -pthread -fsanitize=address,undefined -fno-omit-frame-pointer
  "$L/tests/css_media_frame_test.c" "$N/native_style_engine.c" "$N/native_text.c" "$L/layout_native.c"
  "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c" -lm -o "$OUTPUT_DIR/test")
printf '%q ' "${COMMAND[@]}" > "$OUTPUT_DIR/command.txt"
printf '\n' >> "$OUTPUT_DIR/command.txt"
"${COMMAND[@]}" > "$OUTPUT_DIR/compile.log" 2>&1
set +e
ASAN_OPTIONS=detect_leaks=1:detect_stack_use_after_return=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$OUTPUT_DIR/test" "$OUTPUT_DIR/gallery.lpcss" "$OUTPUT_DIR/rects.tsv" > "$OUTPUT_DIR/test.tap" 2> "$OUTPUT_DIR/test.stderr"
STATUS=$?
printf '%s\n' "$STATUS" > "$OUTPUT_DIR/exit.txt"
exit "$STATUS"
