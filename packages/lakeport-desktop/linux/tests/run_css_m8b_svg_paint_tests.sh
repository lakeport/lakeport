#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m8b-svg-paint-v1/unit-run}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="$ROOT/packages/lakeport-cli/bin/lakeport"

cat >"$TASK/unit.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.root { font-size: 16px; width: 800px; height: 1200px; font-family: "DejaVu Sans", sans-serif; }

.inh-root {
  fill: #e11d48;
  stroke: #0f766e;
  stroke-width: 4.5;
  fill-opacity: 0.75;
  stroke-opacity: 35%;
  fill-rule: evenodd;
  stroke-linecap: round;
  stroke-linejoin: round;
  stroke-miterlimit: 9.5;
}

.prec-parent {
  fill: #ff0000;
  stroke: #00ff00;
  stroke-width: 5;
  fill-opacity: 0.6;
  fill-rule: nonzero;
  stroke-linecap: butt;
  stroke-linejoin: miter;
}
.prec-css     { fill: #112233; }
.prec-initial { fill: initial; }
.prec-inherit { fill: inherit; }
.prec-unset   { fill: unset; }

.cc-parent   { color: #ff0000; fill: currentColor; stroke: currentColor; }
.cc-override { color: #00aa55; }

.url-bare    { fill: url(#grad1); }
.url-color   { fill: url("#grad2") #cc3344; }
.url-none-cc { fill: url('#grad3') none; stroke: url(#grad4) currentColor; }

.sw-ctx      { font-size: 20px; }
.sw-unitless { stroke-width: 3.5; }
.sw-em       { stroke-width: 1.5em; }
.sw-rem      { stroke-width: 1rem; }
.sw-pct      { stroke-width: 10%; }
.sw-zero     { stroke-width: 0; }

.clamp-ops {
  fill-opacity: 1.5;
  stroke-opacity: -0.5;
}

.invalid-props {
  fill: notapaint;
  stroke: url(#missing) badfallback;
  stroke-width: -2px;
  fill-opacity: banana;
  stroke-opacity: 10px;
  fill-rule: zebra;
  stroke-linecap: pointy;
  stroke-linejoin: sharp;
  stroke-miterlimit: 0.5;
}

.svg-zoom {
  zoom: 2;
  stroke-width: 2;
}
.svg-zoom-em {
  stroke-width: 0.5em;
}

.supports-probe { opacity: 0.1; }
@supports (fill: #ff0000)
      and (fill: none)
      and (fill: currentColor)
      and (fill: url(#g) #00ff00)
      and (stroke: #0000ff)
      and (stroke: none)
      and (stroke-width: 2)
      and (stroke-width: 2px)
      and (stroke-width: 10%)
      and (fill-opacity: 0.5)
      and (fill-opacity: 50%)
      and (stroke-opacity: 0.8)
      and (fill-rule: evenodd)
      and (fill-rule: nonzero)
      and (stroke-linecap: butt)
      and (stroke-linecap: round)
      and (stroke-linecap: square)
      and (stroke-linejoin: miter)
      and (stroke-linejoin: round)
      and (stroke-linejoin: bevel)
      and (stroke-miterlimit: 4)
      and (stroke-miterlimit: 1) {
  .supports-probe { opacity: 0.94; }
}
@supports (fill: notapaint) { .supports-probe { opacity: 0.05; } }
@supports (stroke-width: -1px) { .supports-probe { opacity: 0.05; } }
@supports (fill-opacity: banana) { .supports-probe { opacity: 0.05; } }
@supports (stroke-opacity: 10px) { .supports-probe { opacity: 0.05; } }
@supports (fill-rule: zebra) { .supports-probe { opacity: 0.05; } }
@supports (stroke-linecap: pointy) { .supports-probe { opacity: 0.05; } }
@supports (stroke-linejoin: sharp) { .supports-probe { opacity: 0.05; } }
@supports (stroke-miterlimit: 0.5) { .supports-probe { opacity: 0.05; } }
CSS

"$CLI" compile-lpcss "$TASK/unit.css" "$TASK/unit.lpcss" >"$TASK/unit-compile.log" 2>&1

TW_BIN="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/.bin/tailwindcss"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW_LPCSS=""
if [ -x "$TW_BIN" ]; then
  cat >"$TASK/tw_in.html" <<'HTML'
<svg class="fill-none fill-current fill-inherit fill-transparent fill-red-500 fill-[#123456] stroke-none stroke-current stroke-emerald-600 stroke-0 stroke-1 stroke-2 stroke-[3.5] stroke-[2px] [fill-opacity:50%] [stroke-opacity:0.4] [fill-rule:evenodd] [stroke-linecap:round] [stroke-linejoin:bevel] [stroke-miterlimit:8]"></svg>
HTML
  cat >"$TASK/tw_in.css" <<'CSS'
@import "/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/tailwindcss" source(none);
@source "./tw_in.html";
CSS
  NODE_PATH="$TW_NODE" "$TW_BIN" -i "$TASK/tw_in.css" -o "$TASK/tw_m8b.css" --minify >"$TASK/tw.log" 2>&1
  "$CLI" compile-lpcss "$TASK/tw_m8b.css" "$TASK/tw_m8b.lpcss" >"$TASK/tw-compile.log" 2>&1
  TW_LPCSS="$TASK/tw_m8b.lpcss"
fi

PANGO_CFLAGS=$(pkg-config --cflags pangocairo pangoft2 pango cairo)
PANGO_LIBS=$(pkg-config --libs pangocairo pangoft2 pango cairo)
SRCS=(
  "$L/tests/css_m8b_svg_paint_test.c"
  "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c"
  "$L/layout_native.c" "$L/text_pango_native.c"
  "$N/native_text.c" "$N/native_style_engine.c" "$N/json_mini.c"
)

echo "=== M8b plain (-O2 -Wall -Wextra -Werror) ==="
gcc -std=c11 -O2 -Wall -Wextra -Werror -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m8b_test"
"$TASK/build/m8b_test" "$TASK/unit.lpcss" "$TW_LPCSS"

echo "=== M8b ASan + UBSan ==="
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer \
  -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m8b_test_asan"
ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/m8b_test_asan" "$TASK/unit.lpcss" "$TW_LPCSS"

echo "M8B_UNIT_AND_TW4_GREEN"
