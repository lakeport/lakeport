#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${M8K_TASK_DIR:-$HOME/.cache/lakeport/tasks/css-m8k-math-v1}"
CLI="${M8K_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
OUT="$TASK/unit"
mkdir -p "$OUT" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$OUT/math_cases.css" <<'CSS'
@property --m8k-len {
  syntax: "<length>";
  inherits: false;
  initial-value: 0px;
}
@property --m8k-ang {
  syntax: "<angle>";
  inherits: false;
  initial-value: 0deg;
}

/* 1. round() */
.r-near { width: round(nearest, 107px, 20px); }
.r-near-tie-pos { width: round(nearest, 110px, 20px); }
.r-near-tie-neg-w { width: round(nearest, -10px, 20px); }
.r-near-negstep { width: round(nearest, 107px, -20px); }
.r-default { width: round(107px, 20px); }
.r-up-pos { width: round(up, 101px, 20px); }
.r-down-pos { width: round(down, 119px, 20px); }
.r-tozero-pos { width: round(to-zero, 119px, 20px); }
.r-num-1arg { width: calc(round(5.4) * 10px); }
.r-num-up { width: calc(round(up, 1.2) * 10px); }
.r-num-down { width: calc(round(down, 1.8) * 10px); }

.r-near-tie-neg { margin-left: round(nearest, -10px, 20px); }
.r-up-neg { margin-left: round(up, -101px, 20px); }
.r-down-neg { margin-left: round(down, -101px, 20px); }
.r-tozero-neg { margin-left: round(to-zero, -119px, 20px); }

/* 2. mod() & rem() */
.m-pos { width: mod(115px, 30px); }
.m-neg-a { width: mod(-10px, 30px); }
.m-neg-b { margin-left: mod(10px, -3px); }
.rem-pos { width: rem(115px, 30px); }
.rem-neg-a { margin-left: rem(-10px, 3px); }
.rem-neg-b { margin-left: rem(10px, -3px); }

/* 3. abs() & sign() + dynamic % RPN */
.abs-neg { width: abs(-42px); }
.abs-expr { width: abs(10px - 35px); }
.sign-neg { width: calc(100px + sign(-5px) * 20px); }
.sign-zero { width: calc(100px + sign(0px) * 20px); }
.sign-pos { width: calc(100px + sign(5px) * 20px); }

.dyn-round { width: round(nearest, 50%, 30px); }
.dyn-mod { width: mod(55%, 40px); }
.dyn-abs { width: abs(25% - 90px); }
.dyn-sign { width: calc(100px + sign(50% - 120px) * 30px); }
.dyn-hypot { width: hypot(30%, 80px); }

/* 4. Trig & Inverse Trig */
.t-sin30 { width: calc(sin(30deg) * 100px); }
.t-cos60 { width: calc(cos(60deg) * 100px); }
.t-tan45 { width: calc(tan(45deg) * 100px); }
.t-sin-rad { width: calc(sin(calc(pi / 6)) * 100px); }
.t-cos-pi { width: calc(cos(pi) * -1 * 80px); }
.t-atan2-div { width: calc(atan2(1, 1) / 45deg * 80px); }
.t-asin-div { width: calc(asin(0.5) / 1deg * 2px); }
.t-dim-div { width: calc(100px / 50px * 40px); }

.rot-asin { transform: rotate(asin(0.5)); }
.rot-acos { transform: rotate(acos(0.5)); }
.rot-atan { transform: rotate(atan(1)); }
.rot-atan2-num { transform: rotate(atan2(1, 1)); }
.rot-atan2-len { transform: rotate(atan2(100px, 100px)); }
.rot-atan2-180 { transform: rotate(atan2(0, -1)); }
.rot-atan2-neg90 { transform: rotate(atan2(-1, 0)); }
.rot-atan-inf { transform: rotate(atan(infinity)); }

/* 5. Exponential & Constants */
.e-pow { width: calc(pow(2, 5) * 3px); }
.e-sqrt { width: calc(sqrt(81) * 10px); }
.e-hypot2 { width: hypot(30px, 40px); }
.e-hypot3 { width: hypot(30px, 40px, 120px); }
.e-hypot-num { width: calc(hypot(3, 4) * 15px); }
.e-log10 { width: calc(log(100, 10) * 40px); }
.e-ln-e { width: calc(log(e) * 70px); }
.e-exp0 { width: calc(exp(0) * 55px); }
.e-exp-ln { width: calc(exp(log(3)) * 20px); }
.c-pi { width: calc(pi * 20px); }
.c-e { width: calc(e * 20px); }
.c-inf-clamp { width: clamp(10px, calc(infinity * 1px), 80px); }
.c-ninf-clamp { width: clamp(10px, calc(-infinity * 1px), 80px); }
.c-exp-ninf { width: calc(exp(-infinity) * 100px + 25px); }
.c-sign-inf { width: calc(50px + sign(infinity) * 20px); }

/* 6. Gradients, Filters, Opacity, z-index, order, zoom, @property */
.grad-atan2 { background-image: linear-gradient(atan2(1, 1), #2563eb, #22c55e); }
.conic-atan { background-image: conic-gradient(from atan(1), #ef4444, #3b82f6); }
.flt-math { filter: hue-rotate(mod(-30deg, 360deg)) brightness(calc(sin(30deg) + 0.5)); }
.op-math { opacity: calc(sin(30deg) + 0.25); }
.op-pct-round { opacity: round(55%, 10%); }
.z-order-math {
  z-index: calc(round(nearest, 3.6, 1) * 10);
  order: calc(sign(-5) * 2);
  flex-grow: round(2.6);
  zoom: sqrt(2.25);
}
.z-bad-float { z-index: 3.6; }
.reg-math {
  --m8k-len: hypot(30px, 40px);
  --m8k-ang: atan2(1, 1);
  width: calc(var(--m8k-len) + round(58px, 20px));
  transform: rotate(var(--m8k-ang));
}

/* 7. Invalid values must preserve prior declaration */
.inv-unary-fn { width: 77px; width: calc(-cos(180deg) * 10px); }
.inv-round-1arg-len { width: 77px; width: round(10px); }
.inv-sin-len { width: 77px; width: sin(10px); }
.inv-pow-len { width: 77px; width: pow(2px, 3); }
.inv-sqrt-len { width: 77px; width: sqrt(16px); }
.inv-atan2-mismatch { width: 77px; width: calc(atan2(10px, 10deg) / 1deg * 1px); }
.inv-bare-pi { width: 77px; width: pi; }
.inv-bare-e { width: 77px; width: e; }

/* 8. @supports valid TRUE and invalid FALSE (verified via @supports not!) */
.sup-round, .sup-mod, .sup-rem, .sup-abs, .sup-sign,
.sup-sin, .sup-hypot, .sup-pow, .sup-sqrt, .sup-log,
.sup-exp, .sup-atan2, .sup-op-round,
.sup-bad-round, .sup-bad-sin, .sup-bad-pow, .sup-bad-sqrt,
.sup-bad-atan2, .sup-bad-unary, .sup-bad-pi, .sup-bad-op-e {
  background-color: #ef4444;
}
@supports (width: round(nearest, 10px, 5px)) { .sup-round { background-color: #22c55e; } }
@supports (width: mod(10px, 3px)) { .sup-mod { background-color: #22c55e; } }
@supports (width: rem(10px, 3px)) { .sup-rem { background-color: #22c55e; } }
@supports (width: abs(-10px)) { .sup-abs { background-color: #22c55e; } }
@supports (width: calc(sign(-10px) * 10px)) { .sup-sign { background-color: #22c55e; } }
@supports (width: calc(sin(30deg) * 10px)) { .sup-sin { background-color: #22c55e; } }
@supports (width: hypot(3px, 4px)) { .sup-hypot { background-color: #22c55e; } }
@supports (width: calc(pow(2, 3) * 1px)) { .sup-pow { background-color: #22c55e; } }
@supports (width: calc(sqrt(16) * 1px)) { .sup-sqrt { background-color: #22c55e; } }
@supports (width: calc(log(100, 10) * 1px)) { .sup-log { background-color: #22c55e; } }
@supports (width: calc(exp(1) * 1px)) { .sup-exp { background-color: #22c55e; } }
@supports (transform: rotate(atan2(1, 1))) { .sup-atan2 { background-color: #22c55e; } }
@supports (opacity: round(0.55, 0.1)) { .sup-op-round { background-color: #22c55e; } }

@supports not (width: round(10px)) { .sup-bad-round { background-color: #22c55e; } }
@supports not (width: sin(10px)) { .sup-bad-sin { background-color: #22c55e; } }
@supports not (width: pow(2px, 3)) { .sup-bad-pow { background-color: #22c55e; } }
@supports not (width: sqrt(16px)) { .sup-bad-sqrt { background-color: #22c55e; } }
@supports not (width: atan2(10px, 10deg)) { .sup-bad-atan2 { background-color: #22c55e; } }
@supports not (width: calc(-cos(180deg) * 10px)) { .sup-bad-unary { background-color: #22c55e; } }
@supports not (width: pi) { .sup-bad-pi { background-color: #22c55e; } }
@supports not (opacity: e) { .sup-bad-op-e { background-color: #22c55e; } }
CSS

"$CLI" compile-lpcss "$OUT/math_cases.css" "$OUT/math_cases.lpcss"

cat > "$OUT/tw_in.html" <<'HTML'
<div class="w-[round(nearest,107px,20px)] opacity-[calc(sin(30deg)+0.25)]"></div>
<div class="w-[hypot(30px,40px)] z-[calc(round(3.6)*10)]"></div>
<div class="w-[calc(sin(30deg)*160px)] rotate-[atan2(1,1)]"></div>
<div class="w-[mod(115px,30px)] scale-[sqrt(2.25)]"></div>
<div class="w-[abs(-64px)]"></div>
HTML

cat > "$OUT/tw_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$OUT/tw_in.html";
EOF
"$TW" -i "$OUT/tw_in.css" -o "$OUT/tw_out.css" --minify
"$CLI" compile-lpcss "$OUT/tw_out.css" "$OUT/tw_out.lpcss"

SRCS=(
  "$ROOT/packages/lakeport-desktop/linux/tests/css_m8k_math_test.c"
  "$ROOT/packages/lakeport-desktop/linux/lpcss_native.c"
  "$ROOT/packages/lakeport-desktop/linux/lp_native_pure.c"
  "$ROOT/packages/lakeport-desktop/linux/lp2_wire_native.c"
)

echo "[M8k] Compiling & running plain (-O2 -Wall -Wextra -Werror)..."
cc -std=c11 -O2 -Wall -Wextra -Werror "${SRCS[@]}" -lm -o "$OUT/m8k_plain"
"$OUT/m8k_plain" "$OUT/math_cases.lpcss" "$OUT/tw_out.lpcss"

echo "[M8k] Compiling & running ASan/LSan/UBSan..."
cc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer -Wall -Wextra -Werror "${SRCS[@]}" -lm -o "$OUT/m8k_asan"
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1 \
  "$OUT/m8k_asan" "$OUT/math_cases.lpcss" "$OUT/tw_out.lpcss"
