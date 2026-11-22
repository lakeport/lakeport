#!/bin/bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
cd "$ROOT"
T=${LAKEPORT_LINUX_OWNING_FRAME_TASK:-/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/linux-owning-frames}
mkdir -p "$T/tmp"
df -h "$T"
export TMPDIR=$T/tmp
if [ -z "${LAKEPORT_TEST_STYLESHEET:-}" ]; then
 LAKEPORT_TEST_STYLESHEET="$T/frame-motion.lpcss"
 "$ROOT/packages/lakeport-cli/bin/lakeport" compile-lpcss "$ROOT/packages/lakeport-host/tests/fixtures/frame-motion.css" "$LAKEPORT_TEST_STYLESHEET"
fi
L=packages/lakeport-desktop/linux
N=packages/lakeport-host/native
flags=(-std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -ffunction-sections -fdata-sections -Ipackages/lakeport-web/host)
sources=("$L/lp_native_pure.c" "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" "$N/native_text.c" "$N/native_style_engine.c" "$L/lp2_wire_native.c")
cc "${flags[@]}" $(pkg-config --cflags gtk4 pangocairo pangoft2 cairo fontconfig) -c "$L/lakeport_linux_host.c" -o "$T/host.o"
for mode in plain san; do
 san=(); if [[ $mode == san ]]; then san=(-fsanitize=address,undefined -fno-omit-frame-pointer); fi
 cc "${flags[@]}" "${san[@]}" "$L/tests/owning_host_frame_test.c" "${sources[@]}" $(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig) -Wl,--gc-sections -lm -pthread -o "$T/test-$mode"
 ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$T/test-$mode" "$LAKEPORT_TEST_STYLESHEET"
done
sha256sum "$L/lakeport_linux_host.c" "$L/tests/owning_host_frame_test.c" "${sources[@]}" > "$T/source-sha256.txt"
