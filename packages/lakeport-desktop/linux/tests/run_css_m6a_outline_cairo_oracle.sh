#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m6a-outline-v1/cairo-oracle}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="$ROOT/packages/lakeport-cli/bin/lakeport"
CHROME="/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome"

cat >"$TASK/oracle.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
html, body { width: 520px; height: 380px; background: #ffffff; overflow: hidden; }
.stage { position: relative; width: 520px; height: 380px; background: #ffffff; }
.tile { position: absolute; width: 64px; height: 64px; background: rgb(226, 232, 240); }

/* Row 1: Solid, +Offset, -Offset, Rounded+Offset, Double+Rounded */
.o-solid      { left: 24px;  top: 28px; outline: 6px solid rgb(220, 38, 38); }
.o-offset-pos { left: 126px; top: 28px; outline: 4px solid rgb(37, 99, 235); outline-offset: 8px; }
.o-offset-neg { left: 228px; top: 28px; outline: 4px solid rgb(234, 88, 12); outline-offset: -8px; }
.o-rounded    { left: 330px; top: 28px; border-radius: 16px; outline: 6px solid rgb(22, 163, 74); outline-offset: 6px; }
.o-double     { left: 432px; top: 28px; border-radius: 12px; outline: 6px double rgb(147, 51, 234); outline-offset: 4px; }

/* Row 2: Dashed, Dotted, Groove, Ridge, Outset */
.o-dashed     { left: 24px;  top: 148px; outline: 4px dashed rgb(219, 39, 119); outline-offset: 4px; }
.o-dotted     { left: 126px; top: 148px; outline: 4px dotted rgb(13, 148, 136); outline-offset: 4px; }
.o-groove     { left: 228px; top: 148px; outline: 6px groove rgb(100, 116, 139); outline-offset: 3px; }
.o-ridge      { left: 330px; top: 148px; outline: 6px ridge rgb(100, 116, 139); outline-offset: 3px; }
.o-outset     { left: 432px; top: 148px; outline: 6px outset rgb(59, 130, 246); outline-offset: 3px; }

/* Row 3: Own overflow:hidden (outline unclipped), Paint-over-child, Filter+Opacity, 3D warp */
.o-overflow-own   { left: 28px; top: 268px; overflow: hidden; border-radius: 12px;
                    outline: 5px solid rgb(220, 38, 38); outline-offset: 6px; }
.o-overflow-child { position: absolute; left: 40px; top: 16px; width: 44px; height: 32px; background: rgb(250, 204, 21); }
.o-over-child     { left: 156px; top: 268px; outline: 5px solid rgb(16, 185, 129); outline-offset: -10px; }
.o-fill-child     { width: 64px; height: 64px; background: rgb(30, 41, 59); }
.o-filter         { left: 284px; top: 268px; opacity: 0.75; filter: blur(2px);
                    outline: 5px solid rgb(37, 99, 235); outline-offset: 5px; }
.o-3d             { left: 412px; top: 268px; transform: perspective(240px) rotateY(30deg);
                    outline: 5px solid rgb(220, 38, 38); outline-offset: 5px; }
CSS

cat >"$TASK/oracle.html" <<HTML
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body><div class="stage">
  <div class="tile o-solid"></div>
  <div class="tile o-offset-pos"></div>
  <div class="tile o-offset-neg"></div>
  <div class="tile o-rounded"></div>
  <div class="tile o-double"></div>
  <div class="tile o-dashed"></div>
  <div class="tile o-dotted"></div>
  <div class="tile o-groove"></div>
  <div class="tile o-ridge"></div>
  <div class="tile o-outset"></div>
  <div class="tile o-overflow-own"><div class="o-overflow-child"></div></div>
  <div class="tile o-over-child"><div class="o-fill-child"></div></div>
  <div class="tile o-filter"></div>
  <div class="tile o-3d"></div>
</div></body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m6a_outline_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK/lakeport.png"

TMPDIR=/tmp "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --window-size=520,380 --force-device-scale-factor=2 --hide-scrollbars \
  --screenshot="$TASK/chrome.png" "file://$TASK/oracle.html" 2>"$TASK/chrome.err"

python3 - "$TASK/lakeport.png" "$TASK/chrome.png" <<'PY'
import sys
from PIL import Image

lp = Image.open(sys.argv[1]).convert("RGB")
ch = Image.open(sys.argv[2]).convert("RGB")
assert lp.size == ch.size == (1040, 760), f"size mismatch: {lp.size} vs {ch.size}"

# Compare exact geometry tiles against Chrome 156 DPR 2
# (dashed/dotted/bevel shading have minor browser-defined dash phase / bevel curve differences,
#  so we check solid/offset/rounded/double/overflow/over-child/filter/3d strictly and dashed/dotted/bevel structurally)
strict_tiles = [
    ("o-solid",        (8, 12, 104, 108),   1.0),
    ("o-offset-pos",   (108, 10, 208, 110), 1.0),
    ("o-offset-neg",   (220, 20, 300, 100), 1.0),
    ("o-rounded",      (312, 10, 412, 110), 1.5),
    ("o-double",       (416, 12, 512, 108), 2.0),
    ("o-overflow-own", (12, 250, 112, 352), 1.5),
    ("o-over-child",   (148, 260, 228, 340), 1.0),
    ("o-filter",       (264, 248, 368, 352), 2.5),
    ("o-3d",           (392, 248, 496, 352), 3.0),
]
bevel_dash_tiles = [
    ("o-dashed",       (10, 134, 102, 226), 12.0),
    ("o-dotted",       (112, 134, 204, 226), 12.0),
    ("o-groove",       (214, 134, 306, 226), 8.0),
    ("o-ridge",        (316, 134, 408, 226), 8.0),
    ("o-outset",       (418, 134, 510, 226), 8.0),
]

lp_px = lp.load()
ch_px = ch.load()
failed = 0
for name, (x0, y0, x1, y1), max_mad in strict_tiles + bevel_dash_tiles:
    total = 0
    cnt = 0
    for y in range(y0 * 2, y1 * 2):
        for x in range(x0 * 2, x1 * 2):
            a = lp_px[x, y]
            b = ch_px[x, y]
            total += abs(a[0] - b[0]) + abs(a[1] - b[1]) + abs(a[2] - b[2])
            cnt += 3
    mad = total / cnt
    status = "OK" if mad <= max_mad else "FAIL"
    print(f"  {name:16s} MAD={mad:6.3f} (limit {max_mad:4.1f}) [{status}]")
    if mad > max_mad:
        failed += 1

# Point checks:
# 1) o-overflow-own: outline outside right edge (x=28+64+8=100, y=268+32=300) MUST be red,
#    and clipped yellow child outside right edge (x=28+64+3=95, y=268+32=300) MUST be white (gap)!
c_gap = lp_px[95 * 2, 300 * 2]
c_out = lp_px[100 * 2, 300 * 2]
assert c_gap == (255, 255, 255), f"o-overflow-own gap should be white (child clipped), got {c_gap}"
assert c_out == (220, 38, 38), f"o-overflow-own outline should be unclipped red, got {c_out}"

# 2) o-over-child: negative offset outline at (156+7, 268+32) MUST be emerald green ON TOP of dark slate child!
c_over = lp_px[(156 + 7) * 2, (268 + 32) * 2]
assert c_over == (16, 185, 129), f"o-over-child outline should paint over child, got {c_over}"

assert failed == 0, f"{failed} tiles exceeded MAD threshold"
print("PASS M6A_CAIRO_CHROME_ORACLE")
PY
