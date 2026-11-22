#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M8L_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m8l-starting-style-v1/oracle}"
CLI="${M8L_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
mkdir -p "$TASK/build" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$TASK/tw_in.html" <<'HTML'
<div class="h-4 w-28 rounded bg-emerald-500 opacity-100 translate-x-0 starting:opacity-0 starting:translate-x-8 starting:bg-rose-500 transition-all duration-1000 ease-linear"></div>
<div class="h-4 w-32 rounded bg-sky-500 hidden opacity-0 opacity-100 transition-all duration-1000 ease-linear transition-discrete"></div>
<div class="h-3 w-36 rounded bg-amber-500"></div>
<div class="h-6 w-36 border-[6px] border-solid border-double border-violet-600 transition-all duration-1000 ease-linear transition-normal"></div>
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
  background: #ffffff;
  border: 1px solid #cbd5e1;
  border-radius: 6px;
  padding: 8px;
  display: flex;
  flex-direction: column;
  gap: 6px;
  overflow: hidden;
}
.bar { height: 18px; width: 120px; border-radius: 4px; }
.c-emerald { background-color: #10b981; }
.c-sky     { background-color: #0ea5e9; }
.c-amber   { background-color: #f59e0b; }
.c-violet  { background-color: #8b5cf6; }
.c-rose    { background-color: #f43f5e; }
.c-teal    { background-color: #14b8a6; }

/* P1: @starting-style initial-mount entry (p=0.25, 0.50, 0.75) */
.p1-a {
  opacity: 1; transform: translateX(0px); background-color: #10b981;
  transition: opacity 2000ms linear, transform 2000ms linear, background-color 2000ms linear;
  @starting-style { opacity: 0; transform: translateX(40px); background-color: #ef4444; }
}
.p1-b {
  opacity: 1; transform: translateX(0px); background-color: #10b981;
  transition: opacity 1000ms linear, transform 1000ms linear, background-color 1000ms linear;
  @starting-style { opacity: 0; transform: translateX(40px); background-color: #ef4444; }
}
.p1-c {
  opacity: 1; transform: translateX(0px); background-color: #10b981;
  transition: opacity 1000ms linear -250ms, transform 1000ms linear -250ms, background-color 1000ms linear -250ms;
  @starting-style { opacity: 0; transform: translateX(40px); background-color: #ef4444; }
}

/* P2: Nested @starting-style + cascade order */
.p2-nested {
  opacity: 1; background-color: #0ea5e9;
  transition: opacity 1000ms linear, background-color 1000ms linear;
  @starting-style { opacity: 0; background-color: #f59e0b; }
}
.p2-start-after {
  opacity: 1; background-color: #22c55e;
  transition: opacity 1000ms linear, background-color 1000ms linear;
}
@starting-style {
  .p2-start-after { opacity: 0.2; background-color: #ef4444; }
}
@starting-style {
  .p2-reg-after { opacity: 0.2; background-color: #ef4444; }
}
.p2-reg-after {
  opacity: 1; background-color: #8b5cf6;
  transition: opacity 1000ms linear, background-color 1000ms linear;
}

/* P3: @starting-style inside @layer/@media/@supports/@scope + invalid prelude */
@layer components {
  @media (min-width: 320px) {
    @supports (transition-behavior: allow-discrete) {
      .p3-cond {
        opacity: 1; background-color: #0ea5e9;
        transition: opacity 1000ms linear, background-color 1000ms linear;
      }
      @starting-style {
        .p3-cond { opacity: 0.2; background-color: #f43f5e; }
      }
    }
  }
}
@scope (.p3-scope-host) {
  .p3-scoped {
    opacity: 1; background-color: #10b981;
    transition: opacity 1000ms linear, background-color 1000ms linear;
  }
  @starting-style {
    .p3-scoped { opacity: 0.2; background-color: #f59e0b; }
  }
}
.p3-bad-prelude {
  opacity: 1; background-color: #14b8a6;
  transition: opacity 1000ms linear, background-color 1000ms linear;
}
@starting-style invalid_prelude {
  .p3-bad-prelude { opacity: 0; background-color: #ef4444; }
}

/* P4: display: none -> block entry with @starting-style */
.p4-enter-half {
  display: block; opacity: 1; transform: translateX(0px); background-color: #2563eb;
  transition: opacity 1000ms linear, transform 1000ms linear;
  @starting-style { opacity: 0; transform: translateX(48px); }
}
.p4-enter-qtr {
  display: block; opacity: 1; transform: translateX(0px); background-color: #10b981;
  transition: opacity 2000ms linear, transform 2000ms linear;
  @starting-style { opacity: 0; transform: translateX(48px); }
}
.is-none { display: none; }
.p4-sib { background-color: #64748b; }

/* P5 & P6: display: block -> none exit (allow-discrete vs normal) */
.p5-cols { display: flex; gap: 10px; height: 88px; }
.p5-col  { flex: 1; display: flex; flex-direction: column; gap: 6px; }
.p5-card { height: 34px; border-radius: 5px; opacity: 1; }
.p5-sib  { height: 24px; border-radius: 4px; background-color: #334155; }

.p5-exit-disc {
  display: block; background-color: #f43f5e;
  transition: opacity 1000ms linear, display 1000ms linear allow-discrete;
}
.p5-exit-norm {
  display: block; background-color: #f43f5e;
  transition: opacity 1000ms linear, display 1000ms linear normal;
}
.p6-exit-done {
  display: block; background-color: #0ea5e9;
  transition: opacity 400ms linear, display 400ms linear allow-discrete;
}
.p6-exit-75 {
  display: block; background-color: #8b5cf6;
  transition: opacity 1000ms linear -250ms, display 1000ms linear -250ms allow-discrete;
}
.is-gone { display: none; opacity: 0; }

/* P7: display: block -> flex 50% flip */
.p7-wrap { display: block; padding: 2px; background-color: #f1f5f9; border-radius: 4px; }
.p7-chip { width: 52px; height: 10px; border-radius: 2px; }
.p7-disc-25 { transition: display 2000ms linear allow-discrete; }
.p7-disc-75 { transition: display 1000ms linear -250ms allow-discrete; }
.p7-norm-25 { transition: display 2000ms linear normal; }
.is-flex    { display: flex; gap: 6px; }

/* P8: visibility transitions under normal */
.p8-grid { display: grid; grid-template-columns: 76px 76px; gap: 8px; padding-top: 6px; justify-content: center; }
.p8-tile { width: 76px; height: 34px; border-radius: 5px; visibility: visible; }
.p8-vh-half  { transition: visibility 1000ms linear; }
.p8-vh-done  { transition: visibility 400ms linear; }
.p8-hv-qtr   { transition: visibility 2000ms linear; }
.p8-hv-delay { transition: visibility 1000ms linear 600ms; }
.is-hidden   { visibility: hidden; }

/* P9: border-style solid -> double (allow-discrete p=0.25 vs p=0.75 vs normal) */
.p9-box { width: 164px; height: 24px; background-color: #eff6ff; border: 6px solid #2563eb; }
.p9-disc-25 { transition: border-style 2000ms linear allow-discrete; }
.p9-disc-75 { transition: border-style 1000ms linear -250ms allow-discrete; }
.p9-norm-25 { transition: border-style 2000ms linear normal; }
.is-double  { border-style: double; }

/* P10: @starting-style positive / zero / negative delay */
.p10-delay-pos {
  background-color: #10b981;
  transition: background-color 1000ms linear 600ms;
  @starting-style { background-color: #ef4444; }
}
.p10-delay-zero {
  background-color: #10b981;
  transition: background-color 1000ms linear 0ms;
  @starting-style { background-color: #ef4444; }
}
.p10-delay-neg {
  background-color: #10b981;
  transition: background-color 1000ms linear -250ms;
  @starting-style { background-color: #ef4444; }
}

/* P11: @supports (transition-behavior: ...) matrix */
.p11-grid { display: grid; grid-template-columns: repeat(3, 44px); gap: 8px; padding-top: 10px; justify-content: center; }
.dot { width: 44px; height: 28px; border-radius: 5px; background-color: #ef4444; }
@supports (transition-behavior: allow-discrete)         { .s-allow    { background-color: #22c55e; } }
@supports (transition-behavior: normal)                 { .s-normal   { background-color: #22c55e; } }
@supports (transition-behavior: allow-discrete, normal) { .s-list     { background-color: #22c55e; } }
@supports not (transition-behavior: bogus)              { .s-bad-kw   { background-color: #10b981; } }
@supports not (transition-behavior: 10px)               { .s-bad-len  { background-color: #10b981; } }
@supports not (transition-behavior: auto)               { .s-bad-auto { background-color: #10b981; } }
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
    <div class="bar p1-a"></div>
    <div class="bar p1-b"></div>
    <div class="bar p1-c"></div>
  </div>
  <div class="panel p2">
    <div class="bar p2-nested"></div>
    <div class="bar p2-start-after"></div>
    <div class="bar p2-reg-after"></div>
  </div>
  <div class="panel p3">
    <div class="bar p3-cond"></div>
    <div class="p3-scope-host"><div class="bar p3-scoped"></div></div>
    <div class="bar p3-bad-prelude"></div>
  </div>
  <div class="panel p4">
    <div id="n131" class="bar p4-enter-half is-none"></div>
    <div id="n132" class="bar p4-enter-qtr is-none"></div>
    <div class="bar p4-sib"></div>
  </div>
  <div class="panel p5">
    <div class="p5-cols">
      <div class="p5-col">
        <div id="n143" class="p5-card p5-exit-disc"></div>
        <div class="p5-sib"></div>
      </div>
      <div class="p5-col">
        <div id="n146" class="p5-card p5-exit-norm"></div>
        <div class="p5-sib"></div>
      </div>
    </div>
  </div>
  <div class="panel p6">
    <div class="p5-cols">
      <div class="p5-col">
        <div id="n153" class="p5-card p6-exit-done"></div>
        <div class="p5-sib"></div>
      </div>
      <div class="p5-col">
        <div id="n156" class="p5-card p6-exit-75"></div>
        <div class="p5-sib"></div>
      </div>
    </div>
  </div>
  <div class="panel p7">
    <div id="n161" class="p7-wrap p7-disc-25">
      <div class="p7-chip c-emerald"></div>
      <div class="p7-chip c-sky"></div>
    </div>
    <div id="n164" class="p7-wrap p7-disc-75">
      <div class="p7-chip c-amber"></div>
      <div class="p7-chip c-violet"></div>
    </div>
    <div id="n167" class="p7-wrap p7-norm-25">
      <div class="p7-chip c-rose"></div>
      <div class="p7-chip c-teal"></div>
    </div>
  </div>
  <div class="panel p8">
    <div class="p8-grid">
      <div id="n172" class="p8-tile p8-vh-half c-emerald"></div>
      <div id="n173" class="p8-tile p8-vh-done c-rose"></div>
      <div id="n174" class="p8-tile p8-hv-qtr is-hidden c-sky"></div>
      <div id="n175" class="p8-tile p8-hv-delay is-hidden c-amber"></div>
    </div>
  </div>
  <div class="panel p9">
    <div id="n181" class="p9-box p9-disc-25"></div>
    <div id="n182" class="p9-box p9-disc-75"></div>
    <div id="n183" class="p9-box p9-norm-25"></div>
  </div>
  <div class="panel p10">
    <div class="bar p10-delay-pos"></div>
    <div class="bar p10-delay-zero"></div>
    <div class="bar p10-delay-neg"></div>
  </div>
  <div class="panel p11">
    <div class="p11-grid">
      <div class="dot s-allow"></div>
      <div class="dot s-normal"></div>
      <div class="dot s-list"></div>
      <div class="dot s-bad-kw"></div>
      <div class="dot s-bad-len"></div>
      <div class="dot s-bad-auto"></div>
    </div>
  </div>
  <div class="panel p12">
    <div class="h-4 w-28 rounded bg-emerald-500 opacity-100 translate-x-0 starting:opacity-0 starting:translate-x-8 starting:bg-rose-500 transition-all duration-1000 ease-linear"></div>
    <div id="n212" class="h-4 w-32 rounded bg-sky-500 opacity-100 transition-all duration-1000 ease-linear transition-discrete"></div>
    <div class="h-3 w-36 rounded bg-amber-500"></div>
    <div id="n214" class="h-6 w-36 border-[6px] border-solid border-violet-600 transition-all duration-1000 ease-linear transition-normal"></div>
  </div>
</div>
<script>
  // Flush Frame 0 initial styles & start initial-mount @starting-style transitions
  void document.body.offsetHeight;
  // Apply Frame 1 mutations matching native harness
  document.getElementById('n131').className = 'bar p4-enter-half';
  document.getElementById('n132').className = 'bar p4-enter-qtr';
  document.getElementById('n143').className = 'p5-card p5-exit-disc is-gone';
  document.getElementById('n146').className = 'p5-card p5-exit-norm is-gone';
  document.getElementById('n153').className = 'p5-card p6-exit-done is-gone';
  document.getElementById('n156').className = 'p5-card p6-exit-75 is-gone';
  document.getElementById('n161').className = 'p7-wrap p7-disc-25 is-flex';
  document.getElementById('n164').className = 'p7-wrap p7-disc-75 is-flex';
  document.getElementById('n167').className = 'p7-wrap p7-norm-25 is-flex';
  document.getElementById('n172').className = 'p8-tile p8-vh-half is-hidden c-emerald';
  document.getElementById('n173').className = 'p8-tile p8-vh-done is-hidden c-rose';
  document.getElementById('n174').className = 'p8-tile p8-hv-qtr c-sky';
  document.getElementById('n175').className = 'p8-tile p8-hv-delay c-amber';
  document.getElementById('n181').className = 'p9-box p9-disc-25 is-double';
  document.getElementById('n182').className = 'p9-box p9-disc-75 is-double';
  document.getElementById('n183').className = 'p9-box p9-norm-25 is-double';
  document.getElementById('n212').className = 'h-4 w-32 rounded bg-sky-500 hidden opacity-0 transition-all duration-1000 ease-linear transition-discrete';
  document.getElementById('n214').className = 'h-6 w-36 border-[6px] border-double border-violet-600 transition-all duration-1000 ease-linear transition-normal';
  void document.body.offsetHeight;
  // Freeze all animations deterministically at t = 500ms!
  for (const a of document.getAnimations()) {
    a.pause();
    a.currentTime = 500;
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
  "$L/tests/css_m8l_starting_style_cairo_oracle_test.c" \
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
    ("p1-start-mount",   (16,  12,  208, 118), 2.0),
    ("p2-nest-order",    (224, 12,  416, 118), 2.0),
    ("p3-cond-scope",    (432, 12,  624, 118), 2.0),
    ("p4-none-to-blk",   (16,  130, 208, 236), 2.0),
    ("p5-exit-disc",     (224, 130, 416, 236), 2.0),
    ("p6-exit-done75",   (432, 130, 624, 236), 2.0),
    ("p7-blk-to-flex",   (16,  248, 208, 354), 2.0),
    ("p8-visibility",    (224, 248, 416, 354), 2.0),
    ("p9-border-style",  (432, 248, 624, 354), 3.0),
    ("p10-delay-posneg", (16,  366, 208, 472), 2.0),
    ("p11-supports",     (224, 366, 416, 472), 2.0),
    ("p12-tailwind-v4",  (432, 366, 624, 472), 3.0),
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
