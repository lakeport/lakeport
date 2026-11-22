#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
OUT_DIR="/home/ubuntu/.cache/lakeport/tasks/css-m8c-generated-content-v1/unit"
mkdir -p "$OUT_DIR"

CLI="$ROOT/packages/lakeport-cli/bin/lakeport"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW_BIN="$TW_NODE/.bin/tailwindcss"

cat > "$OUT_DIR/m8c.css" <<'EOF'
.parent-q {
    quotes: "«" "»" "‹" "›";
    counter-reset: sec 0 reversed(rev) 10;
}
.plain-child {
    display: block;
}
.kw-test {
    quotes: initial;
    counter-reset: inherit;
}
.multi-content::before {
    content: "[" counter(sec, upper-roman) attr(data-tag, "def") open-quote / "alt label" attr(data-tag);
}
.invalid-fallback::before {
    content: "ok";
    content: bogus;
    quotes: "a" "b";
    quotes: "unpaired";
    counter-increment: step 3;
    counter-increment: none 1;
    counter-reset: a 1.5;
}

.root-box { width: 400px; }
.toc-wrap { counter-reset: sec; }
.toc-item { counter-increment: sec; }
.toc-item::before { content: counters(sec, "."); }
.toc-dnone { display: none; counter-increment: sec 50; }
.toc-dcont { display: contents; counter-increment: sec 20; }
.toc-set { counter-set: sec 10; counter-increment: sec 2; }
.toc-set::before { content: counter(sec); }

.attr-box::before { content: "[" attr(data-tag, "NONE") "]"; }

.q-auto { quotes: auto; }
.q-auto::before { content: open-quote; }
.q-auto::after  { content: close-quote; }

.q-french { quotes: "«" "»" "‹" "›"; }
.q-french::before { content: open-quote; }
.q-french::after  { content: close-quote; }

.li-wrap { counter-reset: list-item 10; }
.li-row { display: list-item; list-style-type: decimal; }
.li-row::after { content: "#" counter(list-item); }

.dot-box::before {
    content: "";
    display: inline-block;
    width: 12px;
    height: 12px;
    background-color: #ef4444;
}
.none-box::before {
    content: "hidden";
    content: none;
}
EOF

"$CLI" compile-lpcss "$OUT_DIR/m8c.css" "$OUT_DIR/m8c.lpcss" >"$OUT_DIR/m8c-compile.log" 2>&1

cat > "$OUT_DIR/tw_in.html" <<'EOF'
<div class="before:content-['★'] before:content-empty before:content-none before:block before:w-3 before:h-3 before:bg-rose-500 after:content-[attr(data-badge)] after:content-[counter(step)] [counter-reset:step] [counter-increment:step] [counter-set:step_5] [quotes:'«'_'»'_'‹'_'›']"></div>
EOF
cat > "$OUT_DIR/tw_in.css" <<'EOF'
@import "/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/tailwindcss" source(none);
@source "./tw_in.html";
EOF
NODE_PATH="$TW_NODE" "$TW_BIN" -i "$OUT_DIR/tw_in.css" -o "$OUT_DIR/tw4_m8c.css" --minify >"$OUT_DIR/tw.log" 2>&1
"$CLI" compile-lpcss "$OUT_DIR/tw4_m8c.css" "$OUT_DIR/tw4_m8c.lpcss" >"$OUT_DIR/tw-compile.log" 2>&1

SRCS=(
    "$ROOT/packages/lakeport-desktop/linux/tests/css_m8c_generated_content_test.c"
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

echo "[M8c] Compiling & running plain (-O2 -Wall -Wextra -Werror)..."
cc "${CFLAGS[@]}" "${SRCS[@]}" -o "$OUT_DIR/m8c_test" "${LIBS[@]}"
"$OUT_DIR/m8c_test" "$OUT_DIR/m8c.lpcss" "$OUT_DIR/tw4_m8c.lpcss"

echo "[M8c] Compiling & running ASan/UBSan..."
cc "${CFLAGS[@]}" -g -fsanitize=address,undefined -fno-omit-frame-pointer "${SRCS[@]}" -o "$OUT_DIR/m8c_test_asan" "${LIBS[@]}"
ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1 \
    "$OUT_DIR/m8c_test_asan" "$OUT_DIR/m8c.lpcss" "$OUT_DIR/tw4_m8c.lpcss"

echo "[M8c] ALL UNIT + TW4 TESTS PASSED!"
