#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${LAKEPORT_CSS_DISPLAY_TASK:-$HOME/.cache/lakeport/tasks/css-display-admission-test}
case "$TASK/" in "$HOME"/.cache/lakeport/tasks/*) ;; *) echo 'Use owned disk task storage' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/source/packages/lakeport-desktop/linux/tests" "$TASK/source/packages/lakeport-host/native" "$TASK/objects"
export TMPDIR="$TASK/tmp"
L="$TASK/source/packages/lakeport-desktop/linux"
cp "$ROOT/packages/lakeport-desktop/linux/"*.[ch] "$L/"
cp "$ROOT/packages/lakeport-host/native/"*.[ch] "$TASK/source/packages/lakeport-host/native/"
cp "$ROOT/packages/lakeport-desktop/linux/tests/css_display_admission_test.c" "$L/tests/"
flags=(-std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer -I "$L")
for unit in lpcss_native lp_native_pure lp2_wire_native; do
  gcc "${flags[@]}" -c "$L/$unit.c" -o "$TASK/objects/$unit.o"
done
gcc "${flags[@]}" "$L/tests/css_display_admission_test.c" "$TASK/objects/"*.o -lm -o "$TASK/test"
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$TASK/test" | tee "$TASK/result.log"
find "$TASK/source" -type f -print0 | sort -z | xargs -0 sha256sum > "$TASK/source-sha256.txt"
