#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${M8N_TASK_DIR:-$HOME/.cache/lakeport/tasks/css-m8n-scroll-anim-v1}"
CLI="${M8N_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
OUT="$TASK/unit"
mkdir -p "$OUT" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$OUT/m8n_cases.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }

@keyframes move-x {
  from { transform: translateX(0px); opacity: 0; }
  to   { transform: translateX(200px); opacity: 1; }
}

@keyframes fade-only {
  from { opacity: 0; }
  to   { opacity: 1; }
}

.root { width: 800px; }
.root-scroll { width: 400px; height: 400px; overflow-y: auto; }
.root-tall-spacer { height: 1000px; }

/* Test 1: shorthand reset & inherit */
.reset-by-shorthand {
  animation-timeline: scroll();
  animation-range: entry 10% exit 90%;
  animation: move-x 1s linear;
}
.inh-parent {
  animation-timeline: scroll();
  animation-range: entry 10% exit 90%;
}
.inh-child {
  animation-timeline: inherit;
  animation-range: inherit;
}

/* Test 2: scroll() */
.v-scroller { width: 200px; height: 200px; overflow-y: auto; }
.v-scroller-spad { width: 200px; height: 200px; overflow-y: auto; scroll-padding-top: 40px; }
.v-spacer { height: 600px; }
.h-scroller { width: 200px; height: 100px; overflow-x: auto; }
.h-spacer { width: 600px; height: 100px; }
.self-scroller {
  width: 200px; height: 200px; overflow-y: auto;
  animation: fade-only auto linear both;
  animation-timeline: scroll(self block);
}
.no-overflow-scroller { width: 200px; height: 200px; overflow-y: auto; }

.box-scroll-nearest {
  width: 40px; height: 20px;
  transform: translateX(17px); opacity: 0.8;
  animation: move-x auto linear both;
  animation-timeline: scroll(nearest block);
}
.box-scroll-root {
  width: 40px; height: 20px;
  animation: move-x auto linear both;
  animation-timeline: scroll(root block);
}
.box-tl-none {
  width: 40px; height: 20px;
  transform: translateX(17px); opacity: 0.8;
  animation: move-x auto linear both;
  animation-timeline: none;
}
.box-scroll-inline {
  width: 40px; height: 20px;
  animation: move-x auto linear both;
  animation-timeline: scroll(nearest inline);
}
.box-scroll-x {
  width: 40px; height: 20px;
  animation: move-x auto linear both;
  animation-timeline: scroll(nearest x);
}

/* Test 3: view() */
.sp-200 { height: 200px; }
.sp-400 { height: 400px; }
.h-scroller-flex { width: 200px; height: 100px; overflow-x: auto; display: flex; flex-direction: row; }
.hsp-200 { width: 200px; height: 100px; flex-shrink: 0; }
.hsp-400 { width: 400px; height: 100px; flex-shrink: 0; }

.v-short-cover       { width: 40px; height: 100px; animation: move-x auto linear both; animation-timeline: view(); animation-range: cover; }
.v-short-contain     { width: 40px; height: 100px; animation: move-x auto linear both; animation-timeline: view(); animation-range: contain; }
.v-short-entry       { width: 40px; height: 100px; animation: move-x auto linear both; animation-timeline: view(); animation-range: entry; }
.v-short-exit        { width: 40px; height: 100px; animation: move-x auto linear both; animation-timeline: view(); animation-range: exit; }
.v-short-entry-cross { width: 40px; height: 100px; animation: move-x auto linear both; animation-timeline: view(); animation-range: entry-crossing; }
.v-short-exit-cross  { width: 40px; height: 100px; animation: move-x auto linear both; animation-timeline: view(); animation-range: exit-crossing; }

.v-tall-cover       { width: 40px; height: 300px; animation: move-x auto linear both; animation-timeline: view(); animation-range: cover; }
.v-tall-contain     { width: 40px; height: 300px; animation: move-x auto linear both; animation-timeline: view(); animation-range: contain; }
.v-tall-entry       { width: 40px; height: 300px; animation: move-x auto linear both; animation-timeline: view(); animation-range: entry; }
.v-tall-exit        { width: 40px; height: 300px; animation: move-x auto linear both; animation-timeline: view(); animation-range: exit; }
.v-tall-entry-cross { width: 40px; height: 300px; animation: move-x auto linear both; animation-timeline: view(); animation-range: entry-crossing; }
.v-tall-exit-cross  { width: 40px; height: 300px; animation: move-x auto linear both; animation-timeline: view(); animation-range: exit-crossing; }

.v-inset-px   { width: 40px; height: 100px; animation: move-x auto linear both; animation-timeline: view(block 40px 20px); animation-range: cover; }
.v-inset-auto { width: 40px; height: 100px; animation: move-x auto linear both; animation-timeline: view(block auto 20px); animation-range: cover; }
.v-inline-cover { width: 100px; height: 40px; flex-shrink: 0; animation: move-x auto linear both; animation-timeline: view(inline); animation-range: cover; }

/* Test 4: named timelines & timeline-scope */
.named-outer-sc { width: 200px; height: 200px; overflow-y: auto; scroll-timeline: --outer-sc block; }
.use-outer-sc   { width: 40px; height: 20px; animation: move-x auto linear both; animation-timeline: --outer-sc; }

.scope-hoist { timeline-scope: --hoist; }
.hoisted-sc  { width: 200px; height: 200px; overflow-y: auto; scroll-timeline-name: --hoist; scroll-timeline-axis: block; }
.use-hoist   { width: 40px; height: 20px; animation: move-x auto linear both; animation-timeline: --hoist; }

.scope-sh    { timeline-scope: --sh; }
.sh-outer-sc { width: 200px; height: 200px; overflow-y: auto; scroll-timeline: --sh block; }
.sh-inner-sc { width: 200px; height: 200px; overflow-y: auto; scroll-timeline: --sh block; }
.use-sh      { width: 40px; height: 20px; animation: move-x auto linear both; animation-timeline: --sh; }

.scope-dup { timeline-scope: --dup; }
.dup-sc    { width: 200px; height: 200px; overflow-y: auto; scroll-timeline: --dup block; }
.use-dup   { width: 40px; height: 20px; transform: translateX(17px); animation: move-x auto linear both; animation-timeline: --dup; }

.scope-vt        { timeline-scope: --vt; }
.named-vt-subject { width: 40px; height: 100px; view-timeline: --vt block; }
.use-vt          { width: 40px; height: 20px; animation: move-x auto linear both; animation-timeline: --vt; animation-range: cover; }

.use-missing { width: 40px; height: 20px; transform: translateX(17px); animation: move-x auto linear both; animation-timeline: --does-not-exist; }

/* Test 5: ranges, fill-mode, direction, iteration-count, steps() */
.rng-px       { width: 40px; height: 20px; animation: move-x auto linear both; animation-timeline: scroll(); animation-range: 100px 300px; }
.rng-pct-none { width: 40px; height: 20px; transform: translateX(11px); animation: move-x auto linear none; animation-timeline: scroll(); animation-range: 25% 75%; }
.rng-pct-back { width: 40px; height: 20px; transform: translateX(11px); animation: move-x auto linear backwards; animation-timeline: scroll(); animation-range: 25% 75%; }
.rng-pct-fwd  { width: 40px; height: 20px; transform: translateX(11px); animation: move-x auto linear forwards; animation-timeline: scroll(); animation-range: 25% 75%; }
.dir-reverse  { width: 40px; height: 20px; animation: move-x auto linear reverse both; animation-timeline: scroll(); }
.iter-alt     { width: 40px; height: 20px; animation: move-x auto linear 2 alternate both; animation-timeline: scroll(); }
.tf-steps     { width: 40px; height: 20px; animation: move-x auto steps(4, end) both; animation-timeline: scroll(); }

.v-rng-cover-px   { width: 40px; height: 100px; animation: move-x auto linear both; animation-timeline: view(); animation-range: cover 50px cover 250px; }
.v-rng-entry-exit { width: 40px; height: 100px; animation: move-x auto linear both; animation-timeline: view(); animation-range: entry 20% exit 80%; }
CSS

cat > "$OUT/tw_in.html" <<'HTML'
<div class="w-[400px] h-[400px] [timeline-scope:--tw-sc]">
  <div class="w-[40px] h-[20px] [animation-name:tw-slide] [animation-duration:auto] [animation-timing-function:linear] [animation-fill-mode:both] [animation-timeline:--tw-sc]"></div>
  <div class="w-[200px] h-[200px] overflow-y-auto [scroll-timeline-name:--tw-sc] [scroll-timeline-axis:block]">
    <div class="h-[600px]">
      <div class="w-[40px] h-[20px] [animation-name:tw-slide] [animation-duration:auto] [animation-timing-function:linear] [animation-fill-mode:both] [animation-timeline:scroll()]"></div>
    </div>
  </div>
  <div class="w-[200px] h-[200px] overflow-y-auto">
    <div class="h-[200px]"></div>
    <div class="w-[40px] h-[100px] [animation-name:tw-slide] [animation-duration:auto] [animation-timing-function:linear] [animation-fill-mode:both] [animation-timeline:view()] [animation-range:entry_10%_exit_90%]"></div>
    <div class="h-[400px]"></div>
  </div>
</div>
HTML

cat > "$OUT/tw_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$OUT/tw_in.html";
@keyframes tw-slide {
  from { transform: translateX(0px); }
  to   { transform: translateX(200px); }
}
EOF

"$TW" -i "$OUT/tw_in.css" -o "$OUT/tw_out.css" --minify
"$CLI" compile-lpcss "$OUT/m8n_cases.css" "$OUT/m8n_cases.lpcss" > "$OUT/compile_cases.log" 2>&1
"$CLI" compile-lpcss "$OUT/tw_out.css"    "$OUT/tw_out.lpcss"    > "$OUT/compile_tw.log" 2>&1

L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
SRCS=(
  "$L/tests/css_m8n_scroll_anim_test.c"
  "$L/lpcss_native.c"
  "$L/lp_native_pure.c"
  "$L/lp2_wire_native.c"
  "$N/native_text.c"
  "$N/json_mini.c"
)

echo "=== 1. GCC plain (-Wall -Wextra -Werror) ==="
gcc -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function \
  -I "$L" -I "$N" "${SRCS[@]}" -lm -o "$OUT/m8n_gcc"
"$OUT/m8n_gcc" "$OUT/m8n_cases.lpcss" "$OUT/tw_out.lpcss"

echo "=== 2. Clang plain (-Wall -Wextra -Werror) ==="
clang -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function \
  -I "$L" -I "$N" "${SRCS[@]}" -lm -o "$OUT/m8n_clang"
"$OUT/m8n_clang" "$OUT/m8n_cases.lpcss" "$OUT/tw_out.lpcss"

echo "=== 3. GCC ASan + LSan + UBSan (-Wall -Wextra -Werror) ==="
gcc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all \
  -Wall -Wextra -Werror -Wno-unused-function \
  -I "$L" -I "$N" "${SRCS[@]}" -lm -o "$OUT/m8n_asan"
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$OUT/m8n_asan" "$OUT/m8n_cases.lpcss" "$OUT/tw_out.lpcss"

echo "ALL_M8N_UNIT_RUNS_PASS"
