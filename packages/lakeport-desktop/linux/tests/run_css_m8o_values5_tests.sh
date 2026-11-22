#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${M8O_TASK_DIR:-$HOME/.cache/lakeport/tasks/css-m8o-values5-v1}"
CLI="${M8O_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
OUT="$TASK/unit"
mkdir -p "$OUT" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$OUT/m8o_cases.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }

@property --reg-len {
  syntax: "<length>";
  inherits: false;
  initial-value: 0px;
}

/* Section 1: if() inline conditionals */
.if-style-a {
  --v: a;
  width: if(style(--v: a): 100px; style(--v: b): 150px; else: 50px);
  background-color: if(style(--v: a): #ef4444; style(--v: b): #10b981; else: #3b82f6);
}
.if-style-b {
  --v: b;
  width: if(style(--v: a): 100px; style(--v: b): 150px; else: 50px);
  background-color: if(style(--v: a): #ef4444; style(--v: b): #10b981; else: #3b82f6);
}
.if-style-c {
  --v: other;
  width: if(style(--v: a): 100px; style(--v: b): 150px; else: 50px);
  background-color: if(style(--v: a): #ef4444; style(--v: b): #10b981; else: #3b82f6);
}
.if-no-else {
  --x: 2;
  width: 99px;
  width: if(style(--x: 1): 40px);
}
.if-empty-branch {
  --e: 1;
  background-color: #2563eb;
  background-color: if(style(--e: 1): ; else: #ef4444);
}
.if-inh-parent {
  --a: 1;
  --c: if(style(--a: 1): 120px; else: 40px);
}
.if-inh-child {
  --a: 2;
  width: var(--c);
  height: if(style(--a: 2): 44px; else: 10px);
}
.if-cycle {
  --self: if(style(--self: 1): 10px; else: 20px);
  width: var(--self, 33px);
  --m1: if(style(--m2: 1): 1; else: 2);
  --m2: var(--m1);
}
.if-untaken {
  --ok: yes;
  width: if(style(--ok: yes): 77px; else: var(--does-not-exist));
}
.if-media {
  width: if(media(width >= 600px): 240px; else: 120px);
  background-color: if(media(prefers-color-scheme: dark): #0f172a; else: #f8fafc);
  height: if(media(orientation: portrait): 90px; else: 60px);
}
.if-supports {
  width: if(supports(display: grid): 111px; else: 10px);
  height: if(supports(selector(:has(> div))): 222px; else: 10px);
  background-color: if(supports(foo-bar: baz): #ef4444; else: #22c55e);
}
.if-compound {
  --a: 1;
  --b: 2;
  width: if(media(width >= 600px) and supports(display: grid): 180px; else: 40px);
  height: if(style((--a: 1) and (--b: 2)): 72px; else: 12px);
  background-color: if(style(not (--a: 9)): #6366f1; else: #ef4444);
  opacity: if((style(--a: 9) or style(--b: 2)) and media(width >= 600px): 0.75; else: 0.25);
}
.if-nested {
  --a: 1;
  --b: 2;
  --target: 1;
  width: calc(if(style(--a: 1): if(style(--b: 2): 100px; else: 50px); else: 20px) + 35px);
  height: var(--missing, if(style(--b: 2): 64px; else: 16px));
  background-color: if(style(--a: var(--target)): #f59e0b; else: #ef4444);
}
.if-shorthand {
  --p: lg;
  --m: on;
  padding: if(style(--p: lg): 20px; else: 8px) 12px;
  margin: if(style(--m: on): 8px 16px; else: 0px);
}
.if-reg {
  --reg-len: 1rem;
  width: if(style(--reg-len: 16px): 88px; else: 11px);
}
.if-trailing-semi {
  width: if(else: 44px;);
}

/* Section 2: Typed attr() */
.attr-all {
  --secret: hacked;
  font-size: 20px;
  width: attr(data-w px);
  height: attr(data-h px);
  min-width: attr(data-p %);
  max-width: attr(data-e em);
  padding-left: attr(data-len type(<length>), 10px);
  margin-top: calc(attr(data-w px, 20px) * 2 + 10px);
  margin-bottom: attr(data-badnum px, 42px);
  margin-left: attr(data-w bogusunit, 28px);
  opacity: attr(data-op type(<number>), 0.5);
  z-index: attr(data-z type(<integer>), 1);
  order: attr(data-badint type(<integer>), 5);
  background-color: attr(data-c type(<color>), #000000);
  color: attr(data-badcol type(<color>), #112233);
  flex-direction: attr(data-dir type(row | column), row);
  transform: rotate(attr(data-rot deg, 0deg));
  --emp: attr(data-empty raw-string, "fb");
  --inj: attr(data-inject raw-string, "fb");
}
.attr-all::before {
  content: attr(data-label raw-string, "fb");
  width: attr(data-w px, 10px);
}
.attr-miss {
  width: 99px;
  width: attr(data-w px);
  height: attr(data-h px, 36px);
  --omitted: attr(data-none);
  --explicit-miss: attr(data-none raw-string);
}

/* Section 3: sibling-index() & sibling-count() */
.sib-parent {
  --idx: sibling-index();
}
.sib-hidden {
  display: none;
}
.sib-item {
  width: calc(sibling-index() * 30px);
  height: calc(var(--idx) * 25px);
  opacity: calc(sibling-index() / sibling-count());
  z-index: sibling-index();
  order: sibling-count();
  column-count: sibling-count();
  grid-column-start: sibling-index();
  grid-row: span sibling-index();
  background-color: rgb(calc(sibling-index() * 50) 0 0);
  animation-delay: calc((sibling-index() - 1) * 100ms);
  animation-duration: calc(sibling-count() * 0.25s);
}
.sib-item::before {
  content: "x";
  width: calc(sibling-index() * 20px);
}
CSS

cat > "$OUT/tw_in.html" <<'HTML'
<div class="flex">
  <div class="w-[if(style(--lg:1):160px;else:80px)] bg-[if(media(width>=600px):#2563eb;else:#dc2626)] h-[attr(data-h_px,24px)] text-[attr(data-c_type(<color>),#111111)]"></div>
  <div class="w-[calc(sibling-index()*32px)] z-[sibling-index()] opacity-[calc(sibling-index()/sibling-count())]"></div>
  <div class="w-[calc(sibling-index()*32px)] z-[sibling-index()] opacity-[calc(sibling-index()/sibling-count())]"></div>
</div>
HTML

cat > "$OUT/tw_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$OUT/tw_in.html";
EOF

"$TW" -i "$OUT/tw_in.css" -o "$OUT/tw_out.css" --minify
"$CLI" compile-lpcss "$OUT/m8o_cases.css" "$OUT/m8o_cases.lpcss" > "$OUT/compile_cases.log" 2>&1
"$CLI" compile-lpcss "$OUT/tw_out.css"    "$OUT/tw_out.lpcss"    > "$OUT/compile_tw.log" 2>&1

L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
SRCS=(
  "$L/tests/css_m8o_values5_test.c"
  "$L/lpcss_native.c"
  "$L/lp_native_pure.c"
  "$L/lp2_wire_native.c"
  "$N/native_text.c"
  "$N/json_mini.c"
)

echo "=== 1. GCC plain (-Wall -Wextra -Werror) ==="
gcc -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function \
  -I "$L" -I "$N" "${SRCS[@]}" -lm -o "$OUT/m8o_gcc"
"$OUT/m8o_gcc" "$OUT/m8o_cases.lpcss" "$OUT/tw_out.lpcss"

echo "=== 2. Clang plain (-Wall -Wextra -Werror) ==="
clang -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function \
  -I "$L" -I "$N" "${SRCS[@]}" -lm -o "$OUT/m8o_clang"
"$OUT/m8o_clang" "$OUT/m8o_cases.lpcss" "$OUT/tw_out.lpcss"

echo "=== 3. GCC ASan + LSan + UBSan (-Wall -Wextra -Werror) ==="
gcc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all \
  -Wall -Wextra -Werror -Wno-unused-function \
  -I "$L" -I "$N" "${SRCS[@]}" -lm -o "$OUT/m8o_asan"
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$OUT/m8o_asan" "$OUT/m8o_cases.lpcss" "$OUT/tw_out.lpcss"

echo "ALL_M8O_UNIT_RUNS_PASS"
