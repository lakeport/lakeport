#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m7c-lists-tables-v1/unit-run}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="$ROOT/packages/lakeport-cli/bin/lakeport"

cat >"$TASK/unit.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.root { font-size: 16px; width: 800px; height: 1600px; font-family: "DejaVu Sans", sans-serif; }

.ls-shorthand-1 { list-style: square inside; }
.ls-shorthand-reset {
  list-style-position: inside;
  list-style-image: url("data:image/png;base64,iVBORw0KGgo=");
  list-style: decimal;
}
.ls-string-inside { list-style: "* " inside; }
.ls-invalid {
  list-style: square disc;
  list-style-type: 123invalid;
  list-style-position: middle;
}

.tbl-props-parent {
  border-collapse: collapse;
  border-spacing: 8px 12px;
  table-layout: fixed;
  caption-side: bottom;
  empty-cells: hide;
  list-style: upper-roman inside;
}
.tbl-props-child { width: 100px; }
.tbl-props-initial {
  border-collapse: initial;
  border-spacing: initial;
  table-layout: initial;
  caption-side: initial;
  empty-cells: initial;
  list-style: initial;
}
.tbl-invalid {
  border-collapse: bogus;
  border-spacing: -4px;
  table-layout: bogus;
  caption-side: left;
  empty-cells: bogus;
}

.supports-probe { opacity: 0.1; }
@supports (display: table) and (display: inline-table) and (display: table-cell) and (display: list-item)
      and (border-collapse: collapse) and (border-spacing: 6px 10px)
      and (table-layout: fixed) and (caption-side: bottom) and (empty-cells: hide)
      and (list-style: square inside) and (list-style-type: "-> ")
      and (border-style: hidden) {
  .supports-probe { opacity: 0.87; }
}
@supports (border-spacing: -4px) { .supports-probe { opacity: 0.05; } }
@supports (table-layout: bogus) { .supports-probe { opacity: 0.05; } }
@supports (empty-cells: bogus) { .supports-probe { opacity: 0.05; } }
@supports (list-style: square disc) { .supports-probe { opacity: 0.05; } }

.border-hidden-box { border: 4px hidden #ff0000; }

/* List layout */
.list-outside { padding-left: 40px; list-style-type: decimal; list-style-position: outside; }
.list-inside  { padding-left: 10px; list-style-type: square; list-style-position: inside; }
.list-none    { list-style-type: none; }
.li-item      { display: list-item; line-height: 20px; }

/* Separate table */
.tbl-sep {
  display: table;
  border-collapse: separate;
  border-spacing: 10px 6px;
  empty-cells: hide;
}
.tr { display: table-row; }
.td { display: table-cell; width: 100px; height: 24px; border: 1px solid #111; background-color: #e2e8f0; }

/* Collapsed table */
.tbl-col {
  display: table;
  border-collapse: collapse;
  width: 200px;
}
.td-col-a {
  display: table-cell;
  width: 100px; height: 30px;
  border: 2px solid #2563eb;
  border-left: 4px hidden #000000;
}
.td-col-b {
  display: table-cell;
  width: 100px; height: 30px;
  border: 6px solid #dc2626;
}

/* Fixed vs Auto table */
.tbl-fixed { display: table; table-layout: fixed; width: 200px; }
.td-f1 { display: table-cell; }
.td-f2 { display: table-cell; }

.tbl-auto { display: table; table-layout: auto; width: 260px; }
.td-a { display: table-cell; }

/* Caption + thead/tbody/tfoot reordering */
.tbl-cap-bot { display: table; caption-side: bottom; width: 180px; }
.cap   { display: table-caption; height: 20px; }
.thead { display: table-header-group; }
.tbody { display: table-row-group; }
.tfoot { display: table-footer-group; }
.td-h24 { display: table-cell; height: 24px; }

/* Anonymous row + vertical-align */
.tbl-anon { display: table; width: 180px; }
.td-va-top { display: table-cell; width: 60px; height: 60px; vertical-align: top; }
.td-va-mid { display: table-cell; width: 60px; height: 60px; vertical-align: middle; }
.td-va-bot { display: table-cell; width: 60px; height: 60px; vertical-align: bottom; }
.va-chip { width: 20px; height: 20px; background-color: #22c55e; }

/* inline-table */
.inline-host { width: 400px; }
.tbl-inline { display: inline-table; }
.td-inl { display: table-cell; padding: 2px 6px; }
CSS

"$CLI" compile-lpcss "$TASK/unit.css" "$TASK/unit.lpcss" >"$TASK/unit-compile.log" 2>&1

TW_BIN="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/.bin/tailwindcss"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW_LPCSS=""
if [ -x "$TW_BIN" ]; then
  cat >"$TASK/tw_in.html" <<'HTML'
<div class="w-full list-disc list-decimal list-none list-inside list-outside list-[upper-roman] list-item table inline-table table-fixed table-auto border-collapse border-separate border-spacing-2 border-spacing-x-4 border-spacing-y-1 caption-top caption-bottom table-header-group table-row-group table-footer-group table-row table-cell table-caption table-column table-column-group [empty-cells:hide] [border-style:hidden]"></div>
HTML
  cat >"$TASK/tw_in.css" <<'CSS'
@import "tailwindcss" source(none);
@source "./tw_in.html";
CSS
  NODE_PATH="$TW_NODE" "$TW_BIN" -i "$TASK/tw_in.css" -o "$TASK/tw_m7c.css" --minify >"$TASK/tw.log" 2>&1
  "$CLI" compile-lpcss "$TASK/tw_m7c.css" "$TASK/tw_m7c.lpcss" >"$TASK/tw-compile.log" 2>&1
  TW_LPCSS="$TASK/tw_m7c.lpcss"
fi

PANGO_CFLAGS=$(pkg-config --cflags pangocairo pangoft2 pango cairo)
PANGO_LIBS=$(pkg-config --libs pangocairo pangoft2 pango cairo)
SRCS=(
  "$L/tests/css_m7c_lists_tables_test.c"
  "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c"
  "$L/layout_native.c" "$L/text_pango_native.c"
  "$N/native_text.c" "$N/native_style_engine.c" "$N/json_mini.c"
)

echo "=== M7c plain (-O2 -Wall -Wextra -Werror) ==="
gcc -std=c11 -O2 -Wall -Wextra -Werror -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m7c_test"
"$TASK/build/m7c_test" "$TASK/unit.lpcss" "$TW_LPCSS"

echo "=== M7c ASan + UBSan ==="
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer \
  -I "$L" -I "$N" $PANGO_CFLAGS \
  "${SRCS[@]}" $PANGO_LIBS -lm -o "$TASK/build/m7c_test_asan"
ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/m7c_test_asan" "$TASK/unit.lpcss" "$TW_LPCSS"

echo "M7C_UNIT_AND_TW4_GREEN"
