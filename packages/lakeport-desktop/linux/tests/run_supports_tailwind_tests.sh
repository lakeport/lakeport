#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_SUPPORTS_TAILWIND_DIR:-/home/ubuntu/.cache/lakeport/tasks/css-supports/desktop/tailwind}"
BROAD="${1:?usage: run_supports_tailwind_tests.sh broad-dir}"
mkdir -p "$TASK/tmp" "$TASK/build" "$TASK/evidence";export TMPDIR="$TASK/tmp"
cd "$ROOT";L=packages/lakeport-desktop/linux
"${CC:-gcc}" -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -I "$L" "$L/tests/supports_tailwind_test.c" "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c" packages/lakeport-host/native/json_mini.c -lm -o "$TASK/build/supports_tailwind_test"
for mode in optimized nested;do "$TASK/build/supports_tailwind_test" "$BROAD/$mode.lpcss" 2>&1 | tee "$TASK/evidence/$mode.tap";done
