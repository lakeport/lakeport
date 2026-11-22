#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
OUT_DIR="/home/ubuntu/.cache/lakeport/tasks/css-m8f-pseudo4-v1/unit"
mkdir -p "$OUT_DIR"
export TMPDIR="$OUT_DIR/tmp"
mkdir -p "$TMPDIR"

CLI="${LP_CLI:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW_BIN="$TW_NODE/.bin/tailwindcss"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"

cat > "$OUT_DIR/m8f.css" <<'EOF'
* { box-sizing: border-box; margin: 0; padding: 0; }
body { font-family: "Inter", sans-serif; font-size: 14px; line-height: 20px; color: #0f172a; }
.root { width: 220px; }

.fl-inline { width: 200px; }
.fl-inline::first-letter { font-size: 32px; color: #dc2626; font-weight: 700; }

.fl-float { width: 200px; }
.fl-float::first-letter {
    float: left;
    font-size: 48px;
    line-height: 1;
    margin-right: 10px;
    color: #b91c1c;
    font-weight: 700;
}

.fl-box { width: 200px; }
.fl-box::first-letter {
    font-size: 28px;
    background-color: #fef08a;
    border: 2px solid #1e3a8a;
    border-radius: 4px;
    padding: 2px 6px;
    margin-right: 4px;
}

.fln-only { width: 180px; }
.fln-only::first-line {
    color: #1d4ed8;
    text-transform: uppercase;
    background-color: #dbeafe;
    margin-left: 40px;
    padding: 20px;
    border: 5px solid #ef4444;
}

.fl-combo-inline { width: 200px; }
.fl-combo-inline::first-line { color: #7c3aed; text-transform: uppercase; font-weight: 700; }
.fl-combo-inline::first-letter { font-size: 36px; }

.fl-combo-float { width: 200px; }
.fl-combo-float::first-line { color: #059669; text-transform: uppercase; }
.fl-combo-float::first-letter { float: left; font-size: 44px; line-height: 1; margin-right: 8px; }

.fl-flex { display: flex; width: 200px; }
.fl-flex::first-line { color: #dc2626; }
.fl-flex::first-letter { font-size: 36px; color: #dc2626; }

.fl-before { width: 200px; }
.fl-before::before { content: ">> "; }
.fl-before::first-letter { color: #e11d48; font-size: 26px; }

.high-fixed { position: fixed; top: 0; left: 0; width: 40px; height: 40px; z-index: 9999; background: #22c55e; }

.dlg-not-top { width: 100px; height: 40px; }
.dlg-not-top::backdrop { background: rgba(15, 23, 42, 0.5); }

.contain-trap { position: relative; left: 50px; top: 50px; width: 120px; height: 80px; contain: layout; will-change: transform; }
.dlg-modal {
    --bd-bg: rgba(15, 23, 42, 0.502);
    position: fixed;
    inset: 0;
    margin: auto;
    width: 240px;
    height: 120px;
    z-index: -1;
    background: #ffffff;
}
.dlg-modal::backdrop { background-color: var(--bd-bg); z-index: 9999; }

.dlg-nobd { position: fixed; top: 10px; left: 10px; width: 50px; height: 30px; }
.dlg-nobd::backdrop { display: none; background: #ef4444; }
EOF

"$CLI" compile-lpcss "$OUT_DIR/m8f.css" "$OUT_DIR/m8f.lpcss" >"$OUT_DIR/m8f-compile.log" 2>&1

cat > "$OUT_DIR/tw_in.html" <<'EOF'
<div class="w-[320px]">
  <p class="first-line:uppercase first-line:tracking-widest first-letter:text-5xl first-letter:font-bold first-letter:mr-3 first-letter:float-left">
    TW4 drop cap
  </p>
  <dialog class="fixed inset-0 m-auto w-[220px] h-[100px] bg-white backdrop:bg-slate-900/50 backdrop:backdrop-blur-sm">
    TW4 modal
  </dialog>
  <div class="fixed w-[40px] h-[20px]">Unstyled top-layer</div>
</div>
EOF

cat > "$OUT_DIR/tw_in.css" <<'EOF'
@import "/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules/tailwindcss" source(none);
@source "./tw_in.html";
EOF

NODE_PATH="$TW_NODE" "$TW_BIN" -i "$OUT_DIR/tw_in.css" -o "$OUT_DIR/tw4_m8f.css" --minify >"$OUT_DIR/tw.log" 2>&1
"$CLI" compile-lpcss "$OUT_DIR/tw4_m8f.css" "$OUT_DIR/tw4_m8f.lpcss" >"$OUT_DIR/tw-compile.log" 2>&1

SRCS=(
    "$ROOT/packages/lakeport-desktop/linux/tests/css_m8f_pseudo4_test.c"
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

echo "[M8f] Compiling & running plain (-O2 -Wall -Wextra -Werror)..."
cc "${CFLAGS[@]}" "${SRCS[@]}" -o "$OUT_DIR/m8f_test" "${LIBS[@]}"
"$OUT_DIR/m8f_test" "$OUT_DIR/m8f.lpcss" "$OUT_DIR/tw4_m8f.lpcss" "$FONTS_DIR"

echo "[M8f] Compiling & running ASan/UBSan..."
cc "${CFLAGS[@]}" -g -fsanitize=address,undefined -fno-omit-frame-pointer "${SRCS[@]}" -o "$OUT_DIR/m8f_test_asan" "${LIBS[@]}"
ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1 \
    "$OUT_DIR/m8f_test_asan" "$OUT_DIR/m8f.lpcss" "$OUT_DIR/tw4_m8f.lpcss" "$FONTS_DIR"

echo "[M8f] ALL UNIT + TW4 TESTS PASSED!"
