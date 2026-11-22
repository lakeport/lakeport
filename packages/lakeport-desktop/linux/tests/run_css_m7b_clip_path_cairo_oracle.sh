#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m7b-clip-path-v1/cairo-oracle}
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
}
.stage { position: relative; width: 640px; height: 480px; background: #ffffff; }
.panel { position: absolute; width: 190px; height: 100px; }

/* Row 1: inset round px, inset round %, rect() */
.p-inset-px {
  left: 20px; top: 16px;
  background-image: linear-gradient(135deg, #2563eb, #9333ea);
  clip-path: inset(12px 18px 12px 18px round 18px);
}
.p-inset-pct {
  left: 225px; top: 16px;
  background-image: linear-gradient(90deg, #0ea5e9, #10b981);
  clip-path: inset(10px round 20%);
}
.p-rect {
  left: 430px; top: 16px;
  background-image: linear-gradient(45deg, #f97316, #ef4444);
  clip-path: rect(12px 172px 88px 18px round 14px);
}

/* Row 2: xywh(), circle(), ellipse() */
.p-xywh {
  left: 20px; top: 132px;
  background-image: linear-gradient(135deg, #ec4899, #8b5cf6);
  clip-path: xywh(16px 12px 158px 76px round 22px 6px);
}
.p-circle {
  left: 225px; top: 132px;
  background-image: linear-gradient(180deg, #14b8a6, #1d4ed8);
  clip-path: circle(42px at 50% 50%);
}
.p-ellipse {
  left: 430px; top: 132px;
  background-image: linear-gradient(90deg, #eab308, #dc2626);
  clip-path: ellipse(42% 38% at 50% 50%);
}

/* Row 3: polygon diamond + clipped child, polygon evenodd star, path evenodd donut */
.p-poly-child {
  left: 20px; top: 248px;
  background-color: #1e293b;
  clip-path: polygon(50% 4%, 96% 50%, 50% 96%, 4% 50%);
}
.child-stripe {
  position: absolute; left: 0px; top: 34px; width: 190px; height: 32px;
  background-color: #facc15;
}
.p-star-eo {
  left: 225px; top: 248px;
  background-image: linear-gradient(135deg, #f43f5e, #fb923c);
  clip-path: polygon(evenodd, 50% 4%, 20% 96%, 94% 38%, 6% 38%, 80% 96%);
}
.p-path-donut {
  left: 430px; top: 248px;
  background-image: linear-gradient(90deg, #6366f1, #06b6d4);
  clip-path: path(evenodd, "M 18 10 H 172 V 90 H 18 Z M 56 30 H 134 V 70 H 56 Z");
}

/* Row 4: geometry-box content-box, clip-path + filter drop-shadow, transform-box content-box vs border-box */
.p-box-content {
  left: 20px; top: 364px;
  border: 12px solid #0f172a;
  padding: 10px;
  border-radius: 24px;
  background-image: linear-gradient(135deg, #22c55e, #0284c7);
  clip-path: content-box;
}
.p-drop-shadow-wrap {
  left: 225px; top: 364px;
  filter: drop-shadow(5px 6px 3px rgba(15, 23, 42, 0.55));
}
.p-clip-shadow {
  position: absolute; left: 20px; top: 10px; width: 140px; height: 74px;
  background-image: linear-gradient(135deg, #a855f7, #ec4899);
  clip-path: polygon(50% 0%, 100% 100%, 0% 100%);
}
.p-transform-box {
  left: 430px; top: 364px;
  background-color: #f8fafc;
}
.tb-card {
  position: absolute; top: 20px; width: 70px; height: 56px;
  border: 4px solid #0f172a;
  padding: 6px 4px 6px 26px;
  transform-origin: 50% 50%;
  transform: rotate(22deg);
}
.tb-border  { left: 16px; background-color: #3b82f6; transform-box: border-box; }
.tb-content { left: 102px; background-color: #ef4444; transform-box: content-box; }
CSS

cat >"$TASK/oracle.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body><div class="stage">
  <div class="panel p-inset-px"></div>
  <div class="panel p-inset-pct"></div>
  <div class="panel p-rect"></div>
  <div class="panel p-xywh"></div>
  <div class="panel p-circle"></div>
  <div class="panel p-ellipse"></div>
  <div class="panel p-poly-child"><div class="child-stripe"></div></div>
  <div class="panel p-star-eo"></div>
  <div class="panel p-path-donut"></div>
  <div class="panel p-box-content"></div>
  <div class="panel p-drop-shadow-wrap"><div class="p-clip-shadow"></div></div>
  <div class="panel p-transform-box">
    <div class="tb-card tb-border"></div>
    <div class="tb-card tb-content"></div>
  </div>
</div></body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m7b_clip_path_cairo_oracle_test.c" \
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
    ("p-inset-px",      (20,  16, 210, 116), 3.0),
    ("p-inset-pct",     (225, 16, 415, 116), 3.0),
    ("p-rect",          (430, 16, 620, 116), 3.0),
    ("p-xywh",          (20,  132, 210, 232), 3.0),
    ("p-circle",        (225, 132, 415, 232), 3.0),
    ("p-ellipse",       (430, 132, 620, 232), 3.0),
    ("p-poly-child",    (20,  248, 210, 348), 3.0),
    ("p-star-eo",       (225, 248, 415, 348), 3.5),
    ("p-path-donut",    (430, 248, 620, 348), 3.0),
    ("p-box-content",   (20,  364, 210, 464), 3.0),
    ("p-drop-shadow",   (225, 364, 415, 464), 4.0),
    ("p-transform-box", (430, 364, 620, 464), 3.5),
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

# Exact hole checks: star center & donut center MUST be pure white (clipped out!)
star_ctr  = lp_px[(225 + 95) * 2, (248 + 50) * 2]
donut_ctr = lp_px[(430 + 95) * 2, (248 + 50) * 2]
print(f"hollow checks: star_ctr={star_ctr} donut_ctr={donut_ctr}")
if star_ctr != (255, 255, 255) or donut_ctr != (255, 255, 255):
    print("FAIL: evenodd hollow centers were not clipped out!")
    fails += 1

assert fails == 0, f"{fails} oracle checks failed"
print("M7B_CAIRO_ORACLE_12_OF_12_PASS")
PY
