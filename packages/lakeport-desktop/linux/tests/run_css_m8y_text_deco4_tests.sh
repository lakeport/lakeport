#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${M8Y_TASK_DIR:-$HOME/.cache/lakeport/tasks/css-m8y-text-deco4-v1}"
CLI="${M8Y_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
OUT="$TASK/unit"
mkdir -p "$OUT" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$OUT/m8y_cases.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.plain { color: #111827; }

/* text-emphasis-style */
.te-dot { text-emphasis-style: dot; }
.te-open-circle { text-emphasis-style: open circle; }
.te-triangle-open { text-emphasis-style: triangle open; }
.te-filled-only { text-emphasis-style: filled; }
.te-open-only { text-emphasis-style: open; }
.te-double-circle { text-emphasis-style: filled double-circle; }
.te-sesame { text-emphasis-style: open sesame; }
.te-str-star { text-emphasis-style: "★"; }
.te-str-esc { text-emphasis-style: "\2605"; }
.te-str-empty { text-emphasis-style: ""; }
.te-str-multi { text-emphasis-style: "ABC"; }
.te-invalid-fallback {
  text-emphasis-style: dot;
  text-emphasis-style: bogus;
  text-emphasis-style: open open;
  text-emphasis-style: dot circle;
  text-emphasis-style: open "x";
  text-emphasis-style: filled open dot;
}

/* text-emphasis shorthand & position preservation */
.te-short-preserve-pos {
  text-emphasis-position: under left;
  text-emphasis: #e11d48 open triangle;
}
.te-short-color-only {
  text-emphasis-style: circle;
  text-emphasis: #2563eb;
}
.te-short-style-only {
  text-emphasis-color: #dc2626;
  text-emphasis: circle;
}
.te-short-iacvt {
  --bad-te: open bogus-shape;
  text-emphasis-style: dot;
  text-emphasis-color: #dc2626;
  text-emphasis: var(--bad-te);
}
.te-webkit {
  -webkit-text-emphasis: sesame #0d9488;
  -webkit-text-emphasis-position: under left;
}

/* text-emphasis-position */
.tep-under { text-emphasis-position: under; }
.tep-left-over { text-emphasis-position: left over; }
.tep-invalid {
  text-emphasis-position: under left;
  text-emphasis-position: left;
  text-emphasis-position: right;
  text-emphasis-position: over under;
  text-emphasis-position: left right;
  text-emphasis-position: over left right;
}

/* text-underline-position */
.tup-under { text-underline-position: under; }
.tup-from-font-left { text-underline-position: from-font left; }
.tup-right-under { text-underline-position: right under; }
.tup-invalid {
  text-underline-position: under;
  text-underline-position: from-font under;
  text-underline-position: auto under;
  text-underline-position: left right;
  text-underline-position: over;
}

/* text-decoration-skip-ink */
.tdsi-none { text-decoration-skip-ink: none; }
.tdsi-all { text-decoration-skip-ink: all; }
.tdsi-invalid {
  text-decoration-skip-ink: none;
  text-decoration-skip-ink: objects;
  text-decoration-skip-ink: bogus;
}

/* text-align-last */
.tal-right { text-align-last: right; }
.tal-justify { text-align-last: justify; }
.tal-center-var { --tal: center; text-align-last: var(--tal); }
.tal-invalid {
  text-align-last: end;
  text-align-last: match-parent;
  text-align-last: bogus;
}

/* Inheritance */
.inh-parent-curr {
  color: #1d4ed8;
  text-emphasis-style: circle;
  text-emphasis-position: under left;
  text-underline-position: under;
  text-decoration-skip-ink: none;
  text-align-last: right;
}
.inh-parent-explicit {
  color: #1d4ed8;
  text-emphasis: circle #dc2626;
  text-emphasis-position: under left;
  text-underline-position: under;
  text-decoration-skip-ink: none;
  text-align-last: right;
}
.inh-child-recolor { color: #059669; }
.inh-child-initial {
  text-emphasis-style: initial;
  text-emphasis-color: initial;
  text-emphasis-position: initial;
  text-underline-position: initial;
  text-decoration-skip-ink: initial;
  text-align-last: initial;
}

/* @supports */
@supports (text-emphasis: open circle red) and (text-emphasis-style: "★") and
          (text-emphasis-color: currentColor) and (text-emphasis-position: under left) and
          (text-underline-position: from-font left) and (text-decoration-skip-ink: none) and
          (text-align-last: justify) and (-webkit-text-emphasis: dot) {
  .sup-ok { opacity: 0.5; }
}
@supports (text-emphasis-position: left) or (text-underline-position: from-font under) or
          (text-decoration-skip-ink: objects) or (text-align-last: match-parent) {
  .sup-bad { opacity: 0.2; }
}

/* Inline layout text-align-last */
.tal-layout-box {
  width: 200px;
  text-align: left;
  text-align-last: right;
}
.tal-chip-a { display: inline-block; width: 120px; height: 20px; }
.tal-chip-b { display: inline-block; width: 120px; height: 20px; }
CSS

"$CLI" compile-lpcss "$OUT/m8y_cases.css" "$OUT/m8y_cases.lpcss"

# Live minified Tailwind CSS v4.3.5 probe
cat > "$OUT/tw4_probe.html" <<'HTML'
<div class="[text-emphasis:filled_circle_#e11d48] [text-emphasis-position:under_right] [text-underline-position:under] [text-decoration-skip-ink:none] [text-align-last:right] underline text-slate-900">
  Tailwind v4 M8y
</div>
HTML

cat > "$OUT/tw4_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$OUT/tw4_probe.html";
EOF
"$TW" -i "$OUT/tw4_in.css" -o "$OUT/tw4_out.css" --minify
"$CLI" compile-lpcss "$OUT/tw4_out.css" "$OUT/tw4_out.lpcss"

L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
SRCS=(
  "$L/tests/css_m8y_text_deco4_test.c"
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
gcc -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCLUDES[@]}" "${SRCS[@]}" -lm -o "$OUT/m8y_gcc"
"$OUT/m8y_gcc" "$OUT/m8y_cases.lpcss" "$OUT/tw4_out.lpcss"

echo "=== [2/3] Clang -O2 -Wall -Wextra -Werror ==="
clang -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCLUDES[@]}" "${SRCS[@]}" -lm -o "$OUT/m8y_clang"
"$OUT/m8y_clang" "$OUT/m8y_cases.lpcss" "$OUT/tw4_out.lpcss"

echo "=== [3/3] GCC ASan + LSan + UBSan ==="
gcc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer \
  -Wall -Wextra -Werror -Wno-unused-function "${INCLUDES[@]}" "${SRCS[@]}" -lm -o "$OUT/m8y_asan"
ASAN_OPTIONS="detect_leaks=1:halt_on_error=1" UBSAN_OPTIONS="halt_on_error=1:print_stacktrace=1" \
  "$OUT/m8y_asan" "$OUT/m8y_cases.lpcss" "$OUT/tw4_out.lpcss"

echo "=== M8y ALL LINUX UNIT + TW4 + ASAN/UBSAN/LSAN TESTS PASS ==="
