#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${M8Q_TASK_DIR:-$HOME/.cache/lakeport/tasks/css-m8q-motion-path-v1}"
CLI="${M8Q_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
OUT="$TASK/unit"
mkdir -p "$OUT" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$OUT/m8q_cases.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.stage { width: 640px; }
.cb200 { position: relative; width: 200px; height: 120px; }
.cb-ray { position: relative; width: 200px; height: 100px; padding: 10px; }
.cb-shape { position: relative; width: 200px; height: 120px; padding: 10px; border: 4px solid #334155; border-radius: 16px; }
.dot { position: absolute; top: 0; left: 0; width: 20px; height: 10px; background-color: #ef4444; }

/* Section 1: @supports checks (default blue #3b82f6; green #10b981 when supported) */
.sup-ok-path, .sup-ok-ray, .sup-ok-ray-reorder, .sup-ok-circle-box,
.sup-ok-box-only, .sup-ok-inset, .sup-ok-poly, .sup-ok-dist-calc,
.sup-ok-rot-auto-ang, .sup-ok-rot-rev-ang, .sup-ok-rot-fixed,
.sup-ok-anchor, .sup-ok-pos-auto, .sup-ok-pos-coord,
.sup-ok-short-full, .sup-ok-short-ray, .sup-ok-short-posonly,
.sup-bad-margin-box, .sup-bad-shape-margin, .sup-bad-path-evenodd,
.sup-bad-rot-zero, .sup-bad-rot-autorev, .sup-bad-dist-auto,
.sup-bad-dist-minc, .sup-bad-short-split, .sup-bad-ray-noang {
  width: 20px; height: 20px; background-color: #3b82f6;
}
@supports (offset-path: path("M 0 0 L 100 0")) { .sup-ok-path { background-color: #10b981; } }
@supports (offset-path: ray(45deg closest-side contain)) { .sup-ok-ray { background-color: #10b981; } }
@supports (offset-path: ray(45deg at 20% 30% contain)) { .sup-ok-ray-reorder { background-color: #10b981; } }
@supports (offset-path: circle(40px) border-box) { .sup-ok-circle-box { background-color: #10b981; } }
@supports (offset-path: content-box) { .sup-ok-box-only { background-color: #10b981; } }
@supports (offset-path: inset(10px round 8px)) { .sup-ok-inset { background-color: #10b981; } }
@supports (offset-path: polygon(0 0, 100% 0, 100% 100%)) { .sup-ok-poly { background-color: #10b981; } }
@supports (offset-distance: calc(25% + 10px)) { .sup-ok-dist-calc { background-color: #10b981; } }
@supports (offset-rotate: auto 45deg) { .sup-ok-rot-auto-ang { background-color: #10b981; } }
@supports (offset-rotate: reverse -30deg) { .sup-ok-rot-rev-ang { background-color: #10b981; } }
@supports (offset-rotate: 0.25turn) { .sup-ok-rot-fixed { background-color: #10b981; } }
@supports (offset-anchor: right 10px bottom 5px) { .sup-ok-anchor { background-color: #10b981; } }
@supports (offset-position: auto) { .sup-ok-pos-auto { background-color: #10b981; } }
@supports (offset-position: 25% 75%) { .sup-ok-pos-coord { background-color: #10b981; } }
@supports (offset: 20px 30px path("M 0 0 L 100 0") 50% auto 15deg / top left) { .sup-ok-short-full { background-color: #10b981; } }
@supports (offset: ray(90deg sides) 40% reverse) { .sup-ok-short-ray { background-color: #10b981; } }
@supports (offset: 20px 30px) { .sup-ok-short-posonly { background-color: #10b981; } }

@supports (offset-path: margin-box) { .sup-bad-margin-box { background-color: #10b981; } }
@supports (offset-path: path("M 0 0 L 10 0") margin-box) { .sup-bad-shape-margin { background-color: #10b981; } }
@supports (offset-path: path(evenodd, "M 0 0 L 10 0")) { .sup-bad-path-evenodd { background-color: #10b981; } }
@supports (offset-rotate: 0) { .sup-bad-rot-zero { background-color: #10b981; } }
@supports (offset-rotate: auto reverse) { .sup-bad-rot-autorev { background-color: #10b981; } }
@supports (offset-distance: auto) { .sup-bad-dist-auto { background-color: #10b981; } }
@supports (offset-distance: min-content) { .sup-bad-dist-minc { background-color: #10b981; } }
@supports (offset: path("M 0 0 L 10 0") 20px 30px) { .sup-bad-short-split { background-color: #10b981; } }
@supports (offset-path: ray(closest-side)) { .sup-bad-ray-noang { background-color: #10b981; } }

/* Section 2: path() open/closed/bezier/clamping */
.p-open-0    { offset-path: path("M 0 0 L 100 0 L 100 100"); offset-distance: 0%; }
.p-open-25   { offset-path: path("M 0 0 L 100 0 L 100 100"); offset-distance: 25%; }
.p-open-75   { offset-path: path("M 0 0 L 100 0 L 100 100"); offset-distance: 75%; }
.p-open-neg  { offset-path: path("M 0 0 L 100 0 L 100 100"); offset-distance: -20%; }
.p-open-over { offset-path: path("M 0 0 L 100 0 L 100 100"); offset-distance: 150%; }
.p-closed-125   { offset-path: path("M 0 0 L 100 0 L 100 100 L 0 100 Z"); offset-distance: 125%; }
.p-closed-neg25 { offset-path: path("M 0 0 L 100 0 L 100 100 L 0 100 Z"); offset-distance: -25%; }
.p-bezier-50    { offset-path: path("M 0 0 C 40 0, 80 100, 120 100"); offset-distance: 50%; }
.p-path-ignores-pos {
  left: 20px; top: 15px;
  offset-path: path("M 0 0 L 100 0");
  offset-distance: 50%;
  offset-position: 90% 90%;
}

/* Section 3: ray() sizes, contain, at, coord-box, unclamped */
.r-0deg            { offset-path: ray(0deg); offset-distance: 100%; }
.r-90deg           { offset-path: ray(90deg); offset-distance: 100%; }
.r-closest-side    { offset-path: ray(90deg closest-side at 40px 30px); offset-distance: 100%; }
.r-farthest-side   { offset-path: ray(90deg farthest-side at 40px 30px); offset-distance: 100%; }
.r-closest-corner  { offset-path: ray(90deg closest-corner at 40px 30px); offset-distance: 100%; }
.r-farthest-corner { offset-path: ray(90deg farthest-corner at 40px 30px); offset-distance: 100%; }
.r-sides           { offset-path: ray(90deg sides at 40px 30px); offset-distance: 100%; }
.r-contain         { offset-path: ray(90deg closest-side contain); offset-distance: 100%; }
.r-unclamped       { offset-path: ray(90deg closest-side); offset-distance: 150%; }
.r-content-box     { offset-path: ray(90deg closest-side) content-box; offset-distance: 100%; }

/* Section 4: <basic-shape> || <coord-box> & offset-position */
.s-circle-0    { offset-path: circle(40px); offset-distance: 0%; }
.s-circle-25   { offset-path: circle(40px); offset-distance: 25%; }
.s-circle-pos  { offset-path: circle(30px); offset-position: 30% 40%; offset-distance: 0%; }
.s-circle-auto { left: 25px; top: 15px; offset-path: circle(30px); offset-position: auto; offset-distance: 0%; }
.s-border-box  { offset-path: border-box; offset-distance: 0%; }
.s-content-box { offset-path: content-box; offset-distance: 0%; }
.s-inset       { offset-path: inset(10px 20px round 8px); offset-distance: 0%; }
.s-polygon     { offset-path: polygon(10px 20px, 110px 20px, 110px 70px); offset-distance: 0%; }

/* Section 5: offset-rotate, offset-anchor, transform-origin, composition order */
.rot-reverse   { offset-path: path("M 0 0 L 100 0"); offset-distance: 50%; offset-rotate: reverse; }
.rot-auto-45   { offset-path: path("M 0 0 L 100 0"); offset-distance: 50%; offset-rotate: auto 45deg; }
.rot-fixed-30  { offset-path: path("M 0 0 L 100 0"); offset-distance: 50%; offset-rotate: 30deg; }
.anchor-tl     { offset-path: path("M 0 0 L 100 0"); offset-distance: 50%; offset-anchor: 0% 0%; }
.anchor-auto-origin {
  offset-path: path("M 0 0 L 100 0");
  offset-distance: 50%;
  offset-anchor: auto;
  transform-origin: 0% 0%;
}
.compose-all {
  translate: 20px 10px;
  rotate: 90deg;
  scale: 2 1;
  offset-path: path("M 0 0 L 40 0");
  offset-distance: 50%;
  offset-anchor: 50% 50%;
  transform: translateX(15px);
}

/* Section 6: Containing block + stacking context + hit-testing */
.cb-offset-path { width: 120px; height: 80px; offset-path: path("M 0 0 L 10 0"); }
.cb-offset-pos-only { width: 120px; height: 80px; offset-position: 10px 20px; }
.fixed-child { position: fixed; top: 5px; left: 5px; width: 20px; height: 20px; }
.abs-child { position: absolute; top: 10px; left: 10px; width: 20px; height: 20px; }
.cb-hit { position: relative; width: 200px; height: 120px; }
.hit-target {
  position: absolute; top: 0; left: 0; width: 30px; height: 20px;
  offset-path: path("M 0 0 L 100 40");
  offset-distance: 100%;
  offset-rotate: 0deg;
}

/* Section 7: shorthand, inherit, var(), paused & forwards fractional @keyframes */
.short-full { offset: path("M 0 0 L 100 0") 50% reverse 15deg / 0% 0%; }
.inherit-parent {
  position: absolute; top: 0; left: 0; width: 200px; height: 120px;
  offset-path: path("M 0 0 L 100 0");
  offset-distance: 60%;
}
.inherit-child { offset-path: inherit; offset-distance: inherit; }
.var-motion {
  --p: path("M 0 0 L 100 0");
  --d: 75%;
  offset-path: var(--p);
  offset-distance: var(--d);
}
@keyframes m8q-dist {
  from { offset-distance: 0%; }
  to { offset-distance: 100%; }
}
@keyframes m8q-dist-rot {
  from { offset-distance: 0%; offset-rotate: 0deg; }
  to { offset-distance: 100%; offset-rotate: 90deg; }
}
.anim-paused-half {
  offset-path: path("M 0 0 L 100 0");
  animation: m8q-dist 1000ms linear -500ms paused both;
}
.anim-forwards-frac {
  offset-path: path("M 0 0 L 100 0");
  animation: m8q-dist 1000ms linear 0ms 1.25 forwards;
}

/* Section 8: Live @keyframes, transitions + reversal, @starting-style, scroll-driven */
.anim-live-move {
  offset-path: path("M 0 0 L 100 0");
  animation: m8q-dist-rot 1000ms linear 0ms 1 forwards;
}
.tr-node {
  offset-path: path("M 0 0 L 100 0");
  transition: offset-distance 400ms linear, offset-rotate 400ms linear, transform 400ms linear;
}
.tr-start { offset-distance: 0%; offset-rotate: 0deg; }
.tr-end   { offset-distance: 100%; offset-rotate: 80deg; }

.start-enter {
  offset-path: path("M 0 0 L 100 0");
  offset-distance: 100%;
  transition: offset-distance 400ms linear;
}
@starting-style {
  .start-enter { offset-distance: 0%; }
}

.scroll-host { position: relative; width: 200px; height: 100px; overflow-y: scroll; }
.scroll-tall { width: 20px; height: 300px; }
.scroll-runner {
  offset-path: path("M 0 0 L 100 0");
  animation: m8q-dist 1s linear both;
  animation-timeline: scroll(nearest);
}
CSS

"$CLI" compile-lpcss "$OUT/m8q_cases.css" "$OUT/m8q_cases.lpcss"

cat > "$OUT/tw_in.html" <<'HTML'
<div class="relative w-[200px] h-[120px]">
  <div class="absolute top-0 left-0 w-[20px] h-[10px] [offset-path:path('M_0_0_L_120_0')] [offset-distance:50%] [offset-rotate:auto_30deg] [offset-anchor:0%_0%]"></div>
  <div class="absolute top-0 left-0 w-[20px] h-[10px] [offset:ray(90deg_closest-side)_50%_reverse]"></div>
  <div class="relative w-[100px] h-[60px] [offset-position:20px_30px] [transition-property:offset-distance,offset-rotate]"></div>
</div>
HTML

cat > "$OUT/tw_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$OUT/tw_in.html";
EOF
"$TW" -i "$OUT/tw_in.css" -o "$OUT/m8q_tw4.css" --minify
"$CLI" compile-lpcss "$OUT/m8q_tw4.css" "$OUT/m8q_tw4.lpcss"

L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
SRCS=(
  "$L/tests/css_m8q_motion_path_test.c"
  "$L/lpcss_native.c"
  "$L/lp_native_pure.c"
  "$L/lp2_wire_native.c"
  "$N/native_text.c"
  "$N/json_mini.c"
)
INCS=("-I$L" "-I$N" "-I$L/tests")

echo "[M8q] Compiling & running with GCC (-std=c11 -Wall -Wextra -Werror)..."
gcc -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCS[@]}" "${SRCS[@]}" -o "$OUT/m8q_gcc" -lm
"$OUT/m8q_gcc" "$OUT/m8q_cases.lpcss" "$OUT/m8q_tw4.lpcss"

echo "[M8q] Compiling & running with Clang (-std=c11 -Wall -Wextra -Werror)..."
clang -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCS[@]}" "${SRCS[@]}" -o "$OUT/m8q_clang" -lm
"$OUT/m8q_clang" "$OUT/m8q_cases.lpcss" "$OUT/m8q_tw4.lpcss"

echo "[M8q] Compiling & running with GCC ASan+LSan+UBSan..."
gcc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer \
  -Wall -Wextra -Werror -Wno-unused-function "${INCS[@]}" "${SRCS[@]}" -o "$OUT/m8q_asan" -lm
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$OUT/m8q_asan" "$OUT/m8q_cases.lpcss" "$OUT/m8q_tw4.lpcss"

echo "[M8q] ALL UNIT + TW4 TESTS PASSED (GCC, Clang, GCC ASan+LSan+UBSan)."
