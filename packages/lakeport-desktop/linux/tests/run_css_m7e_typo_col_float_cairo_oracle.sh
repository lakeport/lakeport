#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m7e-typo-col-float-v1/cairo-oracle}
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
  font-size: 14px; line-height: 18px; color: #0f172a;
}
.stage { position: relative; width: 640px; height: 480px; background: #ffffff; }
.panel { position: absolute; width: 190px; height: 100px; background: #f8fafc; padding: 10px; }

.c-blue   { background-color: #3b82f6; }
.c-teal   { background-color: #14b8a6; }
.c-amber  { background-color: #f59e0b; }
.c-rose   { background-color: #f43f5e; }
.c-indigo { background-color: #6366f1; }
.c-purple { background-color: #8b5cf6; }

.box { width: 170px; background-color: #e2e8f0; }
.bar { width: 100%; }
.h20 { height: 20px; }
.h24 { height: 24px; }
.h32 { height: 32px; }

/* Row 1: Multi-column count, normal 1em gap, column-width */
.p-mc-2col  { left: 20px;  top: 16px; }
.p-mc-3col  { left: 225px; top: 16px; }
.p-mc-width { left: 430px; top: 16px; }

.mc-2col {
  column-count: 2;
  column-gap: 16px;
  column-rule: 4px solid #2563eb;
}
.mc-3col {
  font-size: 16px;
  column-count: 3;
  column-rule: 2px dashed #0f766e;
}
.mc-width {
  column-width: 50px;
  column-gap: 10px;
  column-rule: 2px dotted #dc2626;
}

/* Row 2: Spanner, break-before: column, column-fill: auto + double rule */
.p-mc-span  { left: 20px;  top: 132px; }
.p-mc-break { left: 225px; top: 132px; }
.p-mc-fill  { left: 430px; top: 132px; }

.mc-span {
  column-count: 2;
  column-gap: 16px;
  column-rule: 4px solid #059669;
}
.span-all { column-span: all; }

.mc-break {
  column-count: 2;
  column-gap: 16px;
  column-rule: 2px solid #7c3aed;
}
.brk-col { break-before: column; }

.mc-fill {
  height: 80px;
  column-count: 2;
  column-gap: 16px;
  column-fill: auto;
  column-rule: 6px double #b45309;
}
.mc-fill .bar { break-inside: avoid; }

/* Row 3: Floats, Clear, BFC, RTL logical floats, Wrapping floats */
.p-fl-basic { left: 20px;  top: 248px; }
.p-fl-rtl   { left: 225px; top: 248px; }
.p-fl-wrap  { left: 430px; top: 248px; }

.fl-wrap-box { overflow: hidden; }
.fl-l   { float: left; width: 50px; height: 36px; }
.fl-r   { float: right; width: 50px; height: 56px; }
.fl-mid { overflow: hidden; height: 24px; }
.fl-clr { clear: both; height: 20px; }

.fl-rtl-box { direction: rtl; overflow: hidden; }
.fl-is     { float: inline-start; width: 50px; height: 36px; }
.fl-ie     { float: inline-end; width: 50px; height: 36px; }
.fl-clr-is { clear: inline-start; height: 24px; }

.fl-tile { float: left; width: 70px; height: 28px; }

/* Row 4: Hyphens, Typography (tabular-nums / stretch), appearance: none */
.p-hyphens    { left: 20px;  top: 364px; }
.p-typo-num   { left: 225px; top: 364px; }
.p-appearance { left: 430px; top: 364px; }

.hyp-col { width: 46px; background: #e2e8f0; }
.hyp-none   { display: block; hyphens: none; width: 46px; font-size: 13px; line-height: 16px; color: #0f172a; }
.hyp-manual { display: block; hyphens: manual; width: 46px; font-size: 13px; line-height: 16px; color: #1d4ed8; }

.typo-tnum {
  display: block;
  font-size: 15px; line-height: 20px;
  font-variant-numeric: tabular-nums slashed-zero;
  font-feature-settings: "tnum" 1;
}
.typo-cond {
  display: block;
  font-size: 14px; line-height: 20px;
  font-stretch: condensed;
}

.app-row { display: flex; flex-direction: row; gap: 12px; align-items: center; }
.btn-none {
  appearance: none;
  -webkit-appearance: none;
  display: flex; align-items: center; justify-content: center;
  width: 68px; height: 32px;
  font-family: "DejaVu Sans", sans-serif;
  font-size: 14px; line-height: 18px;
  color: #0f172a;
}
.btn-lbl { font-size: 14px; line-height: 18px; color: #0f172a; }
.app-badge { width: 48px; height: 32px; }
CSS

cat >"$TASK/oracle.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body><div class="stage">
  <div class="panel p-mc-2col">
    <div class="box mc-2col">
      <div class="bar c-blue h24"></div>
      <div class="bar c-teal h24"></div>
      <div class="bar c-amber h24"></div>
      <div class="bar c-rose h24"></div>
    </div>
  </div>
  <div class="panel p-mc-3col">
    <div class="box mc-3col">
      <div class="bar c-blue h32"></div>
      <div class="bar c-teal h32"></div>
      <div class="bar c-amber h32"></div>
    </div>
  </div>
  <div class="panel p-mc-width">
    <div class="box mc-width">
      <div class="bar c-indigo h32"></div>
      <div class="bar c-purple h32"></div>
      <div class="bar c-rose h32"></div>
    </div>
  </div>

  <div class="panel p-mc-span">
    <div class="box mc-span">
      <div class="bar c-blue h20"></div>
      <div class="bar c-teal h20"></div>
      <div class="bar c-indigo h20 span-all"></div>
      <div class="bar c-amber h20"></div>
      <div class="bar c-rose h20"></div>
    </div>
  </div>
  <div class="panel p-mc-break">
    <div class="box mc-break">
      <div class="bar c-blue h24"></div>
      <div class="bar c-rose h24 brk-col"></div>
    </div>
  </div>
  <div class="panel p-mc-fill">
    <div class="box mc-fill">
      <div class="bar c-blue h24"></div>
      <div class="bar c-teal h24"></div>
      <div class="bar c-amber h24"></div>
      <div class="bar c-rose h24"></div>
    </div>
  </div>

  <div class="panel p-fl-basic">
    <div class="box fl-wrap-box">
      <div class="fl-l c-blue"></div>
      <div class="fl-r c-rose"></div>
      <div class="fl-mid c-teal"></div>
      <div class="fl-clr c-amber"></div>
    </div>
  </div>
  <div class="panel p-fl-rtl">
    <div class="box fl-rtl-box">
      <div class="fl-is c-indigo"></div>
      <div class="fl-ie c-amber"></div>
      <div class="fl-clr-is c-teal"></div>
    </div>
  </div>
  <div class="panel p-fl-wrap">
    <div class="box fl-wrap-box">
      <div class="fl-tile c-blue"></div>
      <div class="fl-tile c-teal"></div>
      <div class="fl-tile c-amber"></div>
    </div>
  </div>

  <div class="panel p-hyphens">
    <div class="hyp-col">
      <div class="hyp-none">super&shy;cali</div>
      <div class="hyp-manual">super&shy;cali</div>
    </div>
  </div>
  <div class="panel p-typo-num">
    <div class="typo-tnum">0123456789</div>
    <div class="typo-tnum">1111111111</div>
    <div class="typo-cond">Condensed Text</div>
  </div>
  <div class="panel p-appearance">
    <div class="app-row">
      <button class="btn-none" style="background:transparent;border:0">Plain</button>
      <div class="app-badge c-teal"></div>
    </div>
  </div>
</div></body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m7e_typo_col_float_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK/lakeport.png"

TMPDIR=/tmp "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --window-size=640,480 --force-device-scale-factor=2 \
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
    ("p-mc-2col",    (20,  16, 210, 116), 2.0),
    ("p-mc-3col",    (225, 16, 415, 116), 3.0),
    ("p-mc-width",   (430, 16, 620, 116), 3.0),
    ("p-mc-span",    (20,  132, 210, 232), 2.0),
    ("p-mc-break",   (225, 132, 415, 232), 2.0),
    ("p-mc-fill",    (430, 132, 620, 232), 2.5),
    ("p-fl-basic",   (20,  248, 210, 348), 2.0),
    ("p-fl-rtl",     (225, 248, 415, 348), 2.0),
    ("p-fl-wrap",    (430, 248, 620, 348), 2.0),
    ("p-hyphens",    (20,  364, 210, 464), 8.0),
    ("p-typo-num",   (225, 364, 415, 464), 8.0),
    ("p-appearance", (430, 364, 620, 464), 6.0),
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
    print(f"panel {name:16s}: MAE={mae:6.2f} (limit {max_mae:4.1f}) diff>8={pct_diff:5.2f}% -> {'PASS' if ok else 'FAIL'}")
    if not ok:
        fails += 1

assert fails == 0, f"{fails} oracle checks failed"
print("M7E_CAIRO_ORACLE_12_OF_12_PASS")
PY
