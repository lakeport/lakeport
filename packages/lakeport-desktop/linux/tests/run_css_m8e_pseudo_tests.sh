#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
OUT_DIR="/home/ubuntu/.cache/lakeport/tasks/css-m8e-pseudo-v1/unit"
mkdir -p "$OUT_DIR"

CLI="${LP_CLI:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW_BIN="$TW_NODE/.bin/tailwindcss"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"

cat > "$OUT_DIR/m8e.css" <<'EOF'
* { box-sizing: border-box; margin: 0; padding: 0; }
body { font-family: "Inter", sans-serif; font-size: 16px; line-height: 24px; color: #0f172a; }
.li { display: list-item; }

.strict-ul { list-style-type: disc; padding-left: 28px; }
.strict-li::marker {
    color: #e11d48;
    font-size: 22px;
    font-weight: 700;
    font-style: italic;
    background-color: #ef4444;
    border: 4px solid #000000;
    padding: 12px;
    opacity: 0.1;
    text-decoration: underline;
}

.supp-ul { list-style-type: disc; padding-left: 28px; }
.hide-mk::marker { content: none; }

.custom-ol { list-style-type: decimal; padding-left: 36px; counter-reset: step; }
.custom-ol .step-li { counter-increment: step; }
.custom-ol .step-li::marker {
    content: "[" counter(step, upper-roman) "] ";
    color: #d97706;
    font-weight: 700;
}

.roman-ol { list-style-type: lower-roman; padding-left: 36px; }
.roman-ol .li::marker { text-transform: uppercase; color: #0d9488; }

.inside-ul { list-style-type: disc; list-style-position: inside; padding-left: 8px; }
.inside-ul .li::marker { content: "-> "; color: #dc2626; }

.sel-amber::selection { background-color: #fcd34d; color: #0f172a; }
.sel-parent { --hl-bg: #6366f1; --hl-fg: #ffffff; }
.sel-parent::selection { background-color: var(--hl-bg); color: var(--hl-fg); }

.dlg::backdrop { background-color: rgba(0, 0, 0, 0.5); }
.fl::first-line { text-transform: uppercase; }
.flet::first-letter { font-size: 32px; }
EOF

"$CLI" compile-lpcss "$OUT_DIR/m8e.css" "$OUT_DIR/m8e.lpcss" >"$OUT_DIR/m8e-compile.log" 2>&1

cat > "$OUT_DIR/tw_in.html" <<'EOF'
<div class="list-disc pl-6 marker:text-rose-600 marker:font-bold marker:text-lg marker:content-['→_']">
  <div class="list-item">TW4 bullet</div>
</div>
<div class="selection:bg-amber-300 selection:text-slate-900">
  <p>TW4 selected text</p>
</div>
<dialog class="backdrop:bg-black/50"></dialog>
<p class="first-line:uppercase first-letter:text-3xl">Drop cap</p>
EOF

cat > "$OUT_DIR/tw_in.css" <<'EOF'
@import "/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/tailwindcss" source(none);
@source "./tw_in.html";
EOF

NODE_PATH="$TW_NODE" "$TW_BIN" -i "$OUT_DIR/tw_in.css" -o "$OUT_DIR/tw4_m8e.css" --minify >"$OUT_DIR/tw.log" 2>&1
"$CLI" compile-lpcss "$OUT_DIR/tw4_m8e.css" "$OUT_DIR/tw4_m8e.lpcss" >"$OUT_DIR/tw-compile.log" 2>&1

SRCS=(
    "$ROOT/packages/lakeport-desktop/linux/tests/css_m8e_pseudo_test.c"
    "$ROOT/packages/lakeport-desktop/linux/lp_native_pure.c"
    "$ROOT/packages/lakeport-desktop/linux/lp2_wire_native.c"
    "$ROOT/packages/lakeport-desktop/linux/lpcss_native.c"
    "$ROOT/packages/lakeport-desktop/linux/layout_native.c"
    "$ROOT/packages/lakeport-desktop/linux/text_pango_native.c"
    "$ROOT/packages/lakeport-host/native/native_text.c"
    "$ROOT/packages/lakeport-host/native/native_style_engine.c"
    "$ROOT/packages/lakeport-host/native/json_mini.c"
)
CFLAGS=(
    -std=c11 -O2 -Wall -Wextra -Werror
    -I"$ROOT/packages/lakeport-desktop/linux"
    -I"$ROOT/packages/lakeport-host/native"
    $(pkg-config --cflags pangocairo pangoft2 pango cairo)
)
LIBS=($(pkg-config --libs pangocairo pangoft2 pango cairo) -lm)

echo "[M8e] Compiling & running plain (-O2 -Wall -Wextra -Werror)..."
cc "${CFLAGS[@]}" "${SRCS[@]}" -o "$OUT_DIR/m8e_test" "${LIBS[@]}"
"$OUT_DIR/m8e_test" "$OUT_DIR/m8e.lpcss" "$OUT_DIR/tw4_m8e.lpcss" "$FONTS_DIR"

echo "[M8e] Compiling & running ASan/UBSan..."
cc "${CFLAGS[@]}" -g -fsanitize=address,undefined -fno-omit-frame-pointer "${SRCS[@]}" -o "$OUT_DIR/m8e_test_asan" "${LIBS[@]}"
ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1 \
    "$OUT_DIR/m8e_test_asan" "$OUT_DIR/m8e.lpcss" "$OUT_DIR/tw4_m8e.lpcss" "$FONTS_DIR"

echo "[M8e] ALL UNIT + TW4 TESTS PASSED!"
