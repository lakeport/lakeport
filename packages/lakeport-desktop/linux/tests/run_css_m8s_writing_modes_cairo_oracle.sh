#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M8S_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m8s-writing-modes-v1/oracle}"
CLI="${M8S_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
mkdir -p "$TASK/build" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$TASK/tw_in.html" <<'HTML'
<div class="relative w-[174px] h-[88px] bg-slate-100 rounded">
  <div class="absolute top-[6px] left-[6px] h-[76px] bg-slate-200 p-[4px] [writing-mode:vertical-rl]">
    <div class="w-[22px] h-[36px] bg-blue-600 border-s-4 border-amber-400 rounded-ss-md"></div>
    <div class="w-[22px] h-[36px] ms-[8px] bg-emerald-500 rounded-sm"></div>
  </div>
  <div class="absolute top-[6px] left-[76px] w-[42px] h-[76px] bg-slate-200 p-[4px] [writing-mode:vertical-lr]">
    <div class="w-[14px] h-[44px] bg-rose-500 border-e-4 border-sky-400"></div>
  </div>
  <div class="absolute top-[6px] left-[126px] w-[42px] h-[76px] bg-slate-200 p-[4px] [writing-mode:sideways-lr]">
    <div class="w-[16px] h-[40px] bg-violet-600 border-s-4 border-amber-400"></div>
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
  padding: 8px;
}
.track {
  position: relative;
  width: 174px;
  height: 88px;
  background: #f1f5f9;
  border-radius: 4px;
}

/* P1: Logical properties across horizontal-tb, vertical-rl, vertical-lr */
.p1-htb, .p1-vrl, .p1-vlr {
  position: absolute;
  top: 6px;
  inline-size: 64px;
  block-size: 38px;
  padding-inline-start: 10px;
  padding-block-start: 6px;
  border-inline-start: 5px solid #f59e0b;
  border-block-start: 5px solid #ef4444;
  border-start-start-radius: 10px;
  background-color: #dbeafe;
}
.p1-htb { left: 6px; writing-mode: horizontal-tb; }
.p1-vrl { left: 78px; writing-mode: vertical-rl; }
.p1-vlr { left: 124px; writing-mode: vertical-lr; }
.p1-in  { inline-size: 20px; block-size: 14px; background-color: #2563eb; }

/* P2: Logical properties in vertical-rl + RTL & sideways-lr + LTR/RTL */
.p2-vrl-rtl, .p2-slr-ltr, .p2-slr-rtl {
  position: absolute;
  top: 6px;
  width: 48px;
  height: 76px;
  background-color: #e2e8f0;
  border-inline-start: 5px solid #2563eb;
  border-block-start: 5px solid #10b981;
  border-start-start-radius: 10px;
}
.p2-vrl-rtl { left: 6px;   writing-mode: vertical-rl; direction: rtl; }
.p2-slr-ltr { left: 63px;  writing-mode: sideways-lr; direction: ltr; }
.p2-slr-rtl { left: 120px; writing-mode: sideways-lr; direction: rtl; }
.p2-pin {
  position: absolute;
  inset-inline-start: 6px;
  inset-block-start: 6px;
  inline-size: 18px;
  block-size: 14px;
  background-color: #ec4899;
}

/* P3: Cascade precedence & writing-mode order independence */
@layer low {
  .p3-d { inline-size: 70px; }
}
.p3-a {
  position: absolute; top: 8px; left: 8px;
  writing-mode: vertical-rl;
  inline-size: 70px; block-size: 28px;
  height: 40px; /* overrides inline-size */
  background-color: #2563eb;
}
.p3-b {
  position: absolute; top: 8px; left: 46px;
  writing-mode: vertical-rl;
  width: 60px; height: 50px;
  block-size: 24px; /* overrides width */
  background-color: #10b981;
}
.p3-c {
  position: absolute; top: 8px; left: 82px;
  /* logical props declared BEFORE writing-mode */
  inline-size: 64px; block-size: 26px;
  border-inline-start: 6px solid #f59e0b;
  writing-mode: vertical-rl;
  background-color: #8b5cf6;
}
.p3-d {
  position: absolute; top: 8px; left: 120px;
  writing-mode: vertical-rl;
  block-size: 32px;
  height: 36px; /* unlayered beats @layer low inline-size */
  background-color: #ec4899;
}

/* P4: Vertical block flow & orthogonal auto-width */
.p4-vrl, .p4-vlr {
  position: absolute;
  top: 6px;
  height: 76px;
  width: auto;
  padding: 4px;
  background-color: #cbd5e1;
}
.p4-vrl { left: 8px;  writing-mode: vertical-rl; }
.p4-vlr { left: 96px; writing-mode: vertical-lr; }
.p4-c1 { width: 20px; background-color: #2563eb; }
.p4-c2 { width: 16px; margin-left: 4px; margin-right: 4px; background-color: #10b981; }
.p4-c3 { width: 22px; background-color: #f59e0b; }

/* P5: sideways-rl & sideways-lr block flow + margin-inline: auto vertical centering */
.p5-srl, .p5-slr {
  position: absolute;
  top: 6px;
  width: 76px;
  height: 76px;
  padding: 4px;
  background-color: #cbd5e1;
}
.p5-srl { left: 8px;  writing-mode: sideways-rl; }
.p5-slr { left: 90px; writing-mode: sideways-lr; }
.p5-k1 { width: 24px; height: 34px; margin-inline: auto; background-color: #2563eb; }
.p5-k2 { width: 20px; height: 24px; margin-block-start: 6px; margin-inline: auto; background-color: #ec4899; }

/* P6: Vertical Flex (row, column, row-reverse + space-between) */
.p6-row, .p6-col, .p6-rev {
  position: absolute;
  top: 6px;
  width: 50px;
  height: 76px;
  padding: 4px;
  display: flex;
  writing-mode: vertical-rl;
  background-color: #e2e8f0;
  gap: 6px;
}
.p6-row { left: 6px;   flex-direction: row; }
.p6-col { left: 62px;  flex-direction: column; }
.p6-rev { left: 118px; flex-direction: row-reverse; justify-content: space-between; }
.p6-i1 { width: 16px; height: 22px; background-color: #2563eb; }
.p6-i2 { width: 18px; height: 26px; background-color: #10b981; }

/* P7: Vertical Grid (vertical-rl vs vertical-lr) */
.p7-vrl, .p7-vlr {
  position: absolute;
  top: 6px;
  width: 76px;
  height: 76px;
  padding: 4px;
  display: grid;
  grid-template-columns: 28px 34px;
  grid-template-rows: 24px 30px;
  column-gap: 6px;
  row-gap: 6px;
  background-color: #e2e8f0;
}
.p7-vrl { left: 8px;  writing-mode: vertical-rl; }
.p7-vlr { left: 90px; writing-mode: vertical-lr; }
.p7-g1 { background-color: #2563eb; }
.p7-g2 { background-color: #10b981; }
.p7-g3 { background-color: #f59e0b; }
.p7-g4 { background-color: #ec4899; }

/* P8: Container Queries (inline-size/block-size) & cqi/cqb */
.p8-cq-vrl {
  position: absolute; top: 4px; left: 8px;
  width: 56px; height: 80px;
  writing-mode: vertical-rl;
  container-type: size;
  background-color: #e2e8f0;
}
.p8-cq-htb {
  position: absolute; top: 14px; left: 78px;
  width: 84px; height: 56px;
  writing-mode: horizontal-tb;
  container-type: size;
  background-color: #e2e8f0;
}
.p8-probe {
  inline-size: 50cqi;
  block-size: 50cqb;
  background-color: #94a3b8;
}
@container (inline-size > 70px) and (block-size < 60px) {
  .p8-probe { background-color: #10b981; }
}

/* P9: Vertical text painting (single-line + wrapped vertical-rl & vertical-lr) */
.p9-single, .p9-wrap-vrl, .p9-wrap-vlr {
  position: absolute;
  top: 6px;
  font-family: "DejaVu Sans", sans-serif;
  font-size: 13px;
  line-height: 16px;
  color: #0f172a;
  background-color: #e2e8f0;
}
.p9-single   { left: 6px;   height: 76px; writing-mode: vertical-rl; }
.p9-wrap-vrl { left: 38px;  height: 54px; writing-mode: vertical-rl; }
.p9-wrap-vlr { left: 108px; height: 54px; writing-mode: vertical-lr; }

/* P10: sideways-rl (+90 CW) vs sideways-lr (-90 CCW) text painting */
.p10-srl, .p10-slr {
  position: absolute;
  top: 6px;
  height: 76px;
  padding: 4px;
  font-family: "DejaVu Sans", sans-serif;
  font-size: 14px;
  line-height: 18px;
  color: #0f172a;
  background-color: #e2e8f0;
}
.p10-srl { left: 26px;  writing-mode: sideways-rl; }
.p10-slr { left: 106px; writing-mode: sideways-lr; }

/* P11: text-orientation: upright + @supports badges */
.p11-up-vrl, .p11-up-srl {
  position: absolute;
  top: 6px;
  height: 76px;
  font-family: "DejaVu Sans", sans-serif;
  font-size: 14px;
  line-height: 18px;
  color: #0f172a;
  background-color: #e2e8f0;
  text-orientation: upright;
}
.p11-up-vrl { left: 12px; writing-mode: vertical-rl; }
.p11-up-srl { left: 52px; writing-mode: sideways-rl; }

.p11-badge {
  position: absolute;
  left: 98px;
  width: 64px;
  height: 12px;
  border-radius: 3px;
  background-color: #3b82f6;
}
.p11-s1 { top: 8px; }
.p11-s2 { top: 26px; }
.p11-s3 { top: 44px; }
.p11-s4 { top: 62px; }
@supports (writing-mode: vertical-rl) and (text-orientation: upright) { .p11-s1 { background-color: #10b981; } }
@supports (writing-mode: sideways-lr) and (overflow-inline: hidden)   { .p11-s2 { background-color: #10b981; } }
@supports (writing-mode: diagonal-tb)                                 { .p11-s3 { background-color: #ef4444; } }
@supports (text-orientation: upside-down)                             { .p11-s4 { background-color: #ef4444; } }
CSS

cat "$TASK/base.css" "$TASK/tw_out.css" > "$TASK/oracle.css"

cat > "$TASK/oracle.html" <<HTML
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body>
<div class="stage">
  <div class="panel p1"><div class="track">
    <div class="p1-htb"><div class="p1-in"></div></div>
    <div class="p1-vrl"><div class="p1-in"></div></div>
    <div class="p1-vlr"><div class="p1-in"></div></div>
  </div></div>
  <div class="panel p2"><div class="track">
    <div class="p2-vrl-rtl"><div class="p2-pin"></div></div>
    <div class="p2-slr-ltr"><div class="p2-pin"></div></div>
    <div class="p2-slr-rtl"><div class="p2-pin"></div></div>
  </div></div>
  <div class="panel p3"><div class="track">
    <div class="p3-a"></div><div class="p3-b"></div><div class="p3-c"></div><div class="p3-d"></div>
  </div></div>
  <div class="panel p4"><div class="track">
    <div class="p4-vrl"><div class="p4-c1"></div><div class="p4-c2"></div><div class="p4-c3"></div></div>
    <div class="p4-vlr"><div class="p4-c1"></div><div class="p4-c2"></div><div class="p4-c3"></div></div>
  </div></div>
  <div class="panel p5"><div class="track">
    <div class="p5-srl"><div class="p5-k1"></div><div class="p5-k2"></div></div>
    <div class="p5-slr"><div class="p5-k1"></div><div class="p5-k2"></div></div>
  </div></div>
  <div class="panel p6"><div class="track">
    <div class="p6-row"><div class="p6-i1"></div><div class="p6-i2"></div></div>
    <div class="p6-col"><div class="p6-i1"></div><div class="p6-i2"></div></div>
    <div class="p6-rev"><div class="p6-i1"></div><div class="p6-i2"></div></div>
  </div></div>
  <div class="panel p7"><div class="track">
    <div class="p7-vrl"><div class="p7-g1"></div><div class="p7-g2"></div><div class="p7-g3"></div><div class="p7-g4"></div></div>
    <div class="p7-vlr"><div class="p7-g1"></div><div class="p7-g2"></div><div class="p7-g3"></div><div class="p7-g4"></div></div>
  </div></div>
  <div class="panel p8"><div class="track">
    <div class="p8-cq-vrl"><div class="p8-probe"></div></div>
    <div class="p8-cq-htb"><div class="p8-probe"></div></div>
  </div></div>
  <div class="panel p9"><div class="track">
    <div class="p9-single">Vertical</div>
    <div class="p9-wrap-vrl">One Two Three</div>
    <div class="p9-wrap-vlr">One Two Three</div>
  </div></div>
  <div class="panel p10"><div class="track">
    <div class="p10-srl">SideRL</div>
    <div class="p10-slr">SideLR</div>
  </div></div>
  <div class="panel p11"><div class="track">
    <div class="p11-up-vrl">ABC</div>
    <div class="p11-up-srl">ABC</div>
    <div class="p11-badge p11-s1"></div>
    <div class="p11-badge p11-s2"></div>
    <div class="p11-badge p11-s3"></div>
    <div class="p11-badge p11-s4"></div>
  </div></div>
  <div class="panel p12">
    <div class="relative w-[174px] h-[88px] bg-slate-100 rounded">
      <div class="absolute top-[6px] left-[6px] h-[76px] bg-slate-200 p-[4px] [writing-mode:vertical-rl]">
        <div class="w-[22px] h-[36px] bg-blue-600 border-s-4 border-amber-400 rounded-ss-md"></div>
        <div class="w-[22px] h-[36px] ms-[8px] bg-emerald-500 rounded-sm"></div>
      </div>
      <div class="absolute top-[6px] left-[76px] w-[42px] h-[76px] bg-slate-200 p-[4px] [writing-mode:vertical-lr]">
        <div class="w-[14px] h-[44px] bg-rose-500 border-e-4 border-sky-400"></div>
      </div>
      <div class="absolute top-[6px] left-[126px] w-[42px] h-[76px] bg-slate-200 p-[4px] [writing-mode:sideways-lr]">
        <div class="w-[16px] h-[40px] bg-violet-600 border-s-4 border-amber-400"></div>
      </div>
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
  "$L/tests/css_m8s_writing_modes_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK" "$FONTS_DIR" "$TASK/lakeport.png"

CHROME_TMP="$HOME/.cache/lakeport/tasks/m8s-t"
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
    ("p1-logical-wm",     (16,  12,  208, 118), 2.0),
    ("p2-logical-rtl",    (224, 12,  416, 118), 2.0),
    ("p3-cascade-prec",   (432, 12,  624, 118), 2.0),
    ("p4-vblock-rl-lr",   (16,  130, 208, 236), 2.0),
    ("p5-vblock-sideways",(224, 130, 416, 236), 2.0),
    ("p6-vflex",          (432, 130, 624, 236), 2.0),
    ("p7-vgrid",          (16,  248, 208, 354), 2.0),
    ("p8-cq-units",       (224, 248, 416, 354), 2.0),
    ("p9-text-vrl-vlr",   (432, 248, 624, 354), 10.0),
    ("p10-text-sideways", (16,  366, 208, 472), 10.0),
    ("p11-text-upright",  (224, 366, 416, 472), 10.0),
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
