#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m6d-ui-polish-v1/cairo-oracle}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="$ROOT/packages/lakeport-cli/bin/lakeport"
CHROME="/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome"

# Generate synthetic 80x40 4-quadrant high-contrast PNG + data URI
python3 - "$TASK/quad.png" "$TASK/quad.uri" <<'PY'
import sys, base64
from PIL import Image
im = Image.new("RGB", (80, 40))
px = im.load()
for y in range(40):
    for x in range(80):
        if abs(x - 40) < 2 or abs(y - 20) < 2:
            px[x, y] = (255, 255, 255)
        elif x < 40 and y < 20:
            px[x, y] = (239, 68, 68)   # red TL
        elif x >= 40 and y < 20:
            px[x, y] = (34, 197, 94)   # green TR
        elif x < 40 and y >= 20:
            px[x, y] = (59, 130, 246)  # blue BL
        else:
            px[x, y] = (245, 158, 11)  # amber BR
im.save(sys.argv[1])
with open(sys.argv[1], "rb") as f:
    b64 = base64.b64encode(f.read()).decode("ascii")
with open(sys.argv[2], "w") as f:
    f.write("data:image/png;base64," + b64)
PY

IMG_URI=$(cat "$TASK/quad.uri")

cat >"$TASK/oracle.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
html, body {
  width: 640px; height: 480px; background: #ffffff; overflow: hidden;
  font-family: "DejaVu Sans", sans-serif;
  font-size: 16px;
}
.stage { position: relative; width: 640px; height: 480px; background: #ffffff; }
.panel { position: absolute; width: 190px; height: 100px; background: #f1f5f9; }

.c-red    { background-color: #ef4444; }
.c-green  { background-color: #22c55e; }
.c-blue   { background-color: #3b82f6; }
.c-amber  { background-color: #f59e0b; }
.c-purple { background-color: #9333ea; }

/* Row 1: place-self & place-items & place-content */
.p-ps-grid1 {
  left: 20px; top: 16px;
  display: grid;
  grid-template-columns: 90px 90px;
  grid-template-rows: 45px 45px;
  gap: 10px;
  place-items: safe center;
}
.p-ps-grid2 {
  left: 225px; top: 16px;
  display: grid;
  grid-template-columns: 90px 90px;
  grid-template-rows: 45px 45px;
  gap: 10px;
}
.p-ps-content {
  left: 430px; top: 16px;
  display: grid;
  grid-template-columns: 50px 50px;
  grid-template-rows: 30px 30px;
  column-gap: 16px;
  place-content: space-between safe center;
}
.chip   { width: 34px; height: 18px; }
.chip-s { }
.chip-h { height: 20px; }
.cell   { width: 50px; height: 30px; }
.ps-start          { place-self: start; }
.ps-center         { place-self: center; }
.ps-end            { place-self: end; }
.ps-stretch        { place-self: stretch; }
.ps-start-end      { place-self: start end; }
.ps-end-start      { place-self: end start; }
.ps-safe-ce        { place-self: safe center unsafe end; }
.ps-center-stretch { place-self: center stretch; }

/* Row 2: object-fit + object-position */
.p-obj-contain { left: 20px;  top: 132px; }
.p-obj-cover   { left: 225px; top: 132px; }
.p-obj-none-sd { left: 430px; top: 132px; }
.im { position: absolute; top: 10px; width: 80px; height: 80px; background: #cbd5e1; display: block; }
.im-left  { left: 10px; }
.im-right { left: 100px; }
.of-contain-top    { object-fit: contain;    object-position: top; }
.of-contain-bottom { object-fit: contain;    object-position: bottom; }
.of-cover-left     { object-fit: cover;      object-position: left; }
.of-cover-right    { object-fit: cover;      object-position: right; }
.of-none-pos       { object-fit: none;       object-position: right 8px bottom 6px; }
.of-scaledown-pos  { object-fit: scale-down; object-position: 25% 75%; }

/* Row 3: vertical-align */
.p-va-edges   { left: 20px;  top: 248px; padding: 8px 10px; font-size: 16px; line-height: 20px; }
.p-va-script  { left: 225px; top: 248px; padding: 8px 10px; font-size: 16px; line-height: 20px; }
.p-va-lengths { left: 430px; top: 248px; padding: 8px 10px; font-size: 16px; line-height: 20px; }
.va-anchor { display: inline-block; width: 16px; height: 64px; background: #334155; vertical-align: baseline; margin-right: 6px; }
.va-box    { display: inline-block; width: 26px; height: 20px; margin-right: 6px; }
.va-sm     { display: inline-block; width: 26px; height: 10px; margin-right: 6px; }
.va-top         { vertical-align: top; }
.va-middle      { vertical-align: middle; }
.va-bottom      { vertical-align: bottom; }
.va-baseline    { vertical-align: baseline; }
.va-super       { vertical-align: super; }
.va-sub         { vertical-align: sub; }
.va-text-top    { vertical-align: text-top; }
.va-text-bottom { vertical-align: text-bottom; }
.va-up16        { vertical-align: 16px; }
.va-dn12        { vertical-align: -12px; }
.va-p50         { vertical-align: 50%; }
.va-m25         { vertical-align: -25%; }

/* Row 4: color-scheme + light-dark() */
.p-cs-pair    { left: 20px;  top: 364px; padding: 10px; }
.cs-card      { position: absolute; top: 12px; width: 78px; height: 76px; border-radius: 8px;
                background-color: light-dark(#e0f2fe, #1e1b4b);
                border: 4px solid light-dark(#0284c7, #818cf8); }
.cs-light     { left: 12px;  color-scheme: light; }
.cs-dark      { left: 100px; color-scheme: dark; }

.p-cs-inherit { left: 225px; top: 364px; color-scheme: dark; background-color: light-dark(#f8fafc, #0f172a); }
.cs-inh-child { position: absolute; left: 12px; top: 14px; width: 78px; height: 72px; border-radius: 8px;
                background-color: light-dark(#fef3c7, #312e81);
                border: 3px solid light-dark(#d97706, #a5b4fc); }
.cs-inh-override { position: absolute; left: 100px; top: 14px; width: 78px; height: 72px; border-radius: 8px;
                   color-scheme: light;
                   background-color: light-dark(#fef3c7, #312e81);
                   border: 3px solid light-dark(#d97706, #a5b4fc); }

.p-cs-both    { left: 430px; top: 364px; color-scheme: light dark;
                background-color: light-dark(#dcfce7, #14532d);
                border: 4px solid light-dark(#16a34a, #4ade80); }
.cs-only-dark-badge { position: absolute; left: 24px; top: 20px; width: 134px; height: 52px; border-radius: 8px;
                      color-scheme: only dark;
                      background-color: light-dark(#fee2e2, #7f1d1d);
                      border: 3px solid light-dark(#ef4444, #fca5a5); }
CSS

cat >"$TASK/oracle.html" <<HTML
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body><div class="stage">
  <div class="panel p-ps-grid1"><div class="chip c-red ps-start"></div><div class="chip c-green ps-center"></div><div class="chip c-blue ps-end"></div><div class="chip-s c-amber ps-stretch"></div></div>
  <div class="panel p-ps-grid2"><div class="chip c-red ps-start-end"></div><div class="chip c-green ps-end-start"></div><div class="chip c-blue ps-safe-ce"></div><div class="chip-h c-purple ps-center-stretch"></div></div>
  <div class="panel p-ps-content"><div class="cell c-red"></div><div class="cell c-green"></div><div class="cell c-blue"></div><div class="cell c-amber"></div></div>

  <div class="panel p-obj-contain"><img class="im im-left of-contain-top" src="$IMG_URI"><img class="im im-right of-contain-bottom" src="$IMG_URI"></div>
  <div class="panel p-obj-cover"><img class="im im-left of-cover-left" src="$IMG_URI"><img class="im im-right of-cover-right" src="$IMG_URI"></div>
  <div class="panel p-obj-none-sd"><img class="im im-left of-none-pos" src="$IMG_URI"><img class="im im-right of-scaledown-pos" src="$IMG_URI"></div>

  <div class="panel p-va-edges"><div class="va-anchor"></div><div class="va-box c-red va-top"></div><div class="va-box c-green va-middle"></div><div class="va-box c-blue va-bottom"></div><div class="va-box c-amber va-baseline"></div></div>
  <div class="panel p-va-script"><div class="va-anchor"></div><div class="va-sm c-red va-super"></div><div class="va-sm c-green va-sub"></div><div class="va-sm c-blue va-text-top"></div><div class="va-sm c-amber va-text-bottom"></div></div>
  <div class="panel p-va-lengths"><div class="va-anchor"></div><div class="va-box c-red va-up16"></div><div class="va-box c-green va-dn12"></div><div class="va-box c-blue va-p50"></div><div class="va-box c-amber va-m25"></div></div>

  <div class="panel p-cs-pair"><div class="cs-card cs-light"></div><div class="cs-card cs-dark"></div></div>
  <div class="panel p-cs-inherit"><div class="cs-inh-child"></div><div class="cs-inh-override"></div></div>
  <div class="panel p-cs-both"><div class="cs-only-dark-badge"></div></div>
</div></body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m6d_ui_polish_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK/quad.uri" "$TASK/lakeport.png"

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
    ("p-ps-grid1",    (20,  16, 210, 116), 2.0),
    ("p-ps-grid2",    (225, 16, 415, 116), 2.0),
    ("p-ps-content",  (430, 16, 620, 116), 2.0),
    ("p-obj-contain", (20,  132, 210, 232), 2.5),
    ("p-obj-cover",   (225, 132, 415, 232), 2.5),
    ("p-obj-none-sd", (430, 132, 620, 232), 2.5),
    ("p-va-edges",    (20,  248, 210, 348), 4.0),
    ("p-va-script",   (225, 248, 415, 348), 5.0),
    ("p-va-lengths",  (430, 248, 620, 348), 3.0),
    ("p-cs-pair",     (20,  364, 210, 464), 2.0),
    ("p-cs-inherit",  (225, 364, 415, 464), 2.0),
    ("p-cs-both",     (430, 364, 620, 464), 2.0),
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
print("M6D_CAIRO_ORACLE_12_OF_12_PASS")
PY
