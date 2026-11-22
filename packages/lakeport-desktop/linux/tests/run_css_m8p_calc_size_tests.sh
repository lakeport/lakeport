#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${M8P_TASK_DIR:-$HOME/.cache/lakeport/tasks/css-m8p-calc-size-v1}"
CLI="${M8P_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
OUT="$TASK/unit"
mkdir -p "$OUT" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$OUT/m8p_cases.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.root { width: 640px; }
.box200 { width: 200px; }
.t10 { font-size: 20px; line-height: 20px; }
.h40 { height: 40px; }
.h80 { height: 80px; }

/* Section 1: @supports checks (default blue #3b82f6; green #10b981 when supported) */
.sup-ok-is, .sup-ok-cs, .sup-ok-stretch, .sup-ok-fb-content, .sup-ok-nested,
.sup-bad-margin, .sup-bad-max-auto, .sup-bad-any-size, .sup-bad-1arg,
.sup-bad-flex-shorthand, .sup-bad-is-kw {
  width: 20px; height: 20px; background-color: #3b82f6;
}
@supports (interpolate-size: allow-keywords) { .sup-ok-is { background-color: #10b981; } }
@supports (height: calc-size(auto, size)) { .sup-ok-cs { background-color: #10b981; } }
@supports (width: stretch) { .sup-ok-stretch { background-color: #10b981; } }
@supports (flex-basis: content) { .sup-ok-fb-content { background-color: #10b981; } }
@supports (width: calc-size(calc-size(max-content, size + 20px), size * 2)) { .sup-ok-nested { background-color: #10b981; } }
@supports (margin-left: calc-size(auto, size)) { .sup-bad-margin { background-color: #10b981; } }
@supports (max-width: calc-size(auto, size)) { .sup-bad-max-auto { background-color: #10b981; } }
@supports (width: calc-size(any, size)) { .sup-bad-any-size { background-color: #10b981; } }
@supports (width: calc-size(auto)) { .sup-bad-1arg { background-color: #10b981; } }
@supports (flex: 1 0 calc-size(auto, size)) { .sup-bad-flex-shorthand { background-color: #10b981; } }
@supports (interpolate-size: bogus) { .sup-bad-is-kw { background-color: #10b981; } }

/* Section 2: calc-size() layout */
.cs-auto-half { width: calc-size(auto, size * 0.5); height: 20px; }
.cs-auto-cbox { box-sizing: content-box; padding: 10px; border: 2px solid #000; width: calc-size(auto, size * 0.5); height: 20px; }
.cs-auto-bbox { box-sizing: border-box; padding: 10px; border: 2px solid #000; width: calc-size(auto, size * 0.5); height: 20px; }
.cs-max-plus { width: calc-size(max-content, size + 20px); }
.cs-min-times { width: calc-size(min-content, size * 1.5); }
.cs-nested { width: calc-size(calc-size(max-content, size + 20px), size + 10px); }
.cs-any { width: calc-size(any, 125px); height: 20px; }
.cs-len-basis { width: calc-size(60px, size * 2 + 10px); height: 20px; }
.cs-pct-basis { width: calc-size(50%, size + 15px); height: 20px; }
.cs-stretch { width: stretch; margin-inline: 15px; height: 20px; }
.cs-minmax { width: 40px; min-width: calc-size(max-content, size + 30px); }

.cs-h-auto-plus { height: calc-size(auto, size + 20px); }
.cs-h-cbox { box-sizing: content-box; padding: 10px; height: calc-size(auto, size * 0.5); }
.cs-h-indef-pct { height: calc-size(50%, size + 20px); }
.cs-h-def-box { width: 200px; height: 100px; }
.cs-h-stretch { height: stretch; margin-block: 10px; }
.cs-h-max-intrinsic { max-height: calc-size(fit-content, size * 0.5); overflow: hidden; }

.flex-row { display: flex; flex-direction: row; width: 200px; }
.fb-content-plus { flex: 0 0 auto; flex-basis: calc-size(content, size + 20px); }
.fb-content-bare { flex: 0 0 auto; width: 10px; flex-basis: content; }

.grid-box { display: grid; grid-template-columns: 200px; }
.grid-cs { width: calc-size(auto, size * 0.75); height: 20px; }
.ib-cs { display: inline-block; width: calc-size(auto, size + 20px); }
.abs-host { position: relative; width: 200px; height: 100px; }
.abs-cs { position: absolute; inset: 10px; width: calc-size(auto, size * 0.5); height: calc-size(auto, size * 0.5); }

/* Section 3: interpolate-size inheritance */
.is-allow { interpolate-size: allow-keywords; }
.is-inherit-child { width: 10px; }
.is-reset-num { interpolate-size: numeric-only; }

/* Section 4: paused fractional @keyframes */
@keyframes h-zero-auto {
  from { height: 0px; }
  to { height: auto; }
}
@keyframes h-zero-cs {
  from { height: 0px; }
  to { height: calc-size(auto, size); }
}
@keyframes w-min-max {
  from { width: min-content; }
  to { width: max-content; }
}
.kf-allow-50 { overflow: hidden; animation: h-zero-auto 1s linear -0.5s paused both; }
.kf-num-25 { interpolate-size: numeric-only; overflow: hidden; animation: h-zero-auto 1s linear -0.25s paused both; }
.kf-num-75 { interpolate-size: numeric-only; overflow: hidden; animation: h-zero-auto 1s linear -0.75s paused both; }
.kf-cs-num-50 { interpolate-size: numeric-only; overflow: hidden; animation: h-zero-cs 1s linear -0.5s paused both; }
.kf-mismatch-25 { animation: w-min-max 1s linear -0.25s paused both; }
.kf-mismatch-75 { animation: w-min-max 1s linear -0.75s paused both; }

/* Section 5: Live sizing transitions + @starting-style */
.tr-allow { overflow: hidden; transition: height 1s linear; }
.tr-num { interpolate-size: numeric-only; overflow: hidden; transition: height 1s linear; }
.tr-cs-num { interpolate-size: numeric-only; overflow: hidden; transition: height 1s linear; }
.tr-logical { overflow: hidden; transition: block-size 1s linear; }
.collapsed { height: 0px; }
.open { height: auto; }
.open-cs { height: calc-size(auto, size); }

.tr-starting {
  overflow: hidden;
  height: auto;
  transition: height 1s linear;
}
@starting-style {
  .tr-starting { height: 0px; }
}

/* Section 6: Scroll-driven sizing @keyframes */
@keyframes sda-grow-w {
  from { width: 20px; }
  to { width: 200px; }
}
.scroller { width: 200px; height: 100px; overflow-y: scroll; }
.sda-bar {
  height: 20px;
  animation: sda-grow-w 1s linear both;
  animation-timeline: scroll(nearest);
}
.tall-spacer { height: 280px; }
CSS

"$CLI" compile-lpcss "$OUT/m8p_cases.css" "$OUT/m8p_cases.lpcss"

cat > "$OUT/tw_in.html" <<'HTML'
<div class="w-[200px] [interpolate-size:allow-keywords]">
  <div class="h-[calc-size(auto,size_+_20px)] bg-blue-600"><div class="h-[40px]"></div></div>
  <div class="w-[calc-size(max-content,size*1.5)] bg-emerald-500"><span class="text-[20px]">ABCDEFGH</span></div>
  <div class="w-[stretch] mx-[15px] h-[20px] bg-amber-500"></div>
  <div class="flex"><div class="basis-[calc-size(content,size_+_16px)] h-[20px]"><span class="text-[20px]">ABCD</span></div></div>
  <div class="transition-[height] duration-500 ease-linear h-[0px] h-auto overflow-hidden"><div class="h-[60px]"></div></div>
</div>
HTML

cat > "$OUT/tw_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$OUT/tw_in.html";
EOF
"$TW" -i "$OUT/tw_in.css" -o "$OUT/m8p_tw4.css" --minify
"$CLI" compile-lpcss "$OUT/m8p_tw4.css" "$OUT/m8p_tw4.lpcss"

L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
SRCS=(
  "$L/tests/css_m8p_calc_size_test.c"
  "$L/lpcss_native.c"
  "$L/lp_native_pure.c"
  "$L/lp2_wire_native.c"
  "$N/native_text.c"
  "$N/json_mini.c"
)
INCS=("-I$L" "-I$N" "-I$L/tests")

echo "[M8p] Compiling & running with GCC (-std=c11 -Wall -Wextra -Werror)..."
gcc -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCS[@]}" "${SRCS[@]}" -o "$OUT/m8p_gcc" -lm
"$OUT/m8p_gcc" "$OUT/m8p_cases.lpcss" "$OUT/m8p_tw4.lpcss"

echo "[M8p] Compiling & running with Clang (-std=c11 -Wall -Wextra -Werror)..."
clang -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCS[@]}" "${SRCS[@]}" -o "$OUT/m8p_clang" -lm
"$OUT/m8p_clang" "$OUT/m8p_cases.lpcss" "$OUT/m8p_tw4.lpcss"

echo "[M8p] Compiling & running with GCC ASan+LSan+UBSan..."
gcc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer \
  -Wall -Wextra -Werror -Wno-unused-function "${INCS[@]}" "${SRCS[@]}" -o "$OUT/m8p_asan" -lm
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$OUT/m8p_asan" "$OUT/m8p_cases.lpcss" "$OUT/m8p_tw4.lpcss"

echo "[M8p] ALL UNIT + TW4 TESTS PASSED (GCC, Clang, ASan+LSan+UBSan)."
