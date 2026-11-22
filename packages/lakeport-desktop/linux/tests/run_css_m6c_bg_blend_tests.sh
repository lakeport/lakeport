#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m6c-bg-blend-v1/unit-run}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="$ROOT/packages/lakeport-cli/bin/lakeport"

cat >"$TASK/unit.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.root { font-size: 16px; color: #112233; }
.plain { background-color: #336699; }
.single-grad { background-image: linear-gradient(to right, #ff0000, #0000ff); }
.multi-shorthand {
  background-blend-mode: multiply, screen;
  background:
    linear-gradient(45deg, rgba(255,0,0,0.8), transparent) right 10px bottom 5px / 40px 20px no-repeat content-box padding-box,
    radial-gradient(circle, #00ff00, #0000ff) center / cover repeat-x border-box #223344;
  mix-blend-mode: plus-lighter;
  isolation: isolate;
}
.clip-text-webkit {
  background-image: linear-gradient(90deg, #ff0080, #7928ca);
  -webkit-background-clip: text;
  background-position-x: 25%;
  background-position-y: 12px;
}
.clip-content { background-color: #ff0000; background-clip: content-box; }
.blend-multiply-bg {
  background-color: #80ffff;
  background-image: linear-gradient(#ff8000, #ff8000);
  background-blend-mode: multiply;
}
.repeat-space-round {
  background-image: linear-gradient(#00ff00, #00ff00);
  background-size: 15px 15px;
  background-repeat: space round;
}
.preserve3d-iso { transform-style: preserve-3d; isolation: isolate; }
.preserve3d-blend { transform-style: preserve-3d; mix-blend-mode: multiply; }

.bm-0  { mix-blend-mode: normal;      background-blend-mode: normal; }
.bm-1  { mix-blend-mode: multiply;    background-blend-mode: multiply; }
.bm-2  { mix-blend-mode: screen;      background-blend-mode: screen; }
.bm-3  { mix-blend-mode: overlay;     background-blend-mode: overlay; }
.bm-4  { mix-blend-mode: darken;      background-blend-mode: darken; }
.bm-5  { mix-blend-mode: lighten;     background-blend-mode: lighten; }
.bm-6  { mix-blend-mode: color-dodge; background-blend-mode: color-dodge; }
.bm-7  { mix-blend-mode: color-burn;  background-blend-mode: color-burn; }
.bm-8  { mix-blend-mode: hard-light;  background-blend-mode: hard-light; }
.bm-9  { mix-blend-mode: soft-light;  background-blend-mode: soft-light; }
.bm-10 { mix-blend-mode: difference;  background-blend-mode: difference; }
.bm-11 { mix-blend-mode: exclusion;   background-blend-mode: exclusion; }
.bm-12 { mix-blend-mode: hue;         background-blend-mode: hue; }
.bm-13 { mix-blend-mode: saturation;  background-blend-mode: saturation; }
.bm-14 { mix-blend-mode: color;       background-blend-mode: color; }
.bm-15 { mix-blend-mode: luminosity;  background-blend-mode: luminosity; }
.bm-16 { mix-blend-mode: plus-darker; background-blend-mode: plus-darker; }
.bm-17 { mix-blend-mode: plus-lighter; background-blend-mode: plus-lighter; }

.supports-probe { opacity: 0.1; }
@supports (background-clip: text) and (-webkit-background-clip: text) and (background-origin: content-box) and (background-size: cover) and (background-repeat: space round) and (background-position: right 10px bottom 5px) and (background-blend-mode: multiply, screen) and (mix-blend-mode: plus-lighter) and (mix-blend-mode: plus-darker) and (isolation: isolate) {
  .supports-probe { opacity: 0.77; }
}
@supports (background-clip: bogus-box) {
  .supports-probe { opacity: 0.05; }
}
@supports (background-origin: text) {
  .supports-probe { opacity: 0.05; }
}
@supports (mix-blend-mode: bogus-mode) {
  .supports-probe { opacity: 0.05; }
}
@supports (isolation: strict) {
  .supports-probe { opacity: 0.05; }
}
CSS

"$CLI" compile-lpcss "$TASK/unit.css" "$TASK/unit.lpcss" >"$TASK/unit-compile.log" 2>&1

TW_BIN="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/.bin/tailwindcss"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW_LPCSS=""
if [ -x "$TW_BIN" ]; then
  cat >"$TASK/tw_in.html" <<'HTML'
<div class="bg-clip-border bg-clip-padding bg-clip-content bg-clip-text bg-origin-border bg-origin-padding bg-origin-content bg-auto bg-cover bg-contain bg-repeat bg-no-repeat bg-repeat-x bg-repeat-y bg-repeat-round bg-repeat-space bg-center bg-right-bottom bg-blend-normal bg-blend-multiply bg-blend-screen bg-blend-overlay bg-blend-darken bg-blend-lighten bg-blend-color-dodge bg-blend-color-burn bg-blend-hard-light bg-blend-soft-light bg-blend-difference bg-blend-exclusion bg-blend-hue bg-blend-saturation bg-blend-color bg-blend-luminosity mix-blend-normal mix-blend-multiply mix-blend-screen mix-blend-overlay mix-blend-darken mix-blend-lighten mix-blend-color-dodge mix-blend-color-burn mix-blend-hard-light mix-blend-soft-light mix-blend-difference mix-blend-exclusion mix-blend-hue mix-blend-saturation mix-blend-color mix-blend-luminosity mix-blend-plus-darker mix-blend-plus-lighter isolate isolation-auto bg-linear-to-r from-indigo-500 to-pink-500"></div>
HTML
  cat >"$TASK/tw_in.css" <<'CSS'
@import "tailwindcss" source(none);
@source "./tw_in.html";
CSS
  NODE_PATH="$TW_NODE" "$TW_BIN" -i "$TASK/tw_in.css" -o "$TASK/tw_m6c.css" --minify >"$TASK/tw.log" 2>&1
  "$CLI" compile-lpcss "$TASK/tw_m6c.css" "$TASK/tw_m6c.lpcss" >"$TASK/tw-compile.log" 2>&1
  TW_LPCSS="$TASK/tw_m6c.lpcss"
fi

PANGO_CFLAGS=$(pkg-config --cflags pangocairo pangoft2 pango cairo)
PANGO_LIBS=$(pkg-config --libs pangocairo pangoft2 pango cairo)
SRCS=(
  "$L/tests/css_m6c_bg_blend_test.c"
  "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c"
  "$L/layout_native.c" "$L/text_pango_native.c"
  "$N/native_text.c" "$N/native_style_engine.c" "$N/json_mini.c"
)

echo "=== M6c plain (-O2 -Wall -Wextra -Werror) ==="
gcc -std=c11 -O2 -Wall -Wextra -Werror -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m6c_test"
"$TASK/build/m6c_test" "$TASK/unit.lpcss" "$TW_LPCSS"

echo "=== M6c ASan + UBSan ==="
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer \
  -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m6c_test_asan"
ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/m6c_test_asan" "$TASK/unit.lpcss" "$TW_LPCSS"

echo "M6C_UNIT_AND_TW4_GREEN"
