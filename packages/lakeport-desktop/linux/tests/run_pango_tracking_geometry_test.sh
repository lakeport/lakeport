#!/usr/bin/env bash
set -euo pipefail
[[ $# == 1 && -f $1 && $(basename "$1") == LiberationSans-Regular.ttf ]] || {
  echo 'usage: bash run_pango_tracking_geometry_test.sh /explicit/LiberationSans-Regular.ttf' >&2; exit 2;
}
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
T=${LAKEPORT_PANGO_TRACKING_TASK:-$HOME/.cache/lakeport/tasks/pango-tracking}
case "$T/" in "$HOME"/.cache/lakeport/tasks/*) ;; *) echo 'Use disk-backed task storage' >&2; exit 2;; esac
mkdir -p "$T/fonts" "$T/tmp" "$T/source/packages/lakeport-desktop/linux/tests" "$T/source/packages/lakeport-host/native"
export TMPDIR="$T/tmp"
cp "$1" "$T/fonts/"
L="$T/source/packages/lakeport-desktop/linux"
cp "$ROOT/packages/lakeport-desktop/linux/"*.[ch] "$L/"
cp "$ROOT/packages/lakeport-host/native/"*.[ch] "$T/source/packages/lakeport-host/native/"
cp "$ROOT/packages/lakeport-desktop/linux/tests/pango_tracking_geometry_test.c" "$L/tests/"
read -r -a flags <<< "$(pkg-config --cflags --libs pangocairo pangoft2 fontconfig)"
read -r -a cflags <<< "$(pkg-config --cflags pangocairo pangoft2 fontconfig)"
clang -std=c11 -Wall -Wextra -Werror -fsyntax-only -I "$L" "$L/tests/pango_tracking_geometry_test.c" "$L/text_pango_native.c" "${cflags[@]}"
status=0
for mode in plain san; do
  options=(-std=c11 -O1 -g -Wall -Wextra -Werror -I "$L")
  if [[ $mode == san ]]; then options+=(-fsanitize=address,undefined -fno-omit-frame-pointer); fi
  gcc "${options[@]}" "$L/tests/pango_tracking_geometry_test.c" "$L/"{text_pango_native,lpcss_native,lp_native_pure,lp2_wire_native}.c "$T/source/packages/lakeport-host/native/native_text.c" "${flags[@]}" -lm -pthread -o "$T/$mode"
  rc=0
  ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$T/$mode" "$T/fonts" > "$T/$mode.log" 2>&1 || rc=$?
  printf '%s\n' "$rc" > "$T/$mode.exit"
  if [[ $rc != 0 ]]; then status=1; fi
done
find "$T/source" "$T/fonts" -type f -print0 | sort -z | xargs -0 sha256sum > "$T/inputs-sha256.txt"
exit "$status"
