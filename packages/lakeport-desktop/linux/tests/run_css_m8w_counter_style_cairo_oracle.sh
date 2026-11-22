#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M8W_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m8w-counter-style-v1/oracle}"
CLI="${M8W_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
mkdir -p "$TASK/build" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cp "$FONTS_DIR/Inter-Regular.ttf" "$TASK/Inter-Regular.ttf"

cat > "$TASK/tw_in.html" <<'HTML'
<div class="w-[174px] h-[88px] bg-slate-100 rounded p-[6px]">
  <div class="pl-[42px]">
    <div class="list-item [list-style-type:tw-badge]">TW1</div>
    <div class="list-item [list-style-type:symbols(cyclic_'*'_'#')]">Sym1</div>
  </div>
</div>
HTML

cat > "$TASK/tw_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$TASK/tw_in.html";
@counter-style tw-badge {
  system: numeric;
  symbols: "0" "1" "2" "3" "4" "5" "6" "7" "8" "9";
  pad: 2 "0";
  prefix: "T";
  suffix: ") ";
}
EOF
"$TW" -i "$TASK/tw_in.css" -o "$TASK/tw_out.css" --minify

cat > "$TASK/base.css" <<'CSS'
@layer base {
  * { box-sizing: border-box; margin: 0; padding: 0; }
}

@layer lo, hi;

@font-face {
  font-family: "Inter";
  src: url("Inter-Regular.ttf");
  font-weight: 400;
  font-style: normal;
}

@layer lo {
  @counter-style cs-layer {
    system: fixed;
    symbols: "LO1" "LO2";
    suffix: ": ";
  }
}

@layer hi {
  @counter-style cs-layer {
    system: fixed;
    symbols: "HI1" "HI2";
    suffix: ": ";
  }
}

@media (min-width: 500px) {
  @supports (display: grid) {
    @counter-style cs-layer {
      system: fixed;
      symbols: "W1" "W2";
      prefix: "[";
      suffix: "] ";
    }
  }
}

@counter-style cs-cyclic {
  system: cyclic;
  symbols: "→" "•" "▪";
  suffix: " ";
}
@counter-style cs-fixed5 {
  system: fixed 5;
  symbols: "V" "VI" "VII";
  prefix: "[";
  suffix: "] ";
}
@counter-style cs-sym {
  system: symbolic;
  symbols: "*" "†" "‡";
  suffix: " ";
}
@counter-style cs-alpha {
  system: alphabetic;
  symbols: "α" "β" "γ";
  suffix: ") ";
}
@counter-style cs-padneg {
  system: numeric;
  symbols: "0" "1" "2" "3" "4" "5" "6" "7" "8" "9";
  pad: 4 "0";
  negative: "(" ")";
  suffix: " ";
}
@counter-style cs-add {
  system: additive;
  additive-symbols: 10 "X", 9 "IX", 5 "V", 4 "IV", 1 "I";
  prefix: "§";
  suffix: " ";
}
@counter-style cs-rngfb {
  system: fixed;
  symbols: "A" "B";
  range: 1 2;
  fallback: lower-roman;
  prefix: "<";
  suffix: "> ";
}
@counter-style cs-bin {
  system: numeric;
  symbols: "0" "1";
}
@counter-style cs-ext {
  system: extends cs-bin;
  pad: 3 "0";
  prefix: "b";
  suffix: ": ";
}
@counter-style cs-gc {
  system: alphabetic;
  symbols: "A" "B" "C";
  prefix: "(";
  suffix: ") ";
}
@counter-style lower-roman {
  system: fixed;
  symbols: "i" "ii" "iii";
  prefix: "(";
  suffix: ") ";
}

html, body {
  width: 640px; height: 480px; background: #ffffff; overflow: hidden;
  font-family: "Inter"; font-size: 12px; line-height: 18px; color: #0f172a;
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
.lst {
  padding-left: 48px;
  font-family: "Inter";
  font-size: 12px;
  line-height: 20px;
  color: #0f172a;
}
.li { display: list-item; }
.li::marker { color: #1d4ed8; }

.lst-cyclic { list-style-type: cs-cyclic; padding-left: 28px; }
.lst-fixed  { list-style-type: cs-fixed5; counter-reset: list-item 4; padding-left: 44px; }
.lst-sym    { list-style-type: cs-sym;    padding-left: 34px; }
.lst-alpha  { list-style-type: cs-alpha;  padding-left: 36px; }
.lst-padneg { list-style-type: cs-padneg; counter-reset: list-item -3; padding-left: 50px; }
.lst-add    { list-style-type: cs-add;    counter-reset: list-item 3; padding-left: 44px; }
.lst-rngfb  { list-style-type: cs-rngfb;  padding-left: 38px; }
.lst-ext    { list-style-type: cs-ext;    padding-left: 48px; }
.lst-symfn  { list-style-type: symbols(cyclic "+" "-" "="); list-style-position: inside; padding-left: 8px; }
.lst-layer  { list-style-type: cs-layer;  padding-left: 40px; }
.lst-rom    { list-style-type: lower-roman; padding-left: 40px; }

.gc-root { counter-reset: sec; font-family: "Inter"; font-size: 12px; line-height: 20px; }
.gc-sub  { counter-reset: sec; padding-left: 16px; }
.gc-row  { counter-increment: sec; }
.gc-row::before { content: "[" counters(sec, ".", cs-gc) "]"; color: #0f766e; margin-right: 4px; }
.gc-row::after  { content: "#" counter(sec, symbols(numeric "0" "1")); color: #7c3aed; margin-left: 4px; }

.p12-wrap {
  font-family: "Inter";
  font-size: 12px;
  line-height: 19px;
  color: #0f172a;
}
.p12-sup {
  float: right;
  width: 12px; height: 76px;
  background: #ef4444;
  border-radius: 3px;
}
@supports (list-style-type: tw-badge) and (list-style-type: symbols(cyclic "*" "#")) and (content: counter(x, tw-badge)) {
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
  <div class="panel p1"><div class="lst lst-cyclic"><div class="li">Alpha</div><div class="li">Beta</div><div class="li">Gamma</div><div class="li">Wrap</div></div></div>
  <div class="panel p2"><ol start="5" class="lst lst-fixed"><li class="li">Five</li><li class="li">Six</li><li class="li">Seven</li><li class="li">Fall8</li></ol></div>
  <div class="panel p3"><div class="lst lst-sym"><div class="li">One</div><div class="li">Two</div><div class="li">Three</div><div class="li">Four</div></div></div>
  <div class="panel p4"><div class="lst lst-alpha"><div class="li">First</div><div class="li">Second</div><div class="li">Third</div><div class="li">Fourth</div></div></div>
  <div class="panel p5"><ol start="-2" class="lst lst-padneg"><li class="li">Neg2</li><li class="li">Neg1</li><li class="li">Zero</li><li class="li">Pos1</li></ol></div>
  <div class="panel p6"><ol start="4" class="lst lst-add"><li class="li">Four</li><li class="li">Five</li><li class="li">Six</li><li class="li">Seven</li></ol></div>
  <div class="panel p7"><div class="lst lst-rngfb"><div class="li">In1</div><div class="li">In2</div><div class="li">Out3</div><div class="li">Out4</div></div></div>
  <div class="panel p8"><div class="lst lst-ext"><div class="li">Bit1</div><div class="li">Bit2</div><div class="li">Bit3</div><div class="li">Bit4</div></div></div>
  <div class="panel p9"><div class="lst lst-symfn"><div class="li">Plus</div><div class="li">Minus</div><div class="li">Equal</div><div class="li">Cycle</div></div></div>
  <div class="panel p10"><div class="gc-root"><div class="gc-row">Intro</div><div class="gc-row">Main</div><div class="gc-sub"><div class="gc-row">SubA</div><div class="gc-row">SubB</div></div></div></div>
  <div class="panel p11"><div class="lst lst-layer"><div class="li">Layer</div><div class="li">Media</div></div><div class="lst lst-rom"><div class="li">Rom1</div><div class="li">Rom2</div></div></div>
  <div class="panel p12"><div class="p12-wrap w-[174px] h-[88px] bg-slate-100 rounded p-[6px]"><div class="p12-sup"></div><div class="pl-[42px]"><div class="list-item [list-style-type:tw-badge]">TW1</div><div class="list-item [list-style-type:tw-badge]">TW2</div><div class="list-item [list-style-type:symbols(cyclic_'*'_'#')]">Sym1</div><div class="list-item [list-style-type:symbols(cyclic_'*'_'#')]">Sym2</div></div></div></div>
</div>
</body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

mapfile -t GTK_FLAGS < <(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig freetype2 | tr ' ' '\n' | sed '/^$/d')

cc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all \
  -Wall -Wextra -Werror -Wno-unused-function \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m8w_counter_style_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK" "$FONTS_DIR" "$TASK/lakeport.png"

CHROME_TMP="$HOME/.cache/lakeport/tasks/m8w-t"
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
    ("p1-cyclic",        (16,  12,  208, 118), 4.0),
    ("p2-fixed5-fb",     (224, 12,  416, 118), 4.0),
    ("p3-symbolic",      (432, 12,  624, 118), 4.0),
    ("p4-alphabetic",    (16,  130, 208, 236), 4.0),
    ("p5-pad-negative",  (224, 130, 416, 236), 4.0),
    ("p6-additive",      (432, 130, 624, 236), 4.0),
    ("p7-range-fb",      (16,  248, 208, 354), 4.0),
    ("p8-extends",       (224, 248, 416, 354), 4.0),
    ("p9-symbols-in",    (432, 248, 624, 354), 4.0),
    ("p10-counters-gc",  (16,  366, 208, 472), 6.0),
    ("p11-layer-rom",    (224, 366, 416, 472), 4.0),
    ("p12-supports-tw4", (432, 366, 624, 472), 4.0),
]

full_mae = box_mae((0, 0, 640, 480))
print(f"Full-image 1280x960 MAE = {full_mae:.4f} ({full_mae/255.0*100:.3f}%)")
failed = 1 if full_mae > 3.0 else 0
for name, box, limit in checks:
    m = box_mae(box)
    ok = m <= limit
    if not ok:
        failed += 1
    print(f"  [{'PASS' if ok else 'FAIL'}] {name:18s} MAE={m:.4f} (limit {limit:.1f})")
sys.exit(1 if failed else 0)
PY
echo "=== M8w 12-PANEL CHROME vs LINUX CAIRO ORACLE PASS ==="
