#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${M8G_TASK_DIR:-$HOME/.cache/lakeport/tasks/css-m8g-container-style-v1}"
CLI="${M8G_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
OUT="$TASK/unit"
mkdir -p "$OUT" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$OUT/style_queries.css" <<'CSS'
:root { --root-brand: ocean; }
@property --reg-len { syntax: "<length>"; inherits: true; initial-value: 10px; }
@property --reg-col { syntax: "<color>"; inherits: true; initial-value: #ff0000; }
@property --noninh  { syntax: "*"; inherits: false; initial-value: off; }

/* 1. Normal container + self-exclusion + ::before */
.p1-parent { --theme: dark; background-color: #111111; }
.p1-child { background-color: #cccccc; }
@container style(--theme: dark) {
  .p1-parent { background-color: #ff0000; }
  .p1-child { background-color: #22c55e; }
  .p1-parent::before { content: "B"; display: inline-block; width: 10px; height: 10px; background-color: #3b82f6; }
}

/* 2. Boolean existence, empty, initial, unset */
.f-one { --flag: 1; }
.f-zero { --flag: 0; }
.f-empty { --flag: ; }
.f-init { --flag: initial; }
.f-unset { }
.probe { background-color: #64748b; border: 1px solid #000000; }
@container style(--flag) { .probe { background-color: #10b981; } }
@container style(--flag: ) { .probe { border-top-color: #f59e0b; } }
@container style(--flag: initial) { .probe { border-top-color: #06b6d4; } }

/* 3. Case sensitivity, var(), fallback, guaranteed-invalid */
.v-box { --tone: Gold; --b: crimson; --a: var(--b); --c: violet; --d: violet; --e: emerald; }
.v-child { background-color: #cccccc; border: 1px solid #000000; }
@container style(--tone: Gold) { .v-child { background-color: #eab308; } }
@container style(--tone: gold) { .v-child { background-color: #ff0000; } }
@container style(--a: crimson) { .v-child { border-top-color: #dc2626; } }
@container style(--c: var(--d)) { .v-child { border-right-color: #8b5cf6; } }
@container style(--e: var(--missing, emerald)) { .v-child { border-bottom-color: #10b981; } }
.v-gi-child { background-color: #cccccc; }
@container style(--ghost: var(--missing)) { .v-gi-child { background-color: #ec4899; } }

/* 4. @property typed <length> & <color> */
.reg-def { }
.reg-set { font-size: 16px; --reg-len: 1rem; --reg-col: rgb(0, 128, 255); }
.reg-child { background-color: #94a3b8; border: 1px solid #000000; }
@container style(--reg-len) { .reg-child { background-color: #22c55e; } }
@container style(--reg-len: 10px) { .reg-child { border-top-color: #0ea5e9; } }
@container style(--reg-len: 16px) { .reg-child { border-top-color: #6366f1; } }
@container style(--reg-len: 1rem) { .reg-child { border-right-color: #14b8a6; } }
@container style(--reg-col: red) { .reg-child { border-bottom-color: #ef4444; } }
@container style(--reg-col: #0080ff) { .reg-child { border-bottom-color: #0080ff; } }

/* 5. Non-inherited @property */
.ni-outer { --noninh: on; }
.ni-inner { }
.ni-direct, .ni-grand { background-color: #cccccc; }
@container style(--noninh: on) { .ni-direct, .ni-grand { background-color: #22c55e; } }
@container style(--noninh: off) { .ni-direct, .ni-grand { background-color: #3b82f6; } }

/* 6. Compound inner & outer boolean logic */
.cmp-box { --a: 1; --b: 2; }
.cmp-child { background-color: #cccccc; border: 1px solid #000000; }
@container style((--a: 1) and (--b: 2)) { .cmp-child { background-color: #22c55e; } }
@container style(not (--a: 9)) { .cmp-child { border-top-color: #3b82f6; } }
@container style((--a: 9) or (--b: 2)) { .cmp-child { border-right-color: #a855f7; } }
@container (not style(--a: 9)) and style(--b: 2) { .cmp-child { border-bottom-color: #f97316; } }

/* 7. Named style container & missing-name Kleene UNKNOWN */
.named-outer { container-name: card; --theme: dark; }
.named-inner { --theme: light; }
.named-child { background-color: #cccccc; border: 1px solid #000000; }
@container card style(--theme: dark) { .named-child { background-color: #7c3aed; } }
@container style(--theme: light) { .named-child { border-top-color: #f59e0b; } }
@container missing not style(--theme: dark) { .named-child { border-bottom-color: #ff0000; } }

/* 8. Mixed size+style single container vs nested @container */
.mix-outer { container-type: inline-size; width: 300px; --theme: light; }
.mix-inner { --theme: dark; }
.mix-child { background-color: #cccccc; border: 1px solid #000000; }
@container (min-width: 200px) and style(--theme: light) { .mix-child { background-color: #14b8a6; } }
@container (min-width: 200px) and style(--theme: dark) { .mix-child { border-top-color: #ff0000; } }
@container (min-width: 200px) {
  @container style(--theme: dark) { .mix-child { border-bottom-color: #10b981; } }
}

/* 9. Named mixed size+style vs named pure-style */
.nbox-outer { container-name: box; container-type: inline-size; width: 300px; --mode: wide; }
.nbox-inner { container-name: box; --mode: inner; }
.nbox-child { background-color: #cccccc; border: 1px solid #000000; }
@container box (min-width: 200px) and style(--mode: wide) { .nbox-child { background-color: #2563eb; } }
@container box (min-width: 200px) and style(--mode: inner) { .nbox-child { border-top-color: #ff0000; } }
@container box style(--mode: inner) { .nbox-child { border-bottom-color: #f97316; } }

/* 10. :root style query + comma list */
.root-target { background-color: #cccccc; }
@container style(--root-brand: forest), style(--root-brand: ocean) { .root-target { background-color: #0284c7; } }
CSS

"$CLI" compile-lpcss "$OUT/style_queries.css" "$OUT/style_queries.lpcss"

cat > "$OUT/tw_in.html" <<'HTML'
<div class="tw-host p-4 bg-slate-100"><div class="tw-card rounded-lg bg-white text-slate-900">Card</div></div>
HTML
cat > "$OUT/tw_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$OUT/tw_in.html";
.tw-host { --surface: dark; }
@container style(--surface: dark) {
  .tw-card { background-color: #0f172a; color: #f8fafc; }
}
EOF
"$TW" -i "$OUT/tw_in.css" -o "$OUT/tw_out.css" --minify
"$CLI" compile-lpcss "$OUT/tw_out.css" "$OUT/tw_out.lpcss"

SRCS=(
  "$ROOT/packages/lakeport-desktop/linux/tests/css_m8g_container_style_test.c"
  "$ROOT/packages/lakeport-host/native/native_text.c"
  "$ROOT/packages/lakeport-desktop/linux/lpcss_native.c"
  "$ROOT/packages/lakeport-desktop/linux/lp_native_pure.c"
  "$ROOT/packages/lakeport-desktop/linux/lp2_wire_native.c"
)

echo "[M8g] Compiling & running plain (-O2 -Wall -Wextra -Werror)..."
cc -std=c11 -O2 -Wall -Wextra -Werror "${SRCS[@]}" -lm -o "$OUT/m8g_plain"
"$OUT/m8g_plain" "$OUT/style_queries.lpcss" "$OUT/tw_out.lpcss"

echo "[M8g] Compiling & running ASan/UBSan..."
cc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer -Wall -Wextra -Werror "${SRCS[@]}" -lm -o "$OUT/m8g_asan"
ASAN_OPTIONS=detect_leaks=1 "$OUT/m8g_asan" "$OUT/style_queries.lpcss" "$OUT/tw_out.lpcss"
CSS_EXIT=$?
exit $CSS_EXIT
