#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_GRADIENT_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/css-gradients/desktop/core}"
mkdir -p "$TASK/tmp" "$TASK/build" "$TASK/evidence";export TMPDIR="$TASK/tmp"
cd "$ROOT";L=packages/lakeport-desktop/linux
SOURCES=("$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c" "packages/lakeport-host/native/json_mini.c")
if [[ -n "${1:-}" ]]; then
 CASES_LPCSS="$1"
else
 python3 packages/lakeport-cli/tests/fixtures/gradient-interpolation/generate_native_fixture.py \
  packages/lakeport-cli/tests/fixtures/gradient-interpolation/cases.json "$TASK/fixture"
 packages/lakeport-cli/bin/lakeport compile-lpcss "$TASK/fixture/cases.css" "$TASK/fixture/cases.lpcss"
 CASES_LPCSS="$TASK/fixture/cases.lpcss"
fi
for test in gradient_core_test gradient_ownership_test gradient_supports_test;do
 FLAGS=();if [[ "$test" == gradient_ownership_test ]];then FLAGS=(-DLP_TEST_ALLOC_FAULT -Wl,--wrap=malloc,--wrap=calloc);fi
 gcc -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined "${FLAGS[@]}" "$L/tests/$test.c" "${SOURCES[@]}" -lm -o "$TASK/build/$test"
 ARGS=();if [[ "$test" == gradient_supports_test ]];then ARGS=("$CASES_LPCSS");fi
 "$TASK/build/$test" "${ARGS[@]}" | tee "$TASK/evidence/$test.tap"
done
