#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_INPUT_ERROR_TEST_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks/input-error-layout}"
RUN="$TASK/run-$(date -u +%Y%m%dT%H%M%S)-$$"
export TMPDIR="$RUN/tmp"
mkdir -p "$TMPDIR" "$RUN/build" "$RUN/evidence"
cd "$ROOT"

L="packages/lakeport-desktop/linux"
N="packages/lakeport-host/native"
CC_BIN="${CC:-cc}"
FLAGS=(-std=c11 -O1 -g -Wall -Wextra -Werror -pthread -I "$L" -I "$N" -I "packages/lakeport-web/host")
SOURCES=(
  "$L/tests/input_error_layout_test.c"
  "$N/native_style_engine.c"
  "$N/native_text.c"
  "$L/layout_native.c"
  "$L/lpcss_native.c"
  "$L/lp_native_pure.c"
  "$L/lp2_wire_native.c"
)

"$CC_BIN" "${FLAGS[@]}" "${SOURCES[@]}" -lm -o "$RUN/build/input_error_layout_plain"
"$RUN/build/input_error_layout_plain" | tee "$RUN/evidence/plain.tap"

"$CC_BIN" "${FLAGS[@]}" -fsanitize=address,undefined "${SOURCES[@]}" -lm -o "$RUN/build/input_error_layout_asan"
ASAN_OPT="detect_leaks=1"
if [[ "$(uname -s)" == "Darwin" ]]; then
  ASAN_OPT="detect_leaks=0"
fi
ASAN_OPTIONS="$ASAN_OPT" UBSAN_OPTIONS="print_stacktrace=1:halt_on_error=1" \
  "$RUN/build/input_error_layout_asan" | tee "$RUN/evidence/asan.tap"

printf 'PASS input_error_layout_test plain + ASan/UBSan; evidence %s\n' "$RUN"
