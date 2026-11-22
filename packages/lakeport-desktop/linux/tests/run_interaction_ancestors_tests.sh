#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_INTERACTION_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/css-interactions/linux}"
export TMPDIR="$TASK/tmp"
mkdir -p "$TMPDIR" "$TASK/build" "$TASK/evidence"
cd "$ROOT"
L=packages/lakeport-desktop/linux
read -r -a TEXT_FLAGS <<< "$(pkg-config --cflags --libs pangocairo pangoft2 cairo fontconfig)"
CFLAGS=(-std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -I packages/lakeport-web/host -I "$L")
"${CC:-gcc}" "${CFLAGS[@]}" -include "$L/lpcss_native.h" -c "$L/lp_native_pure.c" -o "$TASK/build/lp_native_pure.o"
"${CC:-gcc}" "${CFLAGS[@]}" \
 "$L/tests/interaction_ancestors_test.c" "$L/lpcss_native.c" \
 "$L/layout_native.c" "$L/text_pango_native.c" "packages/lakeport-host/native/native_text.c" "$TASK/build/lp_native_pure.o" "$L/lp2_wire_native.c" "${TEXT_FLAGS[@]}" -lm -o "$TASK/build/interaction_ancestors_test"
unset LSAN_OPTIONS
ASAN_OPTIONS=detect_leaks=1 "$TASK/build/interaction_ancestors_test" | tee "$TASK/evidence/interaction-ancestors.tap"
