#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${M8V_TASK_DIR:-$HOME/.cache/lakeport/tasks/css-m8v-shapes-v1}"
CLI="${M8V_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
OUT="$TASK/unit"
mkdir -p "$OUT" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$OUT/m8v_cases.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.stage { width: 640px; font-size: 16px; line-height: 20px; }

/* 1. Pure geometry test classes */
.g-circle-default { shape-outside: circle(50%); }
.g-circle-bb { shape-outside: circle(50%) border-box; }
.g-tri-sm20 { shape-outside: polygon(0 0, 100% 0, 0 100%); shape-margin: 20px; }
.g-tri-bb-sm20 { shape-outside: polygon(0 0, 100% 0, 0 100%) border-box; shape-margin: 20px; }
.g-box-content { shape-outside: content-box; }
.g-box-padding { shape-outside: padding-box; }
.g-box-border { shape-outside: border-box; }
.g-box-margin { shape-outside: margin-box; }
.g-inset-top40 { shape-outside: inset(40px 0 0 0); }
.g-grad-half {
  shape-outside: linear-gradient(to right, #000000 50%, transparent 50%);
  shape-image-threshold: 0.5;
}
.g-grad-thr1 {
  shape-outside: linear-gradient(to right, #000000 50%, transparent 50%);
  shape-image-threshold: 1.5;
}
.g-path-tri { shape-outside: path("M 0 0 L 100 0 L 0 100 Z"); }

/* 2. Cascade, phase-1 non-clobber, CSS-wide keywords, @supports, var()/calc() */
.c-init { width: 80px; height: 80px; }
.c-box-before-shape { shape-outside: padding-box ellipse(40% 50% at 50% 50%); }

.c-bad-nonclobber {
  shape-outside: circle(40%);
  shape-outside: fill-box;
  shape-outside: stroke-box;
  shape-outside: view-box;
  shape-outside: linear-gradient(red, blue) border-box;
  shape-outside: circle(50%) ellipse(50% 50%);
  shape-outside: bogus(10px);
  shape-margin: 14px;
  shape-margin: -10px;
  shape-margin: -5%;
  shape-margin: auto;
  shape-margin: min-content;
  shape-image-threshold: 0.4;
  shape-image-threshold: 10px;
  shape-image-threshold: bogus;
}

.c-thr-clamp {
  shape-margin: 10%;
  shape-image-threshold: 1.5;
}

.c-parent {
  shape-outside: rect(10px 90px 90px 10px round 8px);
  shape-margin: 18px;
  shape-image-threshold: 0.65;
}
.c-child-default { width: 40px; }
.c-child-inherit {
  shape-outside: inherit;
  shape-margin: inherit;
  shape-image-threshold: inherit;
}
.c-child-initial {
  shape-outside: circle(50%);
  shape-outside: initial;
  shape-margin: 20px;
  shape-margin: initial;
  shape-image-threshold: 0.8;
  shape-image-threshold: initial;
}

.c-supports-ok { color: #000000; }
@supports (shape-outside: circle(50%)) and (shape-outside: border-box xywh(0 0 100% 100% round 8px)) and (shape-margin: 10%) and (shape-image-threshold: 0.5) {
  .c-supports-ok { color: #16a34a; }
}

.c-supports-no { color: #000000; }
@supports (shape-outside: fill-box) { .c-supports-no { color: #dc2626; } }
@supports (shape-outside: linear-gradient(red, blue) border-box) { .c-supports-no { color: #dc2626; } }
@supports (shape-margin: -10px) { .c-supports-no { color: #dc2626; } }
@supports (shape-image-threshold: 10px) { .c-supports-no { color: #dc2626; } }

.c-var-calc {
  --sh: inset(10px 20px round 6px);
  --sm: 4px;
  shape-outside: var(--sh);
  shape-margin: calc(8px + var(--sm));
  shape-image-threshold: 50%;
}

.c-none-reset {
  shape-outside: circle(50%);
  shape-outside: none;
}

/* 3. End-to-end layout wrapping classes */
.box300 { width: 300px; font-size: 16px; line-height: 20px; overflow: hidden; }
.fl-tri {
  float: left;
  width: 100px;
  height: 100px;
  shape-outside: polygon(0 0, 100% 0, 0 100%);
}
.p-flow { margin: 0; padding: 0; }
.fl-inset40 {
  float: left;
  width: 100px;
  height: 100px;
  shape-outside: inset(40px 0 0 0);
}
.fl-circle-pct {
  float: left;
  width: 100px;
  height: 100px;
  margin: 40px;
  shape-outside: circle(50%) border-box;
  shape-margin: 10%;
}
.bfc-child {
  overflow: hidden;
  height: 40px;
}
.fl-second {
  float: left;
  width: 60px;
  height: 60px;
}
.fl-right-circle {
  float: right;
  width: 100px;
  height: 100px;
  shape-outside: circle(50%);
}
.chip {
  display: inline-block;
  vertical-align: top;
  width: 90px;
  height: 20px;
}
CSS

"$CLI" compile-lpcss "$OUT/m8v_cases.css" "$OUT/m8v_cases.lpcss"

# Live minified Tailwind CSS v4.3.5 arbitrary properties for CSS Shapes Level 1
cat > "$OUT/tw4_probe.html" <<'HTML'
<div class="w-[300px] text-[16px] leading-[20px]">
  <div class="float-left w-[100px] h-[100px] [shape-outside:circle(50%)] [shape-margin:1rem]"></div>
  <div class="float-left w-[100px] h-[100px] [shape-outside:polygon(0_0,100%_0,0_100%)] [shape-margin:10%]"></div>
  <div class="float-left w-[100px] h-[100px] [shape-outside:inset(10px_round_12px)_border-box] [shape-image-threshold:0.5]"></div>
</div>
HTML

cat > "$OUT/tw4_input.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$OUT/tw4_probe.html";
EOF

"$TW" -i "$OUT/tw4_input.css" -o "$OUT/m8v_tw4.css" --minify
"$CLI" compile-lpcss "$OUT/m8v_tw4.css" "$OUT/m8v_tw4.lpcss"

L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
SRCS=(
  "$L/tests/css_m8v_shapes_test.c"
  "$L/lpcss_native.c"
  "$L/layout_native.c"
  "$L/lp_native_pure.c"
  "$L/lp2_wire_native.c"
  "$N/native_text.c"
  "$N/json_mini.c"
)

INCLUDES=(
  "-I$L"
  "-I$N"
  "-I$L/tests"
)

echo "=== [1/3] GCC -Wall -Wextra -Werror ==="
gcc -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCLUDES[@]}" "${SRCS[@]}" -lm -o "$OUT/test_gcc"
"$OUT/test_gcc" "$OUT/m8v_cases.lpcss" "$OUT/m8v_tw4.lpcss"

echo "=== [2/3] Clang -Wall -Wextra -Werror ==="
clang -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCLUDES[@]}" "${SRCS[@]}" -lm -o "$OUT/test_clang"
"$OUT/test_clang" "$OUT/m8v_cases.lpcss" "$OUT/m8v_tw4.lpcss"

echo "=== [3/3] GCC ASan + LSan + UBSan ==="
gcc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer \
  -Wall -Wextra -Werror -Wno-unused-function "${INCLUDES[@]}" "${SRCS[@]}" -lm -o "$OUT/test_asan"
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
  "$OUT/test_asan" "$OUT/m8v_cases.lpcss" "$OUT/m8v_tw4.lpcss"

echo "ALL M8v UNIT + LIVE TW4 TESTS PASSED"
