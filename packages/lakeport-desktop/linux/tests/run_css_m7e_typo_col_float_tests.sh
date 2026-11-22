#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m7e-typo-col-float-v1/unit-run}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="$ROOT/packages/lakeport-cli/bin/lakeport"

cat >"$TASK/unit.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.root { font-size: 16px; width: 800px; height: 1200px; font-family: "DejaVu Sans", sans-serif; }

.typo-parent {
  font-variant-numeric: tabular-nums slashed-zero diagonal-fractions;
  font-stretch: condensed;
  font-feature-settings: "liga" 0, "ss01" on;
  font-variation-settings: "wght" 650, "opsz" 24;
  hyphens: auto;
  column-count: 3;
  resize: both;
  appearance: none;
}
.typo-child { width: 100px; }

.aliases-box {
  font-width: expanded;
  -webkit-hyphens: none;
  -webkit-appearance: none;
}

.shorthands-box {
  columns: 140px 4;
  column-rule: 3px dashed #dc2626;
}

.rule-curcolor {
  color: #0f766e;
  column-rule: 2px solid currentcolor;
}

.rule-none-zero {
  column-rule-width: 8px;
  column-rule-style: none;
}

.m7e-invalid {
  column-count: 0;
  column-width: -10px;
  font-stretch: -5%;
  font-feature-settings: "ab" 1;
  font-variation-settings: "wg" 100;
  hyphens: always;
  float: center;
  clear: top;
  resize: all;
  appearance: bogus;
  column-span: 2;
  column-fill: none;
  break-before: never;
  break-inside: column;
}

.supports-probe { opacity: 0.1; }
@supports (font-variant-numeric: tabular-nums slashed-zero)
      and (font-stretch: condensed) and (font-width: 75%)
      and (font-feature-settings: "liga" 0, "tnum" 1)
      and (font-variation-settings: "wght" 650)
      and (hyphens: auto) and (-webkit-hyphens: manual)
      and (columns: 2 120px) and (column-count: 3) and (column-width: 100px)
      and (column-rule: 2px solid #2563eb) and (column-rule-style: double)
      and (column-span: all) and (column-fill: auto)
      and (break-before: column) and (break-after: avoid-column) and (break-inside: avoid)
      and (float: inline-start) and (clear: inline-end)
      and (resize: vertical) and (appearance: none) and (-webkit-appearance: none) {
  .supports-probe { opacity: 0.91; }
}
@supports (column-count: 0) { .supports-probe { opacity: 0.05; } }
@supports (column-width: -4px) { .supports-probe { opacity: 0.05; } }
@supports (font-stretch: -10%) { .supports-probe { opacity: 0.05; } }
@supports (hyphens: always) { .supports-probe { opacity: 0.05; } }
@supports (float: center) { .supports-probe { opacity: 0.05; } }
@supports (appearance: bogus) { .supports-probe { opacity: 0.05; } }

/* Float blockification + abspos reset + text-decoration skip */
.dec-parent { text-decoration: underline; width: 300px; }
.float-inline { display: inline; float: left; width: 40px; height: 20px; }
.float-inflex { display: inline-flex; float: right; width: 40px; height: 20px; }
.float-abs    { position: absolute; float: left; width: 40px; height: 20px; }

/* Multi-column layout scenarios */
.mc-item { height: 30px; }
.mc-2col {
  width: 320px;
  column-count: 2;
  column-gap: 20px;
  column-rule: 4px solid #2563eb;
}
.mc-3col-normal {
  width: 332px;
  font-size: 16px;
  column-count: 3;
  column-rule: 2px dashed #64748b;
}
.mc-spanner {
  width: 320px;
  column-count: 2;
  column-gap: 20px;
  column-rule: 2px solid #059669;
}
.mc-span-all { column-span: all; height: 20px; }
.mc-break {
  width: 320px;
  column-count: 2;
  column-gap: 20px;
}
.mc-brk-before { break-before: column; }
.mc-fill-auto {
  width: 320px;
  height: 90px;
  column-count: 2;
  column-gap: 20px;
  column-fill: auto;
}
.mc-rtl {
  width: 320px;
  direction: rtl;
  column-count: 2;
  column-gap: 20px;
}

/* Float + clear + BFC layout scenarios */
.float-bfc-container {
  width: 300px;
  overflow: hidden;
}
.fl-left { float: left; width: 80px; height: 40px; }
.fl-right { float: right; width: 100px; height: 70px; }
.fl-bfc-mid { overflow: hidden; height: 25px; }
.fl-clear-left { clear: left; height: 20px; }
.fl-clear-both { clear: both; height: 20px; }

.float-rtl-container {
  width: 300px;
  direction: rtl;
  overflow: hidden;
}
.fl-inline-start { float: inline-start; width: 80px; height: 30px; }
.fl-inline-end   { float: inline-end; width: 90px; height: 30px; }

.btn-app-none { appearance: none; width: 80px; height: 30px; }
CSS

"$CLI" compile-lpcss "$TASK/unit.css" "$TASK/unit.lpcss" >"$TASK/unit-compile.log" 2>&1

TW_BIN="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/.bin/tailwindcss"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW_LPCSS=""
if [ -x "$TW_BIN" ]; then
  cat >"$TASK/tw_in.html" <<'HTML'
<div class="columns-2 columns-3 columns-xs columns-auto break-before-column break-after-column break-inside-avoid break-inside-avoid-column float-left float-right float-start float-end float-none clear-left clear-right clear-both clear-start clear-end clear-none resize resize-x resize-y resize-none appearance-none appearance-auto hyphens-none hyphens-manual hyphens-auto normal-nums ordinal slashed-zero lining-nums oldstyle-nums proportional-nums tabular-nums diagonal-fractions stacked-fractions font-stretch-condensed font-stretch-expanded font-stretch-75% [column-rule:2px_solid_#3b82f6] [column-span:all] [column-fill:auto] [font-feature-settings:'liga'_0,'tnum'_1] [font-variation-settings:'wght'_650]"></div>
HTML
  cat >"$TASK/tw_in.css" <<'CSS'
@import "/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/tailwindcss" source(none);
@source "./tw_in.html";
CSS
  NODE_PATH="$TW_NODE" "$TW_BIN" -i "$TASK/tw_in.css" -o "$TASK/tw_m7e.css" --minify >"$TASK/tw.log" 2>&1
  "$CLI" compile-lpcss "$TASK/tw_m7e.css" "$TASK/tw_m7e.lpcss" >"$TASK/tw-compile.log" 2>&1
  TW_LPCSS="$TASK/tw_m7e.lpcss"
fi

PANGO_CFLAGS=$(pkg-config --cflags pangocairo pangoft2 pango cairo)
PANGO_LIBS=$(pkg-config --libs pangocairo pangoft2 pango cairo)
SRCS=(
  "$L/tests/css_m7e_typo_col_float_test.c"
  "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c"
  "$L/layout_native.c" "$L/text_pango_native.c"
  "$N/native_text.c" "$N/native_style_engine.c" "$N/json_mini.c"
)

echo "=== M7e plain (-O2 -Wall -Wextra -Werror) ==="
gcc -std=c11 -O2 -Wall -Wextra -Werror -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m7e_test"
"$TASK/build/m7e_test" "$TASK/unit.lpcss" "$TW_LPCSS"

echo "=== M7e ASan + UBSan ==="
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer \
  -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m7e_test_asan"
ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/m7e_test_asan" "$TASK/unit.lpcss" "$TW_LPCSS"

echo "M7E_UNIT_AND_TW4_GREEN"
