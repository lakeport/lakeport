#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${1:-${LAKEPORT_M5_CQ_TEST_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks/css-m5-container-queries-v1/unit}}"
CLI="${LAKEPORT_CLI:-lakeport}"
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
cd "$ROOT"

L=packages/lakeport-desktop/linux
N=packages/lakeport-host/native
F="$L/tests/fixtures"

"$CLI" compile-lpcss "$F/m5_container_queries.css" "$TASK/m5_container_queries.lpcss"
"$CLI" compile-lpcss "$F/m5_cq_units_only.css" "$TASK/m5_cq_units_only.lpcss"
"$CLI" compile-lpcss "$F/m5_tailwind_cq.css" "$TASK/m5_tailwind_cq.lpcss"

for mode in plain sanitized; do
  flags=()
  if [[ "$mode" == sanitized ]]; then
    flags=(-fsanitize=address,undefined -fno-sanitize-recover=all)
  fi
  "${CC:-cc}" -std=c11 -O1 -g -Wall -Wextra -Werror "${flags[@]}" \
    "$L/tests/css_m5_container_queries_test.c" \
    "$N/native_text.c" "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
    -lm -o "$TASK/build/$mode"
  ASAN_OPTIONS=detect_leaks=1 "$TASK/build/$mode" \
    "$TASK/m5_container_queries.lpcss" \
    "$TASK/m5_cq_units_only.lpcss" \
    "$TASK/m5_tailwind_cq.lpcss" | tee "$TASK/$mode.log"
done
