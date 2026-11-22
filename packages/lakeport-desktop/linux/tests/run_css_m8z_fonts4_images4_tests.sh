#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${M8Z_TASK_DIR:-$HOME/.cache/lakeport/tasks/css-m8z-fonts4-images4-v1}"
CLI="${M8Z_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
OUT="$TASK/unit"
mkdir -p "$OUT" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$OUT/m8z_cases.css" <<'CSS'
* { box-sizing: border-box; margin: 0; padding: 0; }
.plain { color: #111827; }

/* font-variant-caps */
.fvc-small { font-variant-caps: small-caps; }
.fvc-all-small { font-variant-caps: all-small-caps; }
.fvc-petite { font-variant-caps: petite-caps; }
.fvc-all-petite { font-variant-caps: all-petite-caps; }
.fvc-unicase { font-variant-caps: unicase; }
.fvc-titling { font-variant-caps: titling-caps; }
.fvc-invalid {
  font-variant-caps: small-caps;
  font-variant-caps: bogus;
  font-variant-caps: small-caps petite-caps;
}

/* font-variant-ligatures */
.fvl-none { font-variant-ligatures: none; }
.fvl-combo { font-variant-ligatures: no-common-ligatures discretionary-ligatures historical-ligatures no-contextual; }
.fvl-invalid {
  font-variant-ligatures: discretionary-ligatures;
  font-variant-ligatures: common-ligatures no-common-ligatures;
  font-variant-ligatures: none common-ligatures;
  font-variant-ligatures: bogus;
}

/* font-variant-east-asian */
.fea-combo { font-variant-east-asian: jis90 full-width ruby; }
.fea-invalid {
  font-variant-east-asian: simplified;
  font-variant-east-asian: jis78 jis90;
  font-variant-east-asian: full-width proportional-width;
  font-variant-east-asian: ruby ruby;
  font-variant-east-asian: normal ruby;
}

/* font-variant-position */
.fvp-sub { font-variant-position: sub; }
.fvp-super { font-variant-position: super; }
.fvp-invalid {
  font-variant-position: super;
  font-variant-position: sub super;
  font-variant-position: baseline;
}

/* font-variant shorthand */
.fv-shorthand {
  font-variant: small-caps tabular-nums slashed-zero no-common-ligatures full-width sub;
}
.fv-none {
  font-variant-caps: small-caps;
  font-variant-numeric: tabular-nums;
  font-variant-east-asian: ruby;
  font-variant-position: super;
  font-variant: none;
}
.fv-reset-by-font {
  font-variant-caps: small-caps;
  font-variant-ligatures: no-common-ligatures;
  font-variant-numeric: tabular-nums;
  font-variant-east-asian: full-width;
  font-variant-position: sub;
  font: 16px sans-serif;
}

/* font-kerning & font-optical-sizing */
.fk-none { font-kerning: none; }
.fk-normal { font-kerning: normal; }
.fk-invalid { font-kerning: none; font-kerning: bogus; }
.fos-none { font-optical-sizing: none; }
.fos-invalid { font-optical-sizing: none; font-optical-sizing: manual; }

/* font-synthesis */
.fs-none { font-synthesis: none; }
.fs-weight-only { font-synthesis: weight; }
.fs-style-sc { font-synthesis: style small-caps; }
.fs-longhands {
  font-synthesis-weight: none;
  font-synthesis-style: auto;
  font-synthesis-small-caps: none;
}
.fs-invalid {
  font-synthesis: none;
  font-synthesis: weight weight;
  font-synthesis: none weight;
  font-synthesis: bogus;
}

/* feature resolution precedence */
.feat-precedence {
  font-variant-caps: small-caps;
  font-variant-numeric: tabular-nums;
  font-variant-ligatures: discretionary-ligatures;
  font-kerning: none;
  font-feature-settings: "smcp" 0, "kern" 1;
}

/* image-rendering & image-orientation */
.ir-pixelated { image-rendering: pixelated; }
.ir-crisp { image-rendering: crisp-edges; }
.ir-smooth { image-rendering: smooth; }
.ir-hq { image-rendering: high-quality; }
.ir-invalid { image-rendering: pixelated; image-rendering: blurry; }
.io-none { image-orientation: none; }
.io-from { image-orientation: from-image; }
.io-invalid { image-orientation: none; image-orientation: 90deg; }

/* inheritance */
.inh-parent {
  font-variant-caps: small-caps;
  font-variant-ligatures: no-common-ligatures;
  font-variant-east-asian: full-width;
  font-variant-position: super;
  font-kerning: none;
  font-optical-sizing: none;
  font-synthesis: none;
  image-rendering: pixelated;
  image-orientation: none;
}
.inh-child { color: #0f172a; }
.inh-reset {
  font-variant-caps: initial;
  font-variant-ligatures: initial;
  font-variant-east-asian: initial;
  font-variant-position: initial;
  font-kerning: initial;
  font-optical-sizing: initial;
  font-synthesis-weight: initial;
  font-synthesis-style: initial;
  font-synthesis-small-caps: initial;
  image-rendering: initial;
  image-orientation: initial;
}

/* image-set() & -webkit-image-set() */
.is-dpr {
  background-image: image-set(url("img-1x.png") 1x, url("img-2x.png") 2x);
}
.is-type {
  background-image: image-set(
    url("bad.jxl") 2x type("image/jxl"),
    url("good.png") 2x type("image/png")
  );
}
.is-grad {
  background-image: image-set(
    linear-gradient(to right, #ef4444, #3b82f6) 2x,
    url("fallback.png") 1x
  );
}
.is-webkit {
  background-image: -webkit-image-set("wk-1x.png" 1x, "wk-2x.png" 2x);
}
.is-dpi {
  background-image: image-set(url("lo-dpi.png") 96dpi, url("hi-dpi.png") 192dpi);
}
.is-bg-shorthand {
  background: #ffffff image-set(url("sh-1x.png") 1x, url("sh-2x.png") 2x) no-repeat center/cover;
}
.is-border-image {
  border-image: image-set(url("bi-1x.png") 1x, url("bi-2x.png") 2x) 10 stretch;
}
.is-mask {
  mask-image: image-set(url("mk-1x.png") 1x, url("mk-2x.png") 2x);
}
.is-list {
  list-style-image: image-set(url("li-1x.png") 1x, url("li-2x.png") 2x);
}
.is-invalid-fallback {
  background-image: url("safe.png");
  background-image: image-set();
  background-image: image-set(url("neg.png") -1x);
  background-image: image-set(url("dup.png") 1x 2x);
  background-image: image-set(image-set(url("nest.png") 1x) 1x);
}
.is-all-unsupported {
  background-image: url("safe.png");
  background-image: image-set(url("only-jxl.jxl") type("image/jxl"));
}

/* @supports */
@supports (font-variant-caps: small-caps) and
          (font-variant-ligatures: no-common-ligatures) and
          (font-variant-east-asian: jis90 full-width ruby) and
          (font-variant-position: super) and
          (font-variant: small-caps tabular-nums) and
          (font-kerning: none) and
          (font-optical-sizing: none) and
          (font-synthesis: weight style small-caps) and
          (font-synthesis-weight: none) and
          (font-synthesis-style: none) and
          (font-synthesis-small-caps: none) and
          (image-rendering: pixelated) and
          (image-orientation: none) and
          (background-image: image-set(url("a.png") 1x, url("b.png") 2x)) and
          (background-image: -webkit-image-set(url("a.png") 1x)) {
  .sup-ok { opacity: 0.5; }
}
@supports (font-variant-caps: bogus) or
          (font-kerning: bogus) or
          (font-synthesis: none weight) or
          (image-rendering: blurry) or
          (image-orientation: 90deg) or
          (background-image: image-set()) {
  .sup-bad { opacity: 0.2; }
}

/* var() & IACVT */
.var-ok {
  --vc: all-small-caps;
  --ir: pixelated;
  --fs: none;
  font-variant-caps: var(--vc);
  image-rendering: var(--ir);
  font-synthesis: var(--fs);
}
.var-iacvt {
  --bad-fs: none weight;
  font-synthesis-weight: none;
  font-synthesis: var(--bad-fs);
}
CSS

"$CLI" compile-lpcss "$OUT/m8z_cases.css" "$OUT/m8z_cases.lpcss"

# Live minified Tailwind CSS v4.3.5 probe (assert 0 diagnostics)
cat > "$OUT/tw4_probe.html" <<'HTML'
<div class="[font-variant-caps:small-caps] [font-variant-ligatures:no-common-ligatures] [font-kerning:none] [font-optical-sizing:none] [font-synthesis:none] [image-rendering:pixelated] [image-orientation:none] [background-image:image-set(url('a.png')_1x,url('b.png')_2x)]">
  Tailwind v4 M8z
</div>
HTML

cat > "$OUT/tw4_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$OUT/tw4_probe.html";
EOF
"$TW" -i "$OUT/tw4_in.css" -o "$OUT/tw4_out.css" --minify
"$CLI" compile-lpcss "$OUT/tw4_out.css" "$OUT/tw4_out.lpcss" 2>&1 | tee "$OUT/tw4_compile.log"
if grep -qiE "font-variant|font-kerning|font-optical|font-synthesis|image-rendering|image-orientation|image-set|unknown property|unsupported property" "$OUT/tw4_compile.log"; then
  echo "FAIL: unexpected M8z Tailwind v4 property diagnostic"
  exit 1
fi

L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
SRCS=(
  "$L/tests/css_m8z_fonts4_images4_test.c"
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

echo "=== [1/4] GCC -O2 -Wall -Wextra -Werror ==="
gcc -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCLUDES[@]}" "${SRCS[@]}" -lm -o "$OUT/m8z_gcc"
"$OUT/m8z_gcc" "$OUT/m8z_cases.lpcss" "$OUT/tw4_out.lpcss"

echo "=== [2/4] Clang -O2 -Wall -Wextra -Werror ==="
clang -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function "${INCLUDES[@]}" "${SRCS[@]}" -lm -o "$OUT/m8z_clang"
"$OUT/m8z_clang" "$OUT/m8z_cases.lpcss" "$OUT/tw4_out.lpcss"

echo "=== [3/4] GCC ASan + LSan + UBSan ==="
gcc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer \
  -Wall -Wextra -Werror -Wno-unused-function "${INCLUDES[@]}" "${SRCS[@]}" -lm -o "$OUT/m8z_asan"
ASAN_OPTIONS="detect_leaks=1:halt_on_error=1" UBSAN_OPTIONS="halt_on_error=1:print_stacktrace=1" \
  "$OUT/m8z_asan" "$OUT/m8z_cases.lpcss" "$OUT/tw4_out.lpcss"

echo "=== [4/4] Linux Host (lakeport_linux_host.c + text_pango_native.c) -Wall -Wextra -Werror ==="
GTK_CFLAGS="$(pkg-config --cflags gtk4 pangocairo pangoft2 cairo fontconfig freetype2 harfbuzz)"
gcc -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function -c "$L/text_pango_native.c" \
  -I"$L" -I"$N" $GTK_CFLAGS -o "$OUT/text_pango_native.o"
gcc -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-function -c "$L/lakeport_linux_host.c" \
  -I"$L" -I"$N" -I"$ROOT/packages/lakeport-web/host" $GTK_CFLAGS -o "$OUT/lakeport_linux_host.o"

echo "=== M8z ALL LINUX UNIT + TW4 + ASAN/UBSAN/LSAN + HOST COMPILE TESTS PASS ==="
