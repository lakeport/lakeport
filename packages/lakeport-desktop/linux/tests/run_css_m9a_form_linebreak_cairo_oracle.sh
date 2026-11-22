#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M9A_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m9a-form-linebreak-v1/oracle}"
CLI="${M9A_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
mkdir -p "$TASK/build" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cp "$FONTS_DIR/Inter-Regular.ttf" "$TASK/Inter-Regular.ttf"
cp "$FONTS_DIR/Inter-SemiBold.ttf" "$TASK/Inter-SemiBold.ttf" 2>/dev/null || true
cp "$FONTS_DIR/Inter-Bold.ttf" "$TASK/Inter-Bold.ttf" 2>/dev/null || true

# Generate live Tailwind CSS v4.3.5 utilities used in P12 (without Preflight so P1-P11 keep clean rules)
cat > "$TASK/tw_p12.html" <<'HTML'
<input class="w-[172px] placeholder:italic placeholder:text-rose-600 placeholder:bg-amber-100" />
<input type="file" class="file:mr-2 file:rounded-full file:border-0 file:bg-violet-100 file:px-3 file:py-1 file:text-xs file:font-semibold file:text-violet-700" />
HTML
cat > "$TASK/tw_in.css" <<CSS
@import "$TW_NODE/tailwindcss/theme.css";
@import "$TW_NODE/tailwindcss/utilities.css";
@source "./tw_p12.html";
CSS
"$TW" -i "$TASK/tw_in.css" -o "$TASK/tw_p12.css" --minify

cat > "$TASK/base.css" <<'CSS'
@font-face {
  font-family: 'InterTest';
  src: url('Inter-Regular.ttf');
  font-weight: 400;
  font-style: normal;
}
@font-face {
  font-family: 'InterTest';
  src: url('Inter-Bold.ttf');
  font-weight: 600;
  font-style: normal;
}
@font-face {
  font-family: 'InterTest';
  src: url('Inter-Bold.ttf');
  font-weight: 700;
  font-style: normal;
}
* { box-sizing: border-box; }
html, body {
  margin: 0; padding: 0;
  width: 640px; height: 480px;
  background-color: #f1f5f9;
  font-family: 'InterTest', sans-serif;
  font-size: 13px;
  color: #0f172a;
  overflow: hidden;
}
.stage {
  position: relative;
  width: 640px; height: 480px;
}
.panel {
  position: absolute;
  width: 192px; height: 106px;
  background-color: #ffffff;
  border: 1px solid #cbd5e1;
  border-radius: 6px;
  padding: 8px;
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

.flex-row { display: flex; flex-direction: row; gap: 8px; align-items: flex-start; }

.in {
  display: block;
  appearance: none;
  width: 172px;
  height: 36px;
  padding: 4px 8px;
  margin-bottom: 10px;
  border: 1px solid #94a3b8;
  border-radius: 4px;
  background-color: #ffffff;
  font-family: 'InterTest', sans-serif;
  font-size: 13px;
  line-height: 22px;
  color: #0f172a;
}

.ph-p1a::placeholder { color: #e11d48; font-style: italic; font-weight: 700; opacity: 1; }
.ph-p1b::placeholder { color: #4f46e5; letter-spacing: 1px; opacity: 1; }

.ph-p2a::placeholder { color: #92400e; background-color: #fef3c7; text-transform: uppercase; opacity: 1; }
.ph-p2b::placeholder { color: #1d4ed8; opacity: 0.55; text-decoration: underline; }

.ph-p3::placeholder {
  color: #059669;
  opacity: 1;
  width: 300px;
  height: 120px;
  z-index: 99;
}

input[type="text"].ph-p4a::placeholder { color: #0284c7; opacity: 1; }

.fin {
  display: block;
  width: 172px;
  margin-bottom: 10px;
  font-family: 'InterTest', sans-serif;
  font-size: 11px;
  line-height: 16px;
  color: #334155;
}
.fin::file-selector-button {
  font-family: 'InterTest', sans-serif;
  font-size: 11px;
  line-height: 16px;
}
.fin-pill::file-selector-button {
  background-color: #ede9fe;
  color: #6d28d9;
  border: 0;
  border-radius: 9999px;
  padding: 5px 12px;
  margin-inline-end: 8px;
  font-weight: 600;
}
.fin-em::file-selector-button {
  background-color: #d1fae5;
  color: #065f46;
  border: 1px solid #059669;
  border-radius: 4px;
  padding: 3px 8px;
  margin-inline-end: 6px;
  text-transform: uppercase;
}
.fin-none::file-selector-button { display: none; }
.fin-rtl { direction: rtl; }
.fin-rtl::file-selector-button {
  background-color: #e0f2fe;
  color: #0369a1;
  border: 1px solid #0284c7;
  border-radius: 4px;
  padding: 4px 10px;
  margin-inline-end: 8px;
}

.lb-box {
  width: 80px;
  min-height: 76px;
  padding: 4px;
  border: 1px solid #cbd5e1;
  border-radius: 4px;
  background-color: #f8fafc;
  font-family: 'InterTest', sans-serif;
  font-size: 12px;
  line-height: 16px;
  color: #0f172a;
  overflow: hidden;
}
.lb-any    { line-break: anywhere; }
.lb-auto   { line-break: auto; }
.lb-loose  { line-break: loose; }
.lb-strict { line-break: strict; }
.lb-normal { line-break: normal; }
CSS

cat "$TASK/base.css" "$TASK/tw_p12.css" > "$TASK/oracle.css"

cat > "$TASK/oracle.html" <<HTML
<!doctype html>
<html>
<head>
<meta charset="utf-8">
<link rel="stylesheet" href="oracle.css">
</head>
<body>
<div class="stage">
  <div class="panel p1">
    <input class="in ph-p1a" placeholder="Italic Rose Hint">
    <input class="in ph-p1b" placeholder="Spaced Indigo">
  </div>
  <div class="panel p2">
    <input class="in ph-p2a" placeholder="amber badge">
    <input class="in ph-p2b" placeholder="Faded Underline">
  </div>
  <div class="panel p3">
    <input class="in ph-p3" placeholder="Clean Emerald">
  </div>
  <div class="panel p4">
    <input type="text" class="in ph-p4a" placeholder="Type Text Match">
    <input type="text" class="in ph-p4a" value="Typed Value" placeholder="Hidden Placeholder">
  </div>
  <div class="panel p5">
    <input type="file" class="fin fin-ua">
  </div>
  <div class="panel p6">
    <input type="file" class="fin fin-pill">
  </div>
  <div class="panel p7">
    <input type="file" class="fin fin-em">
    <input type="file" class="fin fin-none">
  </div>
  <div class="panel p8">
    <input type="file" class="fin fin-rtl">
  </div>
  <div class="panel p9 flex-row">
    <div class="lb-box lb-any">ABCDEFGHIJKLMN</div>
    <div class="lb-box lb-auto">ABCDEFGHIJKLMN</div>
  </div>
  <div class="panel p10 flex-row">
    <div class="lb-box lb-loose">AAA&#183;BBB&#183;CCC</div>
    <div class="lb-box lb-strict">AAA&#183;BBB&#183;CCC</div>
  </div>
  <div class="panel p11 flex-row">
    <div class="lb-box lb-normal">\$100%-\$200%</div>
    <div class="lb-box lb-any">\$100%-\$200%</div>
  </div>
  <div class="panel p12">
    <input class="in w-[172px] placeholder:italic placeholder:text-rose-600 placeholder:bg-amber-100" placeholder="TW4 Hint">
    <input type="file" class="fin file:mr-2 file:rounded-full file:border-0 file:bg-violet-100 file:px-3 file:py-1 file:text-xs file:font-semibold file:text-violet-700">
  </div>
</div>
</body>
</html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

mapfile -t GTK_FLAGS < <(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig freetype2 | tr ' ' '\n' | sed '/^$/d')

cc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all \
  -Wall -Wextra -Werror -Wno-unused-function \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$L/tests" -I "$N" \
  "$L/tests/css_m9a_form_linebreak_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK" "$FONTS_DIR" "$TASK/lakeport.png"

CHROME_TMP="$HOME/.cache/lakeport/tasks/m9a-t"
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
    ("p1-ph-font-style",   (16,  12,  208, 118), 8.0),
    ("p2-ph-bg-op-dec",    (224, 12,  416, 118), 8.0),
    ("p3-ph-whitelist",    (432, 12,  624, 118), 8.0),
    ("p4-ph-attr-val",     (16,  130, 208, 236), 8.0),
    ("p5-file-ua",         (224, 130, 416, 236), 10.0),
    ("p6-file-pill",       (432, 130, 624, 236), 8.0),
    ("p7-file-em-none",    (16,  248, 208, 354), 8.0),
    ("p8-file-rtl",        (224, 248, 416, 354), 10.0),
    ("p9-lb-any-auto",     (432, 248, 624, 354), 8.0),
    ("p10-lb-loose-str",   (16,  366, 208, 472), 8.0),
    ("p11-lb-norm-any",    (224, 366, 416, 472), 8.0),
    ("p12-tailwind-v4",    (432, 366, 624, 472), 8.0),
]

full_mae = box_mae((0, 0, 640, 480))
print(f"Full-image 1280x960 MAE = {full_mae:.4f} ({100.0 - full_mae/255.0*100:.3f}%)")
failed = 1 if full_mae > 6.0 else 0
for name, box, lim in checks:
    m = box_mae(box)
    st = "PASS" if m <= lim else "FAIL"
    if m > lim:
        failed = 1
    print(f"  {st} {name:20s} MAE={m:.4f} (limit {lim:.1f})")
sys.exit(failed)
PY
