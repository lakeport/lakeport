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
CHROME="/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome"

cat >"$TASK/oracle.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
html, body { width: 480px; height: 360px; background: #ffffff; overflow: hidden; }
.stage { position: relative; width: 480px; height: 360px; background: #ffffff; }
.tile { position: absolute; width: 70px; height: 70px; background: rgb(200, 100, 50); }
.f-bright   { left: 20px;  top: 20px;  filter: brightness(1.3); }
.f-contrast { left: 110px; top: 20px;  filter: contrast(1.5); }
.f-gray     { left: 200px; top: 20px;  filter: grayscale(1); }
.f-sepia    { left: 290px; top: 20px;  filter: sepia(1); }
.f-hue      { left: 380px; top: 20px;  filter: hue-rotate(90deg); }
.f-sat      { left: 20px;  top: 120px; filter: saturate(2); }
.f-inv      { left: 110px; top: 120px; filter: invert(1); }
.f-op       { left: 200px; top: 120px; filter: opacity(0.5); }
.f-blur     { left: 290px; top: 120px; filter: blur(4px); }
.f-shadow   { left: 380px; top: 120px; filter: drop-shadow(6px 6px 4px rgba(0, 0, 255, 0.8)); }
.bd-left    { position: absolute; left: 20px;  top: 230px; width: 215px; height: 100px; background: rgb(220, 40, 40); }
.bd-right   { position: absolute; left: 235px; top: 230px; width: 215px; height: 100px; background: rgb(40, 80, 220); }
.bd-glass   { position: absolute; left: 140px; top: 245px; width: 190px; height: 70px; border-radius: 16px; background: rgba(255, 255, 255, 0.25); backdrop-filter: blur(8px) saturate(1.4); }
CSS

cat >"$TASK/oracle.html" <<HTML
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body><div class="stage">
  <div class="tile f-bright"></div>
  <div class="tile f-contrast"></div>
  <div class="tile f-gray"></div>
  <div class="tile f-sepia"></div>
  <div class="tile f-hue"></div>
  <div class="tile f-sat"></div>
  <div class="tile f-inv"></div>
  <div class="tile f-op"></div>
  <div class="tile f-blur"></div>
  <div class="tile f-shadow"></div>
  <div class="bd-left"></div>
  <div class="bd-right"></div>
  <div class="bd-glass"></div>
</div></body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m4_filter_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK/lakeport.png"

TMPDIR=/tmp "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --window-size=480,360 --force-device-scale-factor=2 --hide-scrollbars \
  --screenshot="$TASK/chrome.png" "file://$TASK/oracle.html" 2>"$TASK/chrome.err"

python3 - "$TASK/lakeport.png" "$TASK/chrome.png" <<'PY'
import sys
from PIL import Image

lp = Image.open(sys.argv[1]).convert("RGB")
ch = Image.open(sys.argv[2]).convert("RGB")
assert lp.size == ch.size == (960, 720), f"size mismatch: {lp.size} vs {ch.size}"

def sample(im, css_x, css_y):
    return im.getpixel((int(css_x * 2), int(css_y * 2)))

def diff_rgb(a, b):
    return max(abs(a[i] - b[i]) for i in range(3))

probes = [
    # 8 exact color-matrix / transfer tiles (center)
    ("brightness(1.3)", 55, 55, 1),
    ("contrast(1.5)", 145, 55, 1),
    ("grayscale(1)", 235, 55, 1),
    ("sepia(1)", 325, 55, 1),
    ("hue-rotate(90deg)", 415, 55, 1),
    ("saturate(2)", 55, 155, 1),
    ("invert(1)", 145, 155, 1),
    ("opacity(0.5)", 235, 155, 1),
    # blur(4px) center + Gaussian tail outside right edge
    ("blur(4px) center", 325, 155, 1),
    ("blur(4px) right edge x=360", 360, 155, 4),
    ("blur(4px) tail x=364", 364, 155, 4),
    # drop-shadow(6px 6px 4px rgba(0,0,255,0.8)) interior + shadow region
    ("drop-shadow interior", 415, 155, 1),
    ("drop-shadow right tail x=454", 454, 155, 5),
    ("drop-shadow bottom tail y=194", 415, 194, 5),
    # backdrop-filter: blur(8px) saturate(1.4) over red/blue split + rounded clip
    ("backdrop-filter left red zone", 170, 280, 3),
    ("backdrop-filter split seam x=235", 235, 280, 6),
    ("backdrop-filter right blue zone", 300, 280, 3),
    ("backdrop-filter outside rounded corner", 141, 246, 3),
]

failures = 0
max_d = 0
for name, x, y, tol in probes:
    a = sample(lp, x, y)
    b = sample(ch, x, y)
    d = diff_rgb(a, b)
    max_d = max(max_d, d)
    ok = d <= tol
    status = "OK  " if ok else "FAIL"
    print(f"{status} {name:40s} lakeport={a} chrome={b} delta={d} (tol={tol})")
    if not ok:
        failures += 1

# Also check full-image RMSE and >6-delta pixel fraction
pix_lp = list(lp.getdata())
pix_ch = list(ch.getdata())
gt6 = sum(1 for a, b in zip(pix_lp, pix_ch) if max(abs(a[0]-b[0]), abs(a[1]-b[1]), abs(a[2]-b[2])) > 6)
pct_gt6 = 100.0 * gt6 / len(pix_lp)
print(f"ORACLE_SUMMARY probes={len(probes)} failures={failures} max_probe_delta={max_d} pct_pixels_gt6={pct_gt6:.3f}%")
sys.exit(1 if (failures > 0 or pct_gt6 > 0.5) else 0)
PY
