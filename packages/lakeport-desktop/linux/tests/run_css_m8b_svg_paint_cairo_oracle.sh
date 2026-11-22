#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m8b-svg-paint-v1/cairo-oracle}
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
.svg-box { display: block; width: 170px; height: 80px; }

.p1  { left: 20px;  top: 16px; }
.p2  { left: 225px; top: 16px; }
.p3  { left: 430px; top: 16px; }
.p4  { left: 20px;  top: 132px; }
.p5  { left: 225px; top: 132px; }
.p6  { left: 430px; top: 132px; }
.p7  { left: 20px;  top: 248px; }
.p8  { left: 225px; top: 248px; }
.p9  { left: 430px; top: 248px; }
.p10 { left: 20px;  top: 364px; }
.p11 { left: 225px; top: 364px; }
.p12 { left: 430px; top: 364px; display: flex; flex-direction: row; align-items: center; gap: 8px; }

/* Panel 1: CSS fill + stroke + stroke-width + override */
.p1-svg  { fill: #3b82f6; stroke: #1e3a8a; stroke-width: 4; }
.p1-ring { fill: none; stroke: #dc2626; stroke-width: 6; }

/* Panel 2: currentColor inheritance + child color override */
.p2-svg   { color: #2563eb; fill: currentColor; stroke: currentColor; stroke-width: 4; }
.p2-green { color: #16a34a; }

/* Panel 3: CSS Cascade 4 §6.4.4 precedence */
.p3-svg     { fill: #dc2626; stroke: #0f172a; stroke-width: 2; }
.p3-css-win { fill: #16a34a; }

/* Panel 4: fill-opacity + stroke-opacity */
.p4-a { fill: #ef4444; stroke: #1d4ed8; stroke-width: 8; fill-opacity: 0.45; stroke-opacity: 0.7; }
.p4-b { fill: #10b981; stroke: #7c3aed; stroke-width: 8; fill-opacity: 0.55; stroke-opacity: 0.8; }

/* Panel 5: fill-rule: nonzero vs evenodd */
.p5-svg { fill: #6366f1; stroke: #1e1b4b; stroke-width: 2; }
.p5-nz  { fill-rule: nonzero; }
.p5-eo  { fill-rule: evenodd; }

/* Panel 6: stroke-linecap: butt | round | square */
.p6-svg    { fill: none; stroke: #0f766e; stroke-width: 14; }
.p6-butt   { stroke-linecap: butt; }
.p6-round  { stroke-linecap: round; }
.p6-square { stroke-linecap: square; }

/* Panel 7: stroke-linejoin: miter | round | bevel */
.p7-svg   { fill: none; stroke: #d97706; stroke-width: 10; }
.p7-miter { stroke-linejoin: miter; stroke-miterlimit: 10; }
.p7-round { stroke-linejoin: round; }
.p7-bevel { stroke-linejoin: bevel; }

/* Panel 8: stroke-miterlimit sharp spike vs bevel fallback */
.p8-svg { fill: none; stroke: #be123c; stroke-width: 10; stroke-linejoin: miter; }
.p8-hi  { stroke-miterlimit: 10; }
.p8-lo  { stroke-miterlimit: 1.5; }

/* Panel 9: url(#lg1) linearGradient + url(#rg1) radialGradient + fallback */
.p9-lg { fill: url(#lg1); stroke: #0f172a; stroke-width: 2; }
.p9-rg { fill: url(#rg1); stroke: #14532d; stroke-width: 2; }
.p9-fb { fill: url(#missing) #f59e0b; stroke: #92400e; stroke-width: 2; }

/* Panel 10: <g transform> + <clipPath> + inherited CSS painting */
.p10-svg     { fill: #8b5cf6; stroke: #3b0764; stroke-width: 3; }
.p10-clipped { fill: #ec4899; stroke: none; }

/* Panel 11: polygon + ellipse + quadratic path + stroke-width: 5% */
.p11-svg   { fill: #0ea5e9; stroke: #0c4a6e; stroke-width: 5%; stroke-linejoin: round; }
.p11-ell   { fill: #f97316; stroke: #7c2d12; stroke-width: 4; }
.p11-curve { fill: none; stroke: #16a34a; stroke-width: 6; stroke-linecap: round; }

/* Panel 12: zoom: 1.5 on viewBox <svg> + non-viewBox <svg width="46" height="46"> */
.p12-zoom { display: block; zoom: 1.5; fill: #06b6d4; stroke: #155e75; stroke-width: 4; }
.p12-novb { display: block; fill: #f43f5e; stroke: #881337; stroke-width: 4; }
CSS

cat >"$TASK/oracle.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body>
<div class="stage">
  <div class="panel p1">
    <svg class="svg-box p1-svg" viewBox="0 0 170 80">
      <rect x="10" y="10" width="64" height="60" rx="10"></rect>
      <circle class="p1-ring" cx="126" cy="40" r="26"></circle>
    </svg>
  </div>

  <div class="panel p2">
    <svg class="svg-box p2-svg" viewBox="0 0 170 80">
      <circle cx="44" cy="40" r="24"></circle>
      <g class="p2-green">
        <rect x="96" y="16" width="54" height="48" rx="6"></rect>
      </g>
    </svg>
  </div>

  <div class="panel p3">
    <svg class="svg-box p3-svg" viewBox="0 0 170 80">
      <rect x="8" y="16" width="44" height="48"></rect>
      <rect x="63" y="16" width="44" height="48" fill="#2563eb"></rect>
      <rect class="p3-css-win" x="118" y="16" width="44" height="48" fill="#2563eb"></rect>
    </svg>
  </div>

  <div class="panel p4">
    <svg class="svg-box" viewBox="0 0 170 80">
      <rect class="p4-a" x="16" y="14" width="76" height="52"></rect>
      <circle class="p4-b" cx="108" cy="40" r="28"></circle>
    </svg>
  </div>

  <div class="panel p5">
    <svg class="svg-box p5-svg" viewBox="0 0 170 80">
      <path class="p5-nz" d="M45 8 L64 68 L14 31 L76 31 L26 68 Z"></path>
      <path class="p5-eo" d="M125 8 L144 68 L94 31 L156 31 L106 68 Z"></path>
    </svg>
  </div>

  <div class="panel p6">
    <svg class="svg-box p6-svg" viewBox="0 0 170 80">
      <line class="p6-butt" x1="32" y1="18" x2="138" y2="18"></line>
      <line class="p6-round" x1="32" y1="40" x2="138" y2="40"></line>
      <line class="p6-square" x1="32" y1="62" x2="138" y2="62"></line>
    </svg>
  </div>

  <div class="panel p7">
    <svg class="svg-box p7-svg" viewBox="0 0 170 80">
      <polyline class="p7-miter" points="14,64 34,18 54,64"></polyline>
      <polyline class="p7-round" points="66,64 86,18 106,64"></polyline>
      <polyline class="p7-bevel" points="118,64 138,18 158,64"></polyline>
    </svg>
  </div>

  <div class="panel p8">
    <svg class="svg-box p8-svg" viewBox="0 0 170 80">
      <polyline class="p8-hi" points="24,68 42,22 60,68"></polyline>
      <polyline class="p8-lo" points="104,68 122,22 140,68"></polyline>
    </svg>
  </div>

  <div class="panel p9">
    <svg class="svg-box" viewBox="0 0 170 80">
      <defs>
        <linearGradient id="lg1" x1="0%" y1="0%" x2="100%" y2="100%">
          <stop offset="0%" stop-color="#ef4444"></stop>
          <stop offset="100%" stop-color="#3b82f6"></stop>
        </linearGradient>
        <radialGradient id="rg1" cx="50%" cy="50%" r="50%">
          <stop offset="0%" stop-color="#fde047"></stop>
          <stop offset="100%" stop-color="#15803d"></stop>
        </radialGradient>
      </defs>
      <rect class="p9-lg" x="8" y="14" width="46" height="52" rx="6"></rect>
      <circle class="p9-rg" cx="86" cy="40" r="24"></circle>
      <rect class="p9-fb" x="120" y="14" width="42" height="52" rx="6"></rect>
    </svg>
  </div>

  <div class="panel p10">
    <svg class="svg-box p10-svg" viewBox="0 0 170 80">
      <defs>
        <clipPath id="cp1">
          <circle cx="124" cy="40" r="26"></circle>
        </clipPath>
      </defs>
      <g transform="translate(46,40) rotate(18)">
        <rect x="-22" y="-18" width="44" height="36" rx="5"></rect>
      </g>
      <rect class="p10-clipped" x="92" y="8" width="64" height="64" clip-path="url(#cp1)"></rect>
    </svg>
  </div>

  <div class="panel p11">
    <svg class="svg-box p11-svg" viewBox="0 0 170 80">
      <polygon points="32,12 56,36 46,68 18,68 8,36"></polygon>
      <ellipse class="p11-ell" cx="88" cy="40" rx="22" ry="28"></ellipse>
      <path class="p11-curve" d="M122 64 Q142 10 162 64"></path>
    </svg>
  </div>

  <div class="panel p12">
    <svg class="p12-zoom" width="72" height="36" viewBox="0 0 72 36">
      <rect x="6" y="6" width="60" height="24" rx="6"></rect>
    </svg>
    <svg class="p12-novb" width="46" height="46">
      <circle cx="23" cy="23" r="16"></circle>
    </svg>
  </div>
</div>
</body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m8b_svg_paint_cairo_oracle_test.c" \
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
    ("p1-css-svg",   (20,  16,  210, 116), 2.5),
    ("p2-curcolor",  (225, 16,  415, 116), 2.5),
    ("p3-cascade",   (430, 16,  620, 116), 2.5),
    ("p4-opacities", (20,  132, 210, 232), 2.5),
    ("p5-fill-rule", (225, 132, 415, 232), 2.5),
    ("p6-linecap",   (430, 132, 620, 232), 2.5),
    ("p7-linejoin",  (20,  248, 210, 348), 2.5),
    ("p8-miterlim",  (225, 248, 415, 348), 2.5),
    ("p9-url-grads", (430, 248, 620, 348), 2.5),
    ("p10-g-clip",   (20,  364, 210, 464), 2.5),
    ("p11-shapes",   (225, 364, 415, 464), 2.5),
    ("p12-zoom-nv",  (430, 364, 620, 464), 2.5),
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
    print(f"panel {name:14s}: MAE={mae:6.2f} (limit {max_mae:4.1f}) diff>8={pct_diff:5.2f}% -> {'PASS' if ok else 'FAIL'}")
    if not ok:
        fails += 1

assert fails == 0, f"{fails} oracle checks failed"
print("M8B_CAIRO_ORACLE_12_OF_12_PASS")
PY
