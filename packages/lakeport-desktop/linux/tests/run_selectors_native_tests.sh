#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_SELECTORS_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/css-selectors/desktop/linux}"
mkdir -p "$TASK/tmp" "$TASK/build" "$TASK/evidence";export TMPDIR="$TASK/tmp"
cd "$ROOT";L=packages/lakeport-desktop/linux
"${CC:-gcc}" -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined "$L/tests/selectors_native_test.c" "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c" -lm -o "$TASK/build/selectors_native_test"
"$TASK/build/selectors_native_test" "$@" 2>&1 | tee "$TASK/evidence/selectors.tap"
