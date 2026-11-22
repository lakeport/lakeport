#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${M8R_TASK_DIR:-$HOME/.cache/lakeport/tasks/css-m8r-easing-comp-v1}"
CLI="${M8R_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
OUT="$TASK/unit"
mkdir -p "$OUT" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$OUT/m8r_cases.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.stage { width: 640px; }

/* Section 1: @supports checks (default blue #3b82f6; green #10b981 when supported) */
.sup-ok-lin-basic, .sup-ok-lin-dblpct, .sup-ok-lin-rev, .sup-ok-lin-calc,
.sup-ok-comp-rep, .sup-ok-comp-add, .sup-ok-comp-acc, .sup-ok-comp-list,
.sup-bad-lin-empty, .sup-bad-lin-one, .sup-bad-lin-len, .sup-bad-lin-split,
.sup-bad-comp-kw, .sup-bad-comp-list {
  width: 20px; height: 20px; background-color: #3b82f6;
}
@supports (animation-timing-function: linear(0, 1)) { .sup-ok-lin-basic { background-color: #10b981; } }
@supports (animation-timing-function: linear(0, 0.5 25% 75%, 1)) { .sup-ok-lin-dblpct { background-color: #10b981; } }
@supports (animation-timing-function: linear(0, 50% 0.25, 1)) { .sup-ok-lin-rev { background-color: #10b981; } }
@supports (animation-timing-function: linear(0, calc(0.25 * 2) calc(20% + 30%), 1)) { .sup-ok-lin-calc { background-color: #10b981; } }
@supports (animation-composition: replace) { .sup-ok-comp-rep { background-color: #10b981; } }
@supports (animation-composition: add) { .sup-ok-comp-add { background-color: #10b981; } }
@supports (animation-composition: accumulate) { .sup-ok-comp-acc { background-color: #10b981; } }
@supports (animation-composition: replace, add, accumulate) { .sup-ok-comp-list { background-color: #10b981; } }

@supports (animation-timing-function: linear()) { .sup-bad-lin-empty { background-color: #10b981; } }
@supports (animation-timing-function: linear(0)) { .sup-bad-lin-one { background-color: #10b981; } }
@supports (animation-timing-function: linear(0, 10px)) { .sup-bad-lin-len { background-color: #10b981; } }
@supports (animation-timing-function: linear(0, 25% 0.5 75%, 1)) { .sup-bad-lin-split { background-color: #10b981; } }
@supports (animation-composition: bogus) { .sup-bad-comp-kw { background-color: #10b981; } }
@supports (animation-composition: add, bogus) { .sup-bad-comp-list { background-color: #10b981; } }

/* Section 2: linear() parsing, canonicalization, validation, overflow */
.lin-even     { animation-timing-function: linear(0, 0.2, 0.8, 1); }
.lin-rev      { animation-timing-function: linear(0, 50% 0.25, 1); }
.lin-dbl-post { animation-timing-function: linear(0, 0.5 25% 75%, 1); }
.lin-dbl-pre  { animation-timing-function: linear(0, 25% 75% 0.5, 1); }
.lin-nonmono  { animation-timing-function: linear(0, 0.5 70%, 0.8 40%, 1); }
.lin-over     { animation-timing-function: linear(0, 1.4 50%, 1); }
.lin-under    { animation-timing-function: linear(0, -0.5 50%, 1); }
.lin-extrap   { animation-timing-function: linear(0 -20%, 1 120%); }
.lin-flat-end { animation-timing-function: linear(0 0%, 0.5 0%, 1 100%); }
.lin-calc     { animation-timing-function: linear(0, calc(0.25 * 2) calc(20% + 30%), 1); }
.lin-invalid  { animation-timing-function: steps(5, end); animation-timing-function: linear(0); animation-timing-function: linear(0, 10px); animation-timing-function: linear(0, 25% 0.5 75%, 1); }
.lin-49stops  { animation-timing-function: linear(0, 0.02, 0.04, 0.06, 0.08, 0.1, 0.12, 0.14, 0.16, 0.18, 0.2, 0.22, 0.24, 0.26, 0.28, 0.3, 0.32, 0.34, 0.36, 0.38, 0.4, 0.42, 0.44, 0.46, 0.48, 0.5, 0.52, 0.54, 0.56, 0.58, 0.6, 0.62, 0.64, 0.66, 0.68, 0.7, 0.72, 0.74, 0.76, 0.78, 0.8, 0.82, 0.84, 0.86, 0.88, 0.9, 0.92, 0.96, 1); }

/* Section 3: Keyframes for linear(), per-keyframe easing, composition, stacking */
@keyframes kf-tx100 {
  0%   { transform: translateX(0px); }
  100% { transform: translateX(100px); }
}
@keyframes kf-perkf-lin {
  0%   { transform: translateX(0px); animation-timing-function: linear(0, 1.5 50%, 1); }
  50%  { transform: translateX(100px); animation-timing-function: linear(0, 0.2 80%, 1); }
  100% { transform: translateX(200px); }
}
@keyframes kf-tx30 {
  0%   { transform: translateX(30px); }
  100% { transform: translateX(30px); }
}
@keyframes kf-scale3 {
  0%   { transform: scale(3); }
  100% { transform: scale(3); }
}
@keyframes kf-rot15 {
  0%   { transform: rotate(15deg); }
  100% { transform: rotate(15deg); }
}
@keyframes kf-op04 {
  0%   { opacity: 0.4; }
  100% { opacity: 0.4; }
}
@keyframes kf-bg-add {
  0%   { background-color: rgb(50, 80, 100); }
  100% { background-color: rgb(50, 80, 100); }
}
@keyframes kf-w40 {
  0%   { width: 40px; }
  100% { width: 40px; }
}
@keyframes kf-w-neg {
  0%   { width: 20px; }
  100% { width: 120px; }
}
@keyframes kf-motion-add {
  0%   { offset-distance: 30px; offset-rotate: 15deg; }
  100% { offset-distance: 30px; offset-rotate: 15deg; }
}
@keyframes kf-perstop-comp {
  0%   { transform: translateX(40px); animation-composition: add; }
  100% { transform: translateX(40px); animation-composition: replace; }
}
@keyframes kf-ty25 {
  0%   { transform: translateY(25px); }
  100% { transform: translateY(25px); }
}
@keyframes kf-live-a {
  0%   { transform: translateX(0px); }
  100% { transform: translateX(100px); }
}
@keyframes kf-live-b {
  0%   { transform: translateY(0px); opacity: 0.2; }
  100% { transform: translateY(60px); opacity: 0.6; }
}
@keyframes kf-scroll-y {
  0%   { transform: translateY(0px); }
  100% { transform: translateY(80px); }
}

/* At-rest paused samples at t=0 via negative delay */
.k-bounce {
  width: 20px; height: 20px;
  animation: kf-tx100 1000ms linear(0, 1.4 50%, 1) -500ms 1 normal both paused;
}
.k-perkf-25 {
  width: 20px; height: 20px;
  animation: kf-perkf-lin 1000ms linear -250ms 1 normal both paused;
}
.k-perkf-90 {
  width: 20px; height: 20px;
  animation: kf-perkf-lin 1000ms linear -900ms 1 normal both paused;
}
.k-under-clamp {
  width: 20px; height: 20px;
  animation: kf-w-neg 1000ms linear(0, -0.5 50%, 1) -500ms 1 normal both paused;
}
.k-under-tx {
  width: 20px; height: 20px;
  animation: kf-tx100 1000ms linear(0, -0.5 50%, 1) -500ms 1 normal both paused;
}

/* Composition modes */
.comp-rep {
  width: 20px; height: 20px;
  transform: translateX(20px) scale(2);
  animation: kf-tx30 1000ms linear 0s 1 normal both paused;
  animation-composition: replace;
}
.comp-add-mat {
  width: 20px; height: 20px;
  transform: translateX(20px) scale(2);
  animation: kf-tx30 1000ms linear 0s 1 normal both paused;
  animation-composition: add;
}
.comp-add-scale {
  width: 20px; height: 20px;
  transform: scale(2);
  animation: kf-scale3 1000ms linear 0s 1 normal both paused;
  animation-composition: add;
}
.comp-acc-scale {
  width: 20px; height: 20px;
  transform: scale(2);
  animation: kf-scale3 1000ms linear 0s 1 normal both paused;
  animation-composition: accumulate;
}
.comp-acc-tx-scale {
  width: 20px; height: 20px;
  transform: translateX(20px);
  animation: kf-scale3 1000ms linear 0s 1 normal both paused;
  animation-composition: accumulate;
}
.comp-acc-rot {
  width: 20px; height: 20px;
  transform: rotate(30deg);
  animation: kf-rot15 1000ms linear 0s 1 normal both paused;
  animation-composition: accumulate;
}
.comp-add-op {
  width: 20px; height: 20px;
  opacity: 0.3;
  animation: kf-op04 1000ms linear 0s 1 normal both paused;
  animation-composition: add;
}
.comp-add-bg {
  width: 20px; height: 20px;
  background-color: rgb(100, 40, 20);
  animation: kf-bg-add 1000ms linear 0s 1 normal both paused;
  animation-composition: add;
}
.comp-add-w {
  width: 100px; height: 20px;
  animation: kf-w40 1000ms linear 0s 1 normal both paused;
  animation-composition: add;
}
.comp-add-motion {
  width: 20px; height: 20px;
  offset-path: path("M 0 0 L 200 0");
  offset-distance: 20px;
  offset-rotate: 30deg;
  animation: kf-motion-add 1000ms linear 0s 1 normal both paused;
  animation-composition: add;
}
.comp-perstop-mid {
  width: 20px; height: 20px;
  transform: translateX(20px);
  animation: kf-perstop-comp 1000ms linear -500ms 1 normal both paused;
  animation-composition: replace;
}
.comp-shorthand-preserves {
  width: 20px; height: 20px;
  transform: translateX(20px);
  animation-composition: add;
  animation: kf-tx30 1000ms linear 0s 1 normal both paused;
}

/* Multi-animation stacking, cycling, none slot, shorthand */
.stack-3 {
  width: 20px; height: 20px;
  transform: translateX(10px);
  opacity: 0.2;
  animation-name: kf-tx30, kf-ty25, kf-op04;
  animation-duration: 1000ms;
  animation-fill-mode: both;
  animation-play-state: paused;
  animation-composition: add, add;
}
.stack-none-slot {
  width: 20px; height: 20px;
  transform: translateX(10px);
  animation-name: none, kf-tx30;
  animation-duration: 500ms, 1000ms;
  animation-fill-mode: both;
  animation-play-state: paused;
  animation-composition: replace, add;
}
.stack-short {
  width: 20px; height: 20px;
  transform: translateX(10px);
  animation-composition: add, add;
  animation: kf-tx30 1000ms linear(0, 1) 0s 1 normal both paused,
             kf-ty25 2000ms linear 0s 1 normal both paused;
}
.stack-replace-wins {
  width: 20px; height: 20px;
  transform: translateX(10px);
  animation-name: kf-tx30, kf-ty25;
  animation-duration: 1000ms;
  animation-fill-mode: both;
  animation-play-state: paused;
  animation-composition: add, replace;
}

/* Live multi-layer ticking + linear() transition + mixed time/scroll */
.live-multi {
  width: 40px; height: 20px;
  opacity: 0.2;
  animation-name: kf-live-a, kf-live-b;
  animation-duration: 1000ms, 2000ms;
  animation-timing-function: linear(0, 0.8 50%, 1), linear;
  animation-fill-mode: forwards;
  animation-composition: replace, add;
}
.tr-a { width: 40px; height: 20px; opacity: 0.0; transition: opacity 1000ms linear(0, 0.8 25%, 1); }
.tr-b { width: 40px; height: 20px; opacity: 1.0; transition: opacity 1000ms linear(0, 0.8 25%, 1); }

.scroller {
  width: 200px; height: 100px; overflow: scroll;
}
.scroll-content { width: 200px; height: 300px; }
.mixed-ts {
  width: 20px; height: 20px;
  transform: translateX(10px);
  animation-name: kf-tx30, kf-scroll-y;
  animation-duration: 1000ms, auto;
  animation-timing-function: linear, linear;
  animation-fill-mode: both, both;
  animation-play-state: paused, running;
  animation-timeline: auto, scroll();
  animation-composition: add, add;
}
CSS

"$CLI" compile-lpcss "$OUT/m8r_cases.css" "$OUT/m8r_cases.lpcss"

cat > "$OUT/tw_in.html" <<'HTML'
<div class="w-[40px] h-[20px] ease-[linear(0,0.4_25%,1)] [animation-timing-function:linear(0,1.2_50%,1)] [animation-composition:add]"></div>
<div class="w-[40px] h-[20px] [animation-composition:replace,add,accumulate] [animation:a_1s_linear(0,1)_both,b_2s_ease_both]"></div>
HTML

cat > "$OUT/tw_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$OUT/tw_in.html";
EOF
"$TW" -i "$OUT/tw_in.css" -o "$OUT/m8r_tw4.css" --minify
"$CLI" compile-lpcss "$OUT/m8r_tw4.css" "$OUT/m8r_tw4.lpcss"

L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
SRCS=(
  "$L/tests/css_m8r_easing_comp_test.c"
  "$L/lpcss_native.c"
  "$L/lp_native_pure.c"
  "$L/lp2_wire_native.c"
  "$N/native_text.c"
  "$N/json_mini.c"
)
INCS=("-I$L" "-I$N" "-I$L/tests")

echo "[M8r] Compiling & running with GCC (-std=c11 -Wall -Wextra -Werror)..."
gcc -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCS[@]}" "${SRCS[@]}" -o "$OUT/m8r_gcc" -lm
"$OUT/m8r_gcc" "$OUT/m8r_cases.lpcss" "$OUT/m8r_tw4.lpcss"

echo "[M8r] Compiling & running with Clang (-std=c11 -Wall -Wextra -Werror)..."
clang -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCS[@]}" "${SRCS[@]}" -o "$OUT/m8r_clang" -lm
"$OUT/m8r_clang" "$OUT/m8r_cases.lpcss" "$OUT/m8r_tw4.lpcss"

echo "[M8r] Compiling & running with GCC ASan+LSan+UBSan..."
gcc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer \
  -Wall -Wextra -Werror -Wno-unused-function "${INCS[@]}" "${SRCS[@]}" -o "$OUT/m8r_asan" -lm
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$OUT/m8r_asan" "$OUT/m8r_cases.lpcss" "$OUT/m8r_tw4.lpcss"

echo "[M8r] ALL UNIT + TW4 TESTS PASSED (GCC, Clang, GCC ASan+LSan+UBSan)."
