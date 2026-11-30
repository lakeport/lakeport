#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${LAKEPORT_STARTUP_KEYS_TEST_TASK:-$HOME/.cache/lakeport/tasks/agent-dx-startup-keys-20261129/linux-startup-keys}
case "$TASK" in "$HOME"/.cache/lakeport/tasks/*) ;; *) echo 'Tests require an owned task-cache path' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/kv"
chmod 0700 "$TASK/kv"
export TMPDIR="$TASK/tmp"
export LAKEPORT_KV_DIR="$TASK/kv"
rm -f "$TASK/kv/"*.kv "$TASK/kv/"*.lock
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
read -r -a GTK_CFLAGS <<< "$(pkg-config --cflags gtk4 pangocairo pangoft2 cairo fontconfig)"
read -r -a GTK_LIBS <<< "$(pkg-config --libs gtk4 pangocairo pangoft2 cairo fontconfig)"

LPCSS="$TASK/empty.lpcss"
if [[ -n "${LAKEPORT_TEST_EMPTY_LPCSS:-}" && -f "$LAKEPORT_TEST_EMPTY_LPCSS" ]]; then
  LPCSS="$LAKEPORT_TEST_EMPTY_LPCSS"
elif [[ -x "$ROOT/packages/lakeport-cli/bin/lakeport" ]]; then
  printf '' > "$TASK/empty.css"
  "$ROOT/packages/lakeport-cli/bin/lakeport" compile-lpcss "$TASK/empty.css" "$LPCSS"
else
  # Canonical empty LPCSS v1 header ("LPCS", version 1u32 LE, 0 counts).
  printf 'LPCS\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00' > "$LPCSS"
fi

for mode in plain sanitized; do
  rm -f "$TASK/kv/"*.kv "$TASK/kv/"*.lock
  flags=(-std=c11 -Wall -Wextra -Werror -Wno-unused-function -O1 -g -ffunction-sections -fdata-sections)
  if [[ $mode == sanitized ]]; then flags+=(-fsanitize=address,undefined -fno-omit-frame-pointer); fi
  cc "${flags[@]}" -I "$L" -I "$ROOT/packages/lakeport-web/host" "${GTK_CFLAGS[@]}" \
    "$L/tests/startup_and_window_keys_test.c" \
    "$L/lp2_wire_native.c" "$L/lpcss_native.c" "$L/layout_native.c" "$L/lp_native_pure.c" \
    "$L/text_pango_native.c" "$N/native_text.c" "$N/native_style_engine.c" \
    "${GTK_LIBS[@]}" -lm -pthread -Wl,--gc-sections -o "$TASK/test-$mode"
  ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
    "$TASK/test-$mode" "$LPCSS" | tee "$TASK/$mode.log"
done
