#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m6d-ui-polish-v1/unit-run}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="$ROOT/packages/lakeport-cli/bin/lakeport"

cat >"$TASK/unit.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.root { font-size: 16px; color: #112233; width: 400px; }

.ps-grid {
  display: grid;
  grid-template-columns: 100px 100px 100px;
  grid-template-rows: 80px 80px;
  width: 300px;
  height: 160px;
  place-items: safe center;
  place-content: start safe center;
}
.ps-start   { width: 40px; height: 20px; place-self: start; }
.ps-center  { width: 40px; height: 20px; place-self: center; }
.ps-end     { width: 40px; height: 20px; place-self: end; }
.ps-two     { width: 40px; height: 20px; place-self: end start; }
.ps-safe    { width: 40px; height: 20px; place-self: safe center unsafe end; }
.ps-stretch { place-self: stretch; }

.of-contain    { object-fit: contain; }
.of-cover-tr   { object-fit: cover; object-position: right top; }
.of-none-4tok  { object-fit: none; object-position: right 10px bottom 15px; }
.of-scale-down { object-fit: scale-down; object-position: 25% 75%; }
.of-invalid    { object-fit: bogus-fit; object-position: bogus-pos; }

.va-line { display: block; width: 400px; font-size: 16px; line-height: 20px; }
.va-base        { display: inline-block; width: 20px; height: 60px; vertical-align: baseline; }
.va-top         { display: inline-block; width: 20px; height: 20px; vertical-align: top; }
.va-middle      { display: inline-block; width: 20px; height: 20px; vertical-align: middle; }
.va-bottom      { display: inline-block; width: 20px; height: 20px; vertical-align: bottom; }
.va-super       { display: inline-block; width: 20px; height: 20px; vertical-align: super; }
.va-sub         { display: inline-block; width: 20px; height: 20px; vertical-align: sub; }
.va-px-up       { display: inline-block; width: 20px; height: 20px; vertical-align: 12px; }
.va-px-down     { display: inline-block; width: 20px; height: 20px; vertical-align: -10px; }
.va-pct         { display: inline-block; width: 20px; height: 20px; vertical-align: 50%; }
.va-text-top    { display: inline-block; width: 20px; height: 20px; vertical-align: text-top; }
.va-text-bottom { display: inline-block; width: 20px; height: 20px; vertical-align: text-bottom; }

.inh-parent {
  accent-color: #e11d48;
  caret-color: #22c55e;
  cursor: pointer;
  user-select: none;
  color-scheme: dark;
}
.inh-child { color: #334455; }
.inh-reset {
  accent-color: initial;
  caret-color: auto;
  cursor: initial;
  color-scheme: initial;
}

.cs-light     { color-scheme: light; background-color: light-dark(#f1f5f9, #0f172a); }
.cs-dark      { color-scheme: dark; background-color: light-dark(#f1f5f9, #0f172a); }
.cs-both      { color-scheme: light dark; background-color: light-dark(#f1f5f9, #0f172a); }
.cs-only-dark { color-scheme: only dark; }
.cs-dark-child { background-color: light-dark(#f1f5f9, #0f172a); }
.cs-custom    { color-scheme: light my-theme; }

.cur-url-fallback { cursor: url("custom.png") 4 4, crosshair; }
.cur-none         { cursor: none; }
.us-webkit        { -webkit-user-select: all; }

.supports-m6d { opacity: 0.1; }
@supports (place-self: safe center) and (object-fit: scale-down) and (object-position: right 10px bottom 5px) and (vertical-align: text-top) and (accent-color: #ff0000) and (caret-color: auto) and (cursor: grabbing) and (user-select: none) and (-webkit-user-select: none) and (color-scheme: light dark) and (color: light-dark(#fff, #000)) {
  .supports-m6d { opacity: 0.88; }
}
@supports (object-fit: bogus-fit) { .supports-m6d { opacity: 0.05; } }
@supports (cursor: bogus-cursor) { .supports-m6d { opacity: 0.05; } }
@supports (user-select: bogus-select) { .supports-m6d { opacity: 0.05; } }
@supports (color-scheme: only) { .supports-m6d { opacity: 0.05; } }
@supports (place-self: bogus-align) { .supports-m6d { opacity: 0.05; } }
CSS

"$CLI" compile-lpcss "$TASK/unit.css" "$TASK/unit.lpcss" >"$TASK/unit-compile.log" 2>&1

TW_BIN="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/.bin/tailwindcss"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW_LPCSS=""
if [ -x "$TW_BIN" ]; then
  cat >"$TASK/tw_in.html" <<'HTML'
<div class="place-self-auto place-self-start place-self-end place-self-center place-self-stretch place-self-center-safe place-items-center-safe place-content-center-safe object-contain object-cover object-fill object-none object-scale-down object-center object-top object-bottom object-left object-right object-top-left object-top-right object-bottom-left object-bottom-right align-baseline align-top align-middle align-bottom align-text-top align-text-bottom align-sub align-super accent-rose-500 accent-auto caret-emerald-500 caret-transparent cursor-pointer cursor-not-allowed cursor-grab cursor-grabbing cursor-zoom-in cursor-ew-resize select-none select-text select-all select-auto scheme-normal scheme-light scheme-dark scheme-light-dark scheme-only-light scheme-only-dark"></div>
HTML
  cat >"$TASK/tw_in.css" <<'CSS'
@import "tailwindcss" source(none);
@source "./tw_in.html";
CSS
  NODE_PATH="$TW_NODE" "$TW_BIN" -i "$TASK/tw_in.css" -o "$TASK/tw_m6d.css" --minify >"$TASK/tw.log" 2>&1
  "$CLI" compile-lpcss "$TASK/tw_m6d.css" "$TASK/tw_m6d.lpcss" >"$TASK/tw-compile.log" 2>&1
  TW_LPCSS="$TASK/tw_m6d.lpcss"
fi

PANGO_CFLAGS=$(pkg-config --cflags pangocairo pangoft2 pango cairo)
PANGO_LIBS=$(pkg-config --libs pangocairo pangoft2 pango cairo)
SRCS=(
  "$L/tests/css_m6d_ui_polish_test.c"
  "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c"
  "$L/layout_native.c" "$L/text_pango_native.c"
  "$N/native_text.c" "$N/native_style_engine.c" "$N/json_mini.c"
)

echo "=== M6d plain (-O2 -Wall -Wextra -Werror) ==="
gcc -std=c11 -O2 -Wall -Wextra -Werror -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m6d_test"
"$TASK/build/m6d_test" "$TASK/unit.lpcss" "$TW_LPCSS"

echo "=== M6d ASan + UBSan ==="
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer \
  -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m6d_test_asan"
ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/m6d_test_asan" "$TASK/unit.lpcss" "$TW_LPCSS"
