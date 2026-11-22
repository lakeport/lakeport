#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${M8W_TASK_DIR:-$HOME/.cache/lakeport/tasks/css-m8w-counter-style-v1}"
CLI="${M8W_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
OUT="$TASK/unit"
mkdir -p "$OUT" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$OUT/m8w_plain.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.box { width: 100px; height: 40px; background: #3b82f6; }
CSS
"$CLI" compile-lpcss "$OUT/m8w_plain.css" "$OUT/m8w_plain.lpcss"

cat > "$OUT/m8w_cases.css" <<'CSS'
@layer base, overrides;

@layer base {
  @counter-style layered-cs {
    system: cyclic;
    symbols: "X" "Y";
    prefix: "(";
    suffix: ") ";
  }
}

@layer overrides {
  @counter-style layered-cs {
    system: cyclic;
    symbols: "P" "Q";
    prefix: "[";
    suffix: "] ";
  }
}

/* @media-gated counter-style */
@counter-style media-cs {
  system: fixed;
  symbols: "N1" "N2";
  suffix: ": ";
}
@media (min-width: 600px) {
  @counter-style media-cs {
    system: fixed;
    symbols: "W1" "W2";
    suffix: ": ";
  }
}

/* @supports-gated counter-style */
@supports (display: grid) {
  @counter-style sup-cs {
    system: fixed;
    symbols: "OK1" "OK2";
  }
}
@supports (bogus-prop: 123) {
  @counter-style sup-cs {
    system: fixed;
    symbols: "BAD1" "BAD2";
  }
}

/* Overridable predefined name (ASCII case-insensitive) */
@counter-style LOWER-ROMAN {
  system: fixed;
  symbols: "I" "II" "III";
  prefix: "(";
  suffix: ") ";
}

/* Non-overridable names must be ignored by compiler & runtime */
@counter-style decimal {
  system: cyclic;
  symbols: "NOPE";
}

/* Extra styles for wire count coverage */
@counter-style pad-zero {
  system: numeric;
  symbols: "0" "1" "2" "3" "4" "5" "6" "7" "8" "9";
  pad: 3 "0";
  suffix: ". ";
}
@counter-style add-mini {
  system: additive;
  additive-symbols: 10 "X", 5 "V", 1 "I";
}
@counter-style ext-pad {
  system: extends pad-zero;
  prefix: "#";
}
@counter-style rng-fb {
  system: fixed;
  symbols: "A" "B";
  range: 1 2;
  fallback: pad-zero;
}
@counter-style spk-ref {
  system: cyclic;
  symbols: "*";
  speak-as: bullets;
}
@counter-style imp-strip {
  system: cyclic !important;
  symbols: "!" "?";
}

* { box-sizing: border-box; margin: 0; padding: 0; }
.stage { width: 640px; font-size: 16px; line-height: 20px; }
.li { display: list-item; }
.list-layer { padding-left: 40px; list-style-type: layered-cs; }
.list-media { padding-left: 40px; list-style-type: media-cs; }
.list-sup   { padding-left: 40px; list-style-type: sup-cs; }
.list-rom-override { padding-left: 40px; list-style-type: lower-roman; }
.list-symfn { padding-left: 40px; list-style-type: symbols("*" "+"); }

.gc-root { counter-reset: sec; }
.gc-sub  { counter-reset: sec; }
.gc-item { counter-increment: sec; }
.gc-item::before { content: counters(sec, ".", layered-cs); }
.gc-item::after  { content: counters(sec, "-", symbols(numeric "0" "1")); }

.sup-ok { color: #000000; }
@supports (list-style-type: my-custom) and (list-style-type: symbols(cyclic "*" "+")) and (list-style: my-custom inside) and (content: counter(x, my-custom)) {
  .sup-ok { color: #16a34a; }
}
.sup-no { color: #000000; }
@supports (list-style-type: symbols(additive "a")) { .sup-no { color: #dc2626; } }
@supports (list-style-type: 123invalid) { .sup-no { color: #dc2626; } }
@supports (list-style: square disc) { .sup-no { color: #dc2626; } }
CSS
"$CLI" compile-lpcss "$OUT/m8w_cases.css" "$OUT/m8w_cases.lpcss"

# Live minified Tailwind CSS v4.3.5 + custom @counter-style + arbitrary list-style-type utilities
cat > "$OUT/tw4_probe.html" <<'HTML'
<div class="w-[320px] p-2">
  <div class="list-item ml-8 [list-style-type:tw-steps]">Step One</div>
  <div class="list-item ml-8 [list-style-type:tw-steps]">Step Two</div>
  <div class="list-item ml-8 [list-style-type:symbols(cyclic_'*'_'#')]">Starred</div>
</div>
HTML

cat > "$OUT/tw4_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$OUT/tw4_probe.html";
@counter-style tw-steps {
  system: numeric;
  symbols: "0" "1" "2" "3" "4" "5" "6" "7" "8" "9";
  pad: 2 "0";
  prefix: "S";
  suffix: ") ";
}
EOF
"$TW" -i "$OUT/tw4_in.css" -o "$OUT/tw4_out.css" --minify
"$CLI" compile-lpcss "$OUT/tw4_out.css" "$OUT/tw4_out.lpcss"

L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
SRCS=(
  "$L/tests/css_m8w_counter_style_test.c"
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

echo "=== [1/3] GCC -O2 -Wall -Wextra -Werror ==="
gcc -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCLUDES[@]}" "${SRCS[@]}" -lm -o "$OUT/m8w_gcc"
"$OUT/m8w_gcc" "$OUT/m8w_cases.lpcss" "$OUT/m8w_plain.lpcss" "$OUT/tw4_out.lpcss"

echo "=== [2/3] Clang -O2 -Wall -Wextra -Werror ==="
clang -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCLUDES[@]}" "${SRCS[@]}" -lm -o "$OUT/m8w_clang"
"$OUT/m8w_clang" "$OUT/m8w_cases.lpcss" "$OUT/m8w_plain.lpcss" "$OUT/tw4_out.lpcss"

echo "=== [3/3] GCC ASan + LSan + UBSan ==="
gcc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer \
  -Wall -Wextra -Werror -Wno-unused-function "${INCLUDES[@]}" "${SRCS[@]}" -lm -o "$OUT/m8w_asan"
ASAN_OPTIONS="detect_leaks=1:halt_on_error=1" UBSAN_OPTIONS="halt_on_error=1:print_stacktrace=1" \
  "$OUT/m8w_asan" "$OUT/m8w_cases.lpcss" "$OUT/m8w_plain.lpcss" "$OUT/tw4_out.lpcss"

echo "=== M8w ALL LINUX UNIT + TW4 + ASAN/UBSAN/LSAN TESTS PASS ==="
