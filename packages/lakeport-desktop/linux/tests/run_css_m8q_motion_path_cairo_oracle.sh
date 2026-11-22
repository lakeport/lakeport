#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M8Q_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m8q-motion-path-v1/oracle}"
CLI="${M8Q_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
mkdir -p "$TASK/build" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$TASK/tw_in.html" <<'HTML'
<div class="relative w-[174px] h-[88px] bg-slate-100 rounded">
  <div class="absolute top-0 left-0 w-[22px] h-[10px] bg-blue-600 border-r-[5px] border-r-amber-300 rounded-sm [offset-path:path('M_16_70_C_54_12,118_12,156_70')] [offset-distance:20%]"></div>
  <div class="absolute top-0 left-0 w-[22px] h-[10px] bg-emerald-500 border-r-[5px] border-r-slate-900 rounded-sm [offset-path:path('M_16_70_C_54_12,118_12,156_70')] [offset-distance:78%]"></div>
  <div class="absolute top-0 left-0 w-[22px] h-[10px] bg-rose-500 border-r-[5px] border-r-amber-200 rounded-sm [offset:ray(90deg_closest-side)_70%_reverse]"></div>
  <div class="absolute top-0 left-0 w-[22px] h-[10px] bg-violet-600 border-r-[5px] border-r-amber-200 rounded-sm [offset-path:circle(26px)] [offset-distance:35%] [offset-rotate:auto_30deg] [offset-anchor:0%_0%]"></div>
</div>
HTML

cat > "$TASK/tw_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$TASK/tw_in.html";
EOF
"$TW" -i "$TASK/tw_in.css" -o "$TASK/tw_out.css" --minify

cat > "$TASK/base.css" <<'CSS'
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
.track-pad {
  position: relative;
  width: 174px;
  height: 88px;
  padding: 10px;
  border: 4px solid #cbd5e1;
  background: #f1f5f9;
}
.track-round {
  position: relative;
  width: 174px;
  height: 88px;
  padding: 10px;
  border: 4px solid #cbd5e1;
  border-radius: 16px;
  background: #f1f5f9;
}
.arrow {
  position: absolute;
  top: 0;
  left: 0;
  width: 22px;
  height: 10px;
  background-color: #2563eb;
  border-right: 5px solid #fde047;
  border-radius: 2px;
}
.pin {
  position: absolute;
  top: 0;
  left: 0;
  width: 8px;
  height: 8px;
  background-color: #ef4444;
  border-radius: 4px;
}

/* P1: Open cubic Bezier path() + clamping */
.p1-0    { offset-path: path("M 18 70 C 56 8, 118 8, 156 70"); offset-distance: 0%;   background-color: #2563eb; }
.p1-25   { offset-path: path("M 18 70 C 56 8, 118 8, 156 70"); offset-distance: 25%;  background-color: #0ea5e9; }
.p1-50   { offset-path: path("M 18 70 C 56 8, 118 8, 156 70"); offset-distance: 50%;  background-color: #10b981; }
.p1-75   { offset-path: path("M 18 70 C 56 8, 118 8, 156 70"); offset-distance: 75%;  background-color: #f59e0b; }
.p1-100  { offset-path: path("M 18 70 C 56 8, 118 8, 156 70"); offset-distance: 100%; background-color: #ec4899; }
.p1-neg  { offset-path: path("M 18 70 C 56 8, 118 8, 156 70"); offset-distance: -25%; }
.p1-over { offset-path: path("M 18 70 C 56 8, 118 8, 156 70"); offset-distance: 140%; }

/* P2: Closed path() modulo wrapping */
.p2-10    { offset-path: path("M 22 16 L 152 16 L 152 72 L 22 72 Z"); offset-distance: 10%;  background-color: #2563eb; }
.p2-40    { offset-path: path("M 22 16 L 152 16 L 152 72 L 22 72 Z"); offset-distance: 40%;  background-color: #10b981; }
.p2-125   { offset-path: path("M 22 16 L 152 16 L 152 72 L 22 72 Z"); offset-distance: 125%; background-color: #f59e0b; }
.p2-neg15 { offset-path: path("M 22 16 L 152 16 L 152 72 L 22 72 Z"); offset-distance: -15%; background-color: #8b5cf6; }

/* P3: ray() sizes + contain + at <position> */
.p3-0       { offset-path: ray(0deg closest-side at 64px 44px);   offset-distance: 80%;  background-color: #2563eb; }
.p3-90      { offset-path: ray(90deg closest-side at 64px 44px);  offset-distance: 100%; background-color: #0ea5e9; }
.p3-contain { offset-path: ray(90deg closest-side contain at 64px 44px); offset-distance: 100%; background-color: #10b981; }
.p3-sides   { offset-path: ray(125deg sides at 64px 44px);        offset-distance: 70%;  background-color: #f59e0b; }
.p3-ccorner { offset-path: ray(225deg closest-corner at 64px 44px); offset-distance: 55%; background-color: #ec4899; }
.p3-fside   { offset-path: ray(70deg farthest-side at 64px 44px); offset-distance: 75%;  background-color: #8b5cf6; }

/* P4: ray() <coord-box>, unclamped >100%, offset-position */
.p4-bbox { offset-path: ray(90deg closest-side) border-box;  offset-distance: 100%; background-color: #2563eb; }
.p4-cbox { offset-path: ray(90deg closest-side) content-box; offset-distance: 100%; background-color: #10b981; }
.p4-over { offset-path: ray(270deg closest-side) border-box; offset-distance: 145%; background-color: #f59e0b; }
.p4-pos  { offset-path: ray(180deg closest-side); offset-position: 35% 30%; offset-distance: 100%; background-color: #ec4899; }

/* P5: circle() & ellipse() basic shapes + offset-position */
.p5-c0  { offset-path: circle(30px); offset-position: 35% 50%; offset-distance: 0%;  background-color: #2563eb; }
.p5-c25 { offset-path: circle(30px); offset-position: 35% 50%; offset-distance: 25%; background-color: #0ea5e9; }
.p5-c50 { offset-path: circle(30px); offset-position: 35% 50%; offset-distance: 50%; background-color: #10b981; }
.p5-c75 { offset-path: circle(30px); offset-position: 35% 50%; offset-distance: 75%; background-color: #f59e0b; }
.p5-e15 { offset-path: ellipse(46px 26px); offset-position: 68% 50%; offset-distance: 15%; background-color: #8b5cf6; }
.p5-e65 { offset-path: ellipse(46px 26px); offset-position: 68% 50%; offset-distance: 65%; background-color: #ec4899; }

/* P6: inset(round), polygon(), and rounded content-box */
.p6-inset  { offset-path: inset(10px 14px round 12px); offset-distance: 18%; background-color: #2563eb; }
.p6-poly   { offset-path: polygon(22px 68px, 86px 14px, 150px 68px); offset-distance: 42%; background-color: #10b981; }
.p6-cbox0  { offset-path: content-box; offset-distance: 0%;  background-color: #f59e0b; }
.p6-cbox40 { offset-path: content-box; offset-distance: 40%; background-color: #ec4899; }

/* P7: offset-rotate modes */
.p7-auto   { offset-path: path("M 16 18 L 158 70"); offset-distance: 0%;   offset-rotate: auto;       background-color: #2563eb; }
.p7-rev    { offset-path: path("M 16 18 L 158 70"); offset-distance: 25%;  offset-rotate: reverse;    background-color: #10b981; }
.p7-auto45 { offset-path: path("M 16 18 L 158 70"); offset-distance: 50%;  offset-rotate: auto 45deg; background-color: #f59e0b; }
.p7-fix0   { offset-path: path("M 16 18 L 158 70"); offset-distance: 75%;  offset-rotate: 0deg;       background-color: #ec4899; }
.p7-fix90  { offset-path: path("M 16 18 L 158 70"); offset-distance: 100%; offset-rotate: 90deg;      background-color: #8b5cf6; }

/* P8: offset-anchor & transform-origin */
.p8-tl        { offset-path: path("M 26 24 L 146 24"); offset-distance: 15%; offset-rotate: 35deg; offset-anchor: 0% 0%;     background-color: #2563eb; }
.p8-br        { offset-path: path("M 26 24 L 146 24"); offset-distance: 50%; offset-rotate: 35deg; offset-anchor: 100% 100%; background-color: #10b981; }
.p8-ctr       { offset-path: path("M 26 60 L 146 60"); offset-distance: 25%; offset-rotate: 35deg; offset-anchor: 50% 50%;   background-color: #f59e0b; }
.p8-auto-orig { offset-path: path("M 26 60 L 146 60"); offset-distance: 75%; offset-rotate: 35deg; offset-anchor: auto; transform-origin: 0% 0%; background-color: #8b5cf6; }

/* P9: Full CSS Transforms 2 §2 composition order */
.p9-c1 {
  translate: 18px 14px;
  rotate: 20deg;
  scale: 1.25 1;
  offset-path: path("M 10 10 L 90 10");
  offset-distance: 50%;
  offset-rotate: auto;
  transform: translateX(10px);
  background-color: #2563eb;
}
.p9-c2 {
  translate: 12px 20px;
  scale: 1 1.4;
  offset-path: path("M 20 20 L 120 40");
  offset-distance: 60%;
  offset-rotate: reverse;
  transform: rotate(15deg);
  background-color: #10b981;
}
.p9-c3 {
  rotate: -15deg;
  offset-path: path("M 40 60 L 140 60");
  offset-distance: 70%;
  transform: skewX(15deg) translateY(-8px);
  background-color: #ec4899;
}

/* P10: Containing block trapping */
.p10 { display: flex; flex-direction: row; gap: 10px; align-items: flex-start; }
.p10-cb-path {
  width: 76px; height: 70px;
  background: #dbeafe;
  border: 2px solid #2563eb;
  border-radius: 6px;
  offset-path: path("M 40 38 L 56 46");
  offset-distance: 50%;
  offset-rotate: 0deg;
}
.p10-cb-pos {
  width: 76px; height: 70px;
  background: #dcfce7;
  border: 2px solid #10b981;
  border-radius: 6px;
  offset-position: 12px 16px;
}
.p10-fixed { position: fixed; top: 8px; left: 8px; width: 22px; height: 18px; background: #ef4444; border-radius: 3px; }
.p10-abs   { position: absolute; bottom: 8px; right: 8px; width: 22px; height: 18px; background: #f59e0b; border-radius: 3px; }

/* P11: Paused & fractional @keyframes + @supports matrix */
.p11 { display: flex; flex-direction: row; gap: 8px; }
.p11-anim-box { position: relative; width: 104px; height: 88px; background: #f1f5f9; border-radius: 4px; }
@keyframes m8q-kf-arc {
  from { offset-distance: 0%;   offset-rotate: 0deg; }
  to   { offset-distance: 100%; offset-rotate: 90deg; }
}
.p11-kf25 { offset-path: path("M 14 20 L 90 20"); animation: m8q-kf-arc 1s linear -0.25s paused both; background-color: #2563eb; }
.p11-kf75 { offset-path: path("M 14 48 L 90 48"); animation: m8q-kf-arc 1s linear -0.75s paused both; background-color: #10b981; }
.p11-frac { offset-path: path("M 14 74 L 90 74"); animation: m8q-kf-arc 10ms linear 0ms 1.4 forwards; background-color: #f59e0b; }
.p11-sup-grid {
  width: 62px; height: 88px;
  display: grid;
  grid-template-columns: 1fr 1fr;
  gap: 5px;
  align-content: center;
}
.sdot { width: 24px; height: 16px; border-radius: 4px; background-color: #3b82f6; }
@supports (offset-path: ray(45deg at 20% 30% contain)) { .s1 { background-color: #10b981; } }
@supports (offset: 20px 30px) { .s2 { background-color: #10b981; } }
@supports (offset-rotate: reverse 30deg) { .s3 { background-color: #10b981; } }
@supports (offset-path: circle(30px) border-box) { .s4 { background-color: #10b981; } }
@supports (offset-path: path(evenodd, "M 0 0 L 10 0")) { .s5 { background-color: #10b981; } }
@supports (offset-rotate: 0) { .s6 { background-color: #10b981; } }
@supports (offset-path: margin-box) { .s7 { background-color: #10b981; } }
@supports (offset-distance: auto) { .s8 { background-color: #10b981; } }
CSS

cat "$TASK/tw_out.css" "$TASK/base.css" > "$TASK/oracle.css"

cat > "$TASK/oracle.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body>
<div class="stage">
  <div class="panel p1"><div class="track">
    <div class="arrow p1-0"></div><div class="arrow p1-25"></div><div class="arrow p1-50"></div>
    <div class="arrow p1-75"></div><div class="arrow p1-100"></div>
    <div class="pin p1-neg"></div><div class="pin p1-over"></div>
  </div></div>
  <div class="panel p2"><div class="track">
    <div class="arrow p2-10"></div><div class="arrow p2-40"></div>
    <div class="arrow p2-125"></div><div class="arrow p2-neg15"></div>
  </div></div>
  <div class="panel p3"><div class="track">
    <div class="arrow p3-0"></div><div class="arrow p3-90"></div><div class="arrow p3-contain"></div>
    <div class="arrow p3-sides"></div><div class="arrow p3-ccorner"></div><div class="arrow p3-fside"></div>
  </div></div>
  <div class="panel p4"><div class="track-pad">
    <div class="arrow p4-bbox"></div><div class="arrow p4-cbox"></div>
    <div class="arrow p4-over"></div><div class="arrow p4-pos"></div>
  </div></div>
  <div class="panel p5"><div class="track">
    <div class="arrow p5-c0"></div><div class="arrow p5-c25"></div><div class="arrow p5-c50"></div>
    <div class="arrow p5-c75"></div><div class="arrow p5-e15"></div><div class="arrow p5-e65"></div>
  </div></div>
  <div class="panel p6"><div class="track-round">
    <div class="arrow p6-inset"></div><div class="arrow p6-poly"></div>
    <div class="arrow p6-cbox0"></div><div class="arrow p6-cbox40"></div>
  </div></div>
  <div class="panel p7"><div class="track">
    <div class="arrow p7-auto"></div><div class="arrow p7-rev"></div><div class="arrow p7-auto45"></div>
    <div class="arrow p7-fix0"></div><div class="arrow p7-fix90"></div>
  </div></div>
  <div class="panel p8"><div class="track">
    <div class="arrow p8-tl"></div><div class="arrow p8-br"></div>
    <div class="arrow p8-ctr"></div><div class="arrow p8-auto-orig"></div>
  </div></div>
  <div class="panel p9"><div class="track">
    <div class="arrow p9-c1"></div><div class="arrow p9-c2"></div><div class="arrow p9-c3"></div>
  </div></div>
  <div class="panel p10">
    <div class="p10-cb-path"><div class="p10-fixed"></div><div class="p10-abs"></div></div>
    <div class="p10-cb-pos"><div class="p10-fixed"></div><div class="p10-abs"></div></div>
  </div>
  <div class="panel p11">
    <div class="p11-anim-box">
      <div class="arrow p11-kf25"></div><div class="arrow p11-kf75"></div><div class="arrow p11-frac"></div>
    </div>
    <div class="p11-sup-grid">
      <div class="sdot s1"></div><div class="sdot s2"></div><div class="sdot s3"></div><div class="sdot s4"></div>
      <div class="sdot s5"></div><div class="sdot s6"></div><div class="sdot s7"></div><div class="sdot s8"></div>
    </div>
  </div>
  <div class="panel p12">
    <div class="relative w-[174px] h-[88px] bg-slate-100 rounded">
      <div class="absolute top-0 left-0 w-[22px] h-[10px] bg-blue-600 border-r-[5px] border-r-amber-300 rounded-sm [offset-path:path('M_16_70_C_54_12,118_12,156_70')] [offset-distance:20%]"></div>
      <div class="absolute top-0 left-0 w-[22px] h-[10px] bg-emerald-500 border-r-[5px] border-r-slate-900 rounded-sm [offset-path:path('M_16_70_C_54_12,118_12,156_70')] [offset-distance:78%]"></div>
      <div class="absolute top-0 left-0 w-[22px] h-[10px] bg-rose-500 border-r-[5px] border-r-amber-200 rounded-sm [offset:ray(90deg_closest-side)_70%_reverse]"></div>
      <div class="absolute top-0 left-0 w-[22px] h-[10px] bg-violet-600 border-r-[5px] border-r-amber-200 rounded-sm [offset-path:circle(26px)] [offset-distance:35%] [offset-rotate:auto_30deg] [offset-anchor:0%_0%]"></div>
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
  "$L/tests/css_m8q_motion_path_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK" "$FONTS_DIR" "$TASK/lakeport.png"

CHROME_TMP="$HOME/.cache/lakeport/tasks/t"
mkdir -p "$CHROME_TMP"
TMPDIR="$CHROME_TMP" "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --window-size=640,480 --force-device-scale-factor=2 --virtual-time-budget=500 \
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
    ("p1-path-cubic",     (16,  12,  208, 118), 2.0),
    ("p2-path-closed",    (224, 12,  416, 118), 2.0),
    ("p3-ray-sizes",      (432, 12,  624, 118), 2.0),
    ("p4-ray-box-pos",    (16,  130, 208, 236), 2.0),
    ("p5-circle-ellipse", (224, 130, 416, 236), 2.0),
    ("p6-inset-poly-box", (432, 130, 624, 236), 2.0),
    ("p7-rotate-modes",   (16,  248, 208, 354), 2.0),
    ("p8-anchor-origin",  (224, 248, 416, 354), 2.0),
    ("p9-compose-order",  (432, 248, 624, 354), 2.0),
    ("p10-cb-fixed-abs",  (16,  366, 208, 472), 2.0),
    ("p11-kf-supports",   (224, 366, 416, 472), 2.0),
    ("p12-tailwind-v4",   (432, 366, 624, 472), 2.0),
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
