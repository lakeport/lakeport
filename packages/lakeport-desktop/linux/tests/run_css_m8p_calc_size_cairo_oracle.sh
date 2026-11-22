#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M8P_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m8p-calc-size-v1/oracle}"
CLI="${M8P_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
mkdir -p "$TASK/build" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$TASK/tw_in.html" <<'HTML'
<div class="flex flex-col gap-[6px] [interpolate-size:allow-keywords]">
  <div class="h-[calc-size(auto,size_+_12px)] bg-blue-600 rounded"><div class="h-[12px]"></div></div>
  <div class="w-[calc-size(max-content,size*1.5)] h-[16px] bg-emerald-500 rounded"><div class="w-[60px] h-[16px]"></div></div>
  <div class="w-[stretch] mx-[14px] h-[16px] bg-amber-500 rounded"></div>
  <div class="flex"><div class="basis-[calc-size(content,size_+_24px)] h-[16px] bg-indigo-500 rounded"><div class="w-[48px] h-[16px]"></div></div></div>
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
.chip { display: inline-block; height: 12px; vertical-align: top; }
.c28 { width: 28px; }
.c36 { width: 36px; }
.c50 { width: 50px; }

/* P1: calc-size(auto, ...) + box-sizing (border-box vs content-box) */
.p1 { display: block; }
.p1-b { height: 16px; border-radius: 4px; margin-bottom: 6px; }
.p1-half { width: calc-size(auto, size * 0.5); background-color: #2563eb; }
.p1-cbox {
  box-sizing: content-box;
  padding: 0 10px;
  border: 2px solid #047857;
  height: 12px;
  width: calc-size(auto, size * 0.5);
  background-color: #10b981;
}
.p1-bbox {
  box-sizing: border-box;
  padding: 0 10px;
  border: 2px solid #b45309;
  width: calc-size(auto, size * 0.5);
  background-color: #f59e0b;
}
.p1-sub { width: calc-size(auto, size - 24px); background-color: #8b5cf6; margin-bottom: 0; }

/* P2: calc-size(min-content | max-content | fit-content, ...) */
.p2 { display: block; font-size: 0; }
.p2-b { height: 16px; border-radius: 4px; margin-bottom: 6px; overflow: hidden; }
.p2-min { width: calc-size(min-content, size + 24px); background-color: #ef4444; }
.p2-max { width: calc-size(max-content, size + 24px); background-color: #0ea5e9; }
.p2-fit { width: calc-size(fit-content, size * 1.5); background-color: #10b981; }
.p2-max-half { width: calc-size(max-content, size * 0.75 + 20px); background-color: #f97316; margin-bottom: 0; }

/* P3: Nested calc-size(), any, <length>, <percentage> bases */
.p3 { display: block; font-size: 0; }
.p3-b { height: 16px; border-radius: 4px; margin-bottom: 6px; }
.p3-nest { width: calc-size(calc-size(max-content, size + 20px), size * 1.5); background-color: #ec4899; }
.p3-any  { width: calc-size(any, 118px); background-color: #14b8a6; }
.p3-len  { width: calc-size(44px, size * 2 + 12px); background-color: #3b82f6; }
.p3-pct  { width: calc-size(50%, size + 20px); background-color: #a855f7; margin-bottom: 0; }

/* P4: width: stretch, height: stretch, calc-size(stretch, ...) */
.p4 { display: block; }
.p4-w-stretch {
  width: stretch;
  margin-inline: 14px;
  height: 16px;
  border-radius: 4px;
  background-color: #2563eb;
  margin-bottom: 6px;
}
.p4-w-cs-stretch {
  width: calc-size(stretch, size * 0.75);
  margin-inline: 10px;
  height: 16px;
  border-radius: 4px;
  background-color: #10b981;
  margin-bottom: 6px;
}
.p4-h-host {
  width: 100%;
  height: 44px;
  background-color: #e2e8f0;
  border-radius: 4px;
  overflow: hidden;
}
.p4-h-stretch {
  width: 80px;
  height: stretch;
  margin-block: 6px;
  margin-inline: 12px;
  border-radius: 4px;
  background-color: #f59e0b;
}

/* P5: height: calc-size(auto, ...), content-box, indefinite % fallback */
.p5 { display: flex; flex-direction: row; align-items: flex-start; gap: 10px; }
.p5-col { width: 48px; border-radius: 4px; overflow: hidden; }
.p5-h-plus { height: calc-size(auto, size + 24px); background-color: #3b82f6; }
.p5-in36 { height: 36px; }
.p5-h-cbox {
  box-sizing: content-box;
  padding: 8px 0;
  height: calc-size(auto, size * 1.25);
  background-color: #10b981;
}
.p5-in40 { height: 40px; }
.p5-h-indef { height: calc-size(50%, size + 20px); background-color: #f97316; }
.p5-in48 { height: 48px; }

/* P6: min-width, max-width, max-height with calc-size() */
.p6 { display: block; font-size: 0; }
.p6-minw {
  width: 30px;
  min-width: calc-size(max-content, size + 40px);
  height: 16px;
  border-radius: 4px;
  background-color: #2563eb;
  margin-bottom: 6px;
}
.p6-maxw {
  width: 160px;
  max-width: calc-size(max-content, size + 16px);
  height: 16px;
  border-radius: 4px;
  background-color: #10b981;
  margin-bottom: 6px;
}
.p6-maxh {
  width: 120px;
  max-height: calc-size(fit-content, size * 0.5);
  border-radius: 4px;
  background-color: #8b5cf6;
  overflow: hidden;
}
.p6-in24 { height: 24px; }

/* P7: flex-basis: content & flex-basis: calc-size(...) */
.p7 { display: flex; flex-direction: column; gap: 10px; font-size: 0; }
.p7-row { display: flex; flex-direction: row; gap: 8px; }
.p7-fb-content {
  width: 12px;
  flex: 0 0 auto;
  flex-basis: content;
  height: 28px;
  border-radius: 4px;
  background-color: #0ea5e9;
}
.p7-fb-cs-plus {
  flex: 0 0 auto;
  flex-basis: calc-size(content, size + 36px);
  height: 28px;
  border-radius: 4px;
  background-color: #ec4899;
}
.p7-fb-cs-stretch {
  flex: 0 0 auto;
  flex-basis: calc-size(stretch, size * 0.75);
  height: 28px;
  border-radius: 4px;
  background-color: #f59e0b;
}

/* P8: Grid, inline-block, and position: absolute with calc-size() */
.p8 { display: block; font-size: 0; }
.p8-grid {
  display: grid;
  grid-template-columns: 1fr;
  margin-bottom: 6px;
}
.p8-grid-item {
  width: calc-size(auto, size * 0.75);
  height: 16px;
  border-radius: 4px;
  background-color: #2563eb;
}
.p8-ib {
  display: inline-block;
  width: calc-size(auto, size + 30px);
  height: 16px;
  border-radius: 4px;
  background-color: #10b981;
  margin-bottom: 6px;
}
.p8-abs-host {
  position: relative;
  width: 100%;
  height: 44px;
  background-color: #e2e8f0;
  border-radius: 4px;
}
.p8-abs-item {
  position: absolute;
  inset-inline: 12px;
  inset-block: 6px;
  width: calc-size(auto, size * 0.5);
  height: calc-size(auto, size * 0.75);
  border-radius: 4px;
  background-color: #ef4444;
}

/* P9: interpolate-size: allow-keywords vs numeric-only @keyframes (0px -> auto) */
@keyframes m8p-h-auto {
  from { height: 0px; }
  to   { height: auto; }
}
@keyframes m8p-h-cs {
  from { height: 0px; }
  to   { height: calc-size(auto, size); }
}
.is-allow { interpolate-size: allow-keywords; }
.p9 { display: flex; flex-direction: row; gap: 10px; align-items: flex-start; }
.p9-group { display: flex; flex-direction: row; gap: 6px; align-items: flex-start; }
.p9-bar { width: 26px; overflow: hidden; border-radius: 4px; }
.p9-fill { height: 80px; background-color: #2563eb; }
.p9-fill-num { height: 80px; background-color: #ef4444; }
.p9-a25 { animation: m8p-h-auto 1s linear -0.25s paused both; }
.p9-a50 { animation: m8p-h-auto 1s linear -0.50s paused both; }
.p9-a75 { animation: m8p-h-auto 1s linear -0.75s paused both; }
.p9-n25 { interpolate-size: numeric-only; animation: m8p-h-auto 1s linear -0.25s paused both; }
.p9-n75 { interpolate-size: numeric-only; animation: m8p-h-auto 1s linear -0.75s paused both; }

/* P10: 0px -> calc-size(auto, size) under numeric-only + inheritance/reset */
.p10 { display: flex; flex-direction: row; gap: 10px; align-items: flex-start; }
.p10-row { display: flex; flex-direction: row; gap: 6px; align-items: flex-start; }
.p10-bar { width: 26px; overflow: hidden; border-radius: 4px; }
.p10-fill-cs  { height: 80px; background-color: #10b981; }
.p10-fill-inh { height: 80px; background-color: #8b5cf6; }
.p10-fill-rst { height: 80px; background-color: #f59e0b; }
.p10-cs25  { interpolate-size: numeric-only; animation: m8p-h-cs 1s linear -0.25s paused both; }
.p10-cs50  { interpolate-size: numeric-only; animation: m8p-h-cs 1s linear -0.50s paused both; }
.p10-cs75  { interpolate-size: numeric-only; animation: m8p-h-cs 1s linear -0.75s paused both; }
.p10-inh50 { animation: m8p-h-auto 1s linear -0.50s paused both; }
.p10-rst25 { interpolate-size: numeric-only; animation: m8p-h-auto 1s linear -0.25s paused both; }

/* P11: 8 @supports status dots (all green when matching Chrome 159) */
.p11-grid {
  display: grid;
  grid-template-columns: repeat(4, 34px);
  grid-template-rows: repeat(2, 34px);
  gap: 10px;
  padding: 5px 4px;
}
.dot { border-radius: 8px; background-color: #ef4444; }
.s5, .s6, .s7, .s8 { background-color: #10b981; }
@supports (interpolate-size: allow-keywords) { .s1 { background-color: #10b981; } }
@supports (height: calc-size(auto, size)) { .s2 { background-color: #10b981; } }
@supports (width: stretch) { .s3 { background-color: #10b981; } }
@supports (flex-basis: content) { .s4 { background-color: #10b981; } }
@supports (margin-left: calc-size(auto, size)) { .s5 { background-color: #ef4444; } }
@supports (max-width: calc-size(auto, size)) { .s6 { background-color: #ef4444; } }
@supports (width: calc-size(any, size)) { .s7 { background-color: #ef4444; } }
@supports (flex: 1 0 calc-size(auto, size)) { .s8 { background-color: #ef4444; } }

/* P12: Live Tailwind v4.3.5 utilities */
.p12 { padding: 8px; }
CSS

cat "$TASK/tw_out.css" "$TASK/base.css" > "$TASK/oracle.css"

cat > "$TASK/oracle.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body>
<div class="stage">
  <div class="panel p1">
    <div class="p1-b p1-half"></div>
    <div class="p1-b p1-cbox"></div>
    <div class="p1-b p1-bbox"></div>
    <div class="p1-b p1-sub"></div>
  </div>
  <div class="panel p2">
    <div class="p2-b p2-min"><div class="chip c36"></div><div class="chip c28"></div></div>
    <div class="p2-b p2-max"><div class="chip c36"></div><div class="chip c28"></div></div>
    <div class="p2-b p2-fit"><div class="chip c36"></div><div class="chip c28"></div></div>
    <div class="p2-b p2-max-half"><div class="chip c50"></div><div class="chip c50"></div></div>
  </div>
  <div class="panel p3">
    <div class="p3-b p3-nest"><div class="chip c50"></div></div>
    <div class="p3-b p3-any"></div>
    <div class="p3-b p3-len"></div>
    <div class="p3-b p3-pct"></div>
  </div>
  <div class="panel p4">
    <div class="p4-w-stretch"></div>
    <div class="p4-w-cs-stretch"></div>
    <div class="p4-h-host"><div class="p4-h-stretch"></div></div>
  </div>
  <div class="panel p5">
    <div class="p5-col p5-h-plus"><div class="p5-in36"></div></div>
    <div class="p5-col p5-h-cbox"><div class="p5-in40"></div></div>
    <div class="p5-col p5-h-indef"><div class="p5-in48"></div></div>
  </div>
  <div class="panel p6">
    <div class="p6-minw"><div class="chip c50"></div></div>
    <div class="p6-maxw"><div class="chip c50"></div><div class="chip c50"></div></div>
    <div class="p6-maxh"><div class="p6-in24"></div><div class="p6-in24"></div></div>
  </div>
  <div class="panel p7">
    <div class="p7-row">
      <div class="p7-fb-content"><div class="chip c36"></div></div>
      <div class="p7-fb-cs-plus"><div class="chip c36"></div></div>
    </div>
    <div class="p7-row">
      <div class="p7-fb-cs-stretch"></div>
    </div>
  </div>
  <div class="panel p8">
    <div class="p8-grid"><div class="p8-grid-item"></div></div>
    <div class="p8-ib"><div class="chip c50"></div></div>
    <div class="p8-abs-host"><div class="p8-abs-item"></div></div>
  </div>
  <div class="panel p9">
    <div class="p9-group is-allow">
      <div class="p9-bar p9-a25"><div class="p9-fill"></div></div>
      <div class="p9-bar p9-a50"><div class="p9-fill"></div></div>
      <div class="p9-bar p9-a75"><div class="p9-fill"></div></div>
    </div>
    <div class="p9-group">
      <div class="p9-bar p9-n25"><div class="p9-fill-num"></div></div>
      <div class="p9-bar p9-n75"><div class="p9-fill-num"></div></div>
    </div>
  </div>
  <div class="panel p10">
    <div class="p10-row">
      <div class="p10-bar p10-cs25"><div class="p10-fill-cs"></div></div>
      <div class="p10-bar p10-cs50"><div class="p10-fill-cs"></div></div>
      <div class="p10-bar p10-cs75"><div class="p10-fill-cs"></div></div>
    </div>
    <div class="p10-row is-allow">
      <div class="p10-bar p10-inh50"><div class="p10-fill-inh"></div></div>
      <div class="p10-bar p10-rst25"><div class="p10-fill-rst"></div></div>
    </div>
  </div>
  <div class="panel p11">
    <div class="p11-grid">
      <div class="dot s1"></div>
      <div class="dot s2"></div>
      <div class="dot s3"></div>
      <div class="dot s4"></div>
      <div class="dot s5"></div>
      <div class="dot s6"></div>
      <div class="dot s7"></div>
      <div class="dot s8"></div>
    </div>
  </div>
  <div class="panel p12">
    <div class="flex flex-col gap-[6px] [interpolate-size:allow-keywords]">
      <div class="h-[calc-size(auto,size_+_12px)] bg-blue-600 rounded"><div class="h-[12px]"></div></div>
      <div class="w-[calc-size(max-content,size*1.5)] h-[16px] bg-emerald-500 rounded"><div class="w-[60px] h-[16px]"></div></div>
      <div class="w-[stretch] mx-[14px] h-[16px] bg-amber-500 rounded"></div>
      <div class="flex"><div class="basis-[calc-size(content,size_+_24px)] h-[16px] bg-indigo-500 rounded"><div class="w-[48px] h-[16px]"></div></div></div>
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
  "$L/tests/css_m8p_calc_size_cairo_oracle_test.c" \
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
    ("p1-cs-auto-box",    (16,  12,  208, 118), 2.0),
    ("p2-cs-intrinsics",  (224, 12,  416, 118), 2.0),
    ("p3-cs-nest-any",    (432, 12,  624, 118), 2.0),
    ("p4-stretch",        (16,  130, 208, 236), 2.0),
    ("p5-cs-height",      (224, 130, 416, 236), 2.0),
    ("p6-cs-minmax",      (432, 130, 624, 236), 2.0),
    ("p7-flex-basis",     (16,  248, 208, 354), 2.0),
    ("p8-grid-ib-abs",    (224, 248, 416, 354), 2.0),
    ("p9-interp-kf",      (432, 248, 624, 354), 2.0),
    ("p10-cs-kf-inh",     (16,  366, 208, 472), 2.0),
    ("p11-supports-m8p",  (224, 366, 416, 472), 2.0),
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
