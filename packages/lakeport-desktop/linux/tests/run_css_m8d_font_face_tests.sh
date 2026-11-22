#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
OUT_DIR="/home/ubuntu/.cache/lakeport/tasks/css-m8d-font-face-v1/unit"
mkdir -p "$OUT_DIR"

CLI="${LP_CLI:-/home/ubuntu/.cache/lakeport/tasks/css-m8d-font-face-v1/cli-src/bin/lakeport}"
if [ ! -x "$CLI" ]; then
    CLI="$ROOT/packages/lakeport-cli/bin/lakeport"
fi
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW_BIN="$TW_NODE/.bin/tailwindcss"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"

AHEM_B64="$(base64 -w0 "$FONTS_DIR/Ahem.ttf")"
INTER_REG_B64="$(base64 -w0 "$FONTS_DIR/Inter-Regular.ttf")"
INTER_BOLD_B64="$(base64 -w0 "$FONTS_DIR/Inter-Bold.ttf")"

cp "$FONTS_DIR/Ahem.ttf" "$OUT_DIR/rel_ahem.ttf"

cat > "$OUT_DIR/m8d.css" <<EOF
@font-face {
    font-family: "M8dAhemAlias";
    src: url("data:font/ttf;base64,${AHEM_B64}") format("truetype");
    font-display: swap;
}
@font-face {
    font-family: "M8dFileAhem";
    src: url("rel_ahem.ttf") format("truetype");
}
@font-face {
    font-family: "M8dSizeAdjust150";
    src: url("data:font/ttf;base64,${AHEM_B64}") format("truetype");
    size-adjust: 150%;
}
@font-face {
    font-family: "M8dMetricOverride";
    src: url("data:font/ttf;base64,${AHEM_B64}") format("truetype");
    ascent-override: 120%;
    descent-override: 30%;
    line-gap-override: 10%;
}
@font-face {
    font-family: "M8dDigitsOnly";
    src: url("data:font/ttf;base64,${AHEM_B64}") format("truetype");
    unicode-range: U+0030-0039;
}
@font-face {
    font-family: "M8dSrcFallback";
    src: local("NonExistentLakeportFontXYZ"),
         url("data:font/woff2;base64,d09GMg==") format("woff2"),
         url("data:font/ttf;base64,${AHEM_B64}") format("truetype");
}
@media (min-width: 600px) {
    @font-face {
        font-family: "M8dMediaFace";
        src: url("data:font/ttf;base64,${AHEM_B64}") format("truetype");
    }
}
@font-face {
    font-family: "M8dTieFace";
    src: url("data:font/ttf;base64,${INTER_REG_B64}") format("truetype");
    font-weight: 400;
}
@font-face {
    font-family: "M8dTieFace";
    src: url("data:font/ttf;base64,${AHEM_B64}") format("truetype");
    font-weight: 400;
}
@font-face {
    font-family: "M8dWeightFamily";
    src: url("data:font/ttf;base64,${INTER_REG_B64}") format("truetype");
    font-weight: 400;
}
@font-face {
    font-family: "M8dWeightFamily";
    src: url("data:font/ttf;base64,${AHEM_B64}") format("truetype");
    font-weight: 700;
}
@font-face {
    font-family: "M8dBoldInter";
    src: url("data:font/ttf;base64,${INTER_BOLD_B64}") format("truetype");
    font-weight: 700;
}
.probe { font-family: "M8dAhemAlias", sans-serif; font-size: 20px; }
EOF

"$CLI" compile-lpcss "$OUT_DIR/m8d.css" "$OUT_DIR/m8d.lpcss" >"$OUT_DIR/m8d-compile.log" 2>&1

cat > "$OUT_DIR/tw_in.html" <<'EOF'
<div class="font-brand text-[20px]">ABCD</div>
EOF
cat > "$OUT_DIR/tw_in.css" <<EOF
@import "/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/tailwindcss" source(none);
@source "./tw_in.html";
@font-face {
    font-family: "TwBrandFace";
    src: url("data:font/ttf;base64,${AHEM_B64}") format("truetype");
    font-display: swap;
}
@theme {
    --font-brand: "TwBrandFace", sans-serif;
}
EOF
NODE_PATH="$TW_NODE" "$TW_BIN" -i "$OUT_DIR/tw_in.css" -o "$OUT_DIR/tw4_m8d.css" --minify >"$OUT_DIR/tw.log" 2>&1
"$CLI" compile-lpcss "$OUT_DIR/tw4_m8d.css" "$OUT_DIR/tw4_m8d.lpcss" >"$OUT_DIR/tw-compile.log" 2>&1

SRCS=(
    "$ROOT/packages/lakeport-desktop/linux/tests/css_m8d_font_face_test.c"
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

echo "[M8d] Compiling & running plain (-O2 -Wall -Wextra -Werror)..."
cc "${CFLAGS[@]}" "${SRCS[@]}" -o "$OUT_DIR/m8d_test" "${LIBS[@]}"
"$OUT_DIR/m8d_test" "$OUT_DIR/m8d.lpcss" "$OUT_DIR" "$FONTS_DIR" "$OUT_DIR/tw4_m8d.lpcss"

echo "[M8d] Compiling & running ASan/UBSan..."
cc "${CFLAGS[@]}" -g -fsanitize=address,undefined -fno-omit-frame-pointer "${SRCS[@]}" -o "$OUT_DIR/m8d_test_asan" "${LIBS[@]}"
ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1 \
    "$OUT_DIR/m8d_test_asan" "$OUT_DIR/m8d.lpcss" "$OUT_DIR" "$FONTS_DIR" "$OUT_DIR/tw4_m8d.lpcss"

echo "[M8d] ALL UNIT + TW4 TESTS PASSED!"
