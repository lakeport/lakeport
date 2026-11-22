#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 2 ]]; then
  echo "usage: $0 DejaVuSans.ttf LiberationSans-Regular.ttf" >&2
  exit 2
fi
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
T=${LAKEPORT_PANGO_FAMILY_TASK:-$HOME/.cache/lakeport/tasks/pango-family-order}
case "$T/" in "$HOME"/.cache/lakeport/tasks/*) ;; *) echo 'Use disk-backed task storage' >&2; exit 2;; esac
[[ $(basename "$1") == DejaVuSans.ttf && -f $1 ]] || exit 2
[[ $(basename "$2") == LiberationSans-Regular.ttf && -f $2 ]] || exit 2
mkdir -p "$T/fonts" "$T/tmp" "$T/source/packages/lakeport-desktop/linux/tests" "$T/source/packages/lakeport-host/native"
export TMPDIR="$T/tmp"
cp "$1" "$2" "$T/fonts/"
L="$T/source/packages/lakeport-desktop/linux"
cp "$ROOT/packages/lakeport-desktop/linux/"*.[ch] "$L/"
cp "$ROOT/packages/lakeport-host/native/"*.[ch] "$T/source/packages/lakeport-host/native/"
cp "$ROOT/packages/lakeport-desktop/linux/tests/pango_family_order_test.c" "$L/tests/"
read -r -a pkg <<< "$(pkg-config --cflags --libs pangocairo pangoft2 fontconfig)"
status=0
for mode in plain san; do
  flags=(-std=c11 -O1 -g -Wall -Wextra -Werror -I "$L")
  if [[ $mode == san ]]; then flags+=(-fsanitize=address,undefined -fno-omit-frame-pointer); fi
  gcc "${flags[@]}" "$L/tests/pango_family_order_test.c" "$L/"{text_pango_native,lpcss_native,lp_native_pure,lp2_wire_native}.c "$T/source/packages/lakeport-host/native/native_text.c" "${pkg[@]}" -lm -pthread -o "$T/$mode"
  rc=0
  ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$T/$mode" "$T/fonts" > "$T/$mode.log" 2>&1 || rc=$?
  printf '%s\n' "$rc" > "$T/$mode.exit"
  if [[ $rc != 0 ]]; then status=1; fi
done
find "$T/source" "$T/fonts" -type f -print0 | sort -z | xargs -0 sha256sum > "$T/inputs-sha256.txt"
# A sanitizer failure remains a failure, including the known Fontconfig leak.
exit "$status"
