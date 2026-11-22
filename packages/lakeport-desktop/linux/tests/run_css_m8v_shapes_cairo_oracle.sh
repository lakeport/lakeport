#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M8V_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m8v-shapes-v1/oracle}"
CLI="${M8V_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
mkdir -p "$TASK/build" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cp "$FONTS_DIR/Ahem.ttf" "$TASK/Ahem.ttf"

cat > "$TASK/tw_in.html" <<'HTML'
<div class="w-[174px] h-[88px] bg-slate-100 rounded overflow-hidden">
  <div class="float-left w-[64px] h-[64px] m-[6px] rounded-full bg-indigo-500 [shape-outside:circle(50%)] [shape-margin:6px]"></div>
</div>
HTML

cat > "$TASK/tw_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$TASK/tw_in.html";
EOF
"$TW" -i "$TASK/tw_in.css" -o "$TASK/tw_out.css" --minify

cat > "$TASK/base.css" <<'CSS'
@font-face {
  font-family: "Ahem";
  src: url("Ahem.ttf");
  font-weight: 400;
  font-style: normal;
}
@layer base {
  * { box-sizing: border-box; margin: 0; padding: 0; }
}
html, body {
  width: 640px; height: 480px; background: #ffffff; overflow: hidden;
  font-family: "Ahem"; font-size: 8px; line-height: 10px;
}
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
  overflow: hidden;
  font-family: "Ahem";
  font-size: 8px;
  line-height: 10px;
  color: #1e293b;
}
.flow-txt {
  font-family: "Ahem";
  font-size: 8px;
  line-height: 10px;
  color: #1e293b;
}

/* P1: circle(50%) default margin-box (60x60 + margin 10px => 80x80 circle r=40) */
.p1-fl {
  float: left;
  width: 60px; height: 60px;
  margin: 10px;
  border-radius: 50%;
  background: #ef4444;
  shape-outside: circle(50%);
}

/* P2: ellipse(50% 45% at 40% 50%) */
.p2-fl {
  float: left;
  width: 76px; height: 76px;
  margin: 4px 6px 4px 0;
  border-radius: 50%;
  background: #f59e0b;
  shape-outside: ellipse(50% 45% at 40% 50%);
}

/* P3: inset(30px 0 0 0) zero-exclusion top shelf */
.p3-fl {
  float: left;
  width: 64px; height: 80px;
  background: #bbf7d0;
  border-bottom: 50px solid #10b981;
  shape-outside: inset(30px 0 0 0);
}

/* P4: xywh() left + rect() right with round corners */
.p4-fl-l {
  float: left;
  width: 66px; height: 80px;
  background: #dbeafe;
  shape-outside: xywh(0px 10px 60px 60px round 20px);
}
.p4-fl-r {
  float: right;
  width: 52px; height: 80px;
  background: #fce7f3;
  shape-outside: rect(10px 52px 70px 8px round 16px);
}

/* P5: polygon() diagonal triangle */
.p5-fl {
  float: left;
  width: 80px; height: 80px;
  background: #3b82f6;
  clip-path: polygon(0 0, 100% 0, 0 100%);
  shape-outside: polygon(0 0, 100% 0, 0 100%);
}

/* P6: polygon() diamond + shape-margin: 8px */
.p6-fl {
  float: left;
  width: 72px; height: 80px;
  margin-right: 12px;
  background: #8b5cf6;
  clip-path: polygon(0 0, 35% 0, 100% 50%, 35% 100%, 0 100%);
  shape-outside: polygon(0 0, 35% 0, 100% 50%, 35% 100%, 0 100%) border-box;
  shape-margin: 8px;
}

/* P7: path() quadratic Bezier concave notch */
.p7-fl {
  float: left;
  width: 72px; height: 80px;
  background: #ec4899;
  clip-path: path("M 0 0 L 72 0 Q 24 40 72 80 L 0 80 Z");
  shape-outside: path("M 0 0 L 72 0 Q 24 40 72 80 L 0 80 Z");
}

/* P8: <shape-box> border-box with border-radius */
.p8-fl {
  float: left;
  width: 68px; height: 80px;
  border: 6px solid #0f766e;
  padding: 6px;
  border-radius: 34px;
  background: #14b8a6;
  shape-outside: border-box;
}

/* P9: <image> linear-gradient() + shape-image-threshold: 0.5 */
.p9-fl {
  float: left;
  width: 80px; height: 80px;
  background: linear-gradient(135deg, #0ea5e9 0%, #0ea5e9 50%, transparent 50%);
  shape-outside: linear-gradient(135deg, #0ea5e9 0%, #0ea5e9 50%, transparent 50%);
  shape-image-threshold: 0.5;
}

/* P10: dual left+right polygon hourglass floats */
.p10-fl-l {
  float: left;
  width: 56px; height: 80px;
  background: #f97316;
  clip-path: polygon(0 0, 100% 50%, 0 100%);
  shape-outside: polygon(0 0, 100% 50%, 0 100%);
}
.p10-fl-r {
  float: right;
  width: 56px; height: 80px;
  background: #06b6d4;
  clip-path: polygon(100% 0, 0 50%, 100% 100%);
  shape-outside: polygon(100% 0, 0 50%, 100% 100%);
}

/* P11: Top: inline-block chips wrapping triangle; Bottom: BFC avoids margin-box */
.p11-track { padding: 2px; }
.p11-top { width: 170px; height: 42px; overflow: hidden; font-size: 8px; line-height: 10px; }
.p11-fl-tri {
  float: left;
  width: 40px; height: 40px;
  background: #ef4444;
  clip-path: polygon(0 0, 100% 0, 0 100%);
  shape-outside: polygon(0 0, 100% 0, 0 100%);
}
.p11-chip {
  display: inline-block;
  vertical-align: top;
  width: 14px; height: 8px;
  margin-right: 2px;
  margin-bottom: 2px;
  background: #2563eb;
  border-radius: 2px;
}
.p11-bot { width: 170px; height: 40px; margin-top: 2px; overflow: hidden; }
.p11-fl-inset {
  float: left;
  width: 50px; height: 40px;
  background: #fde047;
  border-bottom: 20px solid #ca8a04;
  shape-outside: inset(20px 0 0 0);
}
.p11-bfc {
  overflow: hidden;
  height: 36px;
  background: #16a34a;
  border-radius: 3px;
}

/* P12: @supports indicator + live TW4 arbitrary properties */
.p12-wrap {
  font-family: "Ahem";
  font-size: 8px;
  line-height: 10px;
  color: #1e293b;
}
.p12-sup {
  float: right;
  width: 14px; height: 80px;
  margin: 4px 4px 4px 6px;
  background: #ef4444;
  border-radius: 3px;
}
@supports (shape-outside: circle(50%)) and (shape-margin: 6px) and (shape-image-threshold: 0.5) {
  .p12-sup { background: #10b981; }
}
CSS

cat "$TASK/tw_out.css" > "$TASK/oracle.css"
printf "\n" >> "$TASK/oracle.css"
cat "$TASK/base.css" >> "$TASK/oracle.css"

FILL="X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X X"
CHIPS=""
for _ in $(seq 1 28); do CHIPS="${CHIPS}<div class=\"p11-chip\"></div>"; done

cat > "$TASK/oracle.html" <<HTML
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body>
<div class="stage">
  <div class="panel p1"><div class="track"><div class="p1-fl"></div>${FILL}</div></div>
  <div class="panel p2"><div class="track"><div class="p2-fl"></div>${FILL}</div></div>
  <div class="panel p3"><div class="track"><div class="p3-fl"></div>${FILL}</div></div>
  <div class="panel p4"><div class="track"><div class="p4-fl-l"></div><div class="p4-fl-r"></div>${FILL}</div></div>
  <div class="panel p5"><div class="track"><div class="p5-fl"></div>${FILL}</div></div>
  <div class="panel p6"><div class="track"><div class="p6-fl"></div>${FILL}</div></div>
  <div class="panel p7"><div class="track"><div class="p7-fl"></div>${FILL}</div></div>
  <div class="panel p8"><div class="track"><div class="p8-fl"></div>${FILL}</div></div>
  <div class="panel p9"><div class="track"><div class="p9-fl"></div>${FILL}</div></div>
  <div class="panel p10"><div class="track"><div class="p10-fl-l"></div><div class="p10-fl-r"></div>${FILL}</div></div>
  <div class="panel p11"><div class="track p11-track"><div class="p11-top"><div class="p11-fl-tri"></div>${CHIPS}</div><div class="p11-bot"><div class="p11-fl-inset"></div><div class="p11-bfc"></div></div></div></div>
  <div class="panel p12"><div class="p12-wrap w-[174px] h-[88px] bg-slate-100 rounded overflow-hidden"><div class="p12-sup"></div><div class="float-left w-[64px] h-[64px] m-[6px] rounded-full bg-indigo-500 [shape-outside:circle(50%)] [shape-margin:6px]"></div>${FILL}</div></div>
</div>
</body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

mapfile -t GTK_FLAGS < <(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig freetype2 | tr ' ' '\n' | sed '/^$/d')

cc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all \
  -Wall -Wextra -Werror -Wno-unused-function \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m8v_shapes_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK" "$FONTS_DIR" "$TASK/lakeport.png"

CHROME_TMP="$HOME/.cache/lakeport/tasks/m8v-t"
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
    ("p1-circle-mbox",   (16,  12,  208, 118), 3.0),
    ("p2-ellipse",       (224, 12,  416, 118), 3.0),
    ("p3-inset-shelf",   (432, 12,  624, 118), 3.0),
    ("p4-xywh-rect",     (16,  130, 208, 236), 3.0),
    ("p5-polygon-tri",   (224, 130, 416, 236), 3.0),
    ("p6-diamond-sm8",   (432, 130, 624, 236), 3.0),
    ("p7-path-notch",    (16,  248, 208, 354), 3.0),
    ("p8-shape-box-rad", (224, 248, 416, 354), 3.0),
    ("p9-gradient-thr",  (432, 248, 624, 354), 3.0),
    ("p10-dual-hourgl",  (16,  366, 208, 472), 3.0),
    ("p11-chips-bfc",    (224, 366, 416, 472), 3.0),
    ("p12-supports-tw4", (432, 366, 624, 472), 3.0),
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
