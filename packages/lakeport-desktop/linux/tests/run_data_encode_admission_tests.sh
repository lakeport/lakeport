#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_DATA_ENCODE_TASK:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks/data-encode-admission}"
mkdir -p "$TASK/tmp"
export TMPDIR="$TASK/tmp"
cd "$ROOT"
L=packages/lakeport-desktop/linux
for mode in plain sanitized; do
  flags=(-std=c11 -O1 -g -Wall -Wextra -Werror -DLP_WIRE_TEST_HOOKS)
  if [[ "$mode" == sanitized ]]; then flags+=(-fsanitize=address,undefined -fno-omit-frame-pointer); fi
  "${CC:-cc}" "${flags[@]}" "$L/tests/data_encode_admission_test.c" "$L/lp2_wire_native.c" -o "$TASK/$mode"
  ASAN_OPTIONS=detect_leaks=1 UBSAN_OPTIONS=halt_on_error=1 "$TASK/$mode" > "$TASK/$mode.log" 2>&1
done
sha256sum "$L/lp2_wire_native.c" "$L/lp2_wire_native.h" "$L/tests/data_encode_admission_test.c" \
  "$L/tests/run_data_encode_admission_tests.sh" "$TASK/plain" "$TASK/sanitized" > "$TASK/SHA256SUMS"
cat "$TASK/plain.log" "$TASK/sanitized.log"
