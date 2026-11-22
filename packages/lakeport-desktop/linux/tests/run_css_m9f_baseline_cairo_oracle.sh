#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M9F_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m9f-baseline-v1/oracle}"
CLI="${M9F_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
mkdir -p "$TASK/build" "$TASK/tmp" "$TASK/fonts"

# Copy deterministic TTF fonts for @font-face parity across Chrome, Cairo, Windows D2D, Apple CG
cp -f /usr/share/fonts/truetype/dejavu/DejaVuSans.ttf "$TASK/fonts/OracleSans.ttf"
cp -f /usr/share/fonts/truetype/liberation/LiberationSerif-Regular.ttf "$TASK/fonts/OracleSerif.ttf"

# 1. Generate live Tailwind CSS v4.3.5 utilities for P12 (without Preflight)
cat > "$TASK/tw_p12.html" <<'HTML'
<div class="hyphens-manual rounded-md bg-blue-600 text-white"></div>
HTML
cat > "$TASK/tw_in.css" <<CSS
@import "$TW_NODE/tailwindcss/theme.css";
@import "$TW_NODE/tailwindcss/utilities.css" source(none);
@source "$TASK/tw_p12.html";
CSS
"$TW" -i "$TASK/tw_in.css" -o "$TASK/tw_p12.css" --minify

cat > "$TASK/base.css" <<'CSS'
@font-face {
  font-family: "OracleSans";
  src: url("fonts/OracleSans.ttf") format("truetype");
  font-weight: 400;
  font-style: normal;
}
@font-face {
  font-family: "OracleSerif";
  src: url("fonts/OracleSerif.ttf") format("truetype");
  font-weight: 400;
  font-style: normal;
}
* { box-sizing: border-box; }
html, body {
  margin: 0; padding: 0;
  width: 640px; height: 480px;
  background-color: #f1f5f9;
  font-family: "OracleSans", sans-serif;
  font-size: 13px;
  line-height: 1.25;
  color: #0f172a;
  overflow: hidden;
}
.stage {
  position: relative;
  width: 640px; height: 480px;
  background-color: #f1f5f9;
}
.panel {
  position: absolute;
  width: 192px; height: 106px;
  background-color: #ffffff;
  border: 1px solid #cbd5e1;
  border-radius: 6px;
  overflow: hidden;
  padding: 6px;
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

/* P1: :lang() Extended Filtering */
.lang-card {
  display: block;
  height: 26px;
  margin-bottom: 6px;
  padding: 4px 8px;
  background-color: #e2e8f0;
  border-left: 4px solid #94a3b8;
  border-radius: 3px;
}
.lang-sub {
  display: block;
  height: 18px;
  padding: 0 4px;
  background-color: #f8fafc;
  border-left: 4px solid #94a3b8;
}
.lang-txt { font-size: 12px; line-height: 16px; }
.lang-card:lang(de) {
  background-color: #dbeafe;
  border-left-color: #2563eb;
}
.lang-card:lang(de-CH) {
  color: #1d4ed8;
  border-left-color: #dc2626;
}
.lang-card:lang(fr) {
  background-color: #dcfce7;
  border-left-color: #16a34a;
  color: #15803d;
}
.lang-sub:lang(de) {
  background-color: #fecaca;
  border-left-color: #ef4444;
}

/* P2 & P3: Multi-locale hyphens: auto & empty lang="" */
.hyph-col {
  position: absolute;
  top: 8px;
  width: 82px;
  padding: 4px 5px;
  background-color: #f8fafc;
  border: 1px solid #cbd5e1;
  font-size: 13px;
  line-height: 17px;
}
.col-a { left: 8px; }
.col-b { left: 98px; }
.hyph-auto { hyphens: auto; }
.hyph-none { hyphens: none; }
.hyph-manual { hyphens: manual; }

/* P4: hyphens: none vs manual */
.hyph-wide {
  display: block;
  width: 90px;
  padding: 3px 5px;
  margin-bottom: 6px;
  background-color: #f8fafc;
  border: 1px solid #cbd5e1;
  font-size: 12px;
  line-height: 16px;
}

/* P5: Custom hyphenate-character */
.hc-box {
  display: block;
  width: 74px;
  padding: 3px 5px;
  margin-bottom: 6px;
  background-color: #fefce8;
  border: 1px solid #eab308;
  font-size: 13px;
  line-height: 17px;
  hyphens: manual;
}
.hc-tilde { hyphenate-character: "~"; }
.hc-eq    { hyphenate-character: "=="; }

/* P6: hyphenate-limit-chars */
.hlc-box {
  display: block;
  width: 68px;
  padding: 3px 5px;
  margin-bottom: 6px;
  background-color: #eff6ff;
  border: 1px solid #60a5fa;
  font-size: 13px;
  line-height: 17px;
  hyphens: auto;
}
.hlc-allow { hyphenate-limit-chars: 5 2 2; }
.hlc-block { hyphenate-limit-chars: 16 2 2; }

/* P7: content-visibility: hidden + contain-intrinsic-size */
.cv-hidden-box {
  display: block;
  content-visibility: hidden;
  contain-intrinsic-size: 150px 52px;
  background-color: #dbeafe;
  border: 2px solid #2563eb;
  border-radius: 4px;
  margin-bottom: 8px;
}
.cv-red-child {
  display: block;
  width: 140px;
  height: 44px;
  background-color: #dc2626;
}
.cv-after-bar {
  display: block;
  width: 150px;
  height: 22px;
  background-color: #16a34a;
  border-radius: 3px;
}

/* P8: contain: size + logical contain-intrinsic-inline-size & block-size */
.cis-horiz {
  position: absolute;
  left: 12px; top: 16px;
  contain: size;
  contain-intrinsic-inline-size: 76px;
  contain-intrinsic-block-size: 46px;
  background-color: #2563eb;
  border-radius: 4px;
}
.cis-vert {
  position: absolute;
  left: 112px; top: 12px;
  writing-mode: vertical-rl;
  contain: size;
  contain-intrinsic-inline-size: 76px;
  contain-intrinsic-block-size: 46px;
  background-color: #7c3aed;
  border-radius: 4px;
}

/* P9: font-size-adjust (ex-height & cap-height) */
.fsa-line {
  display: block;
  font-family: "OracleSerif", serif;
  font-size: 16px;
  line-height: 28px;
  color: #0f172a;
}
.fsa-none { font-size-adjust: none; }
.fsa-ex   { font-size-adjust: 0.72; color: #1d4ed8; }
.fsa-cap  { font-size-adjust: cap-height 0.50; color: #047857; }

/* P10: unicode-bidi */
.bidi-row {
  display: block;
  width: 166px;
  padding: 6px 8px;
  margin-bottom: 8px;
  background-color: #f8fafc;
  border: 1px solid #94a3b8;
  font-size: 15px;
  line-height: 20px;
}
.bidi-override-rtl {
  direction: rtl;
  unicode-bidi: bidi-override;
  color: #b91c1c;
}
.bidi-isolate-ltr {
  direction: ltr;
  unicode-bidi: isolate;
  color: #1d4ed8;
}

/* P11: text-combine-upright: all inside vertical-rl */
.tcu-stage {
  position: relative;
  width: 170px;
  height: 90px;
  writing-mode: vertical-rl;
  background-color: #f8fafc;
  border: 1px solid #cbd5e1;
  padding: 6px;
  font-size: 20px;
  line-height: 26px;
}
.tcu-chip {
  display: inline-block;
  text-combine-upright: all;
  background-color: #dbeafe;
  color: #1e3a8a;
  padding: 1px 2px;
  margin: 4px 0;
}
.tcu-chip-2 {
  background-color: #dcfce7;
  color: #14532d;
}

/* P12: @supports + page-break-* aliases + Live Tailwind v4.3.5 */
.sup-badge {
  display: block;
  width: 160px;
  height: 30px;
  padding: 6px 8px;
  margin-bottom: 8px;
  background-color: #dc2626;
  border-radius: 4px;
  page-break-before: always;
  page-break-after: avoid;
  page-break-inside: avoid;
}
.sup-txt { color: #ffffff; font-size: 13px; line-height: 18px; }
@supports selector(:lang(de)) and (hyphenate-character: "~") and (hyphenate-limit-chars: 6 3 3)
  and (content-visibility: hidden) and (contain-intrinsic-size: auto 200px)
  and (font-size-adjust: cap-height 0.7) and (unicode-bidi: bidi-override)
  and (text-combine-upright: all) and (page-break-before: always) {
  .sup-badge { background-color: #16a34a; }
}
.tw-box {
  display: block;
  width: 66px;
  padding: 4px 6px;
  font-size: 13px;
  line-height: 17px;
}
CSS

cat "$TASK/base.css" "$TASK/tw_p12.css" > "$TASK/oracle.css"
"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss"

# 2. Generate matching HTML for Chrome 159 headless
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
    <div class="lang-card" lang="de-CH"><span class="lang-txt">de-CH</span></div>
    <div class="lang-card" lang="fr-CA"><span class="lang-txt">fr-CA</span></div>
    <div class="lang-card" lang="de"><div class="lang-sub" lang=""><span class="lang-txt">reset</span></div></div>
  </div>
  <div class="panel p2">
    <div class="hyph-col hyph-auto col-a" lang="en-US">super&shy;natural</div>
    <div class="hyph-col hyph-auto col-b" lang="">supernatural</div>
  </div>
  <div class="panel p3">
    <div class="hyph-col hyph-auto col-a" lang="de-DE">Donau&shy;dampf&shy;schiff</div>
    <div class="hyph-col hyph-auto col-b" lang="fr-FR">déve&shy;loppe&shy;ment</div>
  </div>
  <div class="panel p4">
    <div class="hyph-wide hyph-none" lang="en-US">micro&shy;architecture</div>
    <div class="hyph-wide hyph-manual" lang="en-US">micro&shy;architecture</div>
  </div>
  <div class="panel p5">
    <div class="hc-box hc-tilde" lang="en-US">extra&shy;ordinary</div>
    <div class="hc-box hc-eq" lang="en-US">extra&shy;ordinary</div>
  </div>
  <div class="panel p6">
    <div class="hlc-box hlc-allow" lang="en-US">typography</div>
    <div class="hlc-box hlc-block" lang="en-US">typography</div>
  </div>
  <div class="panel p7">
    <div class="cv-hidden-box"><div class="cv-red-child"></div></div>
    <div class="cv-after-bar"></div>
  </div>
  <div class="panel p8">
    <div class="cis-horiz"></div>
    <div class="cis-vert"></div>
  </div>
  <div class="panel p9">
    <div class="fsa-line fsa-none">Lakeport 16px</div>
    <div class="fsa-line fsa-ex">Lakeport 16px</div>
    <div class="fsa-line fsa-cap">Lakeport 16px</div>
  </div>
  <div class="panel p10">
    <div class="bidi-row bidi-override-rtl">Lakeport</div>
    <div class="bidi-row bidi-isolate-ltr">Lakeport</div>
  </div>
  <div class="panel p11">
    <div class="tcu-stage"><span class="tcu-chip">26</span><span class="tcu-chip tcu-chip-2">04</span></div>
  </div>
  <div class="panel p12">
    <div class="sup-badge"><span class="sup-txt">M9f OK</span></div>
    <div class="tw-box hyphens-manual rounded-md bg-blue-600 text-white" lang="en-US">inter&shy;face</div>
  </div>
</div>
</body>
</html>
HTML

CHROME_TMP=$(mktemp -d /tmp/lp_m9f_XXXXXX)
TMPDIR="$CHROME_TMP" "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --hide-scrollbars --force-device-scale-factor=2 --window-size=640,480 \
  --user-data-dir="$CHROME_TMP/prof" \
  --screenshot="$TASK/chrome.png" "file://$TASK/oracle.html" 2>/dev/null
rm -rf "$CHROME_TMP"

# 3. Build & run Lakeport Linux Cairo oracle (ASan + UBSan)
gcc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -Wall -Wextra -Werror -Wno-unused-function \
  -I"$L" -I"$L/tests" -I"$N" -I"$ROOT/packages/lakeport-web/host" \
  $(pkg-config --cflags gtk4 pangocairo pangoft2 pango cairo fontconfig freetype2 glib-2.0 harfbuzz) \
  "$L/tests/css_m9f_baseline_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$L/text_pango_native.c" "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  -o "$TASK/build/m9f_cairo_oracle" \
  $(pkg-config --libs gtk4 pangocairo pangoft2 pango cairo fontconfig freetype2 glib-2.0 harfbuzz) -lm

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/m9f_cairo_oracle" "$TASK/oracle.lpcss" "$TASK" "$TASK/fonts" "$TASK/cairo.png"

# 4. Compare Chrome 159 vs Linux Cairo across all 12 panels + write 4x diff map
python3 - "$TASK/chrome.png" "$TASK/cairo.png" "$TASK/diff_cairo.png" <<'PY'
import sys
from PIL import Image, ImageChops

c_im = Image.open(sys.argv[1]).convert("RGB")
l_im = Image.open(sys.argv[2]).convert("RGB")
assert c_im.size == l_im.size == (1280, 960), f"size mismatch: {c_im.size} vs {l_im.size}"

diff = ImageChops.difference(c_im, l_im)
diff4 = diff.point(lambda x: min(255, x * 4))
diff4.save(sys.argv[3])

def region_mae(a, b, box):
    ca = a.crop(box).tobytes()
    cb = b.crop(box).tobytes()
    total = sum(abs(x - y) for x, y in zip(ca, cb))
    return total / len(ca)

full_mae = region_mae(c_im, l_im, (0, 0, 1280, 960))
print(f"FULL 1280x960 MAE = {full_mae:.4f} ({100.0*(1.0 - full_mae/255.0):.3f}% match)")

panels = [
    ("P1-lang-filtering",   (16, 12)),
    ("P2-en-vs-empty-lang", (224, 12)),
    ("P3-de-fr-hyphens",    (432, 12)),
    ("P4-none-vs-manual",   (16, 130)),
    ("P5-hyphenate-char",   (224, 130)),
    ("P6-limit-chars",      (432, 130)),
    ("P7-content-vis",      (16, 248)),
    ("P8-cis-logical",      (224, 248)),
    ("P9-font-size-adjust", (432, 248)),
    ("P10-unicode-bidi",    (16, 366)),
    ("P11-text-combine",    (224, 366)),
    ("P12-supports-tw4",    (432, 366)),
]
worst = 0.0
for name, (x, y) in panels:
    box = (x * 2, y * 2, (x + 192) * 2, (y + 106) * 2)
    m = region_mae(c_im, l_im, box)
    worst = max(worst, m)
    print(f"  {name:20s}: MAE = {m:.4f}")
print(f"WORST_PANEL_MAE = {worst:.4f}")
PY
