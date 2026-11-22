#!/usr/bin/env bash
# Snapshot the shared C dependency closure before compiling. No production source
# is changed. Output diagnoses synthetic rules, not original selector activity.
set -euo pipefail
if [[ $# != 3 ]]; then
  echo "usage: run_css_rule_diagnostics_audit.sh SOURCE_ROOT STYLESHEET.lpcss OUTPUT_DIR" >&2
  exit 2
fi
SOURCE_ROOT=$(realpath "$1")
STYLESHEET=$(realpath "$2")
OUTPUT_DIR=$(realpath -m "$3")
case "$OUTPUT_DIR" in
  /home/ubuntu/.cache/lakeport/tasks/*) ;;
  *) echo "output must be a disk-backed Lakeport task directory" >&2; exit 2 ;;
esac
if [[ -e "$OUTPUT_DIR" ]]; then
  echo "output already exists; use a fresh directory to preserve evidence" >&2
  exit 2
fi
SCRIPT_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
mkdir -p "$OUTPUT_DIR/source/packages/lakeport-desktop/linux" "$OUTPUT_DIR/source/packages/lakeport-host/native" "$OUTPUT_DIR/tmp"
export TMPDIR="$OUTPUT_DIR/tmp"
CROOT="$OUTPUT_DIR/source/packages/lakeport-desktop/linux"
cp "$SOURCE_ROOT"/packages/lakeport-desktop/linux/*.[ch] "$CROOT/"
cp "$SOURCE_ROOT"/packages/lakeport-host/native/*.[ch] "$OUTPUT_DIR/source/packages/lakeport-host/native/"
cp "$SCRIPT_ROOT/css_rule_diagnostics_audit.c" "$CROOT/"
cp "$STYLESHEET" "$OUTPUT_DIR/input.lpcss"
cp "${BASH_SOURCE[0]}" "$OUTPUT_DIR/runner.sh"
find "$OUTPUT_DIR/source" -type f -print0 | sort -z | xargs -0 sha256sum > "$OUTPUT_DIR/source-sha256.txt"
sha256sum "$OUTPUT_DIR/input.lpcss" "$OUTPUT_DIR/runner.sh" > "$OUTPUT_DIR/input-sha256.txt"
FLAGS=(-std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer -I "$CROOT")
COMMAND=(gcc "${FLAGS[@]}" "$CROOT/css_rule_diagnostics_audit.c" "$CROOT/lpcss_native.c" "$CROOT/lp_native_pure.c" "$CROOT/lp2_wire_native.c" -lm -o "$OUTPUT_DIR/audit")
printf '%q ' "${COMMAND[@]}" > "$OUTPUT_DIR/compile-command.txt"
printf '\n' >> "$OUTPUT_DIR/compile-command.txt"
"${COMMAND[@]}" > "$OUTPUT_DIR/compile.log" 2>&1
set +e
ASAN_OPTIONS=detect_leaks=1:detect_stack_use_after_return=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$OUTPUT_DIR/audit" "$OUTPUT_DIR/input.lpcss" > "$OUTPUT_DIR/audit.jsonl" 2> "$OUTPUT_DIR/audit.stderr"
STATUS=$?
set -e
printf '%s\n' "$STATUS" > "$OUTPUT_DIR/exit-code.txt"
exit "$STATUS"
