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
.tile { position: absolute; width: 64px; height: 64px; }

/* Row 1: 2D affine extensions & backface-visibility */
.t-skew      { left: 24px;  top: 24px; background: rgb(220, 40, 40); transform: skew(20deg, 10deg); }
.t-matrix    { left: 120px; top: 24px; background: rgb(40, 160, 60); transform: matrix(1, 0.25, -0.25, 1, 8, -4); }
.t-noncomm   { left: 210px; top: 24px; background: rgb(40, 80, 220); transform: rotate(45deg) translateX(28px); }
.t-bf-flip   { left: 320px; top: 24px; background: rgb(30, 150, 80); transform: scaleX(-1); backface-visibility: hidden; }
.t-bf-hidden { left: 400px; top: 24px; background: rgb(220, 30, 30); transform: rotateY(180deg); backface-visibility: hidden; }

/* Row 2: Projective 3D & parent perspective */
.t-persp-roty { left: 24px; top: 136px; background: rgb(200, 90, 20); transform: perspective(220px) rotateY(42deg); }
.persp-host   { position: absolute; width: 96px; height: 96px; }
.p-rotx-host  { left: 128px; top: 120px; perspective: 220px; perspective-origin: 50% 50%; }
.t-rotx       { left: 16px;  top: 16px;  background: rgb(140, 40, 200); transform: rotateX(45deg); }
.p-tz-host    { left: 244px; top: 120px; perspective: 300px; perspective-origin: 50% 50%; }
.t-tz         { left: 16px;  top: 16px;  background: rgb(20, 140, 170); transform: translateZ(75px); }
.t-originz    { left: 376px; top: 136px; background: rgb(180, 50, 120); transform-origin: 50% 50% -36px; transform: perspective(260px) rotateY(35deg); }

/* Row 3: preserve-3d Z-order + matrix3d */
.p3d-host  { position: absolute; left: 36px; top: 244px; width: 120px; height: 96px; perspective: 400px; transform-style: preserve-3d; }
.p3d-front { position: absolute; left: 16px; top: 16px; width: 64px; height: 64px; background: rgb(220, 30, 30); transform: translateZ(50px); }
.p3d-back  { position: absolute; left: 32px; top: 24px; width: 64px; height: 64px; background: rgb(30, 70, 220); transform: translateZ(-50px); }
.t-matrix3d { left: 220px; top: 256px; background: rgb(30, 120, 40); transform: matrix3d(0.85, 0, 0, -0.0025, 0, 0.9, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1); }
CSS

cat >"$TASK/oracle.html" <<HTML
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body><div class="stage">
  <div class="tile t-skew"></div>
  <div class="tile t-matrix"></div>
  <div class="tile t-noncomm"></div>
  <div class="tile t-bf-flip"></div>
  <div class="tile t-bf-hidden"></div>
  <div class="tile t-persp-roty"></div>
  <div class="persp-host p-rotx-host"><div class="tile t-rotx"></div></div>
  <div class="persp-host p-tz-host"><div class="tile t-tz"></div></div>
  <div class="tile t-originz"></div>
  <div class="p3d-host"><div class="p3d-front"></div><div class="p3d-back"></div></div>
  <div class="tile t-matrix3d"></div>
</div></body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m4b_transform3d_cairo_oracle_test.c" \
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

def box_mean_diff(im1, im2, x0, y0, x1, y1):
    tot = 0
    cnt = 0
    for py in range(y0 * 2, y1 * 2):
        for px in range(x0 * 2, x1 * 2):
            a = im1.getpixel((px, py))
            b = im2.getpixel((px, py))
            tot += max(abs(a[0]-b[0]), abs(a[1]-b[1]), abs(a[2]-b[2]))
            cnt += 1
    return tot / max(1, cnt)

# Region-level RMSE/MAE comparison across every single transform tile (catches any geometry, trapezoid, skew, Z-order, or backface drift!)
regions = [
    ("skew(20deg,10deg)",             (8, 8, 108, 108),    2.5),
    ("matrix(1,0.25,-0.25,1,8,-4)",   (108, 8, 206, 108),  2.5),
    ("rotate(45deg) translateX(28)",  (200, 8, 312, 118),  2.5),
    ("backface-hidden + scaleX(-1)",  (316, 20, 388, 92),  1.0),
    ("backface-hidden + rotateY(180)",(396, 20, 468, 92),  0.5),
    ("perspective(220) rotateY(42)",  (16, 120, 104, 216), 3.0),
    ("parent persp + rotateX(45)",    (124, 118, 232, 218),3.0),
    ("parent persp + translateZ(75)", (240, 116, 352, 224),2.5),
    ("transform-origin Z + rotateY",  (356, 120, 464, 216),3.0),
    ("preserve-3d Z-order",           (30, 238, 168, 350), 2.5),
    ("matrix3d projective",           (212, 248, 316, 336),3.0),
]

failures = 0
for name, (x0, y0, x1, y1), tol in regions:
    mae = box_mean_diff(lp, ch, x0, y0, x1, y1)
    ok = mae <= tol
    status = "OK  " if ok else "FAIL"
    print(f"{status} region {name:34s} MAE={mae:.3f} (tol={tol})")
    if not ok:
        failures += 1

# Exact center/key point spot probes too
probes = [
    ("skew center", 56, 56, 1),
    ("skew top-left shifted outside", 26, 26, 2),
    ("skew top-right shifted inside", 92, 34, 2),
    ("backface scaleX(-1) visible green", 352, 56, 1),
    ("backface rotateY(180) hidden white", 432, 56, 1),
    ("persp+roty left tall interior", 36, 146, 3),
    ("persp+roty right foreshortened outside", 76, 138, 3),
    ("preserve-3d overlap red in front", 90, 290, 1),
    ("preserve-3d back blue visible right", 118, 296, 1),
]
for name, x, y, tol in probes:
    a = sample(lp, x, y)
    b = sample(ch, x, y)
    d = diff_rgb(a, b)
    ok = d <= tol
    status = "OK  " if ok else "FAIL"
    print(f"{status} probe  {name:34s} lakeport={a} chrome={b} delta={d} (tol={tol})")
    if not ok:
        failures += 1

if failures:
    print(f"FAILED: {failures} M4b Cairo oracle check(s)", file=sys.stderr)
    sys.exit(1)
print(f"ALL {len(regions)} regions + {len(probes)} point probes MATCHED Chrome 156 DPR 2!")
PY
