#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m8e-pseudo-v1/cairo-oracle}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="${LP_CLI:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW_BIN="$TW_NODE/.bin/tailwindcss"

INTER_REG_B64="$(base64 -w0 "$FONTS_DIR/Inter-Regular.ttf")"
INTER_BOLD_B64="$(base64 -w0 "$FONTS_DIR/Inter-Bold.ttf")"

# Generate real minified Tailwind CSS v4.3.5 for P9 utilities
cat >"$TASK/tw_in.html" <<'HTML'
<div class="list-disc pl-6 marker:text-rose-600 marker:font-bold"><div class="list-item">TW4</div></div>
<p class="selection:bg-amber-300 selection:text-slate-900">TW4</p>
HTML
cat >"$TASK/tw_in.css" <<'CSS'
@import "/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/tailwindcss" source(none);
@source "./tw_in.html";
CSS
NODE_PATH="$TW_NODE" "$TW_BIN" -i "$TASK/tw_in.css" -o "$TASK/tw4.css" --minify >"$TASK/tw.log" 2>&1

cat >"$TASK/oracle.css" <<CSS
$(cat "$TASK/tw4.css")

@font-face {
  font-family: "M8eInter";
  src: url("data:font/ttf;base64,${INTER_REG_B64}") format("truetype");
  font-weight: 400;
  font-style: normal;
}
@font-face {
  font-family: "M8eInter";
  src: url("data:font/ttf;base64,${INTER_BOLD_B64}") format("truetype");
  font-weight: 700;
  font-style: normal;
}

* { box-sizing: border-box; margin: 0; padding: 0; }
html, body {
  width: 640px; height: 480px; background: #ffffff; overflow: hidden;
  font-family: "M8eInter", sans-serif;
  font-size: 14px; line-height: 22px; color: #0f172a;
}
.stage { position: relative; width: 640px; height: 480px; background: #ffffff; }
.panel { position: absolute; width: 190px; height: 100px; background: #f8fafc; padding: 10px; overflow: hidden; }
.li { display: list-item; }

.p1  { left: 20px;  top: 16px; }
.p2  { left: 225px; top: 16px; }
.p3  { left: 430px; top: 16px; }
.p4  { left: 20px;  top: 132px; }
.p5  { left: 225px; top: 132px; }
.p6  { left: 430px; top: 132px; }
.p7  { left: 20px;  top: 248px; }
.p8  { left: 225px; top: 248px; }
.p9  { left: 430px; top: 248px; }
.p10 { left: 20px;  top: 364px; }
.p11 { left: 225px; top: 364px; }
.p12 { left: 430px; top: 364px; }

.p1-ul { list-style-type: disc; padding-left: 26px; }
.p1-ul .li::marker { color: #e11d48; font-size: 20px; }

.p2-ol { list-style-type: decimal; padding-left: 26px; }
.p2-ol .li::marker { color: #2563eb; font-weight: 700; }

.p3-ul { list-style-type: square; padding-left: 26px; }
.p3-ul .li::marker {
  color: #059669;
  background-color: #ef4444;
  border: 4px solid #000000;
  padding: 12px;
  opacity: 0.1;
}

.p4-ul { list-style-type: disc; padding-left: 28px; }
.p4-ul .li::marker { content: "-> "; color: #7c3aed; font-weight: 700; }

.p5-ul { list-style-type: disc; padding-left: 26px; }
.p5-ul .hide-mk::marker { content: none; }

.p6-ol { list-style-type: decimal; padding-left: 44px; counter-reset: st; }
.p6-ol .li { counter-increment: st; }
.p6-ol .li::marker { content: "[" counter(st, upper-roman) "] "; color: #d97706; font-weight: 700; }

.p7-ul { list-style-type: disc; list-style-position: inside; padding-left: 4px; }
.p7-ul .li::marker { content: "# "; color: #dc2626; font-weight: 700; }

.p8-ol { list-style-type: lower-roman; padding-left: 34px; }
.p8-ol .li::marker { text-transform: uppercase; color: #0d9488; font-weight: 700; }

.tw-sel-line { margin-top: 6px; }

.sel-amber { font-size: 14px; line-height: 22px; color: #0f172a; }
.sel-amber::selection { background-color: #fcd34d; color: #0f172a; }

.sel-parent { --hl-bg: #6366f1; --hl-fg: #ffffff; }
.sel-parent::selection { background-color: var(--hl-bg); color: var(--hl-fg); }
.sel-child { font-size: 14px; line-height: 22px; color: #1e293b; }

.sel-multi { font-size: 14px; line-height: 22px; color: #0f172a; }
.sel-multi::selection { background-color: #0ea5e9; color: #ffffff; }
CSS

cat >"$TASK/oracle.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body>
<div class="stage">
  <div class="panel p1">
    <div class="p1-ul">
      <div class="li">Crimson disc</div>
      <div class="li">Second bullet</div>
      <div class="li">Third bullet</div>
    </div>
  </div>
  <div class="panel p2">
    <div class="p2-ol">
      <div class="li">Bold blue one</div>
      <div class="li">Bold blue two</div>
      <div class="li">Bold blue three</div>
    </div>
  </div>
  <div class="panel p3">
    <div class="p3-ul">
      <div class="li">Strict emerald</div>
      <div class="li">No bg leak</div>
    </div>
  </div>
  <div class="panel p4">
    <div class="p4-ul">
      <div class="li">Arrow first</div>
      <div class="li">Arrow second</div>
      <div class="li">Arrow third</div>
    </div>
  </div>
  <div class="panel p5">
    <div class="p5-ul">
      <div class="li">Visible top</div>
      <div class="li hide-mk">Hidden mid</div>
      <div class="li">Visible bot</div>
    </div>
  </div>
  <div class="panel p6">
    <div class="p6-ol">
      <div class="li">Phase alpha</div>
      <div class="li">Phase beta</div>
      <div class="li">Phase gamma</div>
    </div>
  </div>
  <div class="panel p7">
    <div class="p7-ul">
      <div class="li">Inside one</div>
      <div class="li">Inside two</div>
    </div>
  </div>
  <div class="panel p8">
    <div class="p8-ol">
      <div class="li">Chapter one</div>
      <div class="li">Chapter two</div>
      <div class="li">Chapter three</div>
    </div>
  </div>
  <div class="panel p9">
    <div class="list-disc pl-6 marker:text-rose-600 marker:font-bold">
      <div class="list-item">TW4 rose disc</div>
      <div class="list-item">TW4 bold mk</div>
    </div>
    <div id="sel-p9" class="tw-sel-line selection:bg-amber-300 selection:text-slate-900">TW4 selected!</div>
  </div>
  <div class="panel p10">
    <div id="sel-p10" class="sel-amber">Hello amber highlight!</div>
  </div>
  <div class="panel p11">
    <div class="sel-parent">
      <div id="sel-p11" class="sel-child">Inherited var() text</div>
    </div>
  </div>
  <div class="panel p12">
    <div id="sel-p12" class="sel-multi">The quick brown fox jumps over the lazy dog</div>
  </div>
</div>
<script>
(function() {
  const m = new URLSearchParams(location.search).get('sel');
  const map = {
    p9:  ['sel-p9',  4, 12],
    p10: ['sel-p10', 6, 21],
    p11: ['sel-p11', 0, 15],
    p12: ['sel-p12', 4, 29],
  };
  if (m && map[m]) {
    const [id, s, e] = map[m];
    const el = document.getElementById(id);
    if (el && el.firstChild) {
      const r = document.createRange();
      r.setStart(el.firstChild, s);
      r.setEnd(el.firstChild, e);
      const sel = window.getSelection();
      sel.removeAllRanges();
      sel.addRange(r);
    }
  }
})();
</script>
</body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m8e_pseudo_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK" "$FONTS_DIR" "$TASK/lakeport.png"

# Capture base Chrome screenshot (P1-P8) plus active-selection captures for P9, P10, P11, P12
TMPDIR=/tmp "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --window-size=640,480 --force-device-scale-factor=2 \
  --screenshot="$TASK/chrome_base.png" "file://$TASK/oracle.html" 2>"$TASK/chrome.err"
for selp in p9 p10 p11 p12; do
  TMPDIR=/tmp "$CHROME" --headless=new --disable-gpu --no-sandbox \
    --window-size=640,480 --force-device-scale-factor=2 \
    --screenshot="$TASK/chrome_${selp}.png" "file://$TASK/oracle.html?sel=${selp}" 2>>"$TASK/chrome.err"
done

python3 - "$TASK" <<'PY'
import sys, os
from PIL import Image

task = sys.argv[1]
lp = Image.open(os.path.join(task, "lakeport.png")).convert("RGB")
ch = Image.open(os.path.join(task, "chrome_base.png")).convert("RGB")

# Composite each selection panel from its own live Chrome selection capture
sel_boxes = {
    "p9":  (430, 248, 620, 348),
    "p10": (20,  364, 210, 464),
    "p11": (225, 364, 415, 464),
    "p12": (430, 364, 620, 464),
}
for name, (x0, y0, x1, y1) in sel_boxes.items():
    src = Image.open(os.path.join(task, f"chrome_{name}.png")).convert("RGB")
    box = (x0 * 2, y0 * 2, x1 * 2, y1 * 2)
    ch.paste(src.crop(box), box)
ch.save(os.path.join(task, "chrome.png"))

assert lp.size == ch.size == (1280, 960), f"size mismatch: {lp.size} vs {ch.size}"
lp_px = lp.load()
ch_px = ch.load()

diff_img = Image.new("RGB", lp.size)
df_px = diff_img.load()
for y in range(lp.size[1]):
    for x in range(lp.size[0]):
        a = lp_px[x, y]
        b = ch_px[x, y]
        d = max(abs(a[0]-b[0]), abs(a[1]-b[1]), abs(a[2]-b[2]))
        if d > 8:
            df_px[x, y] = (255, max(0, 255 - d), 0)
        else:
            df_px[x, y] = (a[0]//3 + 170, a[1]//3 + 170, a[2]//3 + 170)
diff_img.save(os.path.join(task, "diff.png"))

panels = [
    ("p1-mk-color-sz",  (20,  16,  210, 116), 5.0),
    ("p2-mk-ol-bold",   (225, 16,  415, 116), 5.0),
    ("p3-mk-allowed",   (430, 16,  620, 116), 5.0),
    ("p4-mk-str",       (20,  132, 210, 232), 5.0),
    ("p5-mk-none",      (225, 132, 415, 232), 5.0),
    ("p6-mk-counter",   (430, 132, 620, 232), 5.0),
    ("p7-mk-inside",    (20,  248, 210, 348), 5.0),
    ("p8-mk-xform",     (225, 248, 415, 348), 5.0),
    ("p9-tw4-mk-sel",   (430, 248, 620, 348), 5.0),
    ("p10-sel-amber",   (20,  364, 210, 464), 5.0),
    ("p11-sel-var",     (225, 364, 415, 464), 5.0),
    ("p12-sel-multi",   (430, 364, 620, 464), 5.0),
]

fails = 0
for name, (x0, y0, x1, y1), max_mae in panels:
    sx0, sy0, sx1, sy1 = x0 * 2, y0 * 2, x1 * 2, y1 * 2
    total = 0
    count = 0
    for y in range(sy0, sy1):
        for x in range(sx0, sx1):
            a = lp_px[x, y]
            b = ch_px[x, y]
            total += abs(a[0] - b[0]) + abs(a[1] - b[1]) + abs(a[2] - b[2])
            count += 3
    mae = total / count
    status = "PASS" if mae <= max_mae else "FAIL"
    if mae > max_mae:
        fails += 1
    print(f"  [{status}] {name:16s} MAE={mae:.3f} (limit {max_mae:.1f})")

if fails > 0:
    sys.exit(1)
print("[M8e] 12/12 Cairo vs Chrome 159 DPR 2 visual oracle panels PASSED!")
PY
