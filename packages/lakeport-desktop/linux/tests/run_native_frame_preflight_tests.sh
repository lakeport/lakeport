#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_NATIVE_FRAME_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/native-engine-frames}"
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
cd "$ROOT"
L=packages/lakeport-desktop/linux
N=packages/lakeport-host/native
"${CC:-cc}" -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined \
 "$L/tests/native_frame_preflight_test.c" "$N/native_style_engine.c" "$N/native_text.c" \
 "$L/layout_native.c" "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c" -lm -o "$TASK/build/native_frame_preflight_test"
ASAN_OPTIONS=detect_leaks=1 "$TASK/build/native_frame_preflight_test"
