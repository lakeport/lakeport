#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_SELECTORS_ORACLE_DIR:-/home/ubuntu/.cache/lakeport/tasks/css-selectors/desktop/oracle}"
mkdir -p "$TASK/tmp" "$TASK/build" "$TASK/evidence";export TMPDIR="$TASK/tmp"
cd "$ROOT";L=packages/lakeport-desktop/linux
"${CC:-gcc}" -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined "$L/tests/selectors_oracle_test.c" "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c" packages/lakeport-host/native/json_mini.c -lm -o "$TASK/build/selectors_oracle_test"
if [[ $# -eq 0 ]]; then
  set -- packages/lakeport-cli/tests/fixtures/selectors/cases.json packages/lakeport-cli/tests/fixtures/selectors/expected-chromium156.json
fi
"$TASK/build/selectors_oracle_test" "$@" 2>&1 | tee "$TASK/evidence/oracle.tap"
