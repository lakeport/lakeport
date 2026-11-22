#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M8N_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m8n-scroll-anim-v1/oracle}"
CLI="${M8N_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
mkdir -p "$TASK/build" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$TASK/tw_in.html" <<'HTML'
<div class="[timeline-scope:--tw-p12]">
  <div class="w-[36px] h-[16px] rounded bg-emerald-500 mt-[8px] ml-[8px] [animation-name:p12-tw] [animation-duration:auto] [animation-timing-function:linear] [animation-fill-mode:both] [animation-timeline:--tw-p12]"></div>
  <div class="w-[172px] h-[34px] mt-[6px] ml-[8px] overflow-y-auto rounded bg-slate-100 [scrollbar-width:none] [scroll-timeline-name:--tw-p12] [scroll-timeline-axis:block]">
    <div class="h-[100px]"></div>
    <div class="w-[36px] h-[16px] rounded bg-sky-500 mt-[9px] ml-[8px] [animation-name:p12-tw] [animation-duration:auto] [animation-timing-function:linear] [animation-fill-mode:both] [animation-timeline:scroll()]"></div>
    <div class="h-[109px]"></div>
  </div>
  <div class="w-[172px] h-[30px] mt-[6px] ml-[8px] overflow-y-auto rounded bg-slate-100 [scrollbar-width:none]">
    <div class="h-[40px]"></div>
    <div class="w-[36px] h-[16px] rounded bg-amber-500 ml-[8px] [animation-name:p12-tw] [animation-duration:auto] [animation-timing-function:linear] [animation-fill-mode:both] [animation-timeline:view()] [animation-range:entry_10%_exit_90%]"></div>
    <div class="h-[60px]"></div>
  </div>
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
}

/* Shared keyframes */
@keyframes slide-120 {
  from { transform: translateX(0px); background-color: #ef4444; }
  to   { transform: translateX(120px); background-color: #10b981; }
}
@keyframes slide-100-fade {
  from { transform: translateX(0px); opacity: 0.25; background-color: #6366f1; }
  to   { transform: translateX(100px); opacity: 1.0; background-color: #0ea5e9; }
}
@keyframes slide-96 {
  from { transform: translateX(0px); background-color: #f59e0b; }
  to   { transform: translateX(96px); background-color: #0ea5e9; }
}
@keyframes bg-tint {
  from { background-color: #e2e8f0; }
  to   { background-color: #bae6fd; }
}
@keyframes p12-tw {
  from { transform: translateX(0px); }
  to   { transform: translateX(120px); }
}

.sc {
  overflow-y: auto;
  overflow-x: hidden;
  scrollbar-width: none;
  background: #f1f5f9;
  border-radius: 4px;
}
.sc-h {
  overflow-x: auto;
  overflow-y: hidden;
  scrollbar-width: none;
  display: flex;
  flex-direction: row;
  background: #f1f5f9;
  border-radius: 4px;
}
.bar {
  width: 36px;
  height: 16px;
  border-radius: 4px;
  background: #334155;
}
.sp-80  { height: 80px; flex-shrink: 0; }
.sp-100 { height: 100px; flex-shrink: 0; }
.sp-120 { height: 120px; flex-shrink: 0; }
.sp-160 { height: 160px; flex-shrink: 0; }
.sp-200 { height: 200px; flex-shrink: 0; }
.sp-240 { height: 240px; flex-shrink: 0; }
.sp-300 { height: 300px; flex-shrink: 0; }
.sp-320 { height: 320px; flex-shrink: 0; }
.hsp-180 { width: 180px; height: 80px; flex-shrink: 0; }
.hsp-240 { width: 240px; height: 80px; flex-shrink: 0; }

/* P1: scroll(nearest block) at 25% and 75% */
.p1-sc1, .p1-sc2 { width: 174px; height: 40px; margin-left: 8px; margin-top: 8px; }
.p1-b1 {
  margin-top: 12px; margin-left: 8px;
  animation: slide-120 auto linear both;
  animation-timeline: scroll(nearest block);
}
.p1-b2 {
  margin-top: 12px; margin-left: 8px;
  animation: slide-100-fade auto linear both;
  animation-timeline: scroll(nearest y);
}

/* P2: scroll(nearest inline), scroll(nearest x), scroll(self inline) */
.p2-sc {
  width: 174px; height: 84px; margin: 10px 8px 0 8px;
  animation: bg-tint auto linear both;
  animation-timeline: scroll(self inline);
}
.p2-col { width: 154px; height: 84px; flex-shrink: 0; padding: 14px 8px 0 8px; }
.p2-inl {
  animation: slide-100-fade auto linear both;
  animation-timeline: scroll(nearest inline);
}
.p2-x {
  margin-top: 14px;
  animation: slide-96 auto linear both;
  animation-timeline: scroll(nearest x);
}

/* P3: view() cover vs contain on short subject */
.p3-sc1, .p3-sc2 { width: 174px; height: 40px; margin-left: 8px; margin-top: 8px; }
.p3-cov {
  width: 36px; height: 24px; margin-left: 8px; border-radius: 4px;
  animation: slide-120 auto linear both;
  animation-timeline: view();
  animation-range: cover;
}
.p3-con {
  width: 36px; height: 24px; margin-left: 8px; border-radius: 4px;
  animation: slide-96 auto linear both;
  animation-timeline: view();
  animation-range: contain;
}

/* P4: view() entry & exit */
.p4-sc1, .p4-sc2 { width: 174px; height: 40px; margin-left: 8px; margin-top: 8px; }
.p4-ent {
  width: 36px; height: 24px; margin-left: 8px; border-radius: 4px;
  animation: slide-100-fade auto linear both;
  animation-timeline: view();
  animation-range: entry;
}
.p4-ext {
  width: 36px; height: 24px; margin-left: 8px; border-radius: 4px;
  animation: slide-120 auto linear both;
  animation-timeline: view();
  animation-range: exit;
}

/* P5: view() tall subject (h=120 > clientH=80) entry-crossing, exit-crossing, contain */
.p5-row { display: flex; flex-direction: row; gap: 6px; padding: 12px 8px 0 8px; }
.p5-sc  { width: 54px; height: 80px; }
@keyframes tall-slide {
  from { transform: translateX(0px); background-color: #f43f5e; }
  to   { transform: translateX(28px); background-color: #10b981; }
}
.p5-tall-ec {
  width: 20px; height: 120px; margin-left: 3px; border-radius: 4px;
  animation: tall-slide auto linear both;
  animation-timeline: view();
  animation-range: entry-crossing;
}
.p5-tall-xc {
  width: 20px; height: 120px; margin-left: 3px; border-radius: 4px;
  animation: tall-slide auto linear both;
  animation-timeline: view();
  animation-range: exit-crossing;
}
.p5-tall-cn {
  width: 20px; height: 120px; margin-left: 3px; border-radius: 4px;
  animation: tall-slide auto linear both;
  animation-timeline: view();
  animation-range: contain;
}

/* P6: view(block 16px 8px) vs view(block auto 8px) + scroll-padding-top: 16px */
.p6-sc1 { width: 174px; height: 40px; margin-left: 8px; margin-top: 8px; }
.p6-sc2 { width: 174px; height: 40px; margin-left: 8px; margin-top: 8px; scroll-padding-top: 16px; }
.p6-ins {
  width: 36px; height: 20px; margin-left: 8px; border-radius: 4px;
  animation: slide-120 auto linear both;
  animation-timeline: view(block 16px 8px);
  animation-range: cover;
}
.p6-auto {
  width: 36px; height: 20px; margin-left: 8px; border-radius: 4px;
  animation: slide-120 auto linear both;
  animation-timeline: view(block auto 8px);
  animation-range: cover;
}

/* P7: Named scroll-timeline across nested scroller */
.p7-outer {
  width: 174px; height: 84px; margin: 10px 8px 0 8px;
  scroll-timeline: --p7-outer block;
}
.p7-inner {
  width: 158px; height: 44px; margin-left: 8px; background: #e2e8f0;
}
.p7-use-outer {
  height: 14px; margin-left: 6px; margin-top: 6px;
  animation: slide-100-fade auto linear both;
  animation-timeline: --p7-outer;
}
.p7-use-inner {
  height: 14px; margin-left: 6px; margin-top: 4px;
  animation: slide-96 auto linear both;
  animation-timeline: scroll(nearest block);
}

/* P8: timeline-scope hoisting descendant scroll-timeline & view-timeline */
.p8 { timeline-scope: --p8-sc, --p8-vt; }
.p8-bar-sc {
  margin: 8px 0 0 8px;
  animation: slide-120 auto linear both;
  animation-timeline: --p8-sc;
}
.p8-bar-vt {
  margin: 6px 0 0 8px;
  animation: slide-96 auto linear both;
  animation-timeline: --p8-vt;
  animation-range: cover;
}
.p8-sc-row { display: flex; flex-direction: row; gap: 8px; margin: 8px 0 0 8px; }
.p8-sc-src { width: 83px; height: 40px; scroll-timeline: --p8-sc block; }
.p8-vt-wrap { width: 83px; height: 40px; }
.p8-vt-src { width: 40px; height: 20px; margin-left: 8px; background: #94a3b8; border-radius: 3px; view-timeline: --p8-vt block; }

/* P9: animation-range offsets (px, %, entry..exit) */
.p9 { timeline-scope: --p9-sc, --p9-vt; }
.p9-b-px {
  height: 14px; margin: 7px 0 0 8px;
  animation: slide-120 auto linear both;
  animation-timeline: --p9-sc;
  animation-range: 40px 160px;
}
.p9-b-pct {
  height: 14px; margin: 5px 0 0 8px;
  animation: slide-120 auto linear both;
  animation-timeline: --p9-sc;
  animation-range: 25% 75%;
}
.p9-b-v {
  height: 14px; margin: 5px 0 0 8px;
  animation: slide-96 auto linear both;
  animation-timeline: --p9-vt;
  animation-range: entry 20% exit 80%;
}
.p9-sc-src { position: absolute; left: 8px; top: 62px; width: 82px; height: 34px; scroll-timeline: --p9-sc block; }
.p9-vt-wrap { position: absolute; left: 98px; top: 62px; width: 82px; height: 34px; }
.p9-vt-src { width: 32px; height: 20px; margin-left: 8px; background: #94a3b8; border-radius: 3px; view-timeline: --p9-vt block; }

/* P10: fill-mode (none before range -> rose base!), reverse, 2 alternate, steps(4, end) */
.p10 { timeline-scope: --p10-sc; }
.p10-none {
  height: 14px; margin: 7px 0 0 8px;
  background-color: #f43f5e; transform: translateX(18px);
  animation: slide-120 auto linear none;
  animation-timeline: --p10-sc;
  animation-range: 50% 100%;
}
.p10-rev {
  height: 14px; margin: 5px 0 0 8px;
  animation: slide-120 auto linear reverse both;
  animation-timeline: --p10-sc;
}
.p10-alt {
  height: 14px; margin: 5px 0 0 8px;
  animation: slide-120 auto linear 2 alternate both;
  animation-timeline: --p10-sc;
}
.p10-steps {
  height: 14px; margin: 5px 0 0 8px;
  animation: slide-96 auto steps(4, end) both;
  animation-timeline: --p10-sc;
}
.p10-src { position: absolute; left: 168px; top: 62px; width: 16px; height: 40px; opacity: 0; scroll-timeline: --p10-sc block; }

/* P11: Inactive timelines + @supports dots */
.p11 { timeline-scope: --p11-dup; }
.p11-none {
  height: 16px; margin: 10px 0 0 8px;
  background-color: #8b5cf6; transform: translateX(24px);
  animation: slide-120 auto linear both;
  animation-timeline: none;
}
.p11-dup {
  height: 16px; margin: 8px 0 0 8px;
  background-color: #f97316; transform: translateX(48px);
  animation: slide-120 auto linear both;
  animation-timeline: --p11-dup;
}
.p11-dup-src { position: absolute; left: 170px; top: 10px; width: 12px; height: 30px; opacity: 0; scroll-timeline: --p11-dup block; }
.p11-dots {
  display: flex; flex-direction: row; gap: 8px;
  margin: 18px 0 0 12px;
}
.dot { width: 20px; height: 20px; border-radius: 10px; background: #ef4444; }
.s-bad { background: #10b981; }
@supports (animation-timeline: scroll(nearest block)) { .s-scroll { background: #10b981; } }
@supports (animation-timeline: view(inline 10px 20px)) { .s-view { background: #10b981; } }
@supports (animation-duration: auto) { .s-auto { background: #10b981; } }
@supports (animation-range: entry 10% exit 90%) { .s-range { background: #10b981; } }
@supports (timeline-scope: --a, --b) { .s-scope { background: #10b981; } }
@supports (timeline-scope: all) { .s-bad { background: #ef4444; } }
CSS

cat "$TASK/tw_out.css" "$TASK/base.css" > "$TASK/oracle.css"

cat > "$TASK/oracle.html" <<HTML
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body>
<div class="stage">
  <div class="panel p1">
    <div class="sc p1-sc1" id="n101"><div class="sp-100"></div><div class="bar p1-b1"></div><div class="sp-320"></div></div>
    <div class="sc p1-sc2" id="n105"><div class="sp-300"></div><div class="bar p1-b2"></div><div class="sp-120"></div></div>
  </div>
  <div class="panel p2">
    <div class="sc-h p2-sc" id="n111">
      <div class="hsp-240"></div>
      <div class="p2-col"><div class="bar p2-inl"></div><div class="bar p2-x"></div></div>
      <div class="hsp-180"></div>
    </div>
  </div>
  <div class="panel p3">
    <div class="sc p3-sc1" id="n121"><div class="sp-100"></div><div class="p3-cov"></div><div class="sp-200"></div></div>
    <div class="sc p3-sc2" id="n125"><div class="sp-100"></div><div class="p3-con"></div><div class="sp-200"></div></div>
  </div>
  <div class="panel p4">
    <div class="sc p4-sc1" id="n131"><div class="sp-100"></div><div class="p4-ent"></div><div class="sp-200"></div></div>
    <div class="sc p4-sc2" id="n135"><div class="sp-100"></div><div class="p4-ext"></div><div class="sp-200"></div></div>
  </div>
  <div class="panel p5">
    <div class="p5-row">
      <div class="sc p5-sc" id="n142"><div class="sp-100"></div><div class="p5-tall-ec"></div><div class="sp-200"></div></div>
      <div class="sc p5-sc" id="n146"><div class="sp-100"></div><div class="p5-tall-xc"></div><div class="sp-200"></div></div>
      <div class="sc p5-sc" id="n150"><div class="sp-100"></div><div class="p5-tall-cn"></div><div class="sp-200"></div></div>
    </div>
  </div>
  <div class="panel p6">
    <div class="sc p6-sc1" id="n161"><div class="sp-100"></div><div class="p6-ins"></div><div class="sp-200"></div></div>
    <div class="sc p6-sc2" id="n165"><div class="sp-100"></div><div class="p6-auto"></div><div class="sp-200"></div></div>
  </div>
  <div class="panel p7">
    <div class="sc p7-outer" id="n171">
      <div class="sp-120"></div>
      <div class="sc p7-inner" id="n173">
        <div class="sp-100"></div>
        <div class="bar p7-use-outer"></div>
        <div class="bar p7-use-inner"></div>
        <div class="sp-100"></div>
      </div>
      <div class="sp-160"></div>
    </div>
  </div>
  <div class="panel p8">
    <div class="bar p8-bar-sc"></div>
    <div class="bar p8-bar-vt"></div>
    <div class="p8-sc-row">
      <div class="sc p8-sc-src" id="n184"><div class="sp-240"></div></div>
      <div class="sc p8-vt-wrap" id="n186"><div class="sp-80"></div><div class="p8-vt-src"></div><div class="sp-120"></div></div>
    </div>
  </div>
  <div class="panel p9">
    <div class="bar p9-b-px"></div>
    <div class="bar p9-b-pct"></div>
    <div class="bar p9-b-v"></div>
    <div class="sc p9-sc-src" id="n194"><div class="sp-240"></div></div>
    <div class="sc p9-vt-wrap" id="n196"><div class="sp-80"></div><div class="p9-vt-src"></div><div class="sp-120"></div></div>
  </div>
  <div class="panel p10">
    <div class="bar p10-none"></div>
    <div class="bar p10-rev"></div>
    <div class="bar p10-alt"></div>
    <div class="bar p10-steps"></div>
    <div class="sc p10-src" id="n205"><div class="sp-240"></div></div>
  </div>
  <div class="panel p11">
    <div class="bar p11-none"></div>
    <div class="bar p11-dup"></div>
    <div class="sc p11-dup-src" id="n213"><div class="sp-200"></div></div>
    <div class="sc p11-dup-src" id="n215"><div class="sp-200"></div></div>
    <div class="p11-dots">
      <div class="dot s-scroll"></div>
      <div class="dot s-view"></div>
      <div class="dot s-auto"></div>
      <div class="dot s-range"></div>
      <div class="dot s-scope"></div>
      <div class="dot s-bad"></div>
    </div>
  </div>
  <div class="panel p12 [timeline-scope:--tw-p12]">
    <div class="w-[36px] h-[16px] rounded bg-emerald-500 mt-[8px] ml-[8px] [animation-name:p12-tw] [animation-duration:auto] [animation-timing-function:linear] [animation-fill-mode:both] [animation-timeline:--tw-p12]"></div>
    <div class="w-[172px] h-[34px] mt-[6px] ml-[8px] overflow-y-auto rounded bg-slate-100 [scrollbar-width:none] [scroll-timeline-name:--tw-p12] [scroll-timeline-axis:block]" id="n232">
      <div class="h-[100px]"></div>
      <div class="w-[36px] h-[16px] rounded bg-sky-500 mt-[9px] ml-[8px] [animation-name:p12-tw] [animation-duration:auto] [animation-timing-function:linear] [animation-fill-mode:both] [animation-timeline:scroll()]"></div>
      <div class="h-[109px]"></div>
    </div>
    <div class="w-[172px] h-[30px] mt-[6px] ml-[8px] overflow-y-auto rounded bg-slate-100 [scrollbar-width:none]" id="n236">
      <div class="h-[40px]"></div>
      <div class="w-[36px] h-[16px] rounded bg-amber-500 ml-[8px] [animation-name:p12-tw] [animation-duration:auto] [animation-timing-function:linear] [animation-fill-mode:both] [animation-timeline:view()] [animation-range:entry_10%_exit_90%]"></div>
      <div class="h-[60px]"></div>
    </div>
  </div>
</div>
<script>
const scrolls = [
  ['n101', 0, 100], ['n105', 0, 300], ['n111', 240, 0],
  ['n121', 0, 88],  ['n125', 0, 92],
  ['n131', 0, 72],  ['n135', 0, 112],
  ['n142', 0, 80],  ['n146', 0, 160], ['n150', 0, 120],
  ['n161', 0, 90],  ['n165', 0, 90],
  ['n171', 0, 120], ['n173', 0, 100],
  ['n184', 0, 150], ['n186', 0, 75],
  ['n194', 0, 120], ['n196', 0, 70],
  ['n205', 0, 75],
  ['n213', 0, 100], ['n215', 0, 100],
  ['n232', 0, 100], ['n236', 0, 33],
];
for (const [id, x, y] of scrolls) {
  const el = document.getElementById(id);
  el.scrollLeft = x;
  el.scrollTop = y;
}
void document.body.offsetHeight;
</script>
</body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

mapfile -t GTK_FLAGS < <(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig freetype2 | tr ' ' '\n' | sed '/^$/d')

cc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all \
  -Wall -Wextra -Werror -Wno-unused-function \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m8n_scroll_anim_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK" "$FONTS_DIR" "$TASK/lakeport.png"

TMPDIR=/tmp "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --window-size=640,480 --force-device-scale-factor=2 --virtual-time-budget=500 \
  --screenshot="$TASK/chrome.png" "file://$TASK/oracle.html" 2>"$TASK/chrome.err"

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
    ("p1-scroll-block",   (16,  12,  208, 118), 2.0),
    ("p2-scroll-inline",  (224, 12,  416, 118), 2.0),
    ("p3-view-cov-con",   (432, 12,  624, 118), 2.0),
    ("p4-view-ent-ext",   (16,  130, 208, 236), 2.0),
    ("p5-view-tall-crs",  (224, 130, 416, 236), 2.0),
    ("p6-view-inset",     (432, 130, 624, 236), 2.0),
    ("p7-named-scroll",   (16,  248, 208, 354), 2.0),
    ("p8-timeline-scope", (224, 248, 416, 354), 2.0),
    ("p9-range-offsets",  (432, 248, 624, 354), 2.0),
    ("p10-fill-dir-iter", (16,  366, 208, 472), 2.0),
    ("p11-inactive-supp", (224, 366, 416, 472), 2.0),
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
