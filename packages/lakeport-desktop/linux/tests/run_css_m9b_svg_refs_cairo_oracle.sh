#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M9B_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m9b-svg-refs-v1/oracle}"
CLI="${M9B_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
mkdir -p "$TASK/build" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

# Generate live Tailwind CSS v4.3.5 utilities for P12 (without Preflight)
cat > "$TASK/tw_p12.html" <<'HTML'
<div class="[clip-path:url(#tw-cp)]"></div>
<div class="[mask-image:url(#tw-mask)] mask-type-alpha"></div>
<div class="[filter:url(#tw-flt)]"></div>
HTML
cat > "$TASK/tw_in.css" <<CSS
@import "$TW_NODE/tailwindcss/theme.css";
@import "$TW_NODE/tailwindcss/utilities.css";
@source "./tw_p12.html";
CSS
"$TW" -i "$TASK/tw_in.css" -o "$TASK/tw_p12.css" --minify

cat > "$TASK/base.css" <<'CSS'
* { box-sizing: border-box; }
html, body {
  margin: 0; padding: 0;
  width: 640px; height: 480px;
  background-color: #f1f5f9;
  overflow: hidden;
}
.stage {
  position: relative;
  width: 640px; height: 480px;
  background-color: #f1f5f9;
}
.svg-defs { position: absolute; left: 0; top: 0; width: 0; height: 0; overflow: hidden; pointer-events: none; }
.panel {
  position: absolute;
  width: 192px; height: 106px;
  background-color: #ffffff;
  border: 1px solid #cbd5e1;
  border-radius: 6px;
  padding: 8px;
  overflow: hidden;
}
.p1  { left: 16px;  top: 12px;  }
.p2  { left: 224px; top: 12px;  }
.p3  { left: 432px; top: 12px;  }
.p4  { left: 16px;  top: 130px; }
.p5  { left: 224px; top: 130px; }
.p6  { left: 432px; top: 130px; }
.p7  { left: 16px;  top: 248px; }
.p8  { left: 224px; top: 248px; }
.p9  { left: 432px; top: 248px; }
.p10 { left: 16px;  top: 366px; }
.p11 { left: 224px; top: 366px; }
.p12 { left: 432px; top: 366px; }

.swatch { position: absolute; left: 8px; top: 8px; width: 174px; height: 88px; }
.half-l { position: absolute; left: 8px; top: 8px; width: 82px; height: 88px; }
.half-r { position: absolute; left: 100px; top: 8px; width: 82px; height: 88px; }

.grad-warm { background-image: linear-gradient(135deg, #f97316, #e11d48); }
.grad-cool { background-image: linear-gradient(135deg, #06b6d4, #3b82f6); }
.grad-emerald { background-image: linear-gradient(135deg, #10b981, #047857); }
.grad-indigo { background-image: linear-gradient(135deg, #6366f1, #ec4899); }
.grad-sunset { background-image: linear-gradient(135deg, #f59e0b, #7c3aed); }
.grad-rgb { background-image: linear-gradient(90deg, #ef4444, #22c55e, #3b82f6); }

.cp-star { clip-path: url(#cp-star); }
.cp-donut { clip-path: url(#cp-bbox-donut); }
.cp-missing { clip-path: url(#does-not-exist); }
.cp-empty { clip-path: url(#cp-empty); }

.msk-lum { mask-image: url(#msk-lum); }
.msk-alpha { mask-image: url(#msk-alpha); }
.msk-override { mask-image: url(#msk-lum2); mask-mode: alpha; }
.msk-grad { mask-image: url(#msk-grad); }

.flt-srgb { filter: url(#f-cmat-srgb); }
.flt-lin { filter: url(#f-cmat-lin); }

.badge-l {
  position: absolute; left: 20px; top: 20px; width: 52px; height: 60px;
  background-color: #e11d48; border-radius: 6px;
}
.badge-r {
  position: absolute; left: 104px; top: 18px; width: 56px; height: 56px;
  background-color: #f59e0b; border-radius: 10px;
}
.flt-blur-x { filter: url(#f-blur-x); }
.flt-drop { filter: url(#f-drop); }

.graph-card {
  position: absolute; left: 28px; top: 18px; width: 112px; height: 56px;
  background-color: #ef4444; border-radius: 8px;
}
.flt-graph { filter: url(#f-graph); }

.flt-ctran { filter: url(#f-ctran); }
.morph-wrap { position: absolute; left: 100px; top: 8px; width: 82px; height: 88px; }
.morph-dot {
  position: absolute; left: 23px; top: 26px; width: 36px; height: 36px;
  background-color: #7c3aed; border-radius: 6px;
}
.flt-morph { filter: url(#f-morph); }

.bd-bg {
  position: absolute; left: 8px; top: 8px; width: 82px; height: 88px;
  overflow: hidden;
}
.bd-stripe-1 { position: absolute; left: 0; top: 0; width: 28px; height: 88px; background-color: #ef4444; }
.bd-stripe-2 { position: absolute; left: 28px; top: 0; width: 26px; height: 88px; background-color: #22c55e; }
.bd-stripe-3 { position: absolute; left: 54px; top: 0; width: 28px; height: 88px; background-color: #2563eb; }
.bd-glass {
  position: absolute; left: 10px; top: 18px; width: 62px; height: 52px;
  background-color: rgba(255, 255, 255, 0.25);
  border: 1px solid rgba(255, 255, 255, 0.7);
  backdrop-filter: url(#f-bd);
}
.flt-miss-inv { filter: url(#no-such-filter) invert(1); }

.p12 { display: flex; flex-direction: row; gap: 6px; align-items: center; }
.tw-tile { width: 54px; height: 84px; flex-shrink: 0; }
CSS

cat "$TASK/base.css" "$TASK/tw_p12.css" > "$TASK/oracle.css"
"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

cat > "$TASK/oracle.html" <<'HTML'
<!doctype html>
<html>
<head>
<meta charset="utf-8" />
<link rel="stylesheet" href="oracle.css" />
</head>
<body>
<div class="stage">
  <svg class="svg-defs">
    <defs>
      <clipPath id="cp-star">
        <polygon points="48,6 59,32 87,32 64,49 73,77 48,60 23,77 32,49 9,32 37,32"></polygon>
        <circle cx="134" cy="44" r="32"></circle>
      </clipPath>
      <clipPath id="cp-bbox-donut" clipPathUnits="objectBoundingBox">
        <path clip-rule="evenodd" d="M 0.06 0.08 H 0.94 V 0.92 H 0.06 Z M 0.32 0.28 H 0.68 V 0.72 H 0.32 Z"></path>
      </clipPath>
      <clipPath id="cp-empty"></clipPath>

      <mask id="msk-lum">
        <rect x="0" y="0" width="58" height="88" fill="#ffffff"></rect>
        <rect x="58" y="0" width="58" height="88" fill="#808080"></rect>
        <rect x="116" y="0" width="58" height="88" fill="#000000"></rect>
        <circle cx="130" cy="44" r="24" fill="#ffffff"></circle>
      </mask>
      <mask id="msk-alpha" mask-type="alpha">
        <rect x="0" y="0" width="42" height="88" fill="#000000"></rect>
        <rect x="42" y="0" width="40" height="88" fill="#000000" fill-opacity="0.45"></rect>
      </mask>
      <mask id="msk-lum2">
        <circle cx="41" cy="44" r="32" fill="#000000"></circle>
      </mask>
      <linearGradient id="grad-mask" x1="0" y1="0" x2="1" y2="0">
        <stop offset="0%" stop-color="#ffffff"></stop>
        <stop offset="100%" stop-color="#000000"></stop>
      </linearGradient>
      <mask id="msk-grad">
        <rect x="0" y="0" width="174" height="88" fill="url(#grad-mask)"></rect>
        <circle cx="132" cy="44" r="24" fill="none" stroke="#ffffff" stroke-width="10"></circle>
      </mask>

      <filter id="f-cmat-srgb" color-interpolation-filters="sRGB">
        <feColorMatrix type="matrix" values="0 0 0.5 0 0  0 0.5 0 0 0  0.5 0 0 0 0  0 0 0 1 0"></feColorMatrix>
      </filter>
      <filter id="f-cmat-lin">
        <feColorMatrix type="matrix" values="0 0 0.5 0 0  0 0.5 0 0 0  0.5 0 0 0 0  0 0 0 1 0"></feColorMatrix>
      </filter>
      <filter id="f-blur-x" x="-40%" y="-20%" width="180%" height="140%" color-interpolation-filters="sRGB">
        <feGaussianBlur stdDeviation="5 0"></feGaussianBlur>
      </filter>
      <filter id="f-drop" x="-30%" y="-30%" width="160%" height="160%" color-interpolation-filters="sRGB">
        <feDropShadow dx="6" dy="5" stdDeviation="3" flood-color="#1d4ed8" flood-opacity="0.85"></feDropShadow>
      </filter>
      <filter id="f-graph" x="-30%" y="-30%" width="160%" height="160%" color-interpolation-filters="sRGB">
        <feFlood flood-color="#10b981" flood-opacity="1" result="fl"></feFlood>
        <feOffset in="SourceAlpha" dx="12" dy="8" result="off"></feOffset>
        <feComposite in="fl" in2="off" operator="in" result="sh"></feComposite>
        <feBlend in="SourceGraphic" in2="sh" mode="screen" result="bl"></feBlend>
        <feMerge>
          <feMergeNode in="sh"></feMergeNode>
          <feMergeNode in="bl"></feMergeNode>
        </feMerge>
      </filter>
      <filter id="f-ctran" color-interpolation-filters="sRGB">
        <feComponentTransfer>
          <feFuncR type="discrete" tableValues="0 0.5 1"></feFuncR>
          <feFuncG type="discrete" tableValues="0 0.5 1"></feFuncG>
          <feFuncB type="discrete" tableValues="0 0.5 1"></feFuncB>
        </feComponentTransfer>
      </filter>
      <filter id="f-morph" color-interpolation-filters="sRGB">
        <feMorphology operator="dilate" radius="4"></feMorphology>
      </filter>
      <filter id="f-bd" color-interpolation-filters="sRGB">
        <feGaussianBlur stdDeviation="3"></feGaussianBlur>
        <feColorMatrix type="saturate" values="0.2"></feColorMatrix>
      </filter>
      <clipPath id="tw-cp" clipPathUnits="objectBoundingBox">
        <polygon points="0.5,0.05 0.95,0.5 0.5,0.95 0.05,0.5"></polygon>
      </clipPath>
      <mask id="tw-mask" mask-type="alpha">
        <circle cx="26" cy="42" r="22" fill="#000000"></circle>
      </mask>
      <filter id="tw-flt" color-interpolation-filters="sRGB">
        <feColorMatrix type="hueRotate" values="120"></feColorMatrix>
      </filter>
    </defs>
  </svg>

  <div class="panel p1"><div class="swatch grad-warm cp-star"></div></div>
  <div class="panel p2"><div class="swatch grad-cool cp-donut"></div></div>
  <div class="panel p3">
    <div class="half-l grad-emerald cp-missing"></div>
    <div class="half-r grad-warm cp-empty"></div>
  </div>
  <div class="panel p4"><div class="swatch grad-indigo msk-lum"></div></div>
  <div class="panel p5">
    <div class="half-l grad-warm msk-alpha"></div>
    <div class="half-r grad-cool msk-override"></div>
  </div>
  <div class="panel p6"><div class="swatch grad-sunset msk-grad"></div></div>
  <div class="panel p7">
    <div class="half-l grad-rgb flt-srgb"></div>
    <div class="half-r grad-rgb flt-lin"></div>
  </div>
  <div class="panel p8">
    <div class="badge-l flt-blur-x"></div>
    <div class="badge-r flt-drop"></div>
  </div>
  <div class="panel p9"><div class="graph-card flt-graph"></div></div>
  <div class="panel p10">
    <div class="half-l grad-rgb flt-ctran"></div>
    <div class="morph-wrap"><div class="morph-dot flt-morph"></div></div>
  </div>
  <div class="panel p11">
    <div class="bd-bg">
      <div class="bd-stripe-1"></div>
      <div class="bd-stripe-2"></div>
      <div class="bd-stripe-3"></div>
      <div class="bd-glass"></div>
    </div>
    <div class="half-r grad-warm flt-miss-inv"></div>
  </div>
  <div class="panel p12">
    <div class="tw-tile grad-warm [clip-path:url(#tw-cp)]"></div>
    <div class="tw-tile grad-cool [mask-image:url(#tw-mask)] mask-type-alpha"></div>
    <div class="tw-tile grad-sunset [filter:url(#tw-flt)]"></div>
  </div>
</div>
</body>
</html>
HTML

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m9b_svg_refs_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK/lakeport.png"

TMPDIR=/tmp "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --window-size=640,480 --force-device-scale-factor=2 \
  --screenshot="$TASK/chrome.png" "file://$TASK/oracle.html" 2>"$TASK/chrome.err"

python3 - "$TASK/lakeport.png" "$TASK/chrome.png" "$TASK/diff.png" <<'PY'
import sys
from PIL import Image

lp = Image.open(sys.argv[1]).convert("RGB")
ch = Image.open(sys.argv[2]).convert("RGB")
assert lp.size == ch.size == (1280, 960), f"size mismatch: {lp.size} vs {ch.size}"
lp_px = lp.load()
ch_px = ch.load()

diff = Image.new("RGB", lp.size)
d_px = diff.load()
for y in range(960):
    for x in range(1280):
        ar, ag, ab = lp_px[x, y]
        br, bg, bb = ch_px[x, y]
        d_px[x, y] = (min(255, abs(ar - br) * 4), min(255, abs(ag - bg) * 4), min(255, abs(ab - bb) * 4))
diff.save(sys.argv[3])

panels = [
    ("p1-cp-star",     (16,  12,  208, 118), 3.0),
    ("p2-cp-donut",    (224, 12,  416, 118), 3.0),
    ("p3-cp-edge",     (432, 12,  624, 118), 2.5),
    ("p4-msk-lum",     (16,  130, 208, 236), 3.0),
    ("p5-msk-alpha",   (224, 130, 416, 236), 3.0),
    ("p6-msk-grad",    (432, 130, 624, 236), 3.0),
    ("p7-flt-cmat",    (16,  248, 208, 354), 3.0),
    ("p8-flt-blurds",  (224, 248, 416, 354), 3.5),
    ("p9-flt-graph",   (432, 248, 624, 354), 3.5),
    ("p10-flt-ctrmo",  (16,  366, 208, 472), 3.5),
    ("p11-bd-missinv", (224, 366, 416, 472), 3.5),
    ("p12-tw-v4",      (432, 366, 624, 472), 3.0),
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
print("M9B_CAIRO_ORACLE_12_OF_12_PASS")
PY
