#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${LAKEPORT_GTK_INPUT_TEST_TASK:-$HOME/.cache/lakeport/tasks/gtk-input-20261116}
case "$TASK" in "$HOME"/.cache/lakeport/tasks/*) ;; *) echo 'Tests require an owned task-cache path' >&2; exit 2;; esac
mkdir -p "$TASK/tmp"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
# Include actual host code rather than extract bodies into a fake host model.
read -r -a GTK_CFLAGS <<< "$(pkg-config --cflags gtk4 pangocairo pangoft2 cairo fontconfig)"
read -r -a GTK_LIBS <<< "$(pkg-config --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
printf '' > "$TASK/empty.css"
"$ROOT/packages/lakeport-cli/bin/lakeport" compile-lpcss "$TASK/empty.css" "$TASK/empty.lpcss"
N="$ROOT/packages/lakeport-host/native"
for mode in plain sanitized; do
  flags=(-std=c11 -Wall -Wextra -Werror -Wno-unused-function -O1 -g -ffunction-sections -fdata-sections)
  if [[ $mode == sanitized ]]; then flags+=(-fsanitize=address,undefined -fno-omit-frame-pointer); fi
  cc "${flags[@]}" -I "$L" -I "$ROOT/packages/lakeport-web/host" "${GTK_CFLAGS[@]}" "$L/tests/gtk_input_test.c" \
    "$L/lp2_wire_native.c" "$L/lpcss_native.c" "$L/layout_native.c" "$L/lp_native_pure.c" \
    "$L/text_pango_native.c" "$N/native_text.c" "$N/native_style_engine.c" \
    "${GTK_LIBS[@]}" -lm -pthread -Wl,--gc-sections -o "$TASK/test-$mode"
  ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
    "$TASK/test-$mode" "$TASK/empty.lpcss" | tee "$TASK/$mode.log"
done
sha256sum "$L/lakeport_linux_host.c" "$L/lp2_wire_native.c" "$L/tests/gtk_input_test.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$L/layout_native.c" "$L/lpcss_native.c" > "$TASK/source-sha256.txt"
