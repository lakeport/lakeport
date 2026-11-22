#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${M8I_TASK_DIR:-$HOME/.cache/lakeport/tasks/css-m8i-scope-v1}"
CLI="${M8I_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
OUT="$TASK/unit"
mkdir -p "$OUT" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$OUT/scope_cases.css" <<'CSS'
/* Defaults */
.item, .direct, .box, .rbox, .slot, .t, .lim-self, .prox-box,
.box-sp, .box-ly, .box-im, .c1, .c2, .c3, .eq-box, .leaf, .kid,
.preludeless, .mr-t, .ns-leaf {
  background-color: #cbd5e1;
  border: 2px solid #000000;
}

/* 1. Basic @scope, direct decl (0,0,0), implicit :where(:scope), explicit :scope > .direct */
.p1-card { border: 2px solid #6366f1; }
@scope (.p1-card) {
  background-color: #1e293b;
  border-color: #38bdf8;
  .item { background-color: #22c55e; }
  :scope > .direct { background-color: #f59e0b; }
}

/* 2. & (0,0,0) vs unscoped (0,1,0) and :scope (0,1,0) vs unscoped (0,1,0) */
.p2-root { background-color: #10b981; }
@scope (.p2-root) {
  & { background-color: #ef4444; }
}
@scope (.p2-root2) {
  :scope { background-color: #3b82f6; }
}
.p2-root2 { background-color: #ef4444; }

/* 3. Donut scope + re-entry */
@scope (.donut-card) to (.slot) {
  .box { background-color: #22c55e; }
  .slot { background-color: #ef4444; }
}
@scope (.rcard) to (.rcard) {
  .rbox { background-color: #8b5cf6; }
}

/* 4. Limit :scope > .stop vs grandchild .stop, and empty to (:scope) */
@scope (.lim-a) to (:scope > .stop) {
  .t { background-color: #14b8a6; }
}
@scope (.lim-self) to (:scope) {
  :scope { background-color: #dc2626; }
  .t { background-color: #dc2626; }
}

/* 5. Scoping proximity beats source order */
@scope (.light) {
  .prox-box { background-color: #facc15; }
}
@scope (.dark) {
  .prox-box { background-color: #1e293b; }
}

/* 6. Specificity, @layer, and !important vs proximity */
@scope (.outer-c) {
  .inner-c .box-sp { background-color: #ec4899; }
}
@scope (.inner-c) {
  .box-sp { background-color: #22c55e; }
}

@layer base {
  @scope (.inner-c) {
    .box-ly { background-color: #ef4444; }
  }
}
@scope (.outer-c) {
  .box-ly { background-color: #0284c7; }
}

@scope (.inner-c) {
  .box-im { background-color: #10b981 !important; }
}
@scope (.outer-c) {
  .box-im { background-color: #dc2626 !important; }
}

/* 7. Relative combinators (> .c1, + .c2, ~ .c3) & scoped vs later unscoped equal spec */
@scope (.rel-root) {
  > .c1 { background-color: #3b82f6; }
  .c1 + .c2 { background-color: #a855f7; }
  .c1 ~ .c3 { background-color: #14b8a6; }
  .eq-box { background-color: #22c55e; }
}
.eq-box { background-color: #dc2626; }

/* 8. Nested @scope (depth 2) + outer limit inside inner (scope_probe6) */
@scope (.n-outer) to (.n-stop) {
  @scope (.n-inner) {
    .leaf { background-color: #22c55e; }
  }
}

/* 9. Nested @scope inside style rule + @media/@supports */
.host-nest {
  @scope (&) to (.stop) {
    .kid { background-color: #f97316; }
  }
}
@media (min-width: 100px) {
  @supports (display: flex) {
    @scope (.cond-root) {
      .kid { background-color: #06b6d4; }
    }
  }
}

/* 10. Pseudo-elements & custom properties inside @scope */
@scope (.ps-root) {
  --accent: #7c3aed;
  :scope::before {
    content: "";
    display: block;
    width: 10px;
    height: 10px;
    background-color: var(--accent);
  }
  .ps-kid::after {
    content: "";
    display: block;
    width: 10px;
    height: 10px;
    background-color: #f43f5e;
  }
}

/* 11. Prelude-less @scope, multi-root list, standalone :scope */
@scope {
  .preludeless { background-color: #0ea5e9; }
}
@scope (.mr-a, .mr-b) {
  .mr-t { background-color: #eab308; }
}
.sc-desc { border: 2px solid #000000; }
:scope .sc-desc { border-top-color: #10b981; }

/* 12. Multiple matching ancestor roots (minimum proximity) */
@scope (.dup) {
  .t { background-color: #22c55e; }
}
@scope (.mid) {
  .t { background-color: #ef4444; }
}

/* 13. Nested @scope with inner &:scope root */
@scope (.ns-a) {
  @scope (&.ns-b) {
    .ns-leaf { background-color: #a855f7; }
  }
}
CSS

"$CLI" compile-lpcss "$OUT/scope_cases.css" "$OUT/scope_cases.lpcss"

cat > "$OUT/tw_in.html" <<'HTML'
<div class="tw-scope p-4 bg-slate-100"><div class="tw-card rounded-lg bg-white text-slate-900">In</div><div class="tw-stop"><div class="tw-card rounded-lg bg-white text-slate-900">Out</div></div></div>
HTML
cat > "$OUT/tw_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$OUT/tw_in.html";
@scope (.tw-scope) to (.tw-stop) {
  .tw-card { background-color: #0f172a; color: #f8fafc; }
}
EOF
"$TW" -i "$OUT/tw_in.css" -o "$OUT/tw_out.css" --minify
"$CLI" compile-lpcss "$OUT/tw_out.css" "$OUT/tw_out.lpcss"

SRCS=(
  "$ROOT/packages/lakeport-desktop/linux/tests/css_m8i_scope_test.c"
  "$ROOT/packages/lakeport-host/native/native_text.c"
  "$ROOT/packages/lakeport-desktop/linux/lpcss_native.c"
  "$ROOT/packages/lakeport-desktop/linux/lp_native_pure.c"
  "$ROOT/packages/lakeport-desktop/linux/lp2_wire_native.c"
)

echo "[M8i] Compiling & running plain (-O2 -Wall -Wextra -Werror)..."
cc -std=c11 -O2 -Wall -Wextra -Werror "${SRCS[@]}" -lm -o "$OUT/m8i_plain"
"$OUT/m8i_plain" "$OUT/scope_cases.lpcss" "$OUT/tw_out.lpcss"

echo "[M8i] Compiling & running ASan/UBSan..."
cc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer -Wall -Wextra -Werror "${SRCS[@]}" -lm -o "$OUT/m8i_asan"
ASAN_OPTIONS=detect_leaks=1 "$OUT/m8i_asan" "$OUT/scope_cases.lpcss" "$OUT/tw_out.lpcss"
