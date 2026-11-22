# Lakeport brand

Version 1 · 2026-11-15 · applies to lakeport.dev, the docs, and every Lakeport repo.

Open [`brand-book.html`](brand-book.html) for the visual standard. This file is the short form.

## The idea

The mark is **Lean's L standing on a waterline above its own reflection**. Lean's build tool
is Lake and its package index is Reservoir; Lakeport is where Lean apps leave for every
platform. The **logotype carries on from the mark**: the L begins *Lake* and the reflection
begins *Port*.

The same idea gives us one signature device, **the waterline**: what someone wrote
stands above the line, and what was checked about it lies below.

## Grid

Everything is drawn on one grid (`tools/lpmark.py`, exact Bézier booleans):

| | |
| --- | --- |
| Unit | 2.25 |
| Cell (every letter, the L and the P) | 12u × 12u (27 × 27) |
| Stroke | 3.5u |
| Counters | 5u × 5u squares |
| Corner radius | 4.5u outer, 1u inner (concentric) |
| Water between rows | 1u |
| Letter gap | 2u (the e/t column sits 1u tighter) |

Rules: each column meets the water with a square left edge; free ends are half-circles.
The tops of P, o, r, t share one band at the water and the bottoms of L, a, e another.
The fading dots under the P are the only thing off the grid.

## Logo

| Use | File |
| --- | --- |
| **Primary: Lake / Port logotype** | `logo/lakeport-logo.svg`, `-reverse`, `-mono`, `-adaptive` |
| Tight horizontal spaces (site nav, footers) | `logo/lakeport-logo-horizontal*.svg` (mark + Geist SemiBold) |
| Mark alone (avatars, icons, small spaces) | `logo/lakeport-mark*.svg` |
| Wordmark only | `logo/lakeport-wordmark*.svg` |
| App / web icons | `icon/` (mark at half the tile height; favicon is a separate pixel-snapped drawing) |

- Two tones in a fixed order: Deep/Foam above the water, Lake/Shallows below.
- Clear space: one stroke (3.5u) on every side. Nothing enters the water below the reflection.
- Minimum: logotype 56 px tall; below that use the horizontal lockup or the mark; below 24 px the favicon.
- Never retype the logotype or wordmark; both are outlines.

Repo README header:

```html
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="brand/logo/lakeport-logo-reverse.svg">
  <img src="brand/logo/lakeport-logo.svg" alt="Lakeport" height="72">
</picture>
```

GitHub: the org profile, per-repo README headers and social previews are in
[`github/`](github/README.md).

## Colour

| Name | Hex | Token | Role |
| --- | --- | --- | --- |
| Abyss | `#00181B` | `--lp-stone-950` | Dark ground, hero, code blocks |
| Deep | `#112424` | `--lp-stone-900` | Ink; the standing L on light |
| Lake | `#06736A` | `--lp-lake-600` | Brand on light (5.3:1 on Mist) |
| Shallows | `#54D5CA` | `--lp-lake-300` | Brand on dark (10.3:1 on Abyss) |
| Foam | `#E1F5F2` | `--lp-foam` | Text and the L on dark (16.2:1) |
| Mist | `#F8F6F3` | `--lp-stone-50` | Light ground |
| Beacon | `#F0B054` / ink `#8A5601` | `--lp-beacon-300/600` | The harbour light. At most once per view |

Full 50–950 ramps are generated in OKLCH. Stone runs from shore sand to deep teal.

**Evidence colours** belong to proof status only and never decorate anything else.
Each always comes with its glyph and its word:

| State | Glyph | Meaning |
| --- | --- | --- |
| Proved | ● | Kernel-checked against the named statement; show the statement and axioms |
| Trusted | ◐ | Assumed and inventoried (FFI, platform glue, compiler) |
| Unknown | ○ (dashed) | Not established; incomplete gates stay visible |
| Failed | ✕ | A gate ran and did not pass; report it with the output |

## Type

| Role | Face | Notes |
| --- | --- | --- |
| Display, horizontal wordmark | Geist 500–700 | −3% tracking at display sizes; emphasis by colour, not italics |
| Text, UI, docs | Schibsted Grotesk 400–700 | Deliberately not the wordmark face; 16 px body, 1.6 leading, ~65ch measure |
| Code | JetBrains Mono + "Lakeport Math" | JuliaMono subset fills `⦃ ⦄ ⟹` etc. via `unicode-range` |

All are SIL OFL (licences in `fonts/licenses/`). Self-host from `fonts/`; don't use the
Google Fonts CDN for code, because Google's JetBrains Mono subset drops `⊢ ℤ ∅ ∎`.

## Voice

Claim exactly what was checked. Second person, present tense, example first; the
documentation of the 2010s is the model. Name the model, the statement and the axioms
behind a proof claim. Never claim platform support or production readiness that the
evidence index does not record.

Taglines: **Apps your agents can prove.** (primary) · *Check it before it ships.* ·
*Write it in Lean. Run it everywhere.* (only once platform gates pass).

## Using the tokens

```html
<link rel="stylesheet" href="/brand/tokens/lakeport.css">
```

Semantic tokens (`--bg`, `--surface`, `--text`, `--text-muted`, `--brand`, `--accent`,
`--proved` …) switch with `prefers-color-scheme` and `[data-theme]`. Native apps read
`tokens/lakeport-tokens.json`, which also carries the mark geometry.

## Regenerating

Every asset comes from `tools/`. Edit there, rerun, commit the output.

```sh
python3 -m venv .venv && .venv/bin/pip install fonttools brotli uharfbuzz pillow skia-pathops
(cd tools && npm i @resvg/resvg-js)              # PNG export
cd tools && ../.venv/bin/python gen.py ..        # SVG logos, icons, social cards, tokens JSON
../.venv/bin/python tokens_css.py ../tokens/lakeport.css
../.venv/bin/python book.py ../brand-book.html
node render.js ../social/og-default.svg ../social/og-default.png 1200   # etc.
```

Source fonts for outlining live in `fonts/source/` (override with `LAKEPORT_FONT_SRC`).
