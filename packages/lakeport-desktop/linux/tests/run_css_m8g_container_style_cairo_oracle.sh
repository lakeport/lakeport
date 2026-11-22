#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m8g-container-style-v1/cairo-oracle}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="${M8G_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW_BIN="$TW_NODE/.bin/tailwindcss"

cat >"$TASK/tw_in.html" <<'HTML'
<div class="tw-host"><div class="tw-card rounded-lg bg-white p-2"></div></div>
HTML
cat >"$TASK/tw_in.css" <<'CSS'
@import "/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/tailwindcss" source(none);
@source "./tw_in.html";
CSS
NODE_PATH="$TW_NODE" "$TW_BIN" -i "$TASK/tw_in.css" -o "$TASK/tw4.css" --minify >"$TASK/tw.log" 2>&1

cat >"$TASK/oracle.css" <<CSS
$(cat "$TASK/tw4.css")

:root { --root-brand: ocean; }
@property --reg-len { syntax: "<length>"; inherits: true; initial-value: 10px; }
@property --reg-col { syntax: "<color>"; inherits: true; initial-value: #ff0000; }
@property --noninh  { syntax: "*"; inherits: false; initial-value: off; }

* { box-sizing: border-box; margin: 0; padding: 0; }
html, body {
  width: 640px; height: 480px; background: #ffffff; overflow: hidden;
}
.stage { position: relative; width: 640px; height: 480px; background: #ffffff; }
.panel {
  position: absolute; width: 192px; height: 106px;
  background: #f1f5f9; border: 2px solid #cbd5e1; border-radius: 6px;
  padding: 10px; overflow: hidden;
}
.p1  { left: 16px;  top: 12px; }
.p2  { left: 224px; top: 12px; }
.p3  { left: 432px; top: 12px; }
.p4  { left: 16px;  top: 130px; }
.p5  { left: 224px; top: 130px; }
.p6  { left: 432px; top: 130px; }
.p7  { left: 16px;  top: 248px; }
.p8  { left: 224px; top: 248px; }
.p9  { left: 432px; top: 248px; }
.p10 { left: 16px;  top: 366px; }
.p11 { left: 224px; top: 366px; }
.p12 { left: 432px; top: 366px; }

.row { display: flex; flex-direction: row; gap: 6px; align-items: center; }
.swatch { width: 28px; height: 76px; border: 4px solid #334155; border-radius: 4px; }
.big-swatch { width: 78px; height: 76px; border: 5px solid #334155; border-radius: 6px; }
.wide-swatch { width: 164px; height: 76px; border: 6px solid #334155; border-radius: 6px; }

/* P1: Normal container + self-exclusion + ::before */
.p1-parent {
  --theme: dark;
  width: 168px; height: 82px; padding: 8px; border-radius: 6px;
  background-color: #1e293b;
  display: flex; flex-direction: row; gap: 10px; align-items: center;
}
.p1-child { width: 70px; height: 56px; border-radius: 4px; background-color: #cbd5e1; }
@container style(--theme: dark) {
  .p1-parent { background-color: #dc2626; }
  .p1-child { background-color: #22c55e; }
  .p1-parent::before {
    content: "";
    display: block;
    width: 56px; height: 56px;
    border-radius: 4px;
    background-color: #3b82f6;
  }
}

/* P2: Boolean existence, empty, initial, unset */
.f-one   { --flag: 1; }
.f-zero  { --flag: 0; }
.f-empty { --flag: ; }
.f-init  { --flag: initial; }
.f-unset { }
.probe { background-color: #64748b; }
@container style(--flag)          { .probe { background-color: #10b981; } }
@container style(--flag: )        { .probe { border-top-color: #f59e0b; border-bottom-color: #f59e0b; } }
@container style(--flag: initial) { .probe { border-top-color: #06b6d4; border-bottom-color: #06b6d4; } }

/* P3: Case sensitivity, var(), fallback, guaranteed-invalid */
.v-box { --tone: Gold; --b: crimson; --a: var(--b); --c: violet; --d: violet; --e: emerald; }
.v-child { background-color: #cbd5e1; }
@container style(--tone: Gold)                  { .v-child { background-color: #eab308; } }
@container style(--tone: gold)                  { .v-child { background-color: #dc2626; } }
@container style(--a: crimson)                  { .v-child { border-top-color: #dc2626; } }
@container style(--c: var(--d))                 { .v-child { border-right-color: #8b5cf6; } }
@container style(--e: var(--missing, emerald))  { .v-child { border-bottom-color: #10b981; } }
.v-gi-child { background-color: #cbd5e1; }
@container style(--ghost: var(--missing))       { .v-gi-child { background-color: #ec4899; border-color: #9d174d; } }

/* P4: @property typed <length> & <color> */
.reg-def { }
.reg-set { font-size: 16px; --reg-len: 1rem; --reg-col: rgb(0, 128, 255); }
.reg-child { background-color: #94a3b8; }
@container style(--reg-len)         { .reg-child { background-color: #22c55e; } }
@container style(--reg-len: 10px)   { .reg-child { border-top-color: #0ea5e9; } }
@container style(--reg-len: 16px)   { .reg-child { border-top-color: #6366f1; } }
@container style(--reg-len: 1rem)   { .reg-child { border-right-color: #14b8a6; } }
@container style(--reg-col: red)    { .reg-child { border-bottom-color: #ef4444; } }
@container style(--reg-col: #0080ff){ .reg-child { border-bottom-color: #0080ff; } }

/* P5: Non-inherited @property */
.ni-outer { --noninh: on; }
.ni-inner { }
.ni-direct, .ni-grand { background-color: #cbd5e1; }
@container style(--noninh: on)  { .ni-direct, .ni-grand { background-color: #22c55e; border-color: #15803d; } }
@container style(--noninh: off) { .ni-direct, .ni-grand { background-color: #3b82f6; border-color: #1d4ed8; } }

/* P6: Compound inner & outer boolean logic */
.cmp-box { --a: 1; --b: 2; }
.cmp-child { background-color: #cbd5e1; }
@container style((--a: 1) and (--b: 2))        { .cmp-child { background-color: #22c55e; } }
@container style(not (--a: 9))                 { .cmp-child { border-top-color: #3b82f6; } }
@container style((--a: 9) or (--b: 2))         { .cmp-child { border-right-color: #a855f7; } }
@container (not style(--a: 9)) and style(--b: 2){ .cmp-child { border-bottom-color: #f97316; } }

/* P7: Named style container & missing-name Kleene UNKNOWN */
.named-outer { container-name: card; --theme: dark; }
.named-inner { --theme: light; }
.named-child { background-color: #cbd5e1; }
@container card style(--theme: dark)        { .named-child { background-color: #7c3aed; } }
@container style(--theme: light)            { .named-child { border-top-color: #f59e0b; } }
@container missing not style(--theme: dark) { .named-child { border-bottom-color: #dc2626; } }

/* P8: Mixed size+style single container */
.mix-outer { container-type: inline-size; width: 168px; --theme: light; }
.mix-inner { --theme: dark; }
.mix-child { background-color: #cbd5e1; }
@container (min-width: 140px) and style(--theme: light) { .mix-child { background-color: #14b8a6; border-top-color: #0f766e; } }
@container (min-width: 140px) and style(--theme: dark)  { .mix-child { border-bottom-color: #dc2626; } }

/* P9: Nested @container size + style multi-container */
.nest-outer { container-type: inline-size; width: 168px; --theme: light; }
.nest-inner { --theme: dark; }
.nest-child { background-color: #cbd5e1; }
@container (min-width: 140px) {
  @container style(--theme: dark) {
    .nest-child { background-color: #10b981; border-color: #047857; }
  }
}

/* P10: Named mixed size+style vs named pure-style */
.nbox-outer { container-name: box; container-type: inline-size; width: 168px; --mode: wide; }
.nbox-inner { container-name: box; --mode: inner; }
.nbox-child { background-color: #cbd5e1; }
@container box (min-width: 140px) and style(--mode: wide)  { .nbox-child { background-color: #2563eb; } }
@container box (min-width: 140px) and style(--mode: inner) { .nbox-child { border-top-color: #dc2626; } }
@container box style(--mode: inner)                        { .nbox-child { border-bottom-color: #f97316; border-right-color: #f97316; } }

/* P11: ::before / ::after matching originating element's style() container */
.pseudo-host {
  --badge: hot;
  width: 168px; height: 82px; padding: 8px; border-radius: 6px;
  background-color: #1e293b;
  display: flex; flex-direction: row; gap: 8px; align-items: center;
}
.pseudo-inner { width: 44px; height: 56px; border-radius: 4px; background-color: #94a3b8; }
@container style(--badge: hot) {
  .pseudo-host { background-color: #dc2626; }
  .pseudo-inner { background-color: #fbbf24; }
  .pseudo-host::before { content: ""; display: block; width: 44px; height: 56px; border-radius: 4px; background-color: #f43f5e; }
  .pseudo-host::after  { content: ""; display: block; width: 44px; height: 56px; border-radius: 4px; background-color: #38bdf8; }
}

/* P12: :root + comma branch list + live TW4 card */
.root-target { background-color: #cbd5e1; }
@container style(--root-brand: forest), style(--root-brand: ocean) {
  .root-target { background-color: #0284c7; border-color: #0369a1; }
}
.tw-host { --surface: dark; }
.tw-card { width: 82px; height: 76px; border: 4px solid #94a3b8; }
@container style(--surface: dark) {
  .tw-card { background-color: #0f172a; border-color: #38bdf8; }
}
CSS

cat >"$TASK/oracle.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body>
<div class="stage">
  <div class="panel p1"><div class="p1-parent"><div class="p1-child"></div></div></div>
  <div class="panel p2">
    <div class="row">
      <div class="f-one"><div class="swatch probe"></div></div>
      <div class="f-zero"><div class="swatch probe"></div></div>
      <div class="f-empty"><div class="swatch probe"></div></div>
      <div class="f-init"><div class="swatch probe"></div></div>
      <div class="f-unset"><div class="swatch probe"></div></div>
    </div>
  </div>
  <div class="panel p3">
    <div class="v-box row">
      <div class="big-swatch v-child"></div>
      <div class="big-swatch v-gi-child"></div>
    </div>
  </div>
  <div class="panel p4">
    <div class="row">
      <div class="reg-def"><div class="big-swatch reg-child"></div></div>
      <div class="reg-set"><div class="big-swatch reg-child"></div></div>
    </div>
  </div>
  <div class="panel p5">
    <div class="ni-outer row">
      <div class="big-swatch ni-direct"></div>
      <div class="ni-inner"><div class="big-swatch ni-grand"></div></div>
    </div>
  </div>
  <div class="panel p6"><div class="cmp-box"><div class="wide-swatch cmp-child"></div></div></div>
  <div class="panel p7"><div class="named-outer"><div class="named-inner"><div class="wide-swatch named-child"></div></div></div></div>
  <div class="panel p8"><div class="mix-outer"><div class="mix-inner"><div class="wide-swatch mix-child"></div></div></div></div>
  <div class="panel p9"><div class="nest-outer"><div class="nest-inner"><div class="wide-swatch nest-child"></div></div></div></div>
  <div class="panel p10"><div class="nbox-outer"><div class="nbox-inner"><div class="wide-swatch nbox-child"></div></div></div></div>
  <div class="panel p11"><div class="pseudo-host"><div class="pseudo-inner"></div></div></div>
  <div class="panel p12">
    <div class="row">
      <div class="big-swatch root-target"></div>
      <div class="tw-host"><div class="tw-card rounded-lg bg-white p-2"></div></div>
    </div>
  </div>
</div>
</body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m8g_container_style_cairo_oracle_test.c" \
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
    ("p1-normal-self-bef", (16,  12,  208, 118), 2.0),
    ("p2-bool-empty-init", (224, 12,  416, 118), 2.0),
    ("p3-case-var-gi",     (432, 12,  624, 118), 2.0),
    ("p4-property-typed",  (16,  130, 208, 236), 2.0),
    ("p5-non-inherited",   (224, 130, 416, 236), 2.0),
    ("p6-compound-bool",   (432, 130, 624, 236), 2.0),
    ("p7-named-unknown",   (16,  248, 208, 354), 2.0),
    ("p8-mixed-single",    (224, 248, 416, 354), 2.0),
    ("p9-nested-multi",    (432, 248, 624, 354), 2.0),
    ("p10-named-mixed",    (16,  366, 208, 472), 2.0),
    ("p11-pseudo-orig",    (224, 366, 416, 472), 2.0),
    ("p12-root-comma-tw4", (432, 366, 624, 472), 2.0),
]

full_mae = box_mae((0, 0, 640, 480))
print(f"  Full-image 1280x960 MAE = {full_mae:.4f}")
fails = 0
for name, box, lim in checks:
    mae = box_mae(box)
    st = "PASS" if mae <= lim else "FAIL"
    if mae > lim: fails += 1
    print(f"  [{st}] {name:20s} MAE={mae:.4f} (limit {lim:.1f})")

if fails > 0:
    sys.exit(1)
print("[M8g] 12/12 Cairo vs Chrome 159 DPR 2 visual oracle panels PASSED!")
PY
