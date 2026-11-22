#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_COLOR_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/native-colors}"
export TMPDIR="$TASK/tmp"
mkdir -p "$TMPDIR" "$TASK/build" "$TASK/evidence"
cd "$ROOT"
L=packages/lakeport-desktop/linux
"${CC:-gcc}" -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined \
    -I packages/lakeport-web/host "$L/tests/color_native_test.c" "$L/lpcss_native.c" \
    "$L/lp_native_pure.c" "$L/lp2_wire_native.c" -lm -o "$TASK/build/color_native_test"
"$TASK/build/color_native_test" "$@" | tee "$TASK/evidence/colors.tap"
