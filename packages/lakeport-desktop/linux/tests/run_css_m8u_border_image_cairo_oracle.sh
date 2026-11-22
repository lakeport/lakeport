#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M8U_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m8u-border-image-v1/oracle}"
CLI="${M8U_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
mkdir -p "$TASK/build" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

# Generate crisp 30x30 9-patch PNG with distinct corners, asymmetric edge tiles, and semi-transparent center
PATCH_B64="$(python3 - "$TASK/patch30.png" <<'PY'
import sys, base64
from PIL import Image

img = Image.new("RGBA", (30, 30), (0, 0, 0, 0))
px = img.load()
for y in range(30):
    ry = 0 if y < 10 else (1 if y < 20 else 2)
    ly = y - ry * 10
    for x in range(30):
        rx = 0 if x < 10 else (1 if x < 20 else 2)
        lx = x - rx * 10
        if ry == 0 and rx == 0:
            # TL corner: red frame with dark center
            px[x, y] = (153, 27, 27, 255) if (2 <= lx <= 7 and 2 <= ly <= 7) else (239, 68, 68, 255)
        elif ry == 0 and rx == 2:
            # TR corner: emerald frame with dark center
            px[x, y] = (6, 95, 70, 255) if (2 <= lx <= 7 and 2 <= ly <= 7) else (16, 185, 129, 255)
        elif ry == 2 and rx == 0:
            # BL corner: blue frame with dark center
            px[x, y] = (30, 64, 175, 255) if (2 <= lx <= 7 and 2 <= ly <= 7) else (59, 130, 246, 255)
        elif ry == 2 and rx == 2:
            # BR corner: amber frame with dark center
            px[x, y] = (146, 64, 14, 255) if (2 <= lx <= 7 and 2 <= ly <= 7) else (245, 158, 11, 255)
        elif ry == 0 and rx == 1:
            # Top edge tile: teal bar with crisp white stripe on left half (makes repeat/round/space obvious)
            px[x, y] = (20, 184, 166, 255) if (lx < 5) else (15, 118, 110, 255)
            if 2 <= lx <= 3 and 2 <= ly <= 7:
                px[x, y] = (255, 255, 255, 255)
        elif ry == 2 and rx == 1:
            # Bottom edge tile: orange two-tone with white dot
            px[x, y] = (249, 115, 22, 255) if (lx < 5) else (194, 65, 12, 255)
            if 6 <= lx <= 7 and 2 <= ly <= 7:
                px[x, y] = (255, 255, 255, 255)
        elif ry == 1 and rx == 0:
            # Left edge tile: purple two-tone vertically
            px[x, y] = (168, 85, 247, 255) if (ly < 5) else (107, 33, 168, 255)
            if 2 <= lx <= 7 and 2 <= ly <= 3:
                px[x, y] = (255, 255, 255, 255)
        elif ry == 1 and rx == 2:
            # Right edge tile: pink two-tone vertically
            px[x, y] = (236, 72, 153, 255) if (ly < 5) else (157, 23, 77, 255)
            if 2 <= lx <= 7 and 6 <= ly <= 7:
                px[x, y] = (255, 255, 255, 255)
        else:
            # Center 10x10: semi-transparent indigo checkerboard so fill shows background underneath!
            px[x, y] = (99, 102, 241, 140) if ((lx // 5 + ly // 5) % 2 == 0) else (165, 180, 252, 140)

img.save(sys.argv[1])
with open(sys.argv[1], "rb") as f:
    print(base64.b64encode(f.read()).decode("ascii"))
PY
)"
PATCH_URI="data:image/png;base64,${PATCH_B64}"

cat > "$TASK/tw_in.html" <<'HTML'
<div class="relative w-[174px] h-[88px] bg-slate-100 rounded">
  <div class="absolute top-[8px] left-[36px] w-[130px] h-[72px] bg-white border-[10px] border-solid [border-image:linear-gradient(90deg,#ef4444,#3b82f6)_1]"></div>
</div>
HTML

cat > "$TASK/tw_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$TASK/tw_in.html";
EOF
"$TW" -i "$TASK/tw_in.css" -o "$TASK/tw_out.css" --minify

cat > "$TASK/base.css" <<CSS
@layer base {
  * { box-sizing: border-box; margin: 0; padding: 0; }
}
html, body { width: 640px; height: 480px; background: #ffffff; overflow: hidden; }
.stage {
  position: relative;
  width: 640px;
  height: 480px;
  display: grid;
  grid-template-columns: 192px 192px 192px;
  grid-template-rows: 106px 106px 106px 106px;
  column-gap: 16px;
  row-gap: 12px;
  padding: 12px 16px;
  background: #f8fafc;
}
.panel {
  position: relative;
  background: #ffffff;
  border: 1px solid #cbd5e1;
  border-radius: 6px;
  overflow: hidden;
  padding: 8px;
}
.track {
  position: relative;
  width: 174px;
  height: 88px;
  background: #f1f5f9;
  border-radius: 4px;
}

/* P1: Linear gradient + slice 1 */
.p1-box {
  position: absolute; top: 8px; left: 12px; width: 150px; height: 72px;
  background: #ffffff;
  border: 12px solid transparent;
  border-image: linear-gradient(90deg, #ef4444, #f59e0b, #10b981, #3b82f6) 1;
}

/* P2: Conic gradient + radial gradient asymmetric widths */
.p2-conic {
  position: absolute; top: 8px; left: 8px; width: 74px; height: 72px;
  background: #ffffff;
  border: 10px solid transparent;
  border-image: conic-gradient(#ef4444, #f59e0b, #10b981, #3b82f6, #ef4444) 1;
}
.p2-radial {
  position: absolute; top: 8px; left: 92px; width: 74px; height: 72px;
  background: #ffffff;
  border: 10px solid transparent;
  border-image: radial-gradient(circle, #fde047 0%, #ef4444 60%, #1d4ed8 100%) 25% / 14px 6px 10px 18px;
}

/* P3: 9-patch PNG stretch */
.p3-box {
  position: absolute; top: 8px; left: 12px; width: 150px; height: 72px;
  background: #e0f2fe;
  border: 12px solid transparent;
  border-image-source: url("${PATCH_URI}");
  border-image-slice: 10;
  border-image-repeat: stretch;
}

/* P4: 9-patch PNG fill + background underneath + child on top */
.p4-box {
  position: absolute; top: 8px; left: 12px; width: 150px; height: 72px;
  background: #fef3c7;
  border: 10px solid transparent;
  border-image: url("${PATCH_URI}") 10 fill stretch;
}
.p4-child {
  position: absolute; top: 14px; left: 30px; width: 70px; height: 24px;
  background: #1e40af;
}

/* P5: repeat (centered) vs round */
.p5-rep {
  position: absolute; top: 7px; left: 8px; width: 76px; height: 74px;
  background: #ffffff;
  border: 10px solid transparent;
  border-image: url("${PATCH_URI}") 10 repeat;
}
.p5-rnd {
  position: absolute; top: 7px; left: 90px; width: 76px; height: 74px;
  background: #ffffff;
  border: 10px solid transparent;
  border-image: url("${PATCH_URI}") 10 round;
}

/* P6: space (equal transparent gaps) */
.p6-box {
  position: absolute; top: 7px; left: 14px; width: 146px; height: 74px;
  background: #ffffff;
  border: 10px solid transparent;
  border-image: url("${PATCH_URI}") 10 space;
}

/* P7: border-image-outset (length + number multiplier) */
.p7-len {
  position: absolute; top: 14px; left: 16px; width: 62px; height: 60px;
  background: #cbd5e1;
  border: 8px solid transparent;
  border-image: url("${PATCH_URI}") 10 / 8px / 6px stretch;
}
.p7-num {
  position: absolute; top: 14px; left: 96px; width: 62px; height: 60px;
  background: #cbd5e1;
  border: 8px solid transparent;
  border-image: linear-gradient(135deg, #ec4899, #6366f1) 1 / 8px / 0.75;
}

/* P8: width: auto + proportional downscaling */
.p8-auto {
  position: absolute; top: 8px; left: 8px; width: 74px; height: 72px;
  background: #ffffff;
  border: 4px solid transparent;
  border-image: url("${PATCH_URI}") 10 / auto stretch;
}
.p8-down {
  position: absolute; top: 8px; left: 92px; width: 72px; height: 72px;
  background: #ffffff;
  border: 10px solid transparent;
  border-image: url("${PATCH_URI}") 10 / 50px stretch;
}

/* P9: slice > 50% + asymmetric % slice */
.p9-over {
  position: absolute; top: 8px; left: 8px; width: 74px; height: 72px;
  background: #e2e8f0;
  border: 12px solid transparent;
  border-image: url("${PATCH_URI}") 20 stretch;
}
.p9-asym {
  position: absolute; top: 8px; left: 92px; width: 74px; height: 72px;
  background: #ffffff;
  border: 12px solid transparent;
  border-image: url("${PATCH_URI}") 30% 20% 40% 25% stretch;
}

/* P10: border-style: none + default width vs explicit width */
.p10-def {
  position: absolute; top: 8px; left: 8px; width: 74px; height: 72px;
  background: #dbeafe;
  border: 10px none #000000;
  border-image: url("${PATCH_URI}") 10;
}
.p10-exp {
  position: absolute; top: 8px; left: 92px; width: 74px; height: 72px;
  background: #dbeafe;
  border: 10px none #000000;
  border-image: url("${PATCH_URI}") 10 / 12px stretch;
}

/* P11: border-radius non-clipping + border shorthand reset */
.p11-rad {
  position: absolute; top: 8px; left: 8px; width: 74px; height: 72px;
  background: #fef08a;
  border-radius: 18px;
  border: 10px solid transparent;
  border-image: linear-gradient(45deg, #ef4444, #3b82f6) 1;
}
.p11-rst {
  position: absolute; top: 8px; left: 92px; width: 74px; height: 72px;
  background: #ffffff;
  border-image: linear-gradient(45deg, #ef4444, #3b82f6) 1;
  border: 8px solid #10b981;
}

/* P12: @supports indicator */
.p12-sup {
  position: absolute; top: 8px; left: 8px; width: 20px; height: 72px;
  background: #ef4444;
  border-radius: 3px;
}
@supports (border-image: linear-gradient(90deg, #ef4444, #3b82f6) 1) {
  .p12-sup { background: #10b981; }
}
CSS

cat "$TASK/tw_out.css" > "$TASK/oracle.css"
printf "\n" >> "$TASK/oracle.css"
cat "$TASK/base.css" >> "$TASK/oracle.css"

cat > "$TASK/oracle.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body>
<div class="stage">
  <div class="panel p1"><div class="track"><div class="p1-box"></div></div></div>
  <div class="panel p2"><div class="track"><div class="p2-conic"></div><div class="p2-radial"></div></div></div>
  <div class="panel p3"><div class="track"><div class="p3-box"></div></div></div>
  <div class="panel p4"><div class="track"><div class="p4-box"><div class="p4-child"></div></div></div></div>
  <div class="panel p5"><div class="track"><div class="p5-rep"></div><div class="p5-rnd"></div></div></div>
  <div class="panel p6"><div class="track"><div class="p6-box"></div></div></div>
  <div class="panel p7"><div class="track"><div class="p7-len"></div><div class="p7-num"></div></div></div>
  <div class="panel p8"><div class="track"><div class="p8-auto"></div><div class="p8-down"></div></div></div>
  <div class="panel p9"><div class="track"><div class="p9-over"></div><div class="p9-asym"></div></div></div>
  <div class="panel p10"><div class="track"><div class="p10-def"></div><div class="p10-exp"></div></div></div>
  <div class="panel p11"><div class="track"><div class="p11-rad"></div><div class="p11-rst"></div></div></div>
  <div class="panel p12">
    <div class="relative w-[174px] h-[88px] bg-slate-100 rounded">
      <div class="p12-sup"></div>
      <div class="absolute top-[8px] left-[36px] w-[130px] h-[72px] bg-white border-[10px] border-solid [border-image:linear-gradient(90deg,#ef4444,#3b82f6)_1]"></div>
    </div>
  </div>
</div>
</body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

mapfile -t GTK_FLAGS < <(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig freetype2 | tr ' ' '\n' | sed '/^$/d')

cc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all \
  -Wall -Wextra -Werror -Wno-unused-function \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m8u_border_image_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK" "$FONTS_DIR" "$TASK/lakeport.png"

CHROME_TMP="$HOME/.cache/lakeport/tasks/m8u-t"
mkdir -p "$CHROME_TMP"
TMPDIR="$CHROME_TMP" "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --window-size=640,480 --force-device-scale-factor=2 --virtual-time-budget=1000 \
  --screenshot="$TASK/chrome.png" "file://$TASK/oracle.html" 2>"$TASK/chrome.err"
rm -rf "$CHROME_TMP"

python3 - "$TASK" <<'PY'
import sys, os
from PIL import Image

task = sys.argv[1]
lp = Image.open(os.path.join(task, "lakeport.png")).convert("RGB")
ch = Image.open(os.path.join(task, "chrome.png")).convert("RGB")
assert lp.size == ch.size == (1280, 960), f"size mismatch: {lp.size} vs {ch.size}"

lp_px, ch_px = lp.load(), ch.load()
diff_img = Image.new("RGB", lp.size)
df_px = diff_img.load()
for y in range(lp.size[1]):
    for x in range(lp.size[0]):
        a, b = lp_px[x, y], ch_px[x, y]
        d = max(abs(a[0]-b[0]), abs(a[1]-b[1]), abs(a[2]-b[2]))
        if d > 8:
            df_px[x, y] = (255, max(0, 255 - d), 0)
        else:
            df_px[x, y] = (a[0]//3 + 170, a[1]//3 + 170, a[2]//3 + 170)
diff_img.save(os.path.join(task, "diff.png"))

def box_mae(box):
    x0, y0, x1, y1 = [v * 2 for v in box]
    total = 0
    count = 0
    for y in range(y0, y1):
        for x in range(x0, x1):
            a, b = lp_px[x, y], ch_px[x, y]
            total += abs(a[0]-b[0]) + abs(a[1]-b[1]) + abs(a[2]-b[2])
            count += 3
    return total / count

checks = [
    ("p1-linear",         (16,  12,  208, 118), 3.0),
    ("p2-conic-radial",   (224, 12,  416, 118), 3.0),
    ("p3-png-stretch",    (432, 12,  624, 118), 3.0),
    ("p4-png-fill-child", (16,  130, 208, 236), 3.0),
    ("p5-repeat-round",   (224, 130, 416, 236), 3.0),
    ("p6-space",          (432, 130, 624, 236), 3.0),
    ("p7-outset",         (16,  248, 208, 354), 3.0),
    ("p8-auto-downscale", (224, 248, 416, 354), 3.0),
    ("p9-slice-over-asym",(432, 248, 624, 354), 3.0),
    ("p10-border-none",   (16,  366, 208, 472), 3.0),
    ("p11-radius-reset",  (224, 366, 416, 472), 3.0),
    ("p12-supports-tw4",  (432, 366, 624, 472), 3.0),
]

full_mae = box_mae((0, 0, 640, 480))
print(f"Full-image 1280x960 MAE = {full_mae:.4f} ({full_mae/255.0*100:.3f}%)")
failed = 0
for name, box, limit in checks:
    m = box_mae(box)
    ok = m <= limit
    if not ok:
        failed += 1
    print(f"  [{'PASS' if ok else 'FAIL'}] {name:18s} MAE={m:.4f} (limit {limit:.1f})")
sys.exit(1 if failed else 0)
PY
