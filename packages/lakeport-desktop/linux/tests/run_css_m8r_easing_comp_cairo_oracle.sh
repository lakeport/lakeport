#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M8R_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m8r-easing-comp-v1/oracle}"
CLI="${M8R_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
mkdir -p "$TASK/build" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$TASK/tw_in.html" <<'HTML'
<div class="relative w-[174px] h-[88px] bg-slate-100 rounded">
  <div class="absolute top-[10px] left-[10px] w-[28px] h-[16px] bg-blue-600 rounded-sm [animation-composition:add] [animation-timing-function:linear(0,1.4_50%,1)]"></div>
  <div class="absolute top-[36px] left-[10px] w-[28px] h-[16px] bg-emerald-500 rounded-sm [animation-composition:add,add]"></div>
  <div class="absolute top-[62px] left-[10px] w-[36px] h-[16px] bg-rose-500 rounded-sm ease-[linear(0,0.4_25%,1)] [animation-composition:accumulate]"></div>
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
.bar {
  position: absolute;
  left: 10px;
  width: 24px;
  height: 14px;
  border-radius: 3px;
  background-color: #2563eb;
}
.dot {
  position: absolute;
  left: 12px;
  width: 14px;
  height: 14px;
  border-radius: 7px;
  background-color: #2563eb;
}
.box {
  position: absolute;
  top: 10px;
  left: 10px;
  width: 28px;
  height: 16px;
  border-radius: 3px;
  background-color: #2563eb;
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
.badge {
  position: absolute;
  bottom: 6px;
  width: 24px;
  height: 10px;
  border-radius: 3px;
  background-color: #3b82f6;
}

/* Keyframes */
@keyframes kf-slide-80 {
  0%   { transform: translateX(0px); }
  100% { transform: translateX(80px); }
}
@keyframes kf-w-20-120 {
  0%   { width: 20px; }
  100% { width: 120px; }
}
@keyframes kf-perkf-lin {
  0%   { transform: translateX(0px); animation-timing-function: linear(0, 1.4 50%, 1); }
  50%  { transform: translateX(70px); animation-timing-function: linear(0, 0.15 70%, 1); }
  100% { transform: translateX(140px); }
}
@keyframes kf-tx20 {
  0%   { transform: translateX(20px); }
  100% { transform: translateX(20px); }
}
@keyframes kf-tx40 {
  0%   { transform: translateX(40px); }
  100% { transform: translateX(40px); }
}
@keyframes kf-ty24 {
  0%   { transform: translateY(24px); }
  100% { transform: translateY(24px); }
}
@keyframes kf-op-add {
  0%   { opacity: 0.45; }
  100% { opacity: 0.45; }
}
@keyframes kf-bg-add {
  0%   { background-color: rgb(180, 70, 50); }
  100% { background-color: rgb(180, 70, 50); }
}
@keyframes kf-sc2 {
  0%   { transform: scaleX(2); }
  100% { transform: scaleX(2); }
}
@keyframes kf-rot20 {
  0%   { transform: rotate(20deg); }
  100% { transform: rotate(20deg); }
}
@keyframes kf-perstop-comp {
  0%   { transform: translateX(50px); animation-composition: add; }
  100% { transform: translateX(50px); animation-composition: replace; }
}
@keyframes kf-w30 {
  0%   { width: 30px; }
  100% { width: 30px; }
}
@keyframes kf-h18 {
  0%   { height: 18px; }
  100% { height: 18px; }
}
@keyframes kf-od60 {
  0%   { offset-distance: 0%; }
  100% { offset-distance: 60%; }
}

/* P1: linear() bounce overshoot: linear(0, 1.35 45%, 0.9 75%, 1) */
.p1-a { top: 8px;  background-color: #2563eb; animation: kf-slide-80 1000ms linear(0, 1.35 45%, 0.9 75%, 1) -200ms 1 normal both paused; }
.p1-b { top: 28px; background-color: #10b981; animation: kf-slide-80 1000ms linear(0, 1.35 45%, 0.9 75%, 1) -450ms 1 normal both paused; }
.p1-c { top: 48px; background-color: #f59e0b; animation: kf-slide-80 1000ms linear(0, 1.35 45%, 0.9 75%, 1) -750ms 1 normal both paused; }
.p1-d { top: 68px; background-color: #ec4899; animation: kf-slide-80 1000ms linear(0, 1.35 45%, 0.9 75%, 1) -1000ms 1 normal both paused; }

/* P2: double-pct flat plateau + non-monotonic clamping */
.p2-a { top: 8px;  background-color: #2563eb; animation: kf-slide-80 1000ms linear(0, 0.5 25% 75%, 1) -350ms 1 normal both paused; }
.p2-b { top: 28px; background-color: #0ea5e9; animation: kf-slide-80 1000ms linear(0, 0.5 25% 75%, 1) -700ms 1 normal both paused; }
.p2-c { top: 48px; background-color: #f59e0b; animation: kf-slide-80 1000ms linear(0, 0.3 65%, 0.8 40%, 1) -500ms 1 normal both paused; }
.p2-d { top: 68px; background-color: #8b5cf6; animation: kf-slide-80 1000ms linear(0, 0.3 65%, 0.8 40%, 1) -650ms 1 normal both paused; }

/* P3: undershoot sizing clamp (0px) vs negative transform allowed */
.p3-w-pos   { top: 10px; background-color: #10b981; animation: kf-w-20-120 1000ms linear(0, -0.5 50%, 1) -800ms 1 normal both paused; }
.p3-w-clamp { top: 36px; background-color: #ef4444; animation: kf-w-20-120 1000ms linear(0, -0.5 50%, 1) -500ms 1 normal both paused; }
.p3-tx-neg  { top: 62px; left: 70px; background-color: #2563eb; animation: kf-slide-80 1000ms linear(0, -0.5 50%, 1) -500ms 1 normal both paused; }

/* P4: per-keyframe linear() */
.p4-a { top: 8px;  background-color: #2563eb; animation: kf-perkf-lin 1000ms linear -125ms 1 normal both paused; }
.p4-b { top: 28px; background-color: #10b981; animation: kf-perkf-lin 1000ms linear -250ms 1 normal both paused; }
.p4-c { top: 48px; background-color: #f59e0b; animation: kf-perkf-lin 1000ms linear -750ms 1 normal both paused; }
.p4-d { top: 68px; background-color: #ec4899; animation: kf-perkf-lin 1000ms linear -850ms 1 normal both paused; }

/* P5: animation-composition: add (matrix post-mul + opacity + opaque bg) */
.p5-mat {
  top: 10px; width: 30px; background-color: #2563eb;
  transform-origin: 0% 0%;
  transform: translateX(12px) scaleX(1.5);
  animation: kf-tx20 1000ms linear 0s 1 normal both paused;
  animation-composition: add;
}
.p5-op {
  top: 36px; width: 120px; background-color: #10b981;
  opacity: 0.3;
  animation: kf-op-add 1000ms linear 0s 1 normal both paused;
  animation-composition: add;
}
.p5-bg {
  top: 62px; width: 120px; background-color: rgb(40, 80, 160);
  animation: kf-bg-add 1000ms linear 0s 1 normal both paused;
  animation-composition: add;
}

/* P6: add vs accumulate (scale & rotate) */
.p6-add-sc {
  top: 10px; width: 40px; background-color: #2563eb;
  transform-origin: 0% 0%;
  transform: scaleX(1.5);
  animation: kf-sc2 1000ms linear 0s 1 normal both paused;
  animation-composition: add;
}
.p6-acc-sc {
  top: 34px; width: 40px; background-color: #10b981;
  transform-origin: 0% 0%;
  transform: scaleX(1.5);
  animation: kf-sc2 1000ms linear 0s 1 normal both paused;
  animation-composition: accumulate;
}
.p6-acc-rot {
  top: 56px; left: 50px; width: 56px; height: 12px; background-color: #f59e0b;
  transform: rotate(15deg);
  animation: kf-rot20 1000ms linear 0s 1 normal both paused;
  animation-composition: accumulate;
}

/* P7: Per-keyframe animation-composition */
.p7-0 {
  top: 10px; background-color: #2563eb;
  transform: translateX(30px);
  animation: kf-perstop-comp 1000ms linear 0s 1 normal both paused;
}
.p7-50 {
  top: 36px; background-color: #10b981;
  transform: translateX(30px);
  animation: kf-perstop-comp 1000ms linear -500ms 1 normal both paused;
}
.p7-100 {
  top: 62px; background-color: #ec4899;
  transform: translateX(30px);
  animation: kf-perstop-comp 1000ms linear -1000ms 1 normal both paused;
}

/* P8: Multi-animation stacking */
.p8-stack3 {
  background-color: rgb(40, 80, 160);
  transform: translateX(10px);
  animation-name: kf-tx40, kf-ty24, kf-bg-add;
  animation-duration: 1000ms;
  animation-fill-mode: both;
  animation-play-state: paused;
  animation-composition: add;
}
.p8-repwin {
  top: 10px; left: 10px; background-color: #f59e0b;
  transform: translateX(40px);
  animation-name: kf-tx40, kf-ty24;
  animation-duration: 1000ms;
  animation-fill-mode: both;
  animation-play-state: paused;
  animation-composition: add, replace;
}
.p8-size {
  top: 44px; left: 90px; width: 40px; height: 16px; background-color: #8b5cf6;
  animation-name: kf-w30, kf-h18;
  animation-duration: 1000ms;
  animation-fill-mode: both;
  animation-play-state: paused;
  animation-composition: add;
}

/* P9: animation-name: none, k + modulo cycling */
.p9-none {
  top: 14px; background-color: #2563eb;
  transform: translateX(20px);
  animation-name: none, kf-slide-80;
  animation-duration: 500ms, 1000ms;
  animation-delay: 0s, -500ms;
  animation-timing-function: ease, linear;
  animation-fill-mode: both;
  animation-play-state: paused;
  animation-composition: replace, add;
}
.p9-cycle {
  top: 48px; background-color: rgb(40, 80, 160);
  transform: translateX(20px);
  animation-name: kf-tx20, kf-tx40, kf-bg-add;
  animation-duration: 1000ms;
  animation-fill-mode: both;
  animation-play-state: paused;
  animation-composition: add, replace;
}

/* P10: animation shorthand preserves animation-composition + multi-shorthand */
.p10-pres {
  top: 14px; background-color: #10b981;
  transform: translateX(25px);
  animation-composition: add;
  animation: kf-slide-80 1000ms linear(0, 1) -500ms 1 normal both paused;
}
.p10-multi {
  top: 40px; background-color: #ec4899;
  transform: translateX(20px);
  animation-composition: add, add;
  animation: kf-tx40 1000ms linear(0, 1) 0s 1 normal both paused,
             kf-ty24 1000ms linear 0s 1 normal both paused;
}

/* P11: Motion path + linear() + add + @supports badges */
.p11-m1 {
  background-color: #2563eb;
  offset-path: path("M 14 58 C 52 10, 120 10, 158 58");
  offset-distance: 15%;
  animation: kf-od60 1000ms linear(0, 1.25 50%, 1) -250ms 1 normal both paused;
  animation-composition: add;
}
.p11-m2 {
  background-color: #10b981;
  offset-path: path("M 14 58 C 52 10, 120 10, 158 58");
  offset-distance: 15%;
  animation: kf-od60 1000ms linear(0, 1.25 50%, 1) -500ms 1 normal both paused;
  animation-composition: add;
}
.p11-s1 { left: 10px; }
.p11-s2 { left: 42px; }
.p11-s3 { left: 74px; }
.p11-s4 { left: 106px; }
@supports (animation-timing-function: linear(0, 0.5 25% 75%, 1)) { .p11-s1 { background-color: #10b981; } }
@supports (animation-composition: replace, add, accumulate)      { .p11-s2 { background-color: #10b981; } }
@supports (animation-timing-function: linear(0))                 { .p11-s3 { background-color: #ef4444; } }
@supports (animation-composition: invalid)                       { .p11-s4 { background-color: #ef4444; } }

/* P12: Tailwind v4.3.5 companions (keyframes/timing driven by TW arbitrary properties) */
.p12-tw1 {
  transform: translateX(15px);
  animation-name: kf-slide-80;
  animation-duration: 1000ms;
  animation-delay: -500ms;
  animation-fill-mode: both;
  animation-play-state: paused;
}
.p12-tw2 {
  transform: translateX(10px);
  animation-name: kf-tx40, kf-ty24;
  animation-duration: 1000ms;
  animation-fill-mode: both;
  animation-play-state: paused;
}
.p12-tw3 {
  transform-origin: 0% 0%;
  transform: scaleX(1.5);
  animation-name: kf-sc2;
  animation-duration: 1000ms;
  animation-fill-mode: both;
  animation-play-state: paused;
}
CSS

cat "$TASK/base.css" "$TASK/tw_out.css" > "$TASK/oracle.css"

cat > "$TASK/oracle.html" <<HTML
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body>
<div class="stage">
  <div class="panel p1"><div class="track">
    <div class="bar p1-a"></div><div class="bar p1-b"></div><div class="bar p1-c"></div><div class="bar p1-d"></div>
  </div></div>
  <div class="panel p2"><div class="track">
    <div class="bar p2-a"></div><div class="bar p2-b"></div><div class="bar p2-c"></div><div class="bar p2-d"></div>
  </div></div>
  <div class="panel p3"><div class="track">
    <div class="bar p3-w-pos"></div><div class="bar p3-w-clamp"></div><div class="bar p3-tx-neg"></div>
  </div></div>
  <div class="panel p4"><div class="track">
    <div class="dot p4-a"></div><div class="dot p4-b"></div><div class="dot p4-c"></div><div class="dot p4-d"></div>
  </div></div>
  <div class="panel p5"><div class="track">
    <div class="bar p5-mat"></div><div class="bar p5-op"></div><div class="bar p5-bg"></div>
  </div></div>
  <div class="panel p6"><div class="track">
    <div class="bar p6-add-sc"></div><div class="bar p6-acc-sc"></div><div class="bar p6-acc-rot"></div>
  </div></div>
  <div class="panel p7"><div class="track">
    <div class="bar p7-0"></div><div class="bar p7-50"></div><div class="bar p7-100"></div>
  </div></div>
  <div class="panel p8"><div class="track">
    <div class="box p8-stack3"></div><div class="box p8-repwin"></div><div class="box p8-size"></div>
  </div></div>
  <div class="panel p9"><div class="track">
    <div class="bar p9-none"></div><div class="bar p9-cycle"></div>
  </div></div>
  <div class="panel p10"><div class="track">
    <div class="bar p10-pres"></div><div class="bar p10-multi"></div>
  </div></div>
  <div class="panel p11"><div class="track">
    <div class="arrow p11-m1"></div><div class="arrow p11-m2"></div>
    <div class="badge p11-s1"></div><div class="badge p11-s2"></div><div class="badge p11-s3"></div><div class="badge p11-s4"></div>
  </div></div>
  <div class="panel p12">
    <div class="relative w-[174px] h-[88px] bg-slate-100 rounded">
      <div class="absolute top-[10px] left-[10px] w-[28px] h-[16px] bg-blue-600 rounded-sm [animation-composition:add] [animation-timing-function:linear(0,1.4_50%,1)] p12-tw1"></div>
      <div class="absolute top-[36px] left-[10px] w-[28px] h-[16px] bg-emerald-500 rounded-sm [animation-composition:add,add] p12-tw2"></div>
      <div class="absolute top-[62px] left-[10px] w-[36px] h-[16px] bg-rose-500 rounded-sm ease-[linear(0,0.4_25%,1)] [animation-composition:accumulate] p12-tw3"></div>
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
  "$L/tests/css_m8r_easing_comp_cairo_oracle_test.c" \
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
    ("p1-linear-bounce",  (16,  12,  208, 118), 2.0),
    ("p2-plateau-clamp",  (224, 12,  416, 118), 2.0),
    ("p3-undershoot",     (432, 12,  624, 118), 2.0),
    ("p4-perkf-linear",   (16,  130, 208, 236), 2.0),
    ("p5-comp-add",       (224, 130, 416, 236), 2.0),
    ("p6-add-vs-accum",   (432, 130, 624, 236), 2.0),
    ("p7-perstop-comp",   (16,  248, 208, 354), 2.0),
    ("p8-stacking",       (224, 248, 416, 354), 2.0),
    ("p9-none-cycling",   (432, 248, 624, 354), 2.0),
    ("p10-shorthand",     (16,  366, 208, 472), 2.0),
    ("p11-motion-sup",    (224, 366, 416, 472), 2.0),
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
