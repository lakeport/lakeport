# Real Tailwind parity specimen

`src/app.css` is real Tailwind CSS 4.3.5 optimised output from
`src/tailwind.css` and `src/App.lp`. The checked-in output lets CSS engine work
be tested independently of CLI Tailwind build integration. Regenerate with the
project's installed Tailwind compiler (its `tailwindcss` import must resolve).

Build with `lakeport build linux examples/tailwind-parity`, then run the produced
executable with `--headless-png out.png --width 640 --height 640`. Build the web
target for a browser reference at the same viewport. The button toggles the
application-owned data theme; the hover shadow requires pointer interaction.
A static PNG alone does not verify either interactive state.

At640×640 the button center is320,468. The Linux host's ordered pointer action
uses the production motion/hit-test path. Set media capabilities separately:

```sh
dist/linux/tailwind-parity --headless-png hover.png --width 640 --height 640 --media-environment 0x2319 --pointer 320 468
dist/linux/tailwind-parity --headless-png dark.png --width 640 --height 640 --click-text 'Toggle dark'
```

Mask0x2319 explicitly requests screen, no reduced-motion preference, primary
hover/fine pointer and available hover/fine pointer. Mask0x14a9 describes a
non-hover coarse-pointer test environment. These are controlled overrides;
pointer position does not imply input capabilities. Add `--pointer 10 10` after
the button pointer action to test leaving it, or a second click to restore light.

This specimen covers palette colours, gradient, shadow, ring, transform, attribute
and application-owned dark variants. Its existence is not a parity pass; see the
current implementation evidence for executed checks and remaining gates.
The [application parity progress](../../docs/implementation/css-application-parity-progress.md)
records actual builds, interaction checks and the remaining paint failures.

The repeatable sampled paint oracle fixes 11 coordinates across light, hover and
dark states before reading either renderer's pixels. Capture original browser
PNGs at viewport640×640/DPR2 as `browser-light.png`, `browser-hover.png` and
`browser-dark.png`; render native `light.png`, `hover.png` and `dark.png` at
640×640/DPR1. Then run:

```sh
python3 oracle/compare_png.py --native-dir NATIVE --browser-dir BROWSER --out report.json
```

It rejects unexpected image dimensions and checks all33 probes at the fixed
one-channel tolerance. Capture metadata must independently establish actual DPR
and original screenshots. Do not resize images to manufacture a match.
Fresh Linux and compiled-Lean-Wasm web builds passed these33 samples on
2026-11-17, including real browser theme clicks and native hover/media actions.
This is sampled paint evidence; the broader gradient/shadow/border matrices
retain failures, and glyph/full-image/platform parity remains unpassed.
