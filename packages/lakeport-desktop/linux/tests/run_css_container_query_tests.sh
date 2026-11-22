#!/usr/bin/env bash
# Usage: run_css_container_query_tests.sh <sheet.lpcss compiled from tests/fixtures/container_queries.css>
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_CONTAINER_QUERY_TEST_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks/css-container-queries}"
SHEET="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
mkdir -p "$TASK/tmp" "$TASK/build"; export TMPDIR="$TASK/tmp"; cd "$ROOT"
L=packages/lakeport-desktop/linux; N=packages/lakeport-host/native
for mode in plain sanitized; do
 flags=(); if [[ "$mode" == sanitized ]]; then flags=(-fsanitize=address,undefined -fno-sanitize-recover=all); fi
 "${CC:-cc}" -std=c11 -O1 -g -Wall -Wextra -Werror "${flags[@]}" "$L/tests/css_container_query_test.c" \
  "$N/native_text.c" "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c" -lm -o "$TASK/build/$mode"
 ASAN_OPTIONS=detect_leaks=1 "$TASK/build/$mode" "$SHEET" | tee "$TASK/$mode.log"
done
