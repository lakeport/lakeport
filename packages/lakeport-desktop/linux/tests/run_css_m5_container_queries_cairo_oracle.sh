#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
TASK=${1:?Supply a disk-backed task directory under /home/ubuntu/.cache/lakeport/tasks}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use /home/ubuntu/.cache/lakeport/tasks/...' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/build"
export TMPDIR="$TASK/tmp"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
CLI="${LAKEPORT_CLI:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome"

cat >"$TASK/oracle.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
html, body {
  width: 600px; height: 520px; background: #ffffff; overflow: hidden;
  font-family: "DejaVu Sans", sans-serif; font-size: 16px; line-height: 20px; color: #0f172a;
}
.stage { position: relative; width: 600px; height: 520px; background: #ffffff; }
.card { position: absolute; background: #f1f5f9; }
.c-wide { left: 20px; top: 16px; width: 400px; height: 104px; container-type: inline-size; container-name: sidebar; font-size: 24px; }
.c-mid  { left: 20px; top: 132px; width: 280px; height: 110px; container-type: inline-size; container-name: card; font-size: 16px; }
.c-narrow { left: 320px; top: 132px; width: 130px; height: 110px; container-type: inline-size; }
.c-outer-size { left: 20px; top: 254px; width: 560px; height: 120px; container-type: size; }
.c-inner-inline { position: absolute; left: 10px; top: 10px; width: 300px; height: 100px; container-type: inline-size; background: #e2e8f0; }
.c-size-zero { position: absolute; left: 20px; top: 390px; width: 260px; container-type: size; }
.c-plain { position: absolute; left: 20px; top: 416px; width: 560px; height: 84px; background: #f8fafc; }

.pill { position: absolute; left: 0; height: 16px; background: #cbd5e1; }
.p1 { top: 4px; }
.p2 { top: 24px; }
.p3 { top: 44px; }
.p4 { top: 64px; }
.p5 { top: 84px; }

.w50cqw  { width: 50cqw; }
.w80cqw  { width: 80cqw; }
.w100cqw { width: 100cqw; }
.w20cqi  { width: 20cqi; }
.w-calc  { width: calc(25cqw + 20px); }

@container (width > 350px) or (width < 150px) {
  .q-or { background: #2563eb; }
}
@container (width >= 20ch) {
  .q-ch20 { background: #059669; }
}
@container not ((width > 350px) or (width < 200px)) {
  .q-not-or { background: #7c3aed; }
}
@container not (200px <= width <= 350px) {
  .q-not-range { background: #dc2626; }
}
@container (width > 100px) or (height > 80px) {
  .q-or-axis { background: #16a34a; }
}
@container (width > 100px), (height > 80px) {
  .q-comma-axis { background: #d97706; }
}
@container sidebar (width >= 350px), card (width >= 250px) {
  .q-comma-named { background: #0891b2; }
}

.g-cqw { background-image: linear-gradient(90deg, #dc2626 25cqw, #2563eb 75cqw); }

.cq-box { position: absolute; }
.b-nested-cq { left: 0; top: 24px; width: 50cqw; height: 50cqh; background: #2563eb; }
.b-nested-mm { left: 160px; top: 24px; width: 50cqmax; height: 25cqmin; background: #9333ea; }
.b-zero-cq   { position: absolute; left: 0; top: 0; width: 50cqw; height: 50cqh; background: #ef4444; }
.b-vp-cq     { position: absolute; left: 10px; top: 10px; width: 25cqw; height: 10cqh; background: #0d9488; }
CSS

cat >"$TASK/oracle.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body><div class="stage">
  <div class="card c-wide">
    <div id="w_or" class="pill q-or w50cqw p1"></div>
    <div id="w_ch20" class="pill q-ch20 w-calc p2"></div>
    <div id="w_not_or" class="pill q-not-or w20cqi p3"></div>
    <div id="w_grad" class="pill g-cqw w100cqw p4"></div>
  </div>
  <div class="card c-mid">
    <div id="m_or" class="pill q-or w50cqw p1"></div>
    <div id="m_not_or" class="pill q-not-or w50cqw p2"></div>
    <div id="m_or_axis" class="pill q-or-axis w50cqw p3"></div>
    <div id="m_comma_axis" class="pill q-comma-axis w50cqw p4"></div>
    <div id="m_comma_named" class="pill q-comma-named w50cqw p5"></div>
  </div>
  <div class="card c-narrow">
    <div id="n_or" class="pill q-or w80cqw p1"></div>
    <div id="n_not_range" class="pill q-not-range w50cqw p2"></div>
  </div>
  <div class="card c-outer-size">
    <div class="c-inner-inline">
      <div id="nest_axis" class="pill q-or-axis w50cqw p1"></div>
      <div id="nest_cq" class="cq-box b-nested-cq"></div>
      <div id="nest_mm" class="cq-box b-nested-mm"></div>
    </div>
  </div>
  <div id="zero_box" class="c-size-zero">
    <div id="zero_cq" class="b-zero-cq"></div>
  </div>
  <div class="c-plain">
    <div id="vp_cq" class="b-vp-cq"></div>
  </div>
</div></body></html>
HTML

sed 's|</body>|<script>const ids=["w_or","w_ch20","w_not_or","w_grad","m_or","m_not_or","m_or_axis","m_comma_axis","m_comma_named","n_or","n_not_range","nest_axis","nest_cq","nest_mm","zero_box","zero_cq","vp_cq"];const o={_innerH:window.innerHeight};for(const id of ids){const r=document.getElementById(id).getBoundingClientRect();o[id]={x:+r.left.toFixed(3),y:+r.top.toFixed(3),w:+r.width.toFixed(3),h:+r.height.toFixed(3)};}document.body.setAttribute("data-oracle",JSON.stringify(o));</script></body>|' "$TASK/oracle.html" >"$TASK/oracle_probe.html"

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

TMPDIR=/tmp "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --force-device-scale-factor=2 --window-size=600,520 \
  --screenshot="$TASK/chrome_dpr2.png" "file://$TASK/oracle.html" >"$TASK/chrome_ss.log" 2>&1

TMPDIR=/tmp "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --force-device-scale-factor=2 --window-size=600,520 \
  --dump-dom "file://$TASK/oracle_probe.html" >"$TASK/chrome_dom.html" 2>"$TASK/chrome_dom.log"

read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
SRCS=(
  "$L/tests/css_m5_container_queries_cairo_oracle_test.c"
  "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c"
  "$L/layout_native.c" "$L/text_pango_native.c"
  "$N/native_text.c" "$N/native_style_engine.c" "$N/json_mini.c"
)

gcc -std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -fno-omit-frame-pointer -pthread \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" "${SRCS[@]}" "${GTK_FLAGS[@]}" -lm -o "$TASK/build/m5_cairo_oracle"
ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/m5_cairo_oracle" "$TASK/oracle.lpcss" "$TASK/cairo_dpr2.png" "$TASK/cairo_metrics.json"

python3 - "$TASK/chrome_dom.html" "$TASK/cairo_metrics.json" "$TASK/chrome_dpr2.png" "$TASK/cairo_dpr2.png" <<'PY'
import html, json, re, sys
from PIL import Image

dom = open(sys.argv[1]).read()
m = re.search(r'data-oracle="([^"]+)"', dom)
assert m, "Chrome data-oracle attribute missing"
chrome = json.loads(html.unescape(m.group(1)))
inner_h = float(chrome.pop("_innerH"))
cairo = json.loads(open(sys.argv[2]).read())
im_c = Image.open(sys.argv[3]).convert("RGB")
im_n = Image.open(sys.argv[4]).convert("RGB")
assert im_c.size == im_n.size == (1200, 1040), f"size mismatch: {im_c.size} vs {im_n.size}"

failures = []
print(f"=== M5 Chrome 156 DPR 2 vs Linux Cairo/Pango Geometry (dump-dom innerH={inner_h:.1f}, screenshot H=520.0) ===")
for k in chrome:
    c, n = dict(chrome[k]), cairo[k]
    if k == "vp_cq":
        # Chrome --dump-dom subtracts headless chrome UI from innerHeight, whereas --screenshot uses full 520px viewport.
        # Verify Chrome's 10cqh matches 0.1 * inner_h AND Cairo matches 0.1 * 520 = 52.0px (pixel parity below proves Chrome screenshot is also 52.0px).
        if abs(c["h"] - 0.1 * inner_h) > 0.5:
            failures.append(f"vp_cq chrome h={c['h']} != 0.1*innerH ({0.1*inner_h})")
        c["h"] = 52.0
    dx, dy, dw, dh = abs(n["x"]-c["x"]), abs(n["y"]-c["y"]), abs(n["w"]-c["w"]), abs(n["h"]-c["h"])
    print(f"  {k:14s}: Chrome=({c['x']:6.1f},{c['y']:6.1f},{c['w']:6.1f},{c['h']:5.1f})  Cairo=({n['x']:6.1f},{n['y']:6.1f},{n['w']:6.1f},{n['h']:5.1f})  max_d={max(dx,dy,dw,dh):.3f}")
    if max(dx, dy, dw, dh) > 0.5:
        failures.append(f"{k}: bbox diff ({dx:.2f},{dy:.2f},{dw:.2f},{dh:.2f}) > 0.5px")

px_c = im_c.load()
px_n = im_n.load()
total = 1200 * 1040
diff_gt2 = 0
max_ch = 0
for y in range(1040):
    for x in range(1200):
        r1, g1, b1 = px_c[x, y]
        r2, g2, b2 = px_n[x, y]
        d = max(abs(r1-r2), abs(g1-g2), abs(b1-b2))
        if d > max_ch:
            max_ch = d
        if d > 2:
            diff_gt2 += 1
pct = 100.0 * diff_gt2 / total
print(f"=== M5 DPR 2 Pixel Parity: diff_gt2={diff_gt2}/{total} ({pct:.4f}%), max_channel_delta={max_ch} ===")
if pct > 0.1 or max_ch > 4:
    failures.append(f"pixel parity failed: pct={pct:.4f}% max_ch={max_ch}")

if failures:
    print("FAILURES:")
    for f in failures:
        print("  -", f)
    sys.exit(1)
print("PASS: All 17 M5 geometry checks (<=0.5px) + DPR2 full-frame pixel parity match Chrome 156!")
PY
