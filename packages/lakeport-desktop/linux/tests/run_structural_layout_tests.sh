#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_STRUCTURAL_LAYOUT_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/css-structural/layout}"
export TMPDIR="$TASK/tmp"
mkdir -p "$TMPDIR" "$TASK/build" "$TASK/evidence"
cd "$ROOT"
L=packages/lakeport-desktop/linux
read -r -a TEXT_FLAGS <<< "$(pkg-config --cflags --libs pangocairo pangoft2 cairo fontconfig)"
"${CC:-gcc}" -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined \
    -I packages/lakeport-web/host "$L/tests/structural_layout_test.c" "$L/lpcss_native.c" \
    "$L/layout_native.c" "$L/text_pango_native.c" "packages/lakeport-host/native/native_text.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c" "${TEXT_FLAGS[@]}" -lm -o "$TASK/build/structural_layout_test"
# Fontconfig owns process-lifetime FcInit() global caches; narrow suppression retains full Lakeport leak detection.
ASAN_OPTIONS=detect_leaks=1 LSAN_OPTIONS="suppressions=$ROOT/$L/tests/fontconfig_init_lsan.supp" "$TASK/build/structural_layout_test" "$@" | tee "$TASK/evidence/structural-layout.tap"
