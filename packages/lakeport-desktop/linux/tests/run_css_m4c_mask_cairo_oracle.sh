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
.tile { position: absolute; width: 72px; height: 72px; }

/* Row 1: Linear, Radial, Conic, Repeating-Linear, Luminance */
.m-linear  { left: 16px;  top: 20px; background: rgb(220, 40, 40);
             mask-image: linear-gradient(to right, black, transparent); }
.m-radial  { left: 108px; top: 20px; background: rgb(40, 150, 70);
             mask-image: radial-gradient(circle at 50% 50%, black 35%, transparent 85%); }
.m-conic   { left: 200px; top: 20px; background: rgb(40, 80, 220);
             mask-image: conic-gradient(from 45deg at 50% 50%, black 0deg, transparent 270deg, black 360deg); }
.m-rep-lin { left: 292px; top: 20px; background: rgb(190, 90, 20);
             mask-image: repeating-linear-gradient(45deg, black 0px 10px, transparent 10px 20px); }
.m-luma    { left: 384px; top: 20px; background: rgb(20, 30, 180);
             mask-image: linear-gradient(to right, rgb(255, 0, 0), rgb(0, 255, 0), rgb(0, 0, 255));
             mask-mode: luminance; }

/* Row 2: Composite (intersect, subtract, exclude), Repeat + Size + Pos, Round */
.m-intersect { left: 16px; top: 132px; background: rgb(180, 30, 120);
               mask-image: linear-gradient(to bottom, black 40%, transparent 100%),
                           linear-gradient(to right, black 40%, transparent 100%);
               mask-composite: intersect; }
.m-subtract  { left: 108px; top: 132px; background: rgb(20, 140, 160);
               mask-image: linear-gradient(to right, black 0%, black 100%),
                           radial-gradient(circle at 50% 50%, black 35%, transparent 36%);
               mask-composite: subtract; }
.m-exclude   { left: 200px; top: 132px; background: rgb(120, 60, 200);
               mask-image: linear-gradient(to right, black 0% 60%, transparent 60% 100%),
                           linear-gradient(to bottom, black 0% 60%, transparent 60% 100%);
               mask-composite: exclude; }
.m-repeat    { left: 292px; top: 132px; background: rgb(40, 120, 40);
               mask-image: radial-gradient(circle at 50% 50%, black 40%, transparent 45%);
               mask-size: 24px 24px;
               mask-repeat: repeat;
               mask-position: 6px 6px; }
.m-round     { left: 384px; top: 132px; background: rgb(200, 60, 50);
               mask-image: radial-gradient(circle at 50% 50%, black 45%, transparent 50%);
               mask-size: 20px 20px;
               mask-repeat: round; }

/* Row 3: Origin/Clip/Rounded, Rotated+Opacity, No-clip child overflow, 3D perspective + mask */
.m-boxclip { left: 16px; top: 248px; background: rgb(30, 110, 210);
             border: 6px solid rgb(230, 140, 20);
             padding: 10px;
             border-radius: 16px;
             mask-image: linear-gradient(to bottom, black, transparent);
             mask-origin: content-box;
             mask-clip: padding-box; }
.m-rotated { left: 124px; top: 248px; background: rgb(210, 50, 90);
             transform: rotate(22deg);
             opacity: 0.85;
             mask-image: linear-gradient(to right, black 20%, transparent 90%); }
.m-noclip  { left: 240px; top: 248px; background: rgb(30, 150, 120);
             mask-image: linear-gradient(to bottom, black 40%, transparent 100%);
             mask-clip: no-clip; }
.m-noclip-child { position: absolute; left: 52px; top: 16px; width: 32px; height: 40px; background: rgb(220, 120, 20); }
.m-3d      { left: 368px; top: 248px; background: rgb(90, 50, 200);
             transform: perspective(240px) rotateY(35deg);
             mask-image: linear-gradient(to right, black 10%, transparent 95%); }
CSS

cat >"$TASK/oracle.html" <<HTML
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body><div class="stage">
  <div class="tile m-linear"></div>
  <div class="tile m-radial"></div>
  <div class="tile m-conic"></div>
  <div class="tile m-rep-lin"></div>
  <div class="tile m-luma"></div>
  <div class="tile m-intersect"></div>
  <div class="tile m-subtract"></div>
  <div class="tile m-exclude"></div>
  <div class="tile m-repeat"></div>
  <div class="tile m-round"></div>
  <div class="tile m-boxclip"></div>
  <div class="tile m-rotated"></div>
  <div class="tile m-noclip"><div class="m-noclip-child"></div></div>
  <div class="tile m-3d"></div>
</div></body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m4c_mask_cairo_oracle_test.c" \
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

regions = [
    ("mask-image: linear-gradient",     (12, 16, 92, 96),    2.0),
    ("mask-image: radial-gradient",     (104, 16, 184, 96),  2.0),
    ("mask-image: conic-gradient",      (196, 16, 276, 96),  2.5),
    ("mask-image: repeating-linear",    (288, 16, 368, 96),  3.0),
    ("mask-mode: luminance (Rec.709)",  (380, 16, 460, 96),  2.0),
    ("mask-composite: intersect",       (12, 128, 92, 208),  2.0),
    ("mask-composite: subtract",        (104, 128, 184, 208),2.5),
    ("mask-composite: exclude",         (196, 128, 276, 208),2.0),
    ("mask-repeat: repeat + size/pos",  (288, 128, 368, 208),3.0),
    ("mask-repeat: round",              (380, 128, 460, 208),3.0),
    ("mask-origin/clip + border-radius",(12, 244, 92, 324),  3.0),
    ("rotated(22deg) + opacity + mask", (104, 232, 214, 338),3.0),
    ("mask-clip: no-clip + child",      (236, 244, 330, 324),2.5),
    ("3D perspective rotateY + mask",   (356, 236, 456, 336),3.5),
]

failures = 0
max_mae = 0.0
for name, (x0, y0, x1, y1), tol in regions:
    mae = box_mean_diff(lp, ch, x0, y0, x1, y1)
    if mae > max_mae:
        max_mae = mae
    ok = mae <= tol
    print(f"[{'PASS' if ok else 'FAIL'}] {name:34s} MAE={mae:.3f} (tol={tol:.1f})")
    if not ok:
        failures += 1

print(f"Summary: max_mae={max_mae:.3f}, failures={failures}/{len(regions)}")
if failures > 0:
    sys.exit(1)
print("M4C_CAIRO_CHROME156_ORACLE_GREEN")
PY
