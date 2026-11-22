# Linux font outline hinting and raster parity

The live Pango adapter now uses `CAIRO_HINT_STYLE_NONE` with its existing
fractional glyph positions and disabled hint metrics. This changes outline
rendering, not CSS glyph advances. No GTK/HMR, layout/cascade, shared header,
Android session/JNI/Activity or CLI source changed in this checkpoint.

## Controlled actual-app result

The retained tracking app from doc247 was rebuilt with identical Lean/CSS/LPCS
and root/layout inputs, changing only slight outline hinting to none. All 14
thresholded glyph-line bounds now match the compiled-Wasm Chrome reference in
both axes; the threshold is 160/255. The prior tracking fix matched horizontal
bounds but left vertical ink edges up to one pixel different.

Full pixel parity still **FAILS**: 4,350/409,600 pixels differ by more than 2/255,
down from 4,623. Maximum channel error falls from 200 to 116. This is not a
pixel-exact rendering result, and the tolerance/region scope was not relaxed.

Across five resolved font families, eight sizes (8–32px), three weights and
three strings, all **360** before/after measured widths are byte-identical. Fresh
Chrome measurements agree within 1/64px. Resolved font files are hash-pinned in
the receipt. This does not establish arbitrary font, language, script or platform
equivalence.

The original Tailwind sample also renders four fresh native states against its
retained actual-Wasm references. Above-2/255 pixel counts are 5,101 light, 5,032
dark, 5,101 light-hover and 5,033 dark-hover: all remain failed full-image parity
gates. The separately inventoried text-free shadow band has no pixels above
2/255, with maxima 1/1/2/2 respectively. That regional check does not replace the
full-image failures. Authored source and emitted LPCS remain identical to the
preceding original-app fixture.

## Current production host verification

A fresh build against the **current live** host, runtime-vtable routing, shared
engine and Pango source links the real compiled Lean app and completes
`--headless-png`. Captured native inputs are unchanged before/after the build.
Its PNG is pixel-identical to the controlled hinted-off tracking candidate.
This checks current production integration; the broader HTML/BODY/root candidate
used by earlier experiments remains a separate adoption gate.

Focused tests pass 995 explicit-font tracking assertions in plain execution.
Current layout passes **207/207**; 15 extraction vectors are byte-identical to
the preceding tracking checkpoint, including callback/refusal/NUL/provider
lifetime checks. The focused GCC/Clang strict compilation checks pass.

Two failures remain explicit:

- ASan/UBSan reaches the passing focused assertions but the process exits 1 for
  the stock Fontconfig **320-byte leak in three allocations**. No suppression or
  sanitized pass is claimed.
- The existing owning-host-frame runner fails to link the `lp_*` functions now
  referenced by the builtin runtime vtable. It does not execute its assertions.
  No runtime stub, HMR routing change or modified host-layout body was introduced
  to make it pass. The successful real-runtime app build does not substitute for
  that runner's lifecycle/fault assertions.

## Density diagnostic and remaining work

A separate diagnostic renders an authored root scale of two into a 1280x1280
viewport and applies exact 2x2 BOX averaging. Maximum raster error falls to 58,
but 4,336 pixels still exceed 2/255. Because its authored scale and viewport
differ, it is **not** the same-source acceptance comparison or a new host density
API. No host surface, HMR fields/includes/routing or admission hooks were edited.

Remaining gates include full raster parity, tracked tabs, paragraph/caret/bidi,
ellipsis/justification, target font consumption, root adoption, original81 and
the full Tailwind/CSS objective. The C/font/raster path remains trusted foreign
code tested here, not a kernel-proved rendering implementation.

## Retained evidence

Task directories are under `css-registration-grammar/` in disk-backed task storage:

- `raster-hint-v1/receipt.json`: controlled hinting and 360 metrics;
- `raster-scale2-v1/receipt.json`: explicitly separate density diagnostic;
- `hint-original-app-v1/receipt.json`: four original-app native states;
- `hint-live-app-v1/receipt.json`: current production real-runtime build/render;
- `hint-live-v1/receipt.json`: live regression and failed-gate inventory.

The final index also binds retained browser references and shadow-band results:
`hint-live-v1/checkpoint-index.json`, SHA-256
`ccd2531fe3035bef9f0074e611f708b9c33b61d2fe8600780dd9469a429633a9`.
Live Pango source SHA-256:
`325f2c18bd6fcb8e9840cccc0661d727ae21c138813dacef430cc6ffedab2c47`.
Shared CLI binaries were only copied read-only for isolated builds; none was
replaced. Shared toolchain configuration and all protected cross-hmr caches and
archives were left untouched.
