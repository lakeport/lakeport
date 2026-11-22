#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_LINUX_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/wave2-thread3/3d}"
export TMPDIR="$TASK/tmp"
mkdir -p "$TMPDIR" "$TASK/build" "$TASK/evidence"
cd "$ROOT"
L=packages/lakeport-desktop/linux
CC_BIN="${CC:-gcc}"
FLAGS=(-std=c11 -O2 -Wall -Wextra -Werror -I "$L" -I packages/lakeport-web/host)
read -r -a GTK_FLAGS <<< "$(pkg-config --cflags gtk4 pangocairo pangoft2 cairo fontconfig)"
read -r -a TEXT_FLAGS <<< "$(pkg-config --cflags --libs pangocairo pangoft2 cairo fontconfig)"
# Compile every owned production translation unit, including the GTK host.
for src in "$L"/*.c; do
    "$CC_BIN" "${FLAGS[@]}" "${GTK_FLAGS[@]}" -c "$src" -o "$TASK/build/$(basename "$src" .c).o"
done
SOURCES=("$L/tests/layout_native_test.c" "$L/lp_native_pure.c" "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" "packages/lakeport-host/native/native_text.c" "$L/lp2_wire_native.c")
"$CC_BIN" "${FLAGS[@]}" "${SOURCES[@]}" "${TEXT_FLAGS[@]}" -lm -o "$TASK/build/layout_native_test"
"$TASK/build/layout_native_test" | tee "$TASK/evidence/tests.tap"
