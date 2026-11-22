#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
TASK="${LP_M9E_TASK:-$HOME/.cache/lakeport/tasks/css-m9e-view-transitions-v1}"
mkdir -p "$TASK/bin" "$TASK/probe"

LIN="$ROOT/packages/lakeport-desktop/linux"
HOST="$ROOT/packages/lakeport-host/native"
WEB="$ROOT/packages/lakeport-web/host"
CLI="${LP_CLI:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"

# 1. Compile M9e comprehensive fixture to .lpcss
cat > "$TASK/probe/m9e_fixture.css" <<'CSS'
* { box-sizing: border-box; }
html, body { margin: 0; padding: 0; }
.stage { position: relative; width: 600px; height: 400px; }

@layer base, overrides;
@layer base {
  @view-transition {
    navigation: none;
    types: base-type;
  }
}
@layer overrides {
  @view-transition {
    navigation: auto;
    types: slide forward;
  }
}
@media (prefers-reduced-motion: reduce) {
  @view-transition {
    navigation: none;
  }
  ::view-transition-group(*),
  ::view-transition-old(*),
  ::view-transition-new(*) {
    animation-duration: 0s !important;
  }
}

.vt-hero  { view-transition-name: hero-card; view-transition-class: card fast; width: 80px; height: 40px; }
.vt-match { view-transition-name: match-element; width: 80px; height: 40px; }
.vt-bad   { view-transition-name: auto; view-transition-class: none extra; width: 80px; height: 40px; }
.vt-var   {
  --vtn: from-var;
  --vtc: var-cls;
  view-transition-name: var(--vtn);
  view-transition-class: var(--vtc);
  width: 80px; height: 40px;
}
.vt-iacvt {
  view-transition-name: ok-before;
  view-transition-name: var(--missing-vtn);
  view-transition-class: ok-cls;
  view-transition-class: var(--missing-vtc);
  width: 80px; height: 40px;
}

@supports (view-transition-name: hero-card) and (view-transition-name: match-element) and
          (view-transition-class: card fast) and
          selector(::view-transition-old(root)) and selector(:active-view-transition-type(slide)) {
  .sup-ok { opacity: 0.5; }
}
@supports (view-transition-name: auto) {
  .sup-bad { opacity: 0.25; }
}
@supports (view-transition-class: none extra) {
  .sup-bad { opacity: 0.25; }
}

.vt-fixed-host  { view-transition-name: fixed-host; position: relative; width: 100px; height: 100px; }
.vt-fixed-child { position: fixed; top: 10px; left: 10px; width: 20px; height: 20px; }

.vt-active-only { width: 40px; height: 40px; opacity: 1; }
:root:active-view-transition-type(slide) .vt-active-only { opacity: 0.35; }

/* Lifecycle test elements */
.card-old { position: absolute; left: 20px; top: 20px; width: 100px; height: 60px; background: #2563eb; view-transition-name: morph-card; view-transition-class: card-cls; }
.card-new { position: absolute; left: 180px; top: 100px; width: 200px; height: 120px; background: #10b981; view-transition-name: morph-card; view-transition-class: card-cls; }

.match-old { position: absolute; left: 20px; top: 100px; width: 80px; height: 40px; background: #f59e0b; view-transition-name: match-element; view-transition-class: card-cls; }
.match-new { position: absolute; left: 220px; top: 180px; width: 120px; height: 60px; background: #ef4444; view-transition-name: match-element; view-transition-class: card-cls; }

.leaving-only  { position: absolute; left: 10px; top: 300px; width: 60px; height: 40px; background: #6366f1; view-transition-name: leaving-box; }
.entering-only { position: absolute; left: 400px; top: 300px; width: 60px; height: 40px; background: #ec4899; view-transition-name: entering-box; }

::view-transition-group(.card-cls) {
  animation-duration: 400ms;
  animation-timing-function: linear;
}

/* Author keyframes + object-fit/object-position test elements */
@keyframes vt-slide-out {
  from { transform: translateX(0px); opacity: 1; }
  to   { transform: translateX(-80px); opacity: 0; }
}
.cover-old { position: absolute; left: 40px; top: 40px; width: 100px; height: 50px; background: #1d4ed8; view-transition-name: cover-box; }
.cover-new { position: absolute; left: 40px; top: 40px; width: 100px; height: 200px; background: #047857; view-transition-name: cover-box; }

::view-transition-group(cover-box) {
  animation-duration: 200ms;
  animation-timing-function: linear;
}
::view-transition-old(cover-box) {
  height: 100%;
  object-fit: cover;
  object-position: 50% 50%;
  animation-name: vt-slide-out;
  animation-timing-function: linear;
}
::view-transition-new(cover-box) {
  height: 100%;
  object-fit: contain;
  object-position: 50% 50%;
}
CSS
"$CLI" compile-lpcss "$TASK/probe/m9e_fixture.css" "$TASK/probe/m9e_fixture.lpcss"

# 2. Live minified Tailwind CSS v4.3.5 M9e utilities -> .lpcss (0 diagnostics)
cat > "$TASK/probe/tw_m9e.html" <<'HTML'
<div class="[view-transition-name:hero-card] [view-transition-class:vt-card] [view-transition-name:match-element]"></div>
HTML
cat > "$TASK/probe/tw_in.css" <<CSS
@import "$TW_NODE/tailwindcss/utilities.css" source(none);
@source "$TASK/probe/tw_m9e.html";
CSS
"$TW" -i "$TASK/probe/tw_in.css" -o "$TASK/probe/tw_m9e.css" --minify
"$CLI" compile-lpcss "$TASK/probe/tw_m9e.css" "$TASK/probe/tw_m9e.lpcss"

SRCS=(
  "$LIN/tests/css_m9e_view_transitions_test.c"
  "$LIN/lpcss_native.c"
  "$LIN/layout_native.c"
  "$LIN/lp_native_pure.c"
  "$LIN/lp2_wire_native.c"
  "$HOST/native_style_engine.c"
  "$HOST/native_text.c"
  "$HOST/json_mini.c"
)
CFLAGS=(
  -std=c11 -O2 -Wall -Wextra -Werror
  -I"$LIN" -I"$LIN/tests" -I"$HOST" -I"$WEB"
)
LDFLAGS=(-lm)

echo "=== [1/4] GCC -Werror ==="
gcc "${CFLAGS[@]}" "${SRCS[@]}" -o "$TASK/bin/m9e_gcc" "${LDFLAGS[@]}"
"$TASK/bin/m9e_gcc" "$TASK/probe/m9e_fixture.lpcss" "$TASK/probe/tw_m9e.lpcss"

echo "=== [2/4] Clang -Werror ==="
clang "${CFLAGS[@]}" "${SRCS[@]}" -o "$TASK/bin/m9e_clang" "${LDFLAGS[@]}"
"$TASK/bin/m9e_clang" "$TASK/probe/m9e_fixture.lpcss" "$TASK/probe/tw_m9e.lpcss"

echo "=== [3/4] GCC ASan+LSan+UBSan ==="
gcc -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer \
  -I"$LIN" -I"$LIN/tests" -I"$HOST" -I"$WEB" \
  "${SRCS[@]}" -o "$TASK/bin/m9e_asan" "${LDFLAGS[@]}"
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1 \
  "$TASK/bin/m9e_asan" "$TASK/probe/m9e_fixture.lpcss" "$TASK/probe/tw_m9e.lpcss"

echo "=== [4/4] GTK4 Linux Host Compile Check (-Werror) ==="
gcc -std=c11 -O2 -Wall -Wextra -Werror \
  $(pkg-config --cflags gtk4 cairo pangocairo) \
  -I"$LIN" -I"$HOST" -I"$WEB" \
  -c "$LIN/lakeport_linux_host.c" -o "$TASK/bin/lakeport_linux_host.o"
echo "ALL M9e LINUX UNIT + SANITIZER + HOST CHECKS PASSED"
