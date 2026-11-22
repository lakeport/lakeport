#!/usr/bin/env bash
# Independent wire and computed-value tests; no layout/paint conformance claim.
set -euo pipefail
if [[ $# != 4 ]]; then
  echo "usage: run_css_extended_media_tests.sh SOURCE_ROOT LEGACY_SINGLE_RULE.lpcss GALLERY_MEDIA.lpcss OUTPUT_DIR" >&2
  exit 2
fi
SOURCE_ROOT=$(realpath "$1")
BASE=$(realpath "$2")
GALLERY=$(realpath "$3")
OUTPUT_DIR=$(realpath -m "$4")
case "$OUTPUT_DIR" in
  /home/ubuntu/.cache/lakeport/tasks/*) ;;
  *) echo "output must be a disk-backed Lakeport task directory" >&2;exit 2 ;;
esac
if [[ -e "$OUTPUT_DIR" ]]; then
  echo "output exists; choose a fresh directory to preserve evidence" >&2;exit 2
fi
SCRIPT_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
CROOT="$OUTPUT_DIR/source/packages/lakeport-desktop/linux"
mkdir -p "$CROOT/tests" "$OUTPUT_DIR/source/packages/lakeport-host/native" "$OUTPUT_DIR/obj" "$OUTPUT_DIR/tmp"
export TMPDIR="$OUTPUT_DIR/tmp"
cp "$SOURCE_ROOT"/packages/lakeport-desktop/linux/*.[ch] "$CROOT/"
cp "$SOURCE_ROOT"/packages/lakeport-host/native/*.[ch] "$OUTPUT_DIR/source/packages/lakeport-host/native/"
cp "$SCRIPT_ROOT/css_extended_media_test.c" "$SCRIPT_ROOT/css_media_gallery_test.c" "$CROOT/tests/"
cp "${BASH_SOURCE[0]}" "$OUTPUT_DIR/runner.sh"
cp "$BASE" "$OUTPUT_DIR/base.lpcss"
cp "$GALLERY" "$OUTPUT_DIR/gallery.lpcss"
find "$OUTPUT_DIR/source" -type f -print0 | sort -z | xargs -0 sha256sum > "$OUTPUT_DIR/source-sha256.txt"
sha256sum "$OUTPUT_DIR/"*.lpcss "$OUTPUT_DIR/runner.sh" > "$OUTPUT_DIR/input-sha256.txt"
gcc --version > "$OUTPUT_DIR/gcc-version.txt"
clang --version > "$OUTPUT_DIR/clang-version.txt"
run_command() {
  printf '%q ' "$@" >> "$OUTPUT_DIR/commands.txt"
  printf '\n' >> "$OUTPUT_DIR/commands.txt"
  "$@"
}
FLAGS=(-std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer -I "$CROOT")
run_command clang -std=c11 -O1 -g -Wall -Wextra -Werror -I "$CROOT" -c "$CROOT/lpcss_native.c" -o "$OUTPUT_DIR/obj/clang-css.o" > "$OUTPUT_DIR/clang-css-compile.log" 2>&1
for UNIT in lpcss_native lp_native_pure lp2_wire_native; do
  run_command gcc "${FLAGS[@]}" -c "$CROOT/$UNIT.c" -o "$OUTPUT_DIR/obj/$UNIT.o" > "$OUTPUT_DIR/$UNIT-compile.log" 2>&1
done
OBJECTS=("$OUTPUT_DIR/obj/lpcss_native.o" "$OUTPUT_DIR/obj/lp_native_pure.o" "$OUTPUT_DIR/obj/lp2_wire_native.o")
for TEST in extended_media media_gallery; do
  run_command gcc "${FLAGS[@]}" "$CROOT/tests/css_${TEST}_test.c" "${OBJECTS[@]}" -lm -o "$OUTPUT_DIR/$TEST" > "$OUTPUT_DIR/$TEST-compile.log" 2>&1
done
set +e
RESULT=0
for TEST in extended_media media_gallery; do
  INPUT="$OUTPUT_DIR/base.lpcss"
  if [[ "$TEST" == media_gallery ]]; then INPUT="$OUTPUT_DIR/gallery.lpcss";fi
  ASAN_OPTIONS=detect_leaks=1:detect_stack_use_after_return=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
    run_command "$OUTPUT_DIR/$TEST" "$INPUT" > "$OUTPUT_DIR/$TEST.tap" 2> "$OUTPUT_DIR/$TEST.stderr"
  STATUS=$?
  printf '%s\n' "$STATUS" > "$OUTPUT_DIR/$TEST-exit.txt"
  if [[ "$STATUS" != 0 ]]; then RESULT=1;fi
done
exit "$RESULT"
