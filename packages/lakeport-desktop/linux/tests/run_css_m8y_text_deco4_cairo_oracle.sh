#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M8Y_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m8y-text-deco4-v1/oracle}"
CLI="${M8Y_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
mkdir -p "$TASK/build" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cp "$FONTS_DIR/Inter-Regular.ttf" "$TASK/Inter-Regular.ttf"

cat > "$TASK/tw_in.html" <<'HTML'
<div class="panel p12">
  <div class="w-full text-[16px] leading-[34px] text-slate-900 underline [text-emphasis:filled_dot_#e11d48] [text-emphasis-position:over_right] [text-underline-position:under] [text-decoration-skip-ink:none] [text-align-last:right]">TW4 gjpq</div>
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

@font-face {
  font-family: "Inter";
  src: url("Inter-Regular.ttf");
  font-weight: 400;
  font-style: normal;
}

body, .stage {
  font-family: "Inter", sans-serif;
  color: #0f172a;
}

.stage {
  position: relative;
  width: 640px;
  height: 480px;
  background: #f8fafc;
}

.panel {
  position: absolute;
  width: 192px;
  height: 106px;
  background: #ffffff;
  border: 1px solid #cbd5e1;
  border-radius: 6px;
  padding: 8px 10px;
  overflow: hidden;
}

.p1  { left: 16px;  top: 12px;  }
.p2  { left: 224px; top: 12px;  }
.p3  { left: 432px; top: 12px;  }
.p4  { left: 16px;  top: 130px; }
.p5  { left: 224px; top: 130px; }
.p6  { left: 432px; top: 130px; }
.p7  { left: 16px;  top: 248px; }
.p8  { left: 224px; top: 248px; }
.p9  { left: 432px; top: 248px; }
.p10 { left: 16px;  top: 366px; }
.p11 { left: 224px; top: 366px; }
.p12 { left: 432px; top: 366px; }

.row {
  font-size: 16px;
  line-height: 36px;
  margin-bottom: 6px;
}

/* P1 */
.te-dot-f { text-emphasis: filled dot #e11d48; }
.te-dot-o { text-emphasis: open dot #2563eb; }

/* P2 */
.te-cir-f { text-emphasis: filled circle #059669; }
.te-cir-o { text-emphasis: open circle #7c3aed; }

/* P3 */
.te-tri-f { text-emphasis: filled triangle #d97706; }
.te-str-plus { text-emphasis: "+" #0f766e; }

/* P4 */
.te-pos-over {
  text-emphasis-position: over;
  text-emphasis: filled dot #be123c;
}
.te-pos-under {
  text-emphasis-position: under;
  text-emphasis: filled dot #0369a1;
}

/* P5 */
.te-skip {
  text-emphasis: filled dot #dc2626;
}
.te-inh-p {
  color: #1d4ed8;
  text-emphasis-style: dot;
}
.te-inh-c {
  color: #059669;
}

/* P6 */
.urow {
  font-size: 16px;
  line-height: 28px;
  text-decoration: underline;
  text-decoration-color: #2563eb;
  text-decoration-thickness: 2px;
  text-decoration-skip-ink: none;
}
.tup-auto { text-underline-position: auto; }
.tup-ff { text-underline-position: from-font; }
.tup-under { text-underline-position: under; }

/* P7 */
.tup-off {
  line-height: 36px;
  text-underline-position: under;
  text-underline-offset: 4px;
  text-decoration-color: #dc2626;
  text-decoration-thickness: 2px;
}
.tup-wavy {
  line-height: 36px;
  text-underline-position: under;
  text-decoration-style: wavy;
  text-decoration-color: #059669;
  text-decoration-thickness: 1.5px;
}

/* P8 */
.srow {
  font-size: 20px;
  line-height: 40px;
  text-decoration: underline;
  text-decoration-color: #e11d48;
  text-decoration-thickness: 3px;
}
.skip-auto { text-decoration-skip-ink: auto; }
.skip-none { text-decoration-skip-ink: none; }

/* P9 */
.para {
  font-size: 12px;
  line-height: 17px;
  width: 170px;
  margin-bottom: 8px;
}
.tal-r { text-align: left; text-align-last: right; }
.tal-c { text-align: left; text-align-last: center; }

/* P10 */
.tal-jr { text-align: justify; text-align-last: right; }
.tal-rl { text-align: right; text-align-last: left; }

/* P11 */
.tal-j { text-align: left; text-align-last: justify; margin-bottom: 14px; }
.tal-rtl { direction: rtl; text-align: right; text-align-last: end; }
CSS

cat "$TASK/tw_out.css" "$TASK/base.css" > "$TASK/oracle.css"

cat > "$TASK/oracle.html" <<'HTML'
<!doctype html>
<html>
<head>
<meta charset="utf-8">
<link rel="stylesheet" href="oracle.css">
</head>
<body>
<div class="stage">
  <div class="panel p1">
    <div class="row te-dot-f">Lakeport</div>
    <div class="row te-dot-o">Emphasis</div>
  </div>
  <div class="panel p2">
    <div class="row te-cir-f">Circles</div>
    <div class="row te-cir-o">Outlined</div>
  </div>
  <div class="panel p3">
    <div class="row te-tri-f">Triangle</div>
    <div class="row te-str-plus">Custom</div>
  </div>
  <div class="panel p4">
    <div class="row te-pos-over">OverLine</div>
    <div class="row te-pos-under">UnderLine</div>
  </div>
  <div class="panel p5">
    <div class="row te-skip">Hi, a! 12</div>
    <div class="row te-inh-p"><div class="te-inh-c">Current</div></div>
  </div>
  <div class="panel p6">
    <div class="urow tup-auto">Auto gjpqy</div>
    <div class="urow tup-ff">Font gjpqy</div>
    <div class="urow tup-under">Under gjpqy</div>
  </div>
  <div class="panel p7">
    <div class="urow tup-off">Offset gjpq</div>
    <div class="urow tup-wavy">Wavy gjpq</div>
  </div>
  <div class="panel p8">
    <div class="srow skip-auto">gjpqy gjpqy</div>
    <div class="srow skip-none">gjpqy gjpqy</div>
  </div>
  <div class="panel p9">
    <div class="para tal-r">First wrapped line of sample text right</div>
    <div class="para tal-c">Second wrapped line of sample center</div>
  </div>
  <div class="panel p10">
    <div class="para tal-jr">Justified first line of text then right</div>
    <div class="para tal-rl">Right aligned first line of text left</div>
  </div>
  <div class="panel p11">
    <div class="para tal-j">Alpha Beta Gamma</div>
    <div class="para tal-rtl">RTL end line</div>
  </div>
  <div class="panel p12">
    <div class="w-full text-[16px] leading-[34px] text-slate-900 underline [text-emphasis:filled_dot_#e11d48] [text-emphasis-position:over_right] [text-underline-position:under] [text-decoration-skip-ink:none] [text-align-last:right]">TW4 gjpq</div>
  </div>
</div>
</body>
</html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

mapfile -t GTK_FLAGS < <(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig freetype2 | tr ' ' '\n' | sed '/^$/d')

cc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all \
  -Wall -Wextra -Werror -Wno-unused-function \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m8y_text_deco4_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK" "$FONTS_DIR" "$TASK/lakeport.png"

CHROME_TMP="$HOME/.cache/lakeport/tasks/m8y-t"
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
    ("p1-te-dot",         (16,  12,  208, 118), 6.0),
    ("p2-te-circle",      (224, 12,  416, 118), 6.0),
    ("p3-te-tri-str",     (432, 12,  624, 118), 6.0),
    ("p4-te-over-under",  (16,  130, 208, 236), 6.0),
    ("p5-te-skip-inh",    (224, 130, 416, 236), 6.0),
    ("p6-tup-positions",  (432, 130, 624, 236), 6.0),
    ("p7-tup-off-wavy",   (16,  248, 208, 354), 6.0),
    ("p8-skip-ink",       (224, 248, 416, 354), 6.0),
    ("p9-tal-r-c",        (432, 248, 624, 354), 6.0),
    ("p10-tal-jr-rl",     (16,  366, 208, 472), 6.0),
    ("p11-tal-j-rtl",     (224, 366, 416, 472), 6.0),
    ("p12-tailwind-v4",   (432, 366, 624, 472), 6.0),
]

full_mae = box_mae((0, 0, 640, 480))
print(f"Full-image 1280x960 MAE = {full_mae:.4f} ({full_mae/255.0*100:.3f}%)")
failed = 1 if full_mae > 4.0 else 0
for name, box, limit in checks:
    m = box_mae(box)
    ok = m <= limit
    if not ok:
        failed += 1
    print(f"  [{'PASS' if ok else 'FAIL'}] {name:18s} MAE={m:.4f} (limit {limit:.1f})")
sys.exit(1 if failed else 0)
PY
echo "=== M8y 12-PANEL CHROME vs LINUX CAIRO ORACLE PASS ==="
