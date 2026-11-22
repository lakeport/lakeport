#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m7d-scroll-v1/cairo-oracle}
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

.sc {
  width: 170px; height: 80px;
  background-color: #e2e8f0;
  border: 2px solid #334155;
}
.bar { width: 100%; }
.h24 { height: 24px; }
.h48 { height: 48px; }
.h160 { height: 160px; }

/* Row 1: Scrollbar color, width: thin, width: none */
.p-sb-color { left: 20px;  top: 16px; }
.p-sb-thin  { left: 225px; top: 16px; }
.p-sb-none  { left: 430px; top: 16px; }

.sc-color { overflow-y: scroll; scrollbar-color: #1d4ed8 #dbeafe; }
.sc-thin  { overflow-y: scroll; scrollbar-width: thin; scrollbar-color: #0f766e #ccfbf1; }
.sc-none  { overflow-y: scroll; scrollbar-width: none; }

/* Row 2: scrollbar-gutter: stable (LTR / RTL / both-edges) */
.p-gutter-ltr  { left: 20px;  top: 132px; }
.p-gutter-rtl  { left: 225px; top: 132px; }
.p-gutter-both { left: 430px; top: 132px; }

.sc-gut-ltr  { overflow-y: auto; scrollbar-gutter: stable; }
.sc-gut-rtl  { overflow-y: auto; scrollbar-gutter: stable; direction: rtl; }
.sc-gut-both { overflow-y: auto; scrollbar-gutter: stable both-edges; }

/* Row 3: both axes, RTL colored scrollbar, overflow: hidden + stable */
.p-sb-both    { left: 20px;  top: 248px; }
.p-sb-rtl     { left: 225px; top: 248px; }
.p-gutter-hid { left: 430px; top: 248px; }

.sc-both    { overflow: scroll; scrollbar-color: #be123c #ffe4e6; }
.big-grid   { width: 320px; height: 220px; background-color: #f1f5f9; padding: 8px; }
.chip       { width: 60px; height: 32px; }
.sc-rtl     { overflow-y: scroll; direction: rtl; scrollbar-color: #7c3aed #ede9fe; }
.sc-gut-hid { overflow: hidden; scrollbar-gutter: stable; }

/* Row 4: Scroll Snap Level 1 (x mandatory, y mandatory, both mandatory center) */
.p-snap-x      { left: 20px;  top: 364px; }
.p-snap-y      { left: 225px; top: 364px; }
.p-snap-center { left: 430px; top: 364px; }

.snap-x-box {
  overflow-x: auto; overflow-y: hidden;
  scrollbar-width: none;
  scroll-snap-type: x mandatory;
  scroll-padding-left: 16px;
}
.snap-x-track  { display: flex; flex-direction: row; width: 420px; height: 76px; background-color: #f1f5f9; }
.snap-x-spacer { width: 54px; height: 76px; flex-shrink: 0; background-color: #cbd5e1; }
.snap-x-card   { width: 120px; height: 76px; flex-shrink: 0; scroll-snap-align: start; scroll-margin-left: 6px; }

.snap-y-box {
  overflow-y: auto; overflow-x: hidden;
  scrollbar-width: none;
  scroll-snap-type: y mandatory;
  scroll-padding-top: 12px;
}
.snap-y-spacer { width: 100%; height: 40px; background-color: #cbd5e1; }
.snap-y-card   { width: 100%; height: 72px; scroll-snap-align: start; scroll-margin-top: 4px; }

.snap-both-box {
  overflow: auto;
  scrollbar-width: none;
  scroll-snap-type: both mandatory;
  scroll-padding: 8px 12px;
}
.snap-both-canvas { position: relative; width: 420px; height: 280px; background-color: #f1f5f9; }
.snap-both-target {
  position: absolute;
  left: 140px; top: 90px; width: 64px; height: 36px;
  background-color: #2563eb;
  border: 3px solid #0f172a;
  scroll-snap-align: center;
}
CSS

cat >"$TASK/oracle.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body><div class="stage">
  <div class="panel p-sb-color">
    <div class="sc sc-color">
      <div class="bar c-blue h24"></div>
      <div class="bar c-teal h24"></div>
      <div class="bar c-amber h24"></div>
      <div class="bar c-rose h160"></div>
    </div>
  </div>
  <div class="panel p-sb-thin">
    <div class="sc sc-thin">
      <div class="bar c-teal h24"></div>
      <div class="bar c-blue h24"></div>
      <div class="bar c-amber h160"></div>
    </div>
  </div>
  <div class="panel p-sb-none">
    <div class="sc sc-none">
      <div class="bar c-indigo h24"></div>
      <div class="bar c-teal h24"></div>
      <div class="bar c-amber h160"></div>
    </div>
  </div>

  <div class="panel p-gutter-ltr">
    <div class="sc sc-gut-ltr"><div class="bar c-blue h48"></div></div>
  </div>
  <div class="panel p-gutter-rtl">
    <div class="sc sc-gut-rtl"><div class="bar c-teal h48"></div></div>
  </div>
  <div class="panel p-gutter-both">
    <div class="sc sc-gut-both"><div class="bar c-amber h48"></div></div>
  </div>

  <div class="panel p-sb-both">
    <div class="sc sc-both"><div class="big-grid"><div class="chip c-blue"></div></div></div>
  </div>
  <div class="panel p-sb-rtl">
    <div class="sc sc-rtl">
      <div class="bar c-purple h24"></div>
      <div class="bar c-teal h24"></div>
      <div class="bar c-rose h160"></div>
    </div>
  </div>
  <div class="panel p-gutter-hid">
    <div class="sc sc-gut-hid"><div class="bar c-rose h48"></div></div>
  </div>

  <div class="panel p-snap-x">
    <div class="sc snap-x-box">
      <div class="snap-x-track">
        <div class="snap-x-spacer"></div>
        <div class="snap-x-card c-blue"></div>
        <div class="snap-x-card c-amber"></div>
      </div>
    </div>
  </div>
  <div class="panel p-snap-y">
    <div class="sc snap-y-box">
      <div class="snap-y-spacer"></div>
      <div class="snap-y-card c-teal"></div>
      <div class="snap-y-card c-rose"></div>
    </div>
  </div>
  <div class="panel p-snap-center">
    <div class="sc snap-both-box">
      <div class="snap-both-canvas">
        <div class="snap-both-target"></div>
      </div>
    </div>
  </div>
</div></body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m7d_scroll_cairo_oracle_test.c" \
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
    ("p-sb-color",    (20,  16, 210, 116), 4.0),
    ("p-sb-thin",     (225, 16, 415, 116), 4.0),
    ("p-sb-none",     (430, 16, 620, 116), 2.0),
    ("p-gutter-ltr",  (20,  132, 210, 232), 2.0),
    ("p-gutter-rtl",  (225, 132, 415, 232), 2.0),
    ("p-gutter-both", (430, 132, 620, 232), 2.0),
    ("p-sb-both",     (20,  248, 210, 348), 5.0),
    ("p-sb-rtl",      (225, 248, 415, 348), 4.0),
    ("p-gutter-hid",  (430, 248, 620, 348), 2.0),
    ("p-snap-x",      (20,  364, 210, 464), 2.0),
    ("p-snap-y",      (225, 364, 415, 464), 2.0),
    ("p-snap-center", (430, 364, 620, 464), 2.0),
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
print("M7D_CAIRO_ORACLE_12_OF_12_PASS")
PY
