#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${M8X_TASK_DIR:-$HOME/.cache/lakeport/tasks/css-m8x-position-try-v1}"
CLI="${M8X_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
OUT="$TASK/unit"
mkdir -p "$OUT" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$OUT/m8x_plain.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.box { width: 100px; height: 40px; background: #3b82f6; }
CSS
"$CLI" compile-lpcss "$OUT/m8x_plain.css" "$OUT/m8x_plain.lpcss"

cat > "$OUT/m8x_cases.css" <<'CSS'
@layer base, overrides;

/* Invalid names must be dropped by compiler */
@position-try not-dashed { top: 10px; }
@position-try -- { top: 10px; }

/* Whitelist & !important stripping verification */
@position-try --whitelist-check {
  top: 12px;
  bottom: 20px !important;
  background: #ff0000;
  padding: 10px;
  box-sizing: content-box;
  z-index: 99;
  transform: translateX(10px);
  --custom: 42px;
}

/* C1 + C10 inherit */
@position-try --below {
  bottom: auto;
  top: anchor(bottom);
  margin-top: 6px;
  width: 70px;
}

/* C2 */
@position-try --below-c2 {
  bottom: auto;
  top: anchor(bottom);
  margin-top: 4px;
}

/* C3: combined with flip-inline in both orders */
@position-try --to-right {
  bottom: auto;
  top: anchor(top);
  left: anchor(right);
  right: auto;
  margin-left: 8px;
  width: 60px;
}

/* C4: preserve vs clear position-area */
@position-try --shrink-h {
  height: 24px;
}
@position-try --clear-pa {
  position-area: none;
  top: anchor(bottom);
  left: anchor(left);
  height: 24px;
}

/* C5: var() resolution inside @position-try */
@position-try --var-below {
  bottom: auto;
  top: anchor(bottom);
  margin-top: var(--gap);
  width: var(--pw);
}

/* C6: switch position-anchor */
@position-try --use-anc-b {
  position-anchor: --c6-b;
  bottom: auto;
  top: anchor(bottom);
  left: anchor(left);
}

/* C7: @layer, @media, @supports, case-sensitivity */
@layer overrides {
  @position-try --layered {
    bottom: auto;
    top: 72px;
  }
}
@layer base {
  @position-try --layered {
    bottom: auto;
    top: 40px;
  }
}

@position-try --media-pt {
  bottom: auto;
  top: 44px;
}
@media (min-width: 600px) {
  @position-try --media-pt {
    bottom: auto;
    top: 84px;
  }
}

@supports (display: grid) {
  @position-try --sup-pt {
    bottom: auto;
    top: 66px;
  }
}
@supports (bogus-prop: 123) {
  @position-try --sup-pt {
    bottom: auto;
    top: 99px;
  }
}

@position-try --CaseTest {
  bottom: auto;
  top: 55px;
}
@position-try --casetest {
  bottom: auto;
  top: 90px;
}

/* C8: logical properties + shorthands + atomic invalid shorthand + anchor-size() */
@position-try --log-rtl {
  inset-block: 40px auto;
  inset-inline: 18px auto;
  inline-size: 64px;
  block-size: 22px;
  margin: 10px bogus;
}
@position-try --asize {
  bottom: auto;
  top: anchor(bottom);
  left: anchor(left);
  width: anchor-size(width);
  height: calc(anchor-size(height) + 10px);
}

/* C9: position-try-order: most-width */
@position-try --wide-right {
  position-area: right;
}

/* C10: overflowing fallback (IMCB [100,120] < height 30px) */
@position-try --still-bad {
  bottom: auto;
  top: 100px;
}

* { box-sizing: border-box; margin: 0; padding: 0; }
.stage { width: 800px; }
.box { position: relative; width: 200px; height: 120px; }
.rtl { direction: rtl; }
.anc { position: absolute; width: 40px; height: 20px; }
.pop { position: absolute; width: 50px; height: 30px; }

.c1-anc { left: 20px; top: 10px; anchor-name: --c1; }
.c1-pop { position-anchor: --c1; bottom: anchor(top); left: anchor(left); position-try-fallbacks: --below; }

.c2-anc { left: 20px; top: 10px; anchor-name: --c2; }
.c2-pop { position-anchor: --c2; bottom: anchor(top); left: anchor(left); position-try-fallbacks: --nonexistent, --below-c2; }

.c3-anc { left: 150px; top: 20px; width: 30px; height: 20px; anchor-name: --c3; }
.c3-pop-a { position-anchor: --c3; bottom: anchor(top); left: anchor(left); height: 30px; position-try-fallbacks: --to-right, --to-right flip-inline; }
.c3-pop-b { position-anchor: --c3; bottom: anchor(top); left: anchor(left); height: 30px; position-try-fallbacks: --to-right, flip-inline --to-right; }

.c4-anc { left: 80px; top: 40px; anchor-name: --c4; }
.c4-keep { position-anchor: --c4; position-area: top; width: 40px; height: 50px; position-try-fallbacks: --shrink-h; }
.c4-none { position-anchor: --c4; position-area: top; width: 40px; height: 50px; position-try-fallbacks: --clear-pa; }

.c5-anc { left: 20px; top: 10px; anchor-name: --c5; }
.c5-pop { --gap: 12px; --pw: 84px; position-anchor: --c5; bottom: anchor(top); left: anchor(left); position-try-fallbacks: --var-below; }

.c6-anc-a { left: 10px; top: 5px; width: 30px; height: 20px; anchor-name: --c6-a; }
.c6-anc-b { left: 110px; top: 60px; width: 40px; height: 20px; anchor-name: --c6-b; }
.c6-pop { position-anchor: --c6-a; bottom: anchor(top); left: anchor(left); position-try-fallbacks: --use-anc-b; }

.c7-anc { left: 20px; top: 10px; anchor-name: --c7; }
.c7-layer { position-anchor: --c7; bottom: anchor(top); left: 10px; position-try-fallbacks: --layered; }
.c7-media { position-anchor: --c7; bottom: anchor(top); left: 10px; position-try-fallbacks: --media-pt; }
.c7-sup   { position-anchor: --c7; bottom: anchor(top); left: 10px; position-try-fallbacks: --sup-pt; }
.c7-case  { position-anchor: --c7; bottom: anchor(top); left: 10px; position-try-fallbacks: --CaseTest; }

.c8-anc { left: 80px; top: 10px; anchor-name: --c8; }
.c8-log   { position-anchor: --c8; bottom: anchor(top); left: 0; position-try-fallbacks: --log-rtl; }
.c8-asize { position-anchor: --c8; bottom: anchor(top); left: 0; position-try-fallbacks: --asize; }

.c9-anc { left: 40px; top: 20px; width: 20px; height: 20px; anchor-name: --c9; }
.c9-order { position-anchor: --c9; position-area: left; width: 30px; height: 20px; position-try: most-width --wide-right; }

.c10-anc { left: 20px; top: 10px; anchor-name: --c10; }
.c10-revert   { position-anchor: --c10; bottom: anchor(top); left: 10px; position-try-fallbacks: --still-bad; }
.c10-vis-hide { position-anchor: --c10; bottom: anchor(top); left: 10px; position-try-fallbacks: --still-bad; position-visibility: no-overflow; }
.c10-parent   { position-try-fallbacks: --below; }
.c10-inherit  { position-anchor: --c10; bottom: anchor(top); left: anchor(left); position-try-fallbacks: inherit; }

.sup-ok { color: #000000; }
@supports (position-try-fallbacks: --below) and (position-try-fallbacks: --below flip-inline) and (position-try-fallbacks: flip-inline --below) and (position-try: most-width --below, flip-block) {
  .sup-ok { color: #16a34a; }
}
.sup-no { color: #000000; }
@supports (position-try-fallbacks: below) { .sup-no { color: #dc2626; } }
@supports (position-try-fallbacks: --a --b) { .sup-no { color: #dc2626; } }
@supports (position-try-fallbacks: --a flip-block flip-block) { .sup-no { color: #dc2626; } }
CSS
"$CLI" compile-lpcss "$OUT/m8x_cases.css" "$OUT/m8x_cases.lpcss"

# Live minified Tailwind CSS v4.3.5 + custom @position-try + arbitrary position-try-fallbacks
cat > "$OUT/tw4_probe.html" <<'HTML'
<div class="relative w-[200px] h-[120px]">
  <div class="absolute left-[20px] top-[8px] w-[40px] h-[20px] [anchor-name:--tw-anc]"></div>
  <div class="absolute w-[80px] h-[30px] [position-anchor:--tw-anc] [bottom:anchor(top)] [left:anchor(left)] [position-try-fallbacks:--tw-below]"></div>
</div>
HTML

cat > "$OUT/tw4_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$OUT/tw4_probe.html";
@position-try --tw-below {
  bottom: auto;
  top: anchor(bottom);
  margin-top: 6px;
  width: 92px;
}
EOF
"$TW" -i "$OUT/tw4_in.css" -o "$OUT/tw4_out.css" --minify
"$CLI" compile-lpcss "$OUT/tw4_out.css" "$OUT/tw4_out.lpcss"

L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
SRCS=(
  "$L/tests/css_m8x_position_try_test.c"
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
gcc -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCLUDES[@]}" "${SRCS[@]}" -lm -o "$OUT/m8x_gcc"
"$OUT/m8x_gcc" "$OUT/m8x_cases.lpcss" "$OUT/m8x_plain.lpcss" "$OUT/tw4_out.lpcss"

echo "=== [2/3] Clang -O2 -Wall -Wextra -Werror ==="
clang -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCLUDES[@]}" "${SRCS[@]}" -lm -o "$OUT/m8x_clang"
"$OUT/m8x_clang" "$OUT/m8x_cases.lpcss" "$OUT/m8x_plain.lpcss" "$OUT/tw4_out.lpcss"

echo "=== [3/3] GCC ASan + LSan + UBSan ==="
gcc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer \
  -Wall -Wextra -Werror -Wno-unused-function "${INCLUDES[@]}" "${SRCS[@]}" -lm -o "$OUT/m8x_asan"
ASAN_OPTIONS="detect_leaks=1:halt_on_error=1" UBSAN_OPTIONS="halt_on_error=1:print_stacktrace=1" \
  "$OUT/m8x_asan" "$OUT/m8x_cases.lpcss" "$OUT/m8x_plain.lpcss" "$OUT/tw4_out.lpcss"

echo "=== M8x ALL LINUX UNIT + TW4 + ASAN/UBSAN/LSAN TESTS PASS ==="
