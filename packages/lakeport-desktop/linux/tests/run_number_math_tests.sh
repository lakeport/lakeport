#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_NUMBER_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/css-unitless-math}"
mkdir -p "$TASK/tmp" "$TASK/build" "$TASK/evidence"
TASK="$(cd "$TASK" && pwd -P)"
case "$TASK/" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use disk-backed Lakeport task storage' >&2; exit 2 ;; esac
export TMPDIR="$TASK/tmp"
cd "$ROOT"
L=packages/lakeport-desktop/linux
"${CC:-gcc}" -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined \
  "$L/tests/number_math_test.c" "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  -lm -o "$TASK/build/number_math_test"
"$TASK/build/number_math_test" | tee "$TASK/evidence/numbers.tap"
sha256sum "$L/tests/number_math_test.c" "$L/lpcss_native.c" "$L/lpcss_native.h" \
  "$L/lp_native_pure.c" "$L/lp_native_pure.h" "$L/lp2_wire_native.c" "$L/lp2_wire_native.h" \
  "$TASK/build/number_math_test" > "$TASK/evidence/SHA256SUMS"
