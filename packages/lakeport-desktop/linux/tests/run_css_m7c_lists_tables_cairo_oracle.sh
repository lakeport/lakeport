#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m7c-lists-tables-v1/cairo-oracle}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="$ROOT/packages/lakeport-cli/bin/lakeport"
CHROME="/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome"

cat >"$TASK/oracle.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
html, body {
  width: 640px; height: 480px; background: #ffffff; overflow: hidden;
  font-family: "DejaVu Sans", sans-serif;
  font-size: 16px; line-height: 22px; color: #0f172a;
}
.stage { position: relative; width: 640px; height: 480px; background: #ffffff; }
.panel { position: absolute; width: 190px; height: 100px; background: #f8fafc; }

/* Colors */
.c-blue  { background-color: #3b82f6; }
.c-teal  { background-color: #14b8a6; }
.c-amber { background-color: #f59e0b; }
.c-rose  { background-color: #f43f5e; }
.c-sky   { background-color: #bae6fd; }
.c-mint  { background-color: #a7f3d0; }
.c-sand  { background-color: #fde68a; }
.c-pink  { background-color: #fecdd3; }

.tr    { display: table-row; }
.thead { display: table-header-group; }
.tbody { display: table-row-group; }
.tfoot { display: table-footer-group; }

/* Row 1: Lists */
.p-list-symbols  { left: 20px;  top: 16px; padding: 12px 10px 10px 36px; }
.p-list-counters { left: 225px; top: 16px; padding: 12px 10px 10px 44px; }
.p-list-inside   { left: 430px; top: 16px; padding: 12px 10px 10px 16px; }
.li { display: list-item; height: 24px; line-height: 24px; }
.li-disc   { list-style-type: disc;        color: #1d4ed8; }
.li-circle { list-style-type: circle;      color: #0f766e; }
.li-square { list-style-type: square;      color: #be123c; }
.li-dec    { list-style-type: decimal;     color: #0f172a; }
.li-roman  { list-style-type: lower-roman; color: #1d4ed8; }
.li-alpha  { list-style-type: upper-alpha; color: #0f766e; }
.li-in-sq  { list-style-type: square; list-style-position: inside; color: #1d4ed8; }
.li-in-str { list-style-type: "> ";   list-style-position: inside; color: #0f766e; }
.li-none   { list-style-type: none;   color: #334155; }

/* Row 2: Separate tables + empty-cells */
.p-tbl-sep    { left: 20px;  top: 132px; padding: 8px; }
.p-empty-hide { left: 225px; top: 132px; padding: 8px; }
.p-empty-show { left: 430px; top: 132px; padding: 8px; }

.tbl-sep {
  display: table;
  border-collapse: separate;
  border-spacing: 10px 8px;
  background-color: #cbd5e1;
  border: 2px solid #334155;
}
.td-sep {
  display: table-cell;
  width: 66px; height: 28px;
  border: 2px solid #0f172a;
}

.tbl-emp {
  display: table;
  border-collapse: separate;
  border-spacing: 8px;
  background-color: #e2e8f0;
  border: 2px solid #475569;
}
.tbl-emp-hide { empty-cells: hide; }
.tbl-emp-show { empty-cells: show; }
.td-emp {
  display: table-cell;
  width: 68px; height: 28px;
  border: 3px solid #0f172a;
}
.dot { width: 10px; height: 10px; background-color: #ffffff; }

/* Row 3: Collapsed tables */
.p-col-eq       { left: 20px;  top: 248px; padding: 12px 16px; }
.p-col-conflict { left: 225px; top: 248px; padding: 12px 16px; }
.p-col-hidden   { left: 430px; top: 248px; padding: 12px 16px; }

.tbl-col-eq {
  display: table;
  border-collapse: collapse;
  width: 156px;
}
.td-eq {
  display: table-cell;
  width: 78px; height: 36px;
  border: 4px solid #0f172a;
}

.tbl-col-cf {
  display: table;
  border-collapse: collapse;
  width: 156px;
}
.td-cf-a { display: table-cell; width: 78px; height: 36px; background-color: #e0f2fe; border: 2px solid #2563eb; }
.td-cf-b { display: table-cell; width: 78px; height: 36px; background-color: #fee2e2; border: 6px solid #dc2626; }
.td-cf-c { display: table-cell; width: 78px; height: 36px; background-color: #dcfce7; border: 4px dashed #15803d; }
.td-cf-d { display: table-cell; width: 78px; height: 36px; background-color: #f3e8ff; border: 4px solid #7e22ce; }

.tbl-col-hid {
  display: table;
  border-collapse: collapse;
  width: 156px;
}
.td-hid-a {
  display: table-cell; width: 78px; height: 36px; background-color: #dbeafe;
  border: 6px solid #1d4ed8; border-right: 6px hidden #000000;
}
.td-hid-b {
  display: table-cell; width: 78px; height: 36px; background-color: #fef3c7;
  border: 6px solid #d97706; border-bottom: 6px hidden #000000;
}
.td-hid-c {
  display: table-cell; width: 78px; height: 36px; background-color: #d1fae5;
  border: 6px solid #059669;
}
.td-hid-d {
  display: table-cell; width: 78px; height: 36px; background-color: #fce7f3;
  border: 6px solid #db2777;
}

/* Row 4: Fixed vs Auto, Caption & Groups, Col Backgrounds & Vertical-Align */
.p-fixed-auto { left: 20px;  top: 364px; padding: 8px 10px; }
.p-cap-groups { left: 225px; top: 364px; padding: 8px 10px; }
.p-col-valign { left: 430px; top: 364px; padding: 8px 10px; }

.tbl-fix { display: table; table-layout: fixed; width: 170px; margin-bottom: 10px; border-collapse: collapse; }
.tbl-aut { display: table; table-layout: auto;  width: 170px; border-collapse: collapse; }
.td-fa   { display: table-cell; height: 18px; border: 2px solid #0f172a; }
.bar-sm   { width: 20px;  height: 10px; background-color: #ffffff; }
.bar-wide { width: 110px; height: 10px; background-color: #ffffff; }

.tbl-cap { display: table; width: 170px; caption-side: bottom; border-collapse: collapse; }
.cap-bar { display: table-caption; height: 18px; background-color: #1e293b; }
.td-band { display: table-cell; width: 170px; height: 22px; border: 2px solid #0f172a; }

.tbl-va { display: table; width: 170px; border-collapse: separate; border-spacing: 4px; background-color: #e2e8f0; }
.col-1  { display: table-column; background-color: #dbeafe; }
.col-2  { display: table-column; background-color: #ccfbf1; }
.col-3  { display: table-column; background-color: #ffe4e6; }
.td-va  { display: table-cell; height: 76px; border: 2px solid #334155; }
.va-top { vertical-align: top; }
.va-mid { vertical-align: middle; }
.va-bot { vertical-align: bottom; }
.va-chip { width: 24px; height: 20px; margin-left: 12px; }
CSS

cat >"$TASK/oracle.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body><div class="stage">
  <div class="panel p-list-symbols">
    <div class="li li-disc">Disc</div>
    <div class="li li-circle">Circle</div>
    <div class="li li-square">Square</div>
  </div>
  <div class="panel p-list-counters">
    <div class="li li-dec">One</div>
    <div class="li li-roman">Two</div>
    <div class="li li-alpha">Three</div>
  </div>
  <div class="panel p-list-inside">
    <div class="li li-in-sq">InSq</div>
    <div class="li li-in-str">Str</div>
    <div class="li li-none">None</div>
  </div>

  <div class="panel p-tbl-sep">
    <div class="tbl-sep">
      <div class="tr"><div class="td-sep c-blue"></div><div class="td-sep c-teal"></div></div>
      <div class="tr"><div class="td-sep c-amber"></div><div class="td-sep c-rose"></div></div>
    </div>
  </div>
  <div class="panel p-empty-hide">
    <div class="tbl-emp tbl-emp-hide">
      <div class="tr"><div class="td-emp c-blue"><div class="dot"></div></div><div class="td-emp c-rose"></div></div>
      <div class="tr"><div class="td-emp c-amber"></div><div class="td-emp c-teal"><div class="dot"></div></div></div>
    </div>
  </div>
  <div class="panel p-empty-show">
    <div class="tbl-emp tbl-emp-show">
      <div class="tr"><div class="td-emp c-blue"><div class="dot"></div></div><div class="td-emp c-rose"></div></div>
      <div class="tr"><div class="td-emp c-amber"></div><div class="td-emp c-teal"><div class="dot"></div></div></div>
    </div>
  </div>

  <div class="panel p-col-eq">
    <div class="tbl-col-eq">
      <div class="tr"><div class="td-eq c-sky"></div><div class="td-eq c-mint"></div></div>
      <div class="tr"><div class="td-eq c-sand"></div><div class="td-eq c-pink"></div></div>
    </div>
  </div>
  <div class="panel p-col-conflict">
    <div class="tbl-col-cf">
      <div class="tr"><div class="td-cf-a"></div><div class="td-cf-b"></div></div>
      <div class="tr"><div class="td-cf-c"></div><div class="td-cf-d"></div></div>
    </div>
  </div>
  <div class="panel p-col-hidden">
    <div class="tbl-col-hid">
      <div class="tr"><div class="td-hid-a"></div><div class="td-hid-b"></div></div>
      <div class="tr"><div class="td-hid-c"></div><div class="td-hid-d"></div></div>
    </div>
  </div>

  <div class="panel p-fixed-auto">
    <div class="tbl-fix">
      <div class="tr"><div class="td-fa c-blue"><div class="bar-sm"></div></div><div class="td-fa c-amber"><div class="bar-sm"></div></div></div>
      <div class="tr"><div class="td-fa c-blue"><div class="bar-wide"></div></div><div class="td-fa c-amber"><div class="bar-sm"></div></div></div>
    </div>
    <div class="tbl-aut">
      <div class="tr"><div class="td-fa c-teal"><div class="bar-wide"></div></div><div class="td-fa c-rose"><div class="bar-sm"></div></div></div>
    </div>
  </div>
  <div class="panel p-cap-groups">
    <div class="tbl-cap">
      <div class="cap-bar"></div>
      <div class="tfoot"><div class="tr"><div class="td-band c-amber"></div></div></div>
      <div class="tbody"><div class="tr"><div class="td-band c-teal"></div></div></div>
      <div class="thead"><div class="tr"><div class="td-band c-blue"></div></div></div>
    </div>
  </div>
  <div class="panel p-col-valign">
    <div class="tbl-va">
      <div class="col-1"></div>
      <div class="col-2"></div>
      <div class="col-3"></div>
      <div class="tr">
        <div class="td-va va-top"><div class="va-chip c-blue"></div></div>
        <div class="td-va va-mid"><div class="va-chip c-teal"></div></div>
        <div class="td-va va-bot"><div class="va-chip c-rose"></div></div>
      </div>
    </div>
  </div>
</div></body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m7c_lists_tables_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK/lakeport.png"

TMPDIR=/tmp "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --window-size=640,480 --force-device-scale-factor=2 --hide-scrollbars \
  --screenshot="$TASK/chrome.png" "file://$TASK/oracle.html" 2>"$TASK/chrome.err"

python3 - "$TASK/lakeport.png" "$TASK/chrome.png" <<'PY'
import sys
from PIL import Image

lp = Image.open(sys.argv[1]).convert("RGB")
ch = Image.open(sys.argv[2]).convert("RGB")
assert lp.size == ch.size == (1280, 960), f"size mismatch: {lp.size} vs {ch.size}"
lp_px = lp.load()
ch_px = ch.load()

panels = [
    ("p-list-symbols",  (20,  16, 210, 116), 5.0),
    ("p-list-counters", (225, 16, 415, 116), 6.0),
    ("p-list-inside",   (430, 16, 620, 116), 6.0),
    ("p-tbl-sep",       (20,  132, 210, 232), 2.5),
    ("p-empty-hide",    (225, 132, 415, 232), 2.5),
    ("p-empty-show",    (430, 132, 620, 232), 2.5),
    ("p-col-eq",        (20,  248, 210, 348), 2.5),
    ("p-col-conflict",  (225, 248, 415, 348), 4.0),
    ("p-col-hidden",    (430, 248, 620, 348), 2.5),
    ("p-fixed-auto",    (20,  364, 210, 464), 3.0),
    ("p-cap-groups",    (225, 364, 415, 464), 2.5),
    ("p-col-valign",    (430, 364, 620, 464), 2.5),
]

fails = 0
for name, (x0, y0, x1, y1), max_mae in panels:
    tot_err = 0
    cnt_gt8 = 0
    n_px = (x1 - x0) * 2 * (y1 - y0) * 2
    for y in range(y0 * 2, y1 * 2):
        for x in range(x0 * 2, x1 * 2):
            ar, ag, ab = lp_px[x, y]
            br, bg, bb = ch_px[x, y]
            dr, dg, db = abs(ar - br), abs(ag - bg), abs(ab - bb)
            tot_err += dr + dg + db
            if max(dr, dg, db) > 8:
                cnt_gt8 += 1
    mae = tot_err / (3.0 * n_px)
    pct_diff = cnt_gt8 * 100.0 / n_px
    ok = mae <= max_mae
    print(f"panel {name:18s}: MAE={mae:6.2f} (limit {max_mae:4.1f}) diff>8={pct_diff:5.2f}% -> {'PASS' if ok else 'FAIL'}")
    if not ok:
        fails += 1

assert fails == 0, f"{fails} oracle checks failed"
print("M7C_CAIRO_ORACLE_12_OF_12_PASS")
PY
