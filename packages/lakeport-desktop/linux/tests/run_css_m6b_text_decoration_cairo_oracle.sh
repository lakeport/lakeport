#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m6b-text-decoration-v1/cairo-oracle}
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
  width: 600px; height: 460px; background: #ffffff; overflow: hidden;
  font-family: "DejaVu Sans", sans-serif; font-size: 20px; line-height: 28px; color: rgb(15, 23, 42);
}
.stage { position: relative; width: 600px; height: 460px; background: #ffffff; }
.panel { position: absolute; padding: 4px 8px; }

/* Row 1: Decoration lines */
.p-ul-solid { left: 16px;  top: 16px; text-decoration: underline solid rgb(220, 38, 38) 2px; text-underline-offset: 4px; }
.p-overline { left: 210px; top: 16px; text-decoration: overline solid rgb(37, 99, 235) 3px; }
.p-strike   { left: 404px; top: 16px; text-decoration: line-through solid rgb(22, 163, 74) 3px; }

/* Row 2: Decoration styles */
.p-double   { left: 16px;  top: 76px; text-decoration: underline double rgb(147, 51, 234) 2px; text-underline-offset: 4px; }
.p-dashed   { left: 210px; top: 76px; text-decoration: underline dashed rgb(219, 39, 119) 3px; text-underline-offset: 4px; }
.p-dotted   { left: 404px; top: 76px; text-decoration: underline dotted rgb(13, 148, 136) 3px; text-underline-offset: 4px; }

/* Row 3: Wavy + Sharp text-shadow + Blurred text-shadow */
.p-wavy         { left: 16px;  top: 140px; text-decoration: underline wavy rgb(234, 88, 12) 2px; text-underline-offset: 4px; }
.p-shadow-sharp { left: 210px; top: 140px; color: rgb(15, 23, 42); text-shadow: 4px 4px 0 rgb(239, 68, 68); }
.p-shadow-blur  { left: 404px; top: 140px; color: rgb(15, 23, 42); text-shadow: 3px 4px 6px rgba(37, 99, 235, 0.85); }

/* Row 4: Multi-layer text-shadow on dark card */
.p-shadow-multi {
  left: 16px; top: 204px; width: 220px; height: 44px; background: rgb(30, 41, 59); color: rgb(255, 255, 255);
  text-shadow: 3px 3px 0 rgb(239, 68, 68), -3px -2px 4px rgb(56, 189, 248);
}

/* Row 5: Positive text-indent (with underline skipping indent) and Negative text-indent */
.p-indent-pos {
  left: 16px; top: 274px; width: 250px; font-size: 16px; line-height: 24px;
  text-indent: 48px; text-decoration: underline solid rgb(220, 38, 38) 2px; text-underline-offset: 3px;
}
.p-indent-neg {
  left: 332px; top: 274px; width: 240px; font-size: 16px; line-height: 24px;
  text-indent: -32px;
}
CSS

cat >"$TASK/oracle.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body><div class="stage">
  <div class="panel p-ul-solid">Underline Solid</div>
  <div class="panel p-overline">Overline Blue</div>
  <div class="panel p-strike">Line Through</div>
  <div class="panel p-double">Double Purple</div>
  <div class="panel p-dashed">Dashed Pink</div>
  <div class="panel p-dotted">Dotted Teal</div>
  <div class="panel p-wavy">Wavy Orange</div>
  <div class="panel p-shadow-sharp">Sharp Shadow</div>
  <div class="panel p-shadow-blur">Blurred Glow</div>
  <div class="panel p-shadow-multi">Multi Shadow</div>
  <div class="panel p-indent-pos">First line indented and wraps cleanly onto line two</div>
  <div class="panel p-indent-neg">Hanging indent pulls first line left while line two aligns</div>
</div></body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m6b_text_decoration_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK/lakeport.png"

TMPDIR=/tmp "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --window-size=600,460 --force-device-scale-factor=2 --hide-scrollbars \
  --screenshot="$TASK/chrome.png" "file://$TASK/oracle.html" 2>"$TASK/chrome.err"

python3 - "$TASK/lakeport.png" "$TASK/chrome.png" <<'PY'
import sys
from PIL import Image

lp = Image.open(sys.argv[1]).convert("RGB")
ch = Image.open(sys.argv[2]).convert("RGB")
assert lp.size == ch.size == (1200, 920), f"size mismatch: {lp.size} vs {ch.size}"

def count_color(img, rect_css, pred):
    x0, y0, x1, y1 = [v * 2 for v in rect_css]
    px = img.load()
    c = 0
    for y in range(y0, y1):
        for x in range(x0, x1):
            r, g, b = px[x, y]
            if pred(r, g, b):
                c += 1
    return c

def bbox_nonwhite(img, rect_css, thr=235):
    x0, y0, x1, y1 = [v * 2 for v in rect_css]
    px = img.load()
    minx, miny, maxx, maxy = 10**9, 10**9, -1, -1
    for y in range(y0, y1):
        for x in range(x0, x1):
            r, g, b = px[x, y]
            if r < thr or g < thr or b < thr:
                if x < minx: minx = x
                if y < miny: miny = y
                if x > maxx: maxx = x
                if y > maxy: maxy = y
    return (minx / 2.0, miny / 2.0, maxx / 2.0, maxy / 2.0)

def panel_mad(rect_css):
    x0, y0, x1, y1 = [v * 2 for v in rect_css]
    lp_px, ch_px = lp.load(), ch.load()
    tot = 0
    cnt = 0
    for y in range(y0, y1):
        for x in range(x0, x1):
            a, b = lp_px[x, y], ch_px[x, y]
            tot += abs(a[0] - b[0]) + abs(a[1] - b[1]) + abs(a[2] - b[2])
            cnt += 3
    return tot / cnt

checks = []
def check(cond, msg):
    checks.append((cond, msg))
    print(f"  [{'PASS' if cond else 'FAIL'}] {msg}")

# 1. Verify colored decoration strokes are present in BOTH Lakeport and Chrome
dec_specs = [
    ("p-ul-solid (red)",     (16, 16, 200, 62),  lambda r,g,b: r > 180 and g < 90 and b < 90),
    ("p-overline (blue)",    (210, 12, 395, 58), lambda r,g,b: b > 180 and r < 90),
    ("p-strike (green)",     (404, 16, 590, 62), lambda r,g,b: g > 120 and r < 80 and b < 110),
    ("p-double (purple)",    (16, 76, 200, 126), lambda r,g,b: r > 110 and b > 180 and g < 110),
    ("p-dashed (pink)",      (210, 76, 395, 126),lambda r,g,b: r > 180 and b > 90 and g < 100),
    ("p-dotted (teal)",      (404, 76, 590, 126),lambda r,g,b: g > 110 and b > 100 and r < 70),
    ("p-wavy (orange)",      (16, 140, 200, 194),lambda r,g,b: r > 190 and g > 50 and g < 150 and b < 60),
    ("p-shadow-sharp (red)", (210, 140, 395, 194),lambda r,g,b: r > 180 and g < 120 and b < 120),
    ("p-shadow-blur (blue)", (404, 140, 590, 194),lambda r,g,b: b > 140 and b - r > 35),
    ("p-shadow-multi (red)", (16, 204, 236, 248),lambda r,g,b: r > 170 and g < 120),
    ("p-shadow-multi (cyan)",(16, 204, 236, 248),lambda r,g,b: b > 170 and g > 120 and r < 140),
]
for name, rect, pred in dec_specs:
    c_lp = count_color(lp, rect, pred)
    c_ch = count_color(ch, rect, pred)
    mad = panel_mad(rect)
    check(c_lp >= 40 and c_ch >= 40, f"{name}: accent px lp={c_lp} ch={c_ch}, panel MAD={mad:.2f}")

# 2. Positive text-indent geometry + underline skips empty indent region
# Panel p-indent-pos is at left=16, padding-left=8 => content x0=24; text-indent=48 => line 0 starts around x=72
# Line 1 starts around x=24. Check that empty indent box [24..64, 278..300] has ZERO non-white pixels (no text and no red underline)!
indent_empty_lp = count_color(lp, (24, 278, 64, 304), lambda r,g,b: r < 230 or g < 230 or b < 230)
indent_empty_ch = count_color(ch, (24, 278, 64, 304), lambda r,g,b: r < 230 or g < 230 or b < 230)
check(indent_empty_lp == 0 and indent_empty_ch == 0, f"p-indent-pos empty indent box [24..64]: lp={indent_empty_lp} ch={indent_empty_ch}")

line0_lp = bbox_nonwhite(lp, (24, 278, 266, 302))
line0_ch = bbox_nonwhite(ch, (24, 278, 266, 302))
line1_lp = bbox_nonwhite(lp, (24, 304, 266, 328))
line1_ch = bbox_nonwhite(ch, (24, 304, 266, 328))
check(abs(line0_lp[0] - line0_ch[0]) <= 3.0 and line0_lp[0] >= 68.0,
      f"p-indent-pos line0 start x: lp={line0_lp[0]:.1f} ch={line0_ch[0]:.1f} (expected >=68)")
check(abs(line1_lp[0] - line1_ch[0]) <= 3.0 and line1_lp[0] <= 30.0,
      f"p-indent-pos line1 start x: lp={line1_lp[0]:.1f} ch={line1_ch[0]:.1f} (expected <=30)")

# 3. Negative text-indent geometry: p-indent-neg left=332, pad-left=8 => content x0=340, indent=-32 => line0 starts ~308, line1 starts ~340
neg0_lp = bbox_nonwhite(lp, (295, 278, 572, 302))
neg0_ch = bbox_nonwhite(ch, (295, 278, 572, 302))
neg1_lp = bbox_nonwhite(lp, (295, 304, 572, 328))
neg1_ch = bbox_nonwhite(ch, (295, 304, 572, 328))
check(abs(neg0_lp[0] - neg0_ch[0]) <= 3.0 and neg0_lp[0] <= 316.0,
      f"p-indent-neg line0 hanging x: lp={neg0_lp[0]:.1f} ch={neg0_ch[0]:.1f} (expected <=316)")
check(abs(neg1_lp[0] - neg1_ch[0]) <= 3.0 and neg1_lp[0] >= 336.0,
      f"p-indent-neg line1 aligned x: lp={neg1_lp[0]:.1f} ch={neg1_ch[0]:.1f} (expected >=336)")

# 4. Overall scene MAD sanity check (Pango vs Blink font rasterization typically < 8.0 MAD across full page)
full_mad = panel_mad((0, 0, 600, 460))
check(full_mad <= 8.0, f"full scene MAD vs Chrome 156 DPR 2: {full_mad:.2f} (threshold <= 8.0)")

failed = sum(1 for ok, _ in checks if not ok)
print(f"M6b Linux Cairo vs Chrome 156 DPR 2: {len(checks) - failed}/{len(checks)} passed")
if failed:
    sys.exit(1)
PY
