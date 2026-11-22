#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m6b-text-decoration-v1/unit-run}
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

.dec-all-lines { text-decoration-line: underline overline line-through; }
.dec-overline-only { text-decoration-line: overline; }
.dec-styles-wavy { text-decoration-line: underline; text-decoration-style: wavy; }
.dec-styles-double { text-decoration-line: underline; text-decoration-style: double; }
.dec-styles-dotted { text-decoration-line: underline; text-decoration-style: dotted; }
.dec-styles-dashed { text-decoration-line: underline; text-decoration-style: dashed; text-decoration-style: groove; }

.dec-color-current { color: #112233; text-decoration: underline currentcolor; color: #cc2288; }

.dec-thick-px { text-decoration-line: underline; text-decoration-thickness: 3px; }
.dec-thick-pct { text-decoration-line: underline; text-decoration-thickness: 20%; }
.dec-thick-from-font { text-decoration-line: underline; text-decoration-thickness: from-font; }
.dec-thick-neg-reject { text-decoration-line: underline; text-decoration-thickness: 4px; text-decoration-thickness: -2px; }

.dec-offset-pos { text-decoration-line: underline; text-underline-offset: 6px; }
.dec-offset-neg { text-decoration-line: underline; text-underline-offset: -3px; }
.dec-offset-pct { text-decoration-line: underline; text-underline-offset: 25%; }

.dec-sh-preserves-offset {
  text-decoration-style: wavy;
  text-decoration-thickness: 5px;
  text-underline-offset: 7px;
  text-decoration: underline;
}
.dec-sh-reordered { text-decoration: wavy #ee2244 3px underline overline; }
.dec-sh-invalid-atomic {
  text-decoration: line-through dashed #008800;
  text-decoration: underline bogus #ff0000;
  text-decoration: underline -3px #ff0000;
  text-decoration: underline solid wavy #ff0000;
}

.prop-parent { text-decoration: underline wavy #e11d48 3px; color: #111111; }
.prop-child-none { text-decoration: none; color: #000000; }
.prop-child-add { text-decoration: line-through dashed #2563eb; }

.shadow-2len-current { color: #111111; text-shadow: 2px 3px; color: #2266aa; }
.shadow-multi { text-shadow: #ff0000 1px 2px, -2px 3px 4px #0000ff, 0 4px 8px; }
.shadow-invalid-reject {
  text-shadow: 3px 4px 2px #228822;
  text-shadow: 1px 2px -2px #ff0000;
  text-shadow: 1px 2px 3px 4px #ff0000;
  text-shadow: inset 1px 2px #ff0000;
}
.shadow-parent { text-shadow: 2px 2px 3px #10b981; }
.shadow-child-inherit { color: #000000; }
.shadow-child-none { text-shadow: none; }

.indent-pos { text-indent: 32px; }
.indent-neg { text-indent: -16px; }
.indent-pct { text-indent: 10%; }
.indent-calc { text-indent: calc(10px + 5%); }
.indent-child-inherit { color: #111111; }

.supports-probe { opacity: 0.25; background: #aa0000; }
@supports (text-decoration: underline wavy red 2px)
      and (text-decoration-line: overline)
      and (text-decoration-style: wavy)
      and (text-decoration-thickness: from-font)
      and (text-underline-offset: -2px)
      and (text-shadow: 2px 2px 4px red)
      and (text-indent: 2em) {
  .supports-probe { opacity: 0.75; background: #22aa44; }
}
@supports (text-decoration-style: groove) {
  .supports-probe { background: #ff0000; }
}
@supports (text-decoration-thickness: -2px) {
  .supports-probe { opacity: 0.1; }
}
@supports (text-shadow: 1px 2px 3px 4px red) {
  .supports-probe { opacity: 0.05; }
}
@supports (text-shadow: inset 1px 1px red) {
  .supports-probe { opacity: 0.05; }
}
@supports (text-shadow: 1px 1px -2px red) {
  .supports-probe { opacity: 0.05; }
}

.wrap-base { width: 120px; font-size: 16px; line-height: 20px; }
.wrap-indent-pos { width: 120px; font-size: 16px; line-height: 20px; text-indent: 60px; }
.wrap-indent-neg { width: 120px; font-size: 16px; line-height: 20px; text-indent: -40px; }
.single-indent-box { width: 200px; font-size: 16px; text-indent: 40px; }
CSS

"$CLI" compile-lpcss "$TASK/unit.css" "$TASK/unit.lpcss" >"$TASK/unit-compile.log" 2>&1

TW_BIN="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/.bin/tailwindcss"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW_LPCSS=""
if [ -x "$TW_BIN" ]; then
  cat >"$TASK/tw_in.html" <<'HTML'
<div class="underline overline line-through no-underline decoration-solid decoration-double decoration-dotted decoration-dashed decoration-wavy decoration-2 decoration-4 decoration-auto decoration-from-font decoration-red-500 decoration-blue-600/50 underline-offset-4 -underline-offset-2 underline-offset-auto indent-8 -indent-4 text-shadow-2xs text-shadow-sm text-shadow-lg text-shadow-none text-shadow-red-500/50"></div>
HTML
  cat >"$TASK/tw_in.css" <<'CSS'
@import "tailwindcss" source(none);
@source "./tw_in.html";
CSS
  NODE_PATH="$TW_NODE" "$TW_BIN" -i "$TASK/tw_in.css" -o "$TASK/tw_m6b.css" --minify >"$TASK/tw.log" 2>&1
  "$CLI" compile-lpcss "$TASK/tw_m6b.css" "$TASK/tw_m6b.lpcss" >"$TASK/tw-compile.log" 2>&1
  TW_LPCSS="$TASK/tw_m6b.lpcss"
fi

PANGO_CFLAGS=$(pkg-config --cflags pangocairo pangoft2 pango cairo)
PANGO_LIBS=$(pkg-config --libs pangocairo pangoft2 pango cairo)
SRCS=(
  "$L/tests/css_m6b_text_decoration_test.c"
  "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c"
  "$L/layout_native.c" "$L/text_pango_native.c"
  "$N/native_text.c" "$N/native_style_engine.c" "$N/json_mini.c"
)

gcc -std=c11 -O2 -Wall -Wextra -Werror -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m6b_test"
"$TASK/build/m6b_test" "$TASK/unit.lpcss" "$TW_LPCSS"

gcc -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer \
  -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m6b_test_asan"
ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/m6b_test_asan" "$TASK/unit.lpcss" "$TW_LPCSS"
