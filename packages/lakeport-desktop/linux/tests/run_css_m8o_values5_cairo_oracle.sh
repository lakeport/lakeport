#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M8O_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m8o-values5-v1/oracle}"
CLI="${M8O_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
mkdir -p "$TASK/build" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$TASK/tw_in.html" <<'HTML'
<div class="flex flex-col gap-[6px] p-[8px]">
  <div class="h-[16px] rounded w-[if(style(--tw:1):156px;else:60px)] bg-[if(media(width>=600px):#2563eb;else:#dc2626)]"></div>
  <div class="h-[16px] rounded w-[attr(data-w_px,40px)] bg-[attr(data-c_type(<color>),#64748b)]"></div>
  <div class="h-[16px] rounded bg-amber-500 w-[calc(sibling-index()*36px)] opacity-[calc(sibling-index()/sibling-count())]"></div>
  <div class="h-[16px] rounded bg-indigo-500 w-[calc(sibling-index()*36px)] opacity-[calc(sibling-index()/sibling-count())]"></div>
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
@property --reg-len {
  syntax: "<length>";
  inherits: false;
  initial-value: 0px;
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

/* P1: if(style()) branches + IACVT no-else */
.p1 { display: flex; flex-direction: column; gap: 6px; }
.p1-b {
  height: 16px;
  border-radius: 4px;
  width: if(style(--v: a): 144px; style(--v: b): 96px; else: 52px);
  background-color: if(style(--v: a): #ef4444; style(--v: b): #10b981; else: #3b82f6);
}
.p1-va { --v: a; }
.p1-vb { --v: b; }
.p1-vc { --v: c; }
.p1-noelse {
  --x: 2;
  width: 40px;
  width: if(style(--x: 1): 30px);
  background-color: #f59e0b;
}

/* P2: if(media()) + if(supports()) */
.p2 { display: flex; flex-direction: column; gap: 6px; }
.p2-b { height: 16px; border-radius: 4px; }
.p2-m1 {
  width: if(media(width >= 600px): 156px; else: 48px);
  background-color: if(media(width >= 600px): #2563eb; else: #ef4444);
}
.p2-m2 {
  width: if(media(orientation: landscape): 128px; else: 48px);
  background-color: if(media(prefers-color-scheme: dark): #1e293b; else: #0ea5e9);
}
.p2-s1 {
  width: if(supports(display: grid): 108px; else: 32px);
  background-color: if(supports(display: grid): #10b981; else: #ef4444);
}
.p2-s2 {
  width: if(supports(selector(:has(> div))) and media(400px <= width <= 800px): 140px; else: 32px);
  background-color: if(supports(foo-bar: baz): #ef4444; else: #8b5cf6);
}

/* P3: compound if(), nested if(), calc(), shorthand if() */
.p3 { display: flex; flex-direction: column; gap: 6px; }
.p3-b { height: 14px; border-radius: 4px; }
.p3-comp {
  --a: 1; --b: 2;
  width: if(style((--a: 1) and (--b: 2)): 152px; else: 40px);
  background-color: #ec4899;
}
.p3-not {
  --a: 1;
  width: if(style(not (--a: 9)): 116px; else: 40px);
  background-color: #14b8a6;
}
.p3-nest {
  --a: 1; --b: 2;
  width: calc(if(style(--a: 1): if(style(--b: 2): 100px; else: 40px); else: 20px) + 32px);
  background-color: #f97316;
}
.p3-sh {
  --pad: lg;
  padding: if(style(--pad: lg): 6px; else: 2px) 16px;
  background-color: #e2e8f0;
  border-radius: 4px;
}
.p3-sh-in { height: 14px; background-color: #334155; border-radius: 3px; }

/* P4: if() inheritance, self-cycle fallback, @property typed style() */
.p4 { display: flex; flex-direction: column; gap: 6px; }
.p4-inh-p {
  --a: 1;
  --c: if(style(--a: 1): 144px; else: 40px);
}
.p4-inh-c {
  --a: 2;
  width: var(--c);
  height: if(style(--a: 2): 24px; else: 10px);
  background-color: #2563eb;
  border-radius: 4px;
}
.p4-cyc {
  --s: if(style(--s: 1): 10px; else: 20px);
  width: var(--s, 96px);
  height: 20px;
  background-color: #ef4444;
  border-radius: 4px;
}
.p4-reg {
  --reg-len: 1rem;
  width: if(style(--reg-len: 16px): 124px; else: 24px);
  height: 20px;
  background-color: #10b981;
  border-radius: 4px;
}

/* P5: typed attr() units (px, %, em on own font-size, calc(attr())) */
.p5 { display: flex; flex-direction: column; gap: 6px; }
.p5-b { height: 16px; border-radius: 4px; }
.p5-px   { width: attr(data-w px, 20px); background-color: #3b82f6; }
.p5-pct  { width: attr(data-p %, 20%); background-color: #10b981; }
.p5-em   { font-size: 20px; width: attr(data-e em, 1em); background-color: #f59e0b; }
.p5-calc { width: calc(attr(data-w px, 20px) + 56px); background-color: #8b5cf6; }

/* P6: typed attr() type(<color>), type(<number>), px border-radius */
.p6-grid {
  display: grid;
  grid-template-columns: 82px 82px;
  grid-template-rows: 40px 40px;
  gap: 8px;
}
.p6-card {
  background-color: attr(data-bg type(<color>), #94a3b8);
  border-radius: attr(data-r px, 4px);
  opacity: attr(data-op type(<number>), 1);
}

/* P7: attr() type(row | column), type(<integer>) order, deg rotate */
.p7-row {
  display: flex;
  flex-direction: attr(data-dir type(row | column), column);
  align-items: center;
  justify-content: space-around;
  height: 88px;
}
.p7-item {
  width: 36px;
  height: 36px;
  border-radius: 6px;
  order: attr(data-ord type(<integer>), 0);
  background-color: attr(data-bg type(<color>), #64748b);
  transform: rotate(attr(data-rot deg, 0deg));
}

/* P8: attr() missing fallback, invalid fallback, IACVT auto, ::before originating attr */
.p8 { display: flex; flex-direction: column; gap: 6px; }
.p8-b { height: 16px; border-radius: 4px; }
.p8-fb-miss { width: attr(data-miss px, 128px); background-color: #0ea5e9; }
.p8-fb-bad  { width: attr(data-w px, 84px); background-color: #f97316; }
.p8-iacvt   { width: 40px; width: attr(data-miss px); background-color: #22c55e; }
.p8-pseudo  { display: flex; }
.p8-pseudo::before {
  content: "";
  display: block;
  width: attr(data-w px, 20px);
  height: 16px;
  border-radius: 4px;
  background-color: #a855f7;
}

/* P9: sibling-index() & sibling-count() bars (width, opacity, hsl color, display:none sibling) */
.p9-list { display: flex; flex-direction: column; gap: 6px; }
.p9-hide { display: none; }
.p9-bar {
  height: 16px;
  border-radius: 4px;
  width: calc(sibling-index() * 32px);
  opacity: calc(sibling-index() / sibling-count());
  background-color: hsl(calc(sibling-index() * 55deg) 75% 48%);
}

/* P10: sibling-index() grid diagonal + sibling-count() reverse flex order */
.p10 { display: flex; flex-direction: column; gap: 8px; }
.p10-grid {
  display: grid;
  grid-template-columns: repeat(4, 1fr);
  grid-template-rows: repeat(4, 12px);
  gap: 3px;
}
.p10-cell {
  grid-column: sibling-index();
  grid-row: sibling-index();
  background-color: #0ea5e9;
  border-radius: 3px;
}
.p10-rev {
  display: flex;
  flex-direction: row;
  gap: 6px;
}
.p10-rc {
  flex: 1;
  height: 20px;
  border-radius: 4px;
  order: calc(sibling-count() - sibling-index());
}
.p10-c1 { background-color: #ef4444; }
.p10-c2 { background-color: #f59e0b; }
.p10-c3 { background-color: #10b981; }
.p10-c4 { background-color: #3b82f6; }

/* P11: 8 @supports status dots (all green when matching Chrome 159) */
.p11-grid {
  display: grid;
  grid-template-columns: repeat(4, 34px);
  grid-template-rows: repeat(2, 34px);
  gap: 10px;
  padding: 6px 4px;
}
.dot { width: 30px; height: 30px; border-radius: 15px; background-color: #ef4444; }
.s7, .s8 { background-color: #10b981; }
@supports (width: if(style(--x: 1): 1px; else: 2px)) { .s1 { background-color: #10b981; } }
@supports (width: if(media(width >= 100px): 1px; else: 2px)) { .s2 { background-color: #10b981; } }
@supports (width: attr(data-w px)) { .s3 { background-color: #10b981; } }
@supports (color: attr(data-c type(<color>))) { .s4 { background-color: #10b981; } }
@supports (z-index: sibling-index()) { .s5 { background-color: #10b981; } }
@supports (width: calc(sibling-index() * 10px)) { .s6 { background-color: #10b981; } }
@supports (width: if()) { .s7 { background-color: #ef4444; } }
@supports (width: sibling-index()) { .s8 { background-color: #ef4444; } }

/* P12: Tailwind v4.3.5 arbitrary Values 5 utilities */
.p12 { padding: 0; }
.p12-tw-wrap { --tw: 1; }
CSS

cat "$TASK/tw_out.css" "$TASK/base.css" > "$TASK/oracle.css"

cat > "$TASK/oracle.html" <<HTML
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body>
<div class="stage">
  <div class="panel p1">
    <div class="p1-b p1-va"></div>
    <div class="p1-b p1-vb"></div>
    <div class="p1-b p1-vc"></div>
    <div class="p1-b p1-noelse"></div>
  </div>
  <div class="panel p2">
    <div class="p2-b p2-m1"></div>
    <div class="p2-b p2-m2"></div>
    <div class="p2-b p2-s1"></div>
    <div class="p2-b p2-s2"></div>
  </div>
  <div class="panel p3">
    <div class="p3-b p3-comp"></div>
    <div class="p3-b p3-not"></div>
    <div class="p3-b p3-nest"></div>
    <div class="p3-sh"><div class="p3-sh-in"></div></div>
  </div>
  <div class="panel p4">
    <div class="p4-inh-p"><div class="p4-inh-c"></div></div>
    <div class="p4-cyc"></div>
    <div class="p4-reg"></div>
  </div>
  <div class="panel p5">
    <div class="p5-b p5-px" data-w="148"></div>
    <div class="p5-b p5-pct" data-p="65"></div>
    <div class="p5-b p5-em" data-e="5"></div>
    <div class="p5-b p5-calc" data-w="72"></div>
  </div>
  <div class="panel p6">
    <div class="p6-grid">
      <div class="p6-card" data-bg="#e11d48" data-r="12" data-op="1"></div>
      <div class="p6-card" data-bg="rgb(14 165 233)" data-r="4" data-op="0.85"></div>
      <div class="p6-card" data-bg="oklch(0.62 0.19 145)" data-r="16" data-op="0.9"></div>
      <div class="p6-card" data-bg="notacolor" data-r="8" data-op="0.6"></div>
    </div>
  </div>
  <div class="panel p7">
    <div class="p7-row" data-dir="row">
      <div class="p7-item" data-ord="3" data-rot="15" data-bg="#ef4444"></div>
      <div class="p7-item" data-ord="1" data-rot="-15" data-bg="#10b981"></div>
      <div class="p7-item" data-ord="2" data-rot="0" data-bg="#3b82f6"></div>
    </div>
  </div>
  <div class="panel p8">
    <div class="p8-b p8-fb-miss"></div>
    <div class="p8-b p8-fb-bad" data-w="abc"></div>
    <div class="p8-b p8-iacvt"></div>
    <div class="p8-pseudo" data-w="112"></div>
  </div>
  <div class="panel p9">
    <div class="p9-list">
      <div class="p9-bar"></div>
      <div class="p9-bar p9-hide"></div>
      <div class="p9-bar"></div>
      <div class="p9-bar"></div>
      <div class="p9-bar"></div>
    </div>
  </div>
  <div class="panel p10">
    <div class="p10-grid">
      <div class="p10-cell"></div>
      <div class="p10-cell"></div>
      <div class="p10-cell"></div>
      <div class="p10-cell"></div>
    </div>
    <div class="p10-rev">
      <div class="p10-rc p10-c1"></div>
      <div class="p10-rc p10-c2"></div>
      <div class="p10-rc p10-c3"></div>
      <div class="p10-rc p10-c4"></div>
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
    <div class="p12-tw-wrap flex flex-col gap-[6px] p-[8px]">
      <div class="h-[16px] rounded w-[if(style(--tw:1):156px;else:60px)] bg-[if(media(width>=600px):#2563eb;else:#dc2626)]"></div>
      <div class="h-[16px] rounded w-[attr(data-w_px,40px)] bg-[attr(data-c_type(<color>),#64748b)]" data-w="132" data-c="#10b981"></div>
      <div class="h-[16px] rounded bg-amber-500 w-[calc(sibling-index()*36px)] opacity-[calc(sibling-index()/sibling-count())]"></div>
      <div class="h-[16px] rounded bg-indigo-500 w-[calc(sibling-index()*36px)] opacity-[calc(sibling-index()/sibling-count())]"></div>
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
  "$L/tests/css_m8o_values5_cairo_oracle_test.c" \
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
    ("p1-if-style",       (16,  12,  208, 118), 2.0),
    ("p2-if-media-supp",  (224, 12,  416, 118), 2.0),
    ("p3-if-comp-nest",   (432, 12,  624, 118), 2.0),
    ("p4-if-inh-cyc-reg", (16,  130, 208, 236), 2.0),
    ("p5-attr-units",     (224, 130, 416, 236), 2.0),
    ("p6-attr-colors",    (432, 130, 624, 236), 2.0),
    ("p7-attr-layout-tf", (16,  248, 208, 354), 2.0),
    ("p8-attr-miss-ps",   (224, 248, 416, 354), 2.0),
    ("p9-sib-bars-hsl",   (432, 248, 624, 354), 2.0),
    ("p10-sib-grid-ord",  (16,  366, 208, 472), 2.0),
    ("p11-supports-v5",   (224, 366, 416, 472), 2.0),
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
