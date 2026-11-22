#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${M8L_TASK_DIR:-$HOME/.cache/lakeport/tasks/css-m8l-starting-style-v1}"
CLI="${M8L_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
OUT="$TASK/unit"
mkdir -p "$OUT" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$OUT/m8l_cases.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.stage { width: 400px; }

/* Cascade order checks */
.ord-start-wins { opacity: 1; }
@starting-style { .ord-start-wins { opacity: 0.2; } }

@starting-style { .ord-regular-wins { opacity: 0.2; } }
.ord-regular-wins { opacity: 1; }

.nested-start {
  opacity: 1;
  transform: translateY(0px);
  @starting-style {
    opacity: 0;
    transform: translateY(24px);
  }
}

@layer components {
  @media (min-width: 320px) {
    @supports (transition-behavior: allow-discrete) {
      .cond-start { opacity: 1; }
      @starting-style { .cond-start { opacity: 0.25; } }
    }
  }
}

.bad-prelude { opacity: 1; }
@starting-style bogus { .bad-prelude { opacity: 0; } }

@supports (transition-behavior: allow-discrete) { .sup-allow { width: 120px; } }
@supports (transition-behavior: normal)         { .sup-normal { height: 40px; } }
@supports not (transition-behavior: bogus)      { .sup-bad { margin-left: 12px; } }
@supports (transition-behavior: allow-discrete, normal) { .sup-list { margin-top: 8px; } }

@scope (.scope-host) {
  .scoped-start { opacity: 1; }
  @starting-style { .scoped-start { opacity: 0.1; } }
}

/* Motion: initial mount & newly mounted @starting-style */
.entry-box {
  width: 100px;
  height: 40px;
  opacity: 1;
  transform: translateY(0px);
  background-color: #22c55e;
  transition: opacity 200ms linear, transform 200ms linear, background-color 200ms linear;
  @starting-style {
    opacity: 0;
    transform: translateY(20px);
    background-color: #ef4444;
  }
}

/* Motion: display: none -> block entry */
.disp-toggle {
  display: block;
  width: 100px;
  height: 40px;
  opacity: 1;
  transform: translateY(0px);
  transition: opacity 200ms linear, transform 200ms linear;
  @starting-style {
    opacity: 0;
    transform: translateY(16px);
  }
}
.disp-toggle.is-none { display: none; }

/* Motion: display: block -> none with allow-discrete vs normal */
.exit-disc {
  display: block;
  width: 100px;
  height: 40px;
  opacity: 1;
  transition: opacity 200ms linear, display 200ms linear allow-discrete;
}
.exit-disc.is-gone {
  display: none;
  opacity: 0;
}
.exit-sibling, .exit-norm-sib {
  width: 100px;
  height: 20px;
}
.exit-norm {
  display: block;
  width: 100px;
  height: 40px;
  opacity: 1;
  transition: opacity 200ms linear, display 200ms linear normal;
}
.exit-norm.is-gone {
  display: none;
  opacity: 0;
}

/* Motion: display: block -> flex with allow-discrete vs normal */
.flip-disc {
  display: block;
  width: 200px;
  transition-property: display;
  transition-duration: 200ms;
  transition-timing-function: linear;
  transition-behavior: allow-discrete;
}
.flip-disc.is-flex { display: flex; }

.flip-norm {
  display: block;
  width: 200px;
  transition-property: display;
  transition-duration: 200ms;
  transition-timing-function: linear;
  transition-behavior: normal;
}
.flip-norm.is-flex { display: flex; }

.flip-child { width: 50px; height: 20px; }

/* Motion: visibility transitions under normal (no allow-discrete needed) */
.vis-norm {
  width: 80px;
  height: 24px;
  visibility: visible;
  transition: visibility 200ms linear;
}
.vis-norm.is-hidden { visibility: hidden; }

.vis-show {
  width: 80px;
  height: 24px;
  visibility: visible;
  transition: visibility 200ms linear;
}
.vis-show.is-hidden { visibility: hidden; }

/* Motion: border-style with allow-discrete vs normal */
.bdr-disc {
  width: 80px;
  height: 24px;
  border: 2px solid #2563eb;
  transition: all 200ms linear allow-discrete;
}
.bdr-disc.is-dashed { border-style: dashed; }

.bdr-norm {
  width: 80px;
  height: 24px;
  border: 2px solid #2563eb;
  transition: all 200ms linear;
}
.bdr-norm.is-dashed { border-style: dashed; }

/* Motion: parent starting-style color inheritance */
.inherit-parent {
  color: #22c55e;
  @starting-style { color: #ef4444; }
}
.inherit-child {
  width: 80px;
  height: 20px;
  transition: color 200ms linear;
}

/* Motion: positive & negative transition-delay with @starting-style */
.delay-pos {
  width: 60px;
  height: 20px;
  opacity: 1;
  transition: opacity 200ms linear 100ms;
  @starting-style { opacity: 0; }
}
.delay-neg {
  width: 60px;
  height: 20px;
  opacity: 1;
  transition: opacity 200ms linear -100ms;
  @starting-style { opacity: 0; }
}
CSS

cat > "$OUT/m8l_combo.css" <<'CSS'
@scope (.card) {
  .item { opacity: 1; }
  @starting-style { .item { opacity: 0; } }
}
CSS

cat > "$OUT/tw_in.html" <<'HTML'
<div class="w-64">
  <div class="w-32 h-10 bg-emerald-500 opacity-100 translate-y-0 starting:opacity-0 starting:translate-y-4 starting:bg-rose-500 transition-all duration-200 ease-linear transition-discrete"></div>
  <div class="w-32 h-10 bg-sky-500 hidden block opacity-0 opacity-100 transition-all duration-200 ease-linear transition-discrete transition-normal"></div>
</div>
HTML

cat > "$OUT/tw_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$OUT/tw_in.html";
EOF

"$TW" -i "$OUT/tw_in.css" -o "$OUT/tw_out.css" --minify
"$CLI" compile-lpcss "$OUT/m8l_cases.css" "$OUT/m8l_cases.lpcss" > "$OUT/compile_cases.log" 2>&1
"$CLI" compile-lpcss "$OUT/m8l_combo.css" "$OUT/m8l_combo.lpcss" > "$OUT/compile_combo.log" 2>&1
"$CLI" compile-lpcss "$OUT/tw_out.css"    "$OUT/tw_out.lpcss"    > "$OUT/compile_tw.log" 2>&1

L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
SRCS=(
  "$L/tests/css_m8l_starting_style_test.c"
  "$L/lpcss_native.c"
  "$L/lp_native_pure.c"
  "$L/lp2_wire_native.c"
  "$N/native_text.c"
  "$N/json_mini.c"
)

echo "=== 1. GCC plain (-Wall -Wextra -Werror) ==="
gcc -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function \
  -I "$L" -I "$N" "${SRCS[@]}" -lm -o "$OUT/m8l_gcc"
"$OUT/m8l_gcc" "$OUT/m8l_cases.lpcss" "$OUT/m8l_combo.lpcss" "$OUT/tw_out.lpcss"

echo "=== 2. Clang plain (-Wall -Wextra -Werror) ==="
clang -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function \
  -I "$L" -I "$N" "${SRCS[@]}" -lm -o "$OUT/m8l_clang"
"$OUT/m8l_clang" "$OUT/m8l_cases.lpcss" "$OUT/m8l_combo.lpcss" "$OUT/tw_out.lpcss"

echo "=== 3. GCC ASan + LSan + UBSan (-Wall -Wextra -Werror) ==="
gcc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all \
  -Wall -Wextra -Werror -Wno-unused-function \
  -I "$L" -I "$N" "${SRCS[@]}" -lm -o "$OUT/m8l_asan"
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$OUT/m8l_asan" "$OUT/m8l_cases.lpcss" "$OUT/m8l_combo.lpcss" "$OUT/tw_out.lpcss"

echo "ALL_M8L_UNIT_RUNS_PASS"
