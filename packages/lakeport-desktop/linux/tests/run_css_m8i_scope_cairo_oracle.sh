#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:-/home/ubuntu/.cache/lakeport/tasks/css-m8i-scope-v1/cairo-oracle}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="${M8I_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW_BIN="$TW_NODE/.bin/tailwindcss"

cat >"$TASK/tw_in.html" <<'HTML'
<div class="tw-scope"><div class="tw-card rounded-lg bg-white p-2"></div></div>
HTML
cat >"$TASK/tw_in.css" <<'CSS'
@import "/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/tailwindcss" source(none);
@source "./tw_in.html";
CSS
NODE_PATH="$TW_NODE" "$TW_BIN" -i "$TASK/tw_in.css" -o "$TASK/tw4.css" --minify >"$TASK/tw.log" 2>&1

cat >"$TASK/oracle.css" <<CSS
$(cat "$TASK/tw4.css")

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
.xs-swatch  { width: 32px; height: 68px; border: 4px solid #334155; border-radius: 4px; background-color: #cbd5e1; }
.q-swatch   { width: 36px; height: 76px; border: 4px solid #334155; border-radius: 4px; background-color: #cbd5e1; }
.sm-swatch  { width: 42px; height: 60px; border: 4px solid #334155; border-radius: 4px; background-color: #cbd5e1; }
.tri-swatch { width: 48px; height: 76px; border: 4px solid #334155; border-radius: 5px; background-color: #cbd5e1; }
.big-swatch { width: 78px; height: 76px; border: 5px solid #334155; border-radius: 6px; background-color: #cbd5e1; }

/* P1: Basic @scope + direct decl (0,0,0) + implicit :where(:scope) + :scope > .direct */
.p1-card { padding: 6px; border: 4px solid #6366f1; border-radius: 6px; }
@scope (.p1-card) {
  background-color: #1e293b;
  border-color: #38bdf8;
  .p1-item { background-color: #22c55e; }
  :scope > .p1-direct { background-color: #f59e0b; }
}

/* P2: & (0,0,0) vs unscoped (0,1,0) and :scope (0,1,0) + prox 0 vs unscoped (0,1,0) */
.p2-root { background-color: #10b981; border-color: #047857; }
@scope (.p2-root) {
  & { background-color: #ef4444; }
}
@scope (.p2-root2) {
  :scope { background-color: #3b82f6; border-color: #1d4ed8; }
}
.p2-root2 { background-color: #ef4444; }

/* P3: Donut scope + nested re-entry */
.donut-card, .rcard { padding: 4px; background-color: #e2e8f0; border-radius: 4px; }
@scope (.donut-card) to (.d-slot) {
  .d-box { background-color: #22c55e; border-color: #15803d; }
  .d-slot { background-color: #ef4444; }
}
@scope (.rcard) to (.rcard) {
  .rbox { background-color: #8b5cf6; border-color: #6d28d9; }
}

/* P4: Limit selector semantics: to (:scope > .stop) vs grandchild .stop, and empty to (:scope) */
@scope (.lim-a) to (:scope > .stop) {
  .lim-t { background-color: #14b8a6; border-color: #0f766e; }
}
@scope (.lim-self) to (:scope) {
  :scope { background-color: #dc2626; }
  .lim-t { background-color: #dc2626; }
}

/* P5: Scoping proximity beats source order */
@scope (.light) {
  .prox-box { background-color: #facc15; border-color: #ca8a04; }
}
@scope (.dark) {
  .prox-box { background-color: #1e293b; border-color: #38bdf8; }
}

/* P6: Specificity, @layer, !important vs proximity */
@scope (.outer-c) {
  .inner-c .box-sp { background-color: #ec4899; border-color: #be185d; }
}
@scope (.inner-c) {
  .box-sp { background-color: #22c55e; }
}
@layer base {
  @scope (.inner-c) {
    .box-ly { background-color: #ef4444; }
  }
}
@scope (.outer-c) {
  .box-ly { background-color: #0284c7; border-color: #0369a1; }
}
@scope (.inner-c) {
  .box-im { background-color: #10b981 !important; border-color: #047857 !important; }
}
@scope (.outer-c) {
  .box-im { background-color: #dc2626 !important; }
}

/* P7: Relative combinators (> .c1, + .c2, ~ .c3) + scoped vs later unscoped */
@scope (.rel-root) {
  > .c1 { background-color: #3b82f6; }
  .c1 + .c2 { background-color: #a855f7; }
  .c1 ~ .c3 { background-color: #14b8a6; }
  .eq-box { background-color: #22c55e; }
}
.eq-box { background-color: #dc2626; }

/* P8: Nested @scope (depth 2) + outer limit inside inner + orphan inner */
@scope (.n-outer) to (.n-stop) {
  @scope (.n-inner) {
    .leaf { background-color: #22c55e; border-color: #15803d; }
  }
}

/* P9: Nested @scope inside style rule + @media/@supports @scope */
.host-nest {
  @scope (&) to (.stop) {
    .kid { background-color: #f97316; border-color: #c2410c; }
  }
}
@media (min-width: 100px) {
  @supports (display: flex) {
    @scope (.cond-root) {
      .kid { background-color: #06b6d4; border-color: #0e7490; }
    }
  }
}

/* P10: Pseudo-elements & custom properties inside @scope */
.ps-root {
  width: 168px; height: 82px; padding: 8px; border-radius: 6px;
  background-color: #1e293b;
  display: flex; flex-direction: row; gap: 10px; align-items: center;
}
.ps-kid {
  display: flex; flex-direction: row; gap: 8px; align-items: center;
  width: 96px; height: 56px; padding: 6px; border-radius: 4px;
  background-color: #475569;
}
@scope (.ps-root) {
  --accent: #7c3aed;
  :scope::before {
    content: ""; display: block; width: 44px; height: 56px;
    border-radius: 4px; background-color: var(--accent);
  }
  .ps-kid::after {
    content: ""; display: block; width: 44px; height: 44px;
    border-radius: 4px; background-color: #f43f5e;
  }
}

/* P11: Prelude-less @scope + multi-root list + standalone :scope */
@scope {
  .preludeless { background-color: #0ea5e9; border-color: #0369a1; }
}
@scope (.mr-a, .mr-b) {
  .mr-t { background-color: #eab308; border-color: #a16207; }
}
:scope .sc-desc { background-color: #a7f3d0; border-color: #10b981; }

/* P12: Multiple matching ancestor roots (min proximity) + live minified TW4 */
@scope (.dup) {
  .dup-t { background-color: #22c55e; border-color: #15803d; }
}
@scope (.mid) {
  .dup-t { background-color: #ef4444; }
}
.tw-card { width: 78px; height: 76px; border: 4px solid #94a3b8; }
@scope (.tw-scope) {
  .tw-card { background-color: #0f172a; border-color: #38bdf8; }
}
CSS

cat >"$TASK/oracle.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"></head>
<body>
<link rel="stylesheet" href="oracle.css">
<div class="stage">
  <div class="panel p1">
    <div class="row">
      <div class="p1-card row">
        <div class="sm-swatch p1-item"></div>
        <div class="sm-swatch p1-direct"></div>
      </div>
      <div class="sm-swatch p1-item"></div>
    </div>
  </div>
  <div class="panel p2">
    <div class="row">
      <div class="big-swatch p2-root"></div>
      <div class="big-swatch p2-root2"></div>
    </div>
  </div>
  <div class="panel p3">
    <div class="row">
      <div class="donut-card row">
        <div class="xs-swatch d-box"></div>
        <div class="d-slot"><div class="xs-swatch d-box"></div></div>
      </div>
      <div class="rcard row">
        <div class="xs-swatch rbox"></div>
        <div class="rcard"><div class="xs-swatch rbox"></div></div>
      </div>
    </div>
  </div>
  <div class="panel p4">
    <div class="row">
      <div class="lim-a row">
        <div class="stop"><div class="tri-swatch lim-t"></div></div>
        <div class="wrap"><div class="stop"><div class="tri-swatch lim-t"></div></div></div>
      </div>
      <div class="lim-self"><div class="tri-swatch lim-t"></div></div>
    </div>
  </div>
  <div class="panel p5">
    <div class="row">
      <div class="dark"><div class="light"><div class="big-swatch prox-box"></div></div></div>
      <div class="light"><div class="dark"><div class="big-swatch prox-box"></div></div></div>
    </div>
  </div>
  <div class="panel p6">
    <div class="outer-c">
      <div class="inner-c row">
        <div class="tri-swatch box-sp"></div>
        <div class="tri-swatch box-ly"></div>
        <div class="tri-swatch box-im"></div>
      </div>
    </div>
  </div>
  <div class="panel p7">
    <div class="rel-root row">
      <div class="q-swatch c1"></div>
      <div class="q-swatch c2"></div>
      <div class="q-swatch c3"></div>
      <div class="q-swatch eq-box"></div>
    </div>
  </div>
  <div class="panel p8">
    <div class="row">
      <div class="n-outer row">
        <div class="n-inner row">
          <div class="tri-swatch leaf"></div>
          <div class="n-stop"><div class="tri-swatch leaf"></div></div>
        </div>
      </div>
      <div class="n-inner"><div class="tri-swatch leaf"></div></div>
    </div>
  </div>
  <div class="panel p9">
    <div class="row">
      <div class="host-nest row">
        <div class="tri-swatch kid"></div>
        <div class="stop"><div class="tri-swatch kid"></div></div>
      </div>
      <div class="cond-root"><div class="tri-swatch kid"></div></div>
    </div>
  </div>
  <div class="panel p10">
    <div class="ps-root"><div class="ps-kid"></div></div>
  </div>
  <div class="panel p11">
    <div class="row">
      <div class="tri-swatch preludeless"></div>
      <div class="mr-b"><div class="tri-swatch mr-t"></div></div>
      <div class="tri-swatch sc-desc"></div>
    </div>
  </div>
  <div class="panel p12">
    <div class="row">
      <div class="dup"><div class="mid"><div class="dup"><div class="big-swatch dup-t"></div></div></div></div>
      <div class="tw-scope"><div class="tw-card rounded-lg bg-white p-2"></div></div>
    </div>
  </div>
</div>
</body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m8i_scope_cairo_oracle_test.c" \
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
    ("p1-basic-direct",    (16,  12,  208, 118), 2.0),
    ("p2-amp-vs-scope",    (224, 12,  416, 118), 2.0),
    ("p3-donut-reentry",   (432, 12,  624, 118), 2.0),
    ("p4-limit-semantics", (16,  130, 208, 236), 2.0),
    ("p5-prox-order",      (224, 130, 416, 236), 2.0),
    ("p6-spec-layer-imp",  (432, 130, 624, 236), 2.0),
    ("p7-rel-comb-eq",     (16,  248, 208, 354), 2.0),
    ("p8-nested-depth2",   (224, 248, 416, 354), 2.0),
    ("p9-style-cond-nest", (432, 248, 624, 354), 2.0),
    ("p10-pseudo-var",     (16,  366, 208, 472), 2.0),
    ("p11-preludeless",    (224, 366, 416, 472), 2.0),
    ("p12-minprox-tw4",    (432, 366, 624, 472), 2.0),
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
print("[M8i] 12/12 Cairo vs Chrome 159 DPR 2 visual oracle panels PASSED!")
PY
