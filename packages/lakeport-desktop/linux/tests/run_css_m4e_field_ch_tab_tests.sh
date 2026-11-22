#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:?Supply a disk-backed task directory under /home/ubuntu/.cache/lakeport/tasks}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="$ROOT/packages/lakeport-cli/bin/lakeport"

cat >"$TASK/unit.css" <<'CSS'
html.root-mono { font-size: 16px; font-family: "DejaVu Sans Mono", monospace; tab-size: 4; }
.child-ch-rch { font-size: 24px; font-family: "DejaVu Sans", sans-serif; width: 10ch; max-width: 10rch; padding-left: calc(2ch + 16px); field-sizing: content; }
.grand-font-ch { font-size: 2ch; font-family: "DejaVu Sans", sans-serif; tab-size: 4ch; }
.ts-neg-literal { tab-size: 6; tab-size: -2; tab-size: -10px; tab-size: 50%; }
.ts-calc-neg { tab-size: calc(-5px); }
.ch-fallback { font-size: 20px; width: 10ch; }
CSS
"$CLI" compile-lpcss "$TASK/unit.css" "$TASK/unit.lpcss" >"$TASK/unit-compile.log" 2>&1

cat >"$TASK/layout.css" <<'CSS'
html, .root-page { font-family: "DejaVu Sans", sans-serif; font-size: 16px; line-height: 24px; }
.box-ch10 { width: 10ch; height: 10px; }
.box-ch10-24 { font-size: 24px; width: 10ch; height: 20px; }
.box-rch10 { width: 10rch; height: 10px; }
.box-ch10-mono { font-family: "DejaVu Sans Mono", monospace; width: 10ch; height: 10px; }
.inp { display: inline-block; box-sizing: border-box; font-family: "DejaVu Sans", sans-serif; font-size: 16px; line-height: 24px; padding: 4px 8px; border: 1px solid #333; }
.ta { display: inline-block; box-sizing: border-box; font-family: "DejaVu Sans", sans-serif; font-size: 16px; line-height: 24px; padding: 4px 8px; border: 1px solid #333; }
.fs-fixed { field-sizing: fixed; }
.fs-content { field-sizing: content; }
.fs-clamped { max-width: 120px; }
.tab-row { display: flex; flex-direction: column; align-items: flex-start; }
.pre { white-space: pre; font-family: "DejaVu Sans", sans-serif; font-size: 16px; line-height: 24px; }
.ts0 { tab-size: 0; }
.ts2 { tab-size: 2; }
.ts4 { tab-size: 4; }
.ts8 { tab-size: 8; }
.ts40px { tab-size: 40px; }
.ts4ch { tab-size: 4ch; }
.ls6 { letter-spacing: 6px; }
.ts-norm { white-space: normal; tab-size: 8; font-family: "DejaVu Sans", sans-serif; font-size: 16px; line-height: 24px; }
CSS
"$CLI" compile-lpcss "$TASK/layout.css" "$TASK/layout.lpcss" >"$TASK/layout-compile.log" 2>&1

TW_BIN="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/.bin/tailwindcss"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW_LPCSS=""
if [ -x "$TW_BIN" ]; then
  cat >"$TASK/tw_in.html" <<'HTML'
<div class="field-sizing-content field-sizing-fixed max-w-[65ch] w-[20ch] w-[15rch] [tab-size:2] [tab-size:40px] [tab-size:0]"></div>
HTML
  cat >"$TASK/tw_in.css" <<'CSS'
@import "tailwindcss" source(none);
@source "./tw_in.html";
CSS
  NODE_PATH="$TW_NODE" "$TW_BIN" -i "$TASK/tw_in.css" -o "$TASK/tw_m4e.css" --minify >"$TASK/tw.log" 2>&1
  "$CLI" compile-lpcss "$TASK/tw_m4e.css" "$TASK/tw_m4e.lpcss" >"$TASK/tw-compile.log" 2>&1
  TW_LPCSS="$TASK/tw_m4e.lpcss"
fi

PANGO_CFLAGS=$(pkg-config --cflags pangocairo pangoft2 pango cairo)
PANGO_LIBS=$(pkg-config --libs pangocairo pangoft2 pango cairo)
SRCS=(
  "$L/tests/css_m4e_field_ch_tab_test.c"
  "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c"
  "$L/layout_native.c" "$L/text_pango_native.c"
  "$N/native_text.c" "$N/native_style_engine.c" "$N/json_mini.c"
)

gcc -std=c11 -O2 -Wall -Wextra -Werror -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m4e_plain"
"$TASK/build/m4e_plain" "$TASK/unit.lpcss" "$TASK/layout.lpcss" ${TW_LPCSS:+"$TW_LPCSS"}

gcc -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer \
  -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m4e_san"
ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/m4e_san" "$TASK/unit.lpcss" "$TASK/layout.lpcss" ${TW_LPCSS:+"$TW_LPCSS"}
