#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m6a-outline-v1/unit-run}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="$ROOT/packages/lakeport-cli/bin/lakeport"

cat >"$TASK/unit.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.root { font-size: 16px; color: #112233; }
.initial-box { color: #224466; }
.kw-thin { outline-style: solid; outline-width: thin; }
.kw-medium { outline-style: solid; outline-width: medium; }
.kw-thick { outline-style: solid; outline-width: thick; }
.sh-solid-only { color: #112233; outline: solid; }
.sh-reordered { outline: #ee3344 dashed 4px; }
.sh-preserves-offset { outline-offset: 7px; outline: 2px dotted #0044ff; }
.sh-invalid-atomic {
  outline: 2px solid #008800;
  outline: 4px hidden #ff0000;
  outline: -2px dashed #ff0000;
  outline: 2px solid #ff0000 extra;
}
.style-hidden-reject { outline-style: dashed; outline-style: hidden; outline-width: 2px; }
.style-auto { outline: 2px auto #1155ff; }
.style-double { outline: 6px double #1155ff; }
.style-groove { outline: 6px groove #888888; }
.style-ridge { outline: 6px ridge #888888; }
.style-inset { outline: 6px inset #888888; }
.style-outset { outline: 6px outset #888888; }
.neg-width-reject { outline-style: solid; outline-width: 4px; outline-width: -3px; }
.neg-offset { outline: 3px solid #222222; outline-offset: -6px; }
.color-currentcolor { color: #111111; outline: 2px solid currentcolor; color: #aa22cc; }
.color-invert { color: #334455; outline: 2px solid invert; }
.inherit-parent { outline: 6px double #dd5500; outline-offset: 5px; }
.inherit-child {
  outline-style: inherit;
  outline-width: inherit;
  outline-color: inherit;
  outline-offset: inherit;
}
.unset-child {
  outline: 4px solid #ff0000;
  outline-offset: 9px;
  outline: unset;
  outline-offset: unset;
}
.supports-probe { opacity: 0.25; background: #aa0000; }
@supports (outline: 2px solid red) and (outline-style: auto) and (outline-width: medium) and (outline-color: currentcolor) and (outline-offset: -4px) {
  .supports-probe { opacity: 0.75; background: #22aa44; }
}
@supports (outline-style: hidden) {
  .supports-probe { background: #ff0000; }
}
@supports (outline-width: -2px) {
  .supports-probe { opacity: 0.1; }
}
@supports (outline-offset: bogus) {
  .supports-probe { opacity: 0.05; }
}
.layout-row { display: flex; flex-direction: row; width: 400px; }
.layout-ref { width: 80px; height: 40px; }
.layout-outlined { width: 80px; height: 40px; outline: 12px solid #ff0000; outline-offset: 8px; }
.layout-after { width: 80px; height: 40px; }
.sh-none-zeros-width { outline: 5px solid #000000; outline: none; }
.calc-outline { outline-style: solid; outline-width: calc(2px + 0.25rem); outline-offset: calc(-8px + 4px); }
CSS

"$CLI" compile-lpcss "$TASK/unit.css" "$TASK/unit.lpcss" >"$TASK/unit-compile.log" 2>&1

TW_BIN="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/.bin/tailwindcss"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW_LPCSS=""
if [ -x "$TW_BIN" ]; then
  cat >"$TASK/tw_in.html" <<'HTML'
<div class="outline outline-2 outline-4 outline-6 outline-solid outline-dashed outline-dotted outline-double outline-none outline-hidden outline-offset-4 -outline-offset-2 outline-red-500 outline-blue-600 outline-blue-600/50 outline-emerald-500 outline-purple-600 outline-amber-500"></div>
HTML
  cat >"$TASK/tw_in.css" <<'CSS'
@import "tailwindcss" source(none);
@source "./tw_in.html";
CSS
  NODE_PATH="$TW_NODE" "$TW_BIN" -i "$TASK/tw_in.css" -o "$TASK/tw_m6a.css" --minify >"$TASK/tw.log" 2>&1
  "$CLI" compile-lpcss "$TASK/tw_m6a.css" "$TASK/tw_m6a.lpcss" >"$TASK/tw-compile.log" 2>&1
  TW_LPCSS="$TASK/tw_m6a.lpcss"
fi

PANGO_CFLAGS=$(pkg-config --cflags pangocairo pangoft2 pango cairo)
PANGO_LIBS=$(pkg-config --libs pangocairo pangoft2 pango cairo)
SRCS=(
  "$L/tests/css_m6a_outline_test.c"
  "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c"
  "$L/layout_native.c" "$L/text_pango_native.c"
  "$N/native_text.c" "$N/native_style_engine.c" "$N/json_mini.c"
)

gcc -std=c11 -O2 -Wall -Wextra -Werror -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m6a_plain"
"$TASK/build/m6a_plain" "$TASK/unit.lpcss" ${TW_LPCSS:+"$TW_LPCSS"}

gcc -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer \
  -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m6a_san"
ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/m6a_san" "$TASK/unit.lpcss" ${TW_LPCSS:+"$TW_LPCSS"}
