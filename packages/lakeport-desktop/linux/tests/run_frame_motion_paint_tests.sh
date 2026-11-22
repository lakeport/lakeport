#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${LAKEPORT_FRAME_PAINT_TASK:-$HOME/.cache/lakeport/tasks/frame-motion-paint}
case "$TASK/" in "$HOME"/.cache/lakeport/tasks/*) ;; *) echo 'Use owned disk task storage' >&2; exit 2;; esac
mkdir -p "$TASK/tmp";export TMPDIR="$TASK/tmp"
cd "$ROOT"
L=packages/lakeport-desktop/linux;N=packages/lakeport-host/native
df -h "$TASK" > "$TASK/disk.txt"
packages/lakeport-cli/bin/lakeport compile-lpcss packages/lakeport-host/tests/fixtures/frame-motion.css "$TASK/motion.lpcss"
read -r -a GTK <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
for mode in plain san; do
 flags=(-std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -ffunction-sections -fdata-sections -Ipackages/lakeport-web/host)
 if [[ $mode == san ]]; then flags+=(-fsanitize=address,undefined -fno-omit-frame-pointer); fi
 cc "${flags[@]}" "$L/tests/frame_motion_paint_test.c" "$L/"{lp_native_pure,lpcss_native,layout_native,text_pango_native,lp2_wire_native}.c "$N/"{native_text,native_style_engine}.c "${GTK[@]}" -Wl,--gc-sections -lm -pthread -o "$TASK/$mode"
 ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$TASK/$mode" "$TASK/motion.lpcss" "$TASK/$mode.png" > "$TASK/$mode.log" 2>&1
done
sha256sum "$L/tests/frame_motion_paint_test.c" "$L/lakeport_linux_host.c" "$L/"{lp_native_pure,lpcss_native,layout_native,text_pango_native,lp2_wire_native}.c "$N/"{native_text,native_style_engine}.c "$TASK/"*.png > "$TASK/sha256.txt"
echo "PASS actual frame paint plain + strict ASan/UBSan/LSan (zero suppressions): $TASK"
