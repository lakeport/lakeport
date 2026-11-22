#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_LAYOUT_CHECKED_TEST_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks/layout-checked-construction}"
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
cd "$ROOT"
L=packages/lakeport-desktop/linux
N=packages/lakeport-host/native
for mode in plain sanitized; do
 flags=(); if [[ "$mode" == sanitized ]]; then flags=(-fsanitize=address,undefined); fi
 "${CC:-cc}" -std=c11 -O1 -g -Wall -Wextra -Werror "${flags[@]}" \
 "$L/tests/layout_checked_construction_test.c" "$N/native_text.c" "$L/lpcss_native.c" \
 "$L/lp_native_pure.c" "$L/lp2_wire_native.c" -Wl,--wrap=lpcss_cascade_compute_checked -lm -o "$TASK/build/$mode"
 ASAN_OPTIONS=detect_leaks=1 "$TASK/build/$mode" | tee "$TASK/$mode.log"
done

"${CC:-cc}" -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -DLP_LAYOUT_PRODUCTION_CSS \
 "$L/tests/layout_checked_construction_test.c" "$N/native_text.c" "$L/lpcss_native.c" \
 "$L/lp_native_pure.c" "$L/lp2_wire_native.c" -lm -o "$TASK/build/production-css"
ASAN_OPTIONS=detect_leaks=1 "$TASK/build/production-css" | tee "$TASK/production-css.log"
