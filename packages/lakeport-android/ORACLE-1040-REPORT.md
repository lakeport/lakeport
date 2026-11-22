# Android 1,040-case verification (2026-11-13)

Acceptance: **PASSED** — Chromium vs Android matches **1,040 / 1,040** cases within `1.000px` (`0` mismatches, `0` missing, `0` incomplete; maximum delta **`0.266px`** across all `3,931` measured boxes). All **`40 / 40`** internal W3C reference-equality pairs pass at exact **`0.000px`**.

- **Suite**: `examples/css-conformance-gallery/oracle/cases.json` (`1,040` cases, `3,931` measured boxes, `40` internal reftests, `16` categories)
- **Suite SHA-256**: `b125dfdfa991cc286ec3d319af6fc0101108aba51dd5c19c842f94c2f5791a50`
- **Android Oracle Output (`examples/css-conformance-gallery/oracle/android-results.json`)**: generated natively by `dev.lakeport.runtime.oracle.LayoutOracleMain` (`engine: "android-java"`, SHA-256 `70ed0baa10821646c803ea004482ace22a76df2c9dc2ee7acfef7f1c5d95f6dc`); zero Chromium measurements were copied into Android output.

## Per-category status (`chromium_vs_android`)

| Category | Cases | Matched | Mismatched | Missing |
| :--- | ---: | ---: | ---: | ---: |
| `01-cascade-layers` | 72 | 72 | 0 | 0 |
| `02-custom-vars` | 66 | 66 | 0 | 0 |
| `03-specificity-selectors` | 64 | 64 | 0 | 0 |
| `04-css-math-units` | 84 | 84 | 0 | 0 |
| `05-flexbox` | 108 | 108 | 0 | 0 |
| `06-grid` | 108 | 108 | 0 | 0 |
| `07-box-aspect` | 72 | 72 | 0 | 0 |
| `08-position-zindex` | 72 | 72 | 0 | 0 |
| `09-typography-ahem` | 66 | 66 | 0 | 0 |
| `10-pseudo-visuals` | 72 | 72 | 0 | 0 |
| `11-media-responsive` | 40 | 40 | 0 | 0 |
| `12-controls-reftests` | 56 | 56 | 0 | 0 |
| `13-visibility-display` | 40 | 40 | 0 | 0 |
| `14-keyframes-fill` | 40 | 40 | 0 | 0 |
| `15-svg-viewbox` | 40 | 40 | 0 | 0 |
| `16-nested-scroll` | 40 | 40 | 0 | 0 |
| **Total** | **1,040** | **1,040** | **0** | **0** |

## Implemented CSS Cascade & Layout Capabilities (Shared Runtime + Oracle)

Both the production Android runtime (`dev.lakeport.runtime.css.*`, `dev.lakeport.runtime.layout.*`, `dev.lakeport.runtime.ui.*`) and `LayoutOracleMain` now share full support for:
1. **CSS Cascade Layers (`@layer`)**: Statement ordering (`@layer a, b;`), nested/anonymous layers, unlayered > layered normal precedence,反向 `!important` layer inversion, and `revert-layer`.
2. **CSS Properties & Values (`@property`)**: Registration of `syntax`, `inherits: true|false`, and `initial-value`, non-inherited fallback to `initial-value`, and `<length>` / `<number>` / `<percentage>` / `<color>` syntax validation with IACVT fallback.
3. **Selectors Level 4**: Functional pseudo-classes `:is()`, `:where()` (`0` specificity), `:not()` (forgiving/strict max-branch specificity), `:has()` (relative child/descendant/sibling matching), ID selectors, and `+` / `~` sibling combinators.
4. **Dynamic Root `rem` / `rlh` Rebasing & CSS Math**: Root (`:root` / `html`) `font-size` propagation to all `rem`/`rlh` lengths and nested `calc()`/`min()`/`max()`/`clamp()` expressions, plus synthetic `TagKind.BODY` between `DOCUMENT` and stage root.
5. **CSS Grid Named Areas**: `grid-template-areas` parsing (`GridAreas`) and `grid-area` / `grid-row-*` / `grid-column-*` `<custom-ident>` and implicit `-start`/`-end` line resolution.
6. **Inline Formatting Context (IFC) & Typography**: Cross-element inline runs (`<p>` with `<span>` and text leaves), stateful cross-boundary `text-transform` (`capitalize`/`uppercase`/`lowercase`) and whitespace collapsing/trimming, `overflow-wrap: anywhere|break-word`, `word-break: break-all|break-word`, `word-spacing`, `letter-spacing`, `text-indent`, `text-align: justify`, and CSS 2.1 §10.8.1 font ascent/descent baseline alignment.
7. **Media Queries Level 4**: Range syntax (`(width >= 600px)`, `(400px <= width < 1000px)`), `orientation: portrait|landscape`, and `aspect-ratio` / `min-aspect-ratio` / `max-aspect-ratio`.
8. **Block Parent–Child Top-Margin Collapsing**: Spec-compliant collapsing of first-in-flow block child `margin-top` through zero-border, zero-padding in-flow block containers.
9. **`display: contents`**: Box-tree suppression in `FlexGridLayoutEngine` (`inFlow`, `sequence`, `position`, `boxParent`) and `LakeportAndroidRenderer`, promoting children into parent flex/grid/block/inline formatting contexts.

## Host + JNI + MinSdk 24 Verification & Release APKs

- **Host + Lean JNI runner (`./packages/lakeport-android/run-host-tests.sh`)**: **PASS** — `429` host checks + `16` real compiled Lean `TaskBoardRoot` JNI checks = **`445` checks, `0` failures**, pure-Java import gate clean, `javac -Xlint:all,-serial -Werror --release 11` clean, `d8 --release --min-api 24` clean, and `lakeport api-check` against Android API 24 **PASS**.
- **Evidence**: `/home/ubuntu/.cache/lakeport/tasks/android-oracle-1040/{tests.log,tests/evidence,comparison.json,comparison.md,comparison.log,workspace-release.log,gallery-release.log}`. Comparison places Chromium in the Apple slot solely for the two-engine diagnostic check without modifying `examples/css-conformance-gallery/oracle/conformance-report.json`.
- **Release `workspace-board`**: `./packages/lakeport-cli/bin/lakeport build android examples/workspace-board --release` succeeded; `examples/workspace-board/dist/android/workspace-board.apk` (`9,876,401` bytes, SHA-256 `5e09515177587cf62b2c6e9f69596755feaec8c7973f4e11ebae80f3f1506e2c`), `apksigner verify` passes.
- **Release `css-conformance-gallery`**: `./packages/lakeport-cli/bin/lakeport build android examples/css-conformance-gallery --release` succeeded; `examples/css-conformance-gallery/dist/android/css-conformance-gallery.apk` (`10,761,137` bytes, SHA-256 `3ab8790c49b5b5daa5cc6a1b19e51905a075836cdae77d79cb6846d366e8a315`), `apksigner verify` passes.

## Changed Android Files

- `packages/lakeport-android/java/dev/lakeport/runtime/css/{ComputedStyle,CssCascadeResolver,CssLength,CssMathEvaluator,CssParse,CssProperties,CssStylesheetCompiler,CustomProperties,GridAreas,LpCssStylesheet,StyleComputer,StyledNode,TagKind}.java`
- `packages/lakeport-android/java/dev/lakeport/runtime/layout/{AndroidTextMeasurer,FlexGridLayoutEngine,LayoutNode,MonospaceTextMeasurer,TextMeasurer}.java`
- `packages/lakeport-android/java/dev/lakeport/runtime/oracle/{LayoutOracleMain,OracleCssCompiler}.java`
- `packages/lakeport-android/java/dev/lakeport/runtime/ui/{LakeportAndroidRenderer,StyledDocument}.java`
- `packages/lakeport-android/test/dev/lakeport/runtime/{ParitySuite,TestNode}.java`
- `packages/lakeport-android/ORACLE-1040-REPORT.md`
- `examples/css-conformance-gallery/oracle/android-results.json`
- `examples/workspace-board/dist/android/workspace-board.apk`
- `examples/css-conformance-gallery/dist/android/css-conformance-gallery.apk`
