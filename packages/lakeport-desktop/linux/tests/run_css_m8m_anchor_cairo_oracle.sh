#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M8M_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m8m-anchor-v1/oracle}"
CLI="${M8M_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
mkdir -p "$TASK/build" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$TASK/tw_in.html" <<'HTML'
<div class="w-12 h-6 bg-slate-700 rounded mt-10 ml-14 [anchor-name:--tw]"></div>
<div class="absolute [position-anchor:--tw] [position-area:top] w-14 h-4 bg-emerald-500 rounded"></div>
<div class="absolute [position-anchor:--tw] [left:calc(anchor(right)+6px)] [top:anchor(top)] [height:anchor-size(height)] w-10 bg-sky-500 rounded"></div>
<div class="absolute [position-anchor:--tw] [position-area:bottom] w-16 h-4 bg-amber-500 rounded"></div>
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

/* P1: anchor() sides + calc() + explicit anchor name + percentage */
.p1-anc {
  anchor-name: --a1;
  margin-top: 34px;
  margin-left: 56px;
  width: 48px;
  height: 24px;
  background-color: #334155;
  border-radius: 4px;
}
.p1-t1 {
  position: absolute;
  position-anchor: --a1;
  left: calc(anchor(right) + 8px);
  top: anchor(top);
  width: 28px;
  height: 24px;
  background-color: #10b981;
  border-radius: 4px;
}
.p1-t2 {
  position: absolute;
  right: calc(anchor(--a1 left) + 8px);
  bottom: anchor(--a1 bottom);
  width: 28px;
  height: 16px;
  background-color: #0ea5e9;
  border-radius: 4px;
}
.p1-t3 {
  position: absolute;
  position-anchor: --a1;
  left: anchor(25%);
  top: calc(anchor(bottom) + 6px);
  width: 36px;
  height: 14px;
  background-color: #f59e0b;
  border-radius: 4px;
}

/* P2: anchor-size() + calc() + cross-axis + missing fallback */
.p2-anc {
  anchor-name: --a2;
  margin-top: 12px;
  margin-left: 14px;
  width: 64px;
  height: 26px;
  background-color: #334155;
  border-radius: 4px;
}
.p2-t1 {
  position: absolute;
  position-anchor: --a2;
  left: anchor(left);
  top: calc(anchor(bottom) + 6px);
  width: anchor-size(width);
  height: calc(anchor-size(height) - 8px);
  background-color: #8b5cf6;
  border-radius: 4px;
}
.p2-t2 {
  position: absolute;
  position-anchor: --a2;
  left: calc(anchor(right) + 10px);
  top: anchor(top);
  width: calc(anchor-size(height) + 14px);
  height: calc(anchor-size(width) * 0.75);
  background-color: #f43f5e;
  border-radius: 4px;
}
.p2-t3 {
  position: absolute;
  left: anchor(--missing right, 14px);
  top: 72px;
  width: anchor-size(--missing width, 52px);
  height: 16px;
  background-color: #14b8a6;
  border-radius: 4px;
}

/* P3: position-area 3x3 IMCB grid */
.p3-anc {
  anchor-name: --a3;
  margin-top: 38px;
  margin-left: 70px;
  width: 48px;
  height: 26px;
  background-color: #334155;
  border-radius: 4px;
}
.p3-t1 {
  position: absolute;
  position-anchor: --a3;
  position-area: top;
  width: 30px;
  height: 18px;
  background-color: #10b981;
  border-radius: 4px;
}
.p3-t2 {
  position: absolute;
  position-anchor: --a3;
  position-area: bottom span-right;
  width: 72px;
  height: 18px;
  background-color: #0ea5e9;
  border-radius: 4px;
}
.p3-t3 {
  position: absolute;
  position-anchor: --a3;
  position-area: left;
  width: 32px;
  height: 20px;
  background-color: #f59e0b;
  border-radius: 4px;
}
.p3-t4 {
  position: absolute;
  position-anchor: --a3;
  position-area: top right;
  width: 26px;
  height: 16px;
  background-color: #f43f5e;
  border-radius: 4px;
}

/* P4: anchor-center alignment + safe clamping + place-self */
.p4-anc1 {
  position: absolute;
  left: 72px;
  top: 12px;
  width: 44px;
  height: 22px;
  anchor-name: --a4a;
  background-color: #334155;
  border-radius: 4px;
}
.p4-t1 {
  position: absolute;
  position-anchor: --a4a;
  top: calc(anchor(bottom) + 6px);
  justify-self: anchor-center;
  width: 80px;
  height: 16px;
  background-color: #10b981;
  border-radius: 4px;
}
.p4-badge {
  position: absolute;
  position-anchor: --a4a;
  place-self: anchor-center;
  width: 18px;
  height: 10px;
  background-color: #fbbf24;
  border-radius: 2px;
}
.p4-anc2 {
  position: absolute;
  left: 8px;
  top: 72px;
  width: 20px;
  height: 18px;
  anchor-name: --a4b;
  background-color: #334155;
  border-radius: 4px;
}
.p4-t2 {
  position: absolute;
  position-anchor: --a4b;
  bottom: calc(anchor(top) + 4px);
  justify-self: anchor-center;
  width: 76px;
  height: 14px;
  background-color: #f43f5e;
  border-radius: 4px;
}

/* P5: position-try-fallbacks: flip-block & flip-inline */
.p5-anc1 {
  position: absolute;
  left: 16px;
  top: 72px;
  width: 52px;
  height: 22px;
  anchor-name: --a5a;
  background-color: #334155;
  border-radius: 4px;
}
.p5-t1 {
  position: absolute;
  position-anchor: --a5a;
  position-area: bottom;
  position-try-fallbacks: flip-block;
  width: 52px;
  height: 24px;
  background-color: #10b981;
  border-radius: 4px;
}
.p5-anc2 {
  position: absolute;
  left: 132px;
  top: 38px;
  width: 44px;
  height: 24px;
  anchor-name: --a5b;
  background-color: #334155;
  border-radius: 4px;
}
.p5-t2 {
  position: absolute;
  position-anchor: --a5b;
  position-area: right;
  position-try-fallbacks: flip-inline;
  width: 36px;
  height: 24px;
  background-color: #0ea5e9;
  border-radius: 4px;
}

/* P6: position-try-fallbacks: flip-block flip-inline, <position-area>, flip-start */
.p6-anc1 {
  position: absolute;
  left: 124px;
  top: 68px;
  width: 46px;
  height: 22px;
  anchor-name: --a6a;
  background-color: #334155;
  border-radius: 4px;
}
.p6-t1 {
  position: absolute;
  position-anchor: --a6a;
  position-area: bottom right;
  position-try-fallbacks: flip-block flip-inline;
  width: 36px;
  height: 24px;
  background-color: #8b5cf6;
  border-radius: 4px;
}
.p6-t2 {
  position: absolute;
  position-anchor: --a6a;
  position-area: bottom;
  position-try-fallbacks: right, left;
  width: 46px;
  height: 22px;
  background-color: #f59e0b;
  border-radius: 4px;
}
.p6-anc2 {
  position: absolute;
  left: 10px;
  top: 10px;
  width: 22px;
  height: 44px;
  anchor-name: --a6b;
  background-color: #334155;
  border-radius: 4px;
}
.p6-t3 {
  position: absolute;
  position-anchor: --a6b;
  top: anchor(bottom);
  left: anchor(left);
  width: 24px;
  height: 58px;
  position-try-fallbacks: flip-start;
  background-color: #f43f5e;
  border-radius: 4px;
}

/* P7: position-try-order (most-height, most-width) + position-try shorthand */
.p7-anc {
  position: absolute;
  left: 46px;
  top: 22px;
  width: 44px;
  height: 22px;
  anchor-name: --a7;
  background-color: #334155;
  border-radius: 4px;
}
.p7-t1 {
  position: absolute;
  position-anchor: --a7;
  position-area: top;
  width: 44px;
  height: 18px;
  position-try: most-height flip-block;
  background-color: #10b981;
  border-radius: 4px;
}
.p7-t2 {
  position: absolute;
  position-anchor: --a7;
  position-area: left;
  width: 36px;
  height: 22px;
  position-try: most-width flip-inline;
  background-color: #0ea5e9;
  border-radius: 4px;
}

/* P8: position-visibility (no-overflow + anchors-visible) */
.p8-anc1 {
  position: absolute;
  left: 12px;
  top: 76px;
  width: 44px;
  height: 18px;
  anchor-name: --a8a;
  background-color: #334155;
  border-radius: 4px;
}
.p8-t1-hide {
  position: absolute;
  position-anchor: --a8a;
  position-area: bottom;
  width: 44px;
  height: 24px;
  position-visibility: no-overflow;
  background-color: #f43f5e;
  border-radius: 4px;
}
.p8-t2-show {
  position: absolute;
  position-anchor: --a8a;
  position-area: top;
  width: 44px;
  height: 18px;
  position-visibility: no-overflow;
  background-color: #10b981;
  border-radius: 4px;
}
.p8-clip {
  position: absolute;
  left: 92px;
  top: 10px;
  width: 86px;
  height: 40px;
  overflow: hidden;
  border: 1px solid #94a3b8;
  border-radius: 4px;
}
.p8-anc-vis {
  margin-top: 8px;
  margin-left: 10px;
  width: 32px;
  height: 16px;
  anchor-name: --a8v;
  background-color: #334155;
  border-radius: 3px;
}
.p8-anc-out {
  margin-top: 32px;
  margin-left: 10px;
  width: 32px;
  height: 16px;
  anchor-name: --a8o;
  background-color: #ef4444;
  border-radius: 3px;
}
.p8-t3-hide {
  position: absolute;
  position-anchor: --a8o;
  left: anchor(left);
  top: 64px;
  width: 36px;
  height: 24px;
  position-visibility: anchors-visible;
  background-color: #f43f5e;
  border-radius: 4px;
}
.p8-t4-show {
  position: absolute;
  position-anchor: --a8v;
  left: calc(anchor(right) + 4px);
  top: 64px;
  width: 36px;
  height: 24px;
  position-visibility: anchors-visible;
  background-color: #0ea5e9;
  border-radius: 4px;
}

/* P9: anchor-scope isolation + duplicate anchor-name last-wins */
.p9-row {
  display: flex;
  gap: 10px;
  padding: 10px 12px;
}
.p9-card {
  position: relative;
  anchor-scope: --item;
  width: 78px;
  height: 82px;
  border: 1px solid #cbd5e1;
  border-radius: 4px;
}
.p9-anc-a {
  anchor-name: --item;
  margin-top: 10px;
  margin-left: 10px;
  width: 28px;
  height: 18px;
  background-color: #334155;
  border-radius: 3px;
}
.p9-t-a {
  position: absolute;
  position-anchor: --item;
  position-area: bottom;
  width: 28px;
  height: 14px;
  background-color: #10b981;
  border-radius: 3px;
}
.p9-anc-b1 {
  anchor-name: --item;
  margin-top: 8px;
  margin-left: 8px;
  width: 28px;
  height: 14px;
  background-color: #94a3b8;
  border-radius: 3px;
}
.p9-anc-b2 {
  anchor-name: --item;
  margin-top: 8px;
  margin-left: 36px;
  width: 28px;
  height: 14px;
  background-color: #334155;
  border-radius: 3px;
}
.p9-t-b {
  position: absolute;
  position-anchor: --item;
  position-area: bottom;
  width: 28px;
  height: 14px;
  background-color: #0ea5e9;
  border-radius: 3px;
}

/* P10: RTL logical position-area & anchor(start/end) + position: relative anchor */
.p10 {
  direction: rtl;
}
.p10-anc {
  anchor-name: --a10;
  position: relative;
  top: 8px;
  left: 6px;
  margin-top: 22px;
  margin-right: 72px;
  width: 44px;
  height: 22px;
  background-color: #334155;
  border-radius: 4px;
}
.p10-t1 {
  position: absolute;
  position-anchor: --a10;
  position-area: inline-start;
  width: 28px;
  height: 18px;
  background-color: #10b981;
  border-radius: 4px;
}
.p10-t2 {
  position: absolute;
  position-anchor: --a10;
  position-area: inline-end;
  width: 28px;
  height: 18px;
  background-color: #0ea5e9;
  border-radius: 4px;
}
.p10-t3 {
  position: absolute;
  position-anchor: --a10;
  top: calc(anchor(end) + 6px);
  left: anchor(end);
  width: 44px;
  height: 14px;
  background-color: #f59e0b;
  border-radius: 4px;
}

/* P11: Later-in-tree in-flow anchor + OOF chaining + @supports matrix */
.p11-anc {
  anchor-name: --a11;
  margin-top: 14px;
  margin-left: 12px;
  width: 34px;
  height: 20px;
  background-color: #334155;
  border-radius: 4px;
}
.p11-t1 {
  position: absolute;
  position-anchor: --a11;
  anchor-name: --a11-chain;
  left: anchor(left);
  top: calc(anchor(bottom) + 6px);
  width: 34px;
  height: 18px;
  background-color: #10b981;
  border-radius: 4px;
}
.p11-t2 {
  position: absolute;
  position-anchor: --a11-chain;
  left: anchor(left);
  top: calc(anchor(bottom) + 6px);
  width: 34px;
  height: 18px;
  background-color: #0ea5e9;
  border-radius: 4px;
}
.p11-grid {
  position: absolute;
  right: 12px;
  top: 16px;
  display: grid;
  grid-template-columns: repeat(3, 30px);
  gap: 6px;
}
.dot { width: 30px; height: 28px; border-radius: 4px; background-color: #ef4444; }
@supports (anchor-name: --x)                          { .s-aname { background-color: #22c55e; } }
@supports (position-area: top span-right)             { .s-parea { background-color: #22c55e; } }
@supports (position-try-fallbacks: flip-block)        { .s-ptry  { background-color: #22c55e; } }
@supports (position-visibility: anchors-visible)      { .s-pvis  { background-color: #22c55e; } }
@supports (justify-self: anchor-center)               { .s-ac    { background-color: #22c55e; } }
@supports not (width: anchor(right))                  { .s-bad   { background-color: #10b981; } }
CSS

cat "$TASK/tw_out.css" "$TASK/base.css" > "$TASK/oracle.css"

{
  printf '<!doctype html><html><head><meta charset="utf-8"><style>\n'
  cat "$TASK/oracle.css"
  printf '\n</style></head><body>\n'
} > "$TASK/oracle.html"
cat >> "$TASK/oracle.html" <<'HTML'
<div class="stage">
  <div class="panel p1">
    <div class="p1-anc"></div>
    <div class="p1-t1"></div>
    <div class="p1-t2"></div>
    <div class="p1-t3"></div>
  </div>
  <div class="panel p2">
    <div class="p2-anc"></div>
    <div class="p2-t1"></div>
    <div class="p2-t2"></div>
    <div class="p2-t3"></div>
  </div>
  <div class="panel p3">
    <div class="p3-anc"></div>
    <div class="p3-t1"></div>
    <div class="p3-t2"></div>
    <div class="p3-t3"></div>
    <div class="p3-t4"></div>
  </div>
  <div class="panel p4">
    <div class="p4-anc1"></div>
    <div class="p4-t1"></div>
    <div class="p4-badge"></div>
    <div class="p4-anc2"></div>
    <div class="p4-t2"></div>
  </div>
  <div class="panel p5">
    <div class="p5-anc1"></div>
    <div class="p5-t1"></div>
    <div class="p5-anc2"></div>
    <div class="p5-t2"></div>
  </div>
  <div class="panel p6">
    <div class="p6-anc1"></div>
    <div class="p6-t1"></div>
    <div class="p6-t2"></div>
    <div class="p6-anc2"></div>
    <div class="p6-t3"></div>
  </div>
  <div class="panel p7">
    <div class="p7-anc"></div>
    <div class="p7-t1"></div>
    <div class="p7-t2"></div>
  </div>
  <div class="panel p8">
    <div class="p8-anc1"></div>
    <div class="p8-t1-hide"></div>
    <div class="p8-t2-show"></div>
    <div class="p8-clip">
      <div class="p8-anc-vis"></div>
      <div class="p8-anc-out"></div>
    </div>
    <div class="p8-t3-hide"></div>
    <div class="p8-t4-show"></div>
  </div>
  <div class="panel p9">
    <div class="p9-row">
      <div class="p9-card">
        <div class="p9-anc-a"></div>
        <div class="p9-t-a"></div>
      </div>
      <div class="p9-card">
        <div class="p9-anc-b1"></div>
        <div class="p9-anc-b2"></div>
        <div class="p9-t-b"></div>
      </div>
    </div>
  </div>
  <div class="panel p10">
    <div class="p10-anc"></div>
    <div class="p10-t1"></div>
    <div class="p10-t2"></div>
    <div class="p10-t3"></div>
  </div>
  <div class="panel p11">
    <div class="p11-t1"></div>
    <div class="p11-t2"></div>
    <div class="p11-anc"></div>
    <div class="p11-grid">
      <div class="dot s-aname"></div>
      <div class="dot s-parea"></div>
      <div class="dot s-ptry"></div>
      <div class="dot s-pvis"></div>
      <div class="dot s-ac"></div>
      <div class="dot s-bad"></div>
    </div>
  </div>
  <div class="panel p12">
    <div class="w-12 h-6 bg-slate-700 rounded mt-10 ml-14 [anchor-name:--tw]"></div>
    <div class="absolute [position-anchor:--tw] [position-area:top] w-14 h-4 bg-emerald-500 rounded"></div>
    <div class="absolute [position-anchor:--tw] [left:calc(anchor(right)+6px)] [top:anchor(top)] [height:anchor-size(height)] w-10 bg-sky-500 rounded"></div>
    <div class="absolute [position-anchor:--tw] [position-area:bottom] w-16 h-4 bg-amber-500 rounded"></div>
  </div>
</div>
</body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

mapfile -t GTK_FLAGS < <(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig freetype2 | tr ' ' '\n' | sed '/^$/d')

cc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all \
  -Wall -Wextra -Werror -Wno-unused-function \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m8m_anchor_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK" "$FONTS_DIR" "$TASK/lakeport.png"

TMPDIR=/tmp "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --window-size=640,480 --force-device-scale-factor=2 \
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
    ("p1-anchor-fn",     (16,  12,  208, 118), 2.0),
    ("p2-anchor-size",   (224, 12,  416, 118), 2.0),
    ("p3-pos-area",      (432, 12,  624, 118), 2.0),
    ("p4-anchor-center", (16,  130, 208, 236), 2.0),
    ("p5-flip-blk-inl",  (224, 130, 416, 236), 2.0),
    ("p6-flip-area-st",  (432, 130, 624, 236), 2.0),
    ("p7-try-order",     (16,  248, 208, 354), 2.0),
    ("p8-pos-vis",       (224, 248, 416, 354), 2.0),
    ("p9-anchor-scope",  (432, 248, 624, 354), 2.0),
    ("p10-rtl-rel",      (16,  366, 208, 472), 2.0),
    ("p11-chain-supp",   (224, 366, 416, 472), 2.0),
    ("p12-tailwind-v4",  (432, 366, 624, 472), 2.0),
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
