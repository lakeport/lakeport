# Lakeport CSS Conformance Oracle Report

- **Overall verdict**: `pass`
- **Mode**: 4-engine (chromium, android, apple, windows; 6 pairs)
- **Engines present**: `chromium`, `android`, `apple`, `windows`
- **Engines absent / unusable**: none
- **Suite**: `examples/css-conformance-gallery/oracle/cases.json` — 1040 cases, 3931 measured boxes, 40 internal reference-equality pairs, 16 categories
- **Suite sha256**: `b125dfdfa991cc286ec3d319af6fc0101108aba51dd5c19c842f94c2f5791a50`
- **Cross-engine tolerance**: `|Δx|, |Δy|, |Δw|, |Δh| ≤ 1.000px` (exact integer millipixels)
- **Reftest tolerance**: exact (`0.000px`, 0 millipixels)

### Cases covered per engine

| Engine | Required | Input | Cases covered | Cases missing | Boxes present / expected | Extra (stale) cases | Suite binding | Synthetic |
| :--- | :---: | :--- | ---: | ---: | ---: | ---: | :--- | :---: |
| `chromium` | yes | `loaded` | 1040 / 1040 | 0 | 3931 / 3931 | 0 | match | no |
| `android` | yes | `loaded` | 1040 / 1040 | 0 | 3931 / 3931 | 0 | match | no |
| `apple` | yes | `loaded` | 1040 / 1040 | 0 | 3931 / 3931 | 0 | match | no |
| `windows` | optional | `loaded` | 1040 / 1040 | 0 | 3931 / 3931 | 0 | match | no |

### Why this verdict

- All required engines cover every case and box, all pairs match within 1.000px, and all reftests match exactly.

## Internal reference-equality pairs per engine

| Engine | Status | Pairs | Match | Mismatch | Missing | Max Δ (px) |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| `chromium` | `pass` | 40 | 40 | 0 | 0 | `0.000` |
| `android` | `pass` | 40 | 40 | 0 | 0 | `0.000` |
| `apple` | `pass` | 40 | 40 | 0 | 0 | `0.000` |
| `windows` | `pass` | 40 | 40 | 0 | 0 | `0.000` |

| # | Case | Subject == Reference | `chromium` | `android` | `apple` | `windows` |
| ---: | :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | `12-controls-reftests-001` | `subject` == `reference` | match | match | match | match |
| 2 | `12-controls-reftests-002` | `subject` == `reference` | match | match | match | match |
| 3 | `12-controls-reftests-003` | `subject` == `reference` | match | match | match | match |
| 4 | `12-controls-reftests-004` | `subject` == `reference` | match | match | match | match |
| 5 | `12-controls-reftests-005` | `subject` == `reference` | match | match | match | match |
| 6 | `12-controls-reftests-006` | `subject` == `reference` | match | match | match | match |
| 7 | `12-controls-reftests-007` | `subject` == `reference` | match | match | match | match |
| 8 | `12-controls-reftests-008` | `subject` == `reference` | match | match | match | match |
| 9 | `12-controls-reftests-009` | `subject` == `reference` | match | match | match | match |
| 10 | `12-controls-reftests-010` | `subject` == `reference` | match | match | match | match |
| 11 | `12-controls-reftests-011` | `subject` == `reference` | match | match | match | match |
| 12 | `12-controls-reftests-012` | `subject` == `reference` | match | match | match | match |
| 13 | `12-controls-reftests-013` | `subject` == `reference` | match | match | match | match |
| 14 | `12-controls-reftests-014` | `subject` == `reference` | match | match | match | match |
| 15 | `12-controls-reftests-015` | `subject` == `reference` | match | match | match | match |
| 16 | `12-controls-reftests-016` | `subject` == `reference` | match | match | match | match |
| 17 | `12-controls-reftests-017` | `subject` == `reference` | match | match | match | match |
| 18 | `12-controls-reftests-018` | `subject` == `reference` | match | match | match | match |
| 19 | `12-controls-reftests-019` | `subject` == `reference` | match | match | match | match |
| 20 | `12-controls-reftests-020` | `subject` == `reference` | match | match | match | match |
| 21 | `12-controls-reftests-021` | `subject` == `reference` | match | match | match | match |
| 22 | `12-controls-reftests-022` | `subject` == `reference` | match | match | match | match |
| 23 | `12-controls-reftests-023` | `subject` == `reference` | match | match | match | match |
| 24 | `12-controls-reftests-024` | `subject` == `reference` | match | match | match | match |
| 25 | `12-controls-reftests-025` | `subject` == `reference` | match | match | match | match |
| 26 | `12-controls-reftests-026` | `subject` == `reference` | match | match | match | match |
| 27 | `12-controls-reftests-027` | `subject` == `reference` | match | match | match | match |
| 28 | `12-controls-reftests-028` | `subject` == `reference` | match | match | match | match |
| 29 | `12-controls-reftests-045` | `subject` == `reference` | match | match | match | match |
| 30 | `12-controls-reftests-046` | `subject` == `reference` | match | match | match | match |
| 31 | `12-controls-reftests-047` | `subject` == `reference` | match | match | match | match |
| 32 | `12-controls-reftests-048` | `subject` == `reference` | match | match | match | match |
| 33 | `12-controls-reftests-049` | `subject` == `reference` | match | match | match | match |
| 34 | `12-controls-reftests-050` | `subject` == `reference` | match | match | match | match |
| 35 | `12-controls-reftests-051` | `subject` == `reference` | match | match | match | match |
| 36 | `12-controls-reftests-052` | `subject` == `reference` | match | match | match | match |
| 37 | `12-controls-reftests-053` | `subject` == `reference` | match | match | match | match |
| 38 | `12-controls-reftests-054` | `subject` == `reference` | match | match | match | match |
| 39 | `12-controls-reftests-055` | `subject` == `reference` | match | match | match | match |
| 40 | `12-controls-reftests-056` | `subject` == `reference` | match | match | match | match |

## Pairwise comparisons

| Pair | Status | Match | Mismatch | Missing in A | Missing in B | Missing in both | Incomplete nodes | Boxes compared | Max Δ (px) |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `chromium_vs_android` | `pass` | 1040 | 0 | 0 | 0 | 0 | 0 | 3931 | `0.266` |
| `chromium_vs_apple` | `pass` | 1040 | 0 | 0 | 0 | 0 | 0 | 3931 | `0.266` |
| `chromium_vs_windows` | `pass` | 1040 | 0 | 0 | 0 | 0 | 0 | 3931 | `0.266` |
| `android_vs_apple` | `pass` | 1040 | 0 | 0 | 0 | 0 | 0 | 3931 | `0.000` |
| `android_vs_windows` | `pass` | 1040 | 0 | 0 | 0 | 0 | 0 | 3931 | `0.000` |
| `apple_vs_windows` | `pass` | 1040 | 0 | 0 | 0 | 0 | 0 | 3931 | `0.000` |

## Per-category status (matched / mismatched / missing)

| Category | Cases | `chromium_vs_android` | `chromium_vs_apple` | `chromium_vs_windows` | `android_vs_apple` | `android_vs_windows` | `apple_vs_windows` |
| :--- | ---: | :--- | :--- | :--- | :--- | :--- | :--- |
| `01-cascade-layers` | 72 | 72 / 0 / 0 | 72 / 0 / 0 | 72 / 0 / 0 | 72 / 0 / 0 | 72 / 0 / 0 | 72 / 0 / 0 |
| `02-custom-vars` | 66 | 66 / 0 / 0 | 66 / 0 / 0 | 66 / 0 / 0 | 66 / 0 / 0 | 66 / 0 / 0 | 66 / 0 / 0 |
| `03-specificity-selectors` | 64 | 64 / 0 / 0 | 64 / 0 / 0 | 64 / 0 / 0 | 64 / 0 / 0 | 64 / 0 / 0 | 64 / 0 / 0 |
| `04-css-math-units` | 84 | 84 / 0 / 0 | 84 / 0 / 0 | 84 / 0 / 0 | 84 / 0 / 0 | 84 / 0 / 0 | 84 / 0 / 0 |
| `05-flexbox` | 108 | 108 / 0 / 0 | 108 / 0 / 0 | 108 / 0 / 0 | 108 / 0 / 0 | 108 / 0 / 0 | 108 / 0 / 0 |
| `06-grid` | 108 | 108 / 0 / 0 | 108 / 0 / 0 | 108 / 0 / 0 | 108 / 0 / 0 | 108 / 0 / 0 | 108 / 0 / 0 |
| `07-box-aspect` | 72 | 72 / 0 / 0 | 72 / 0 / 0 | 72 / 0 / 0 | 72 / 0 / 0 | 72 / 0 / 0 | 72 / 0 / 0 |
| `08-position-zindex` | 72 | 72 / 0 / 0 | 72 / 0 / 0 | 72 / 0 / 0 | 72 / 0 / 0 | 72 / 0 / 0 | 72 / 0 / 0 |
| `09-typography-ahem` | 66 | 66 / 0 / 0 | 66 / 0 / 0 | 66 / 0 / 0 | 66 / 0 / 0 | 66 / 0 / 0 | 66 / 0 / 0 |
| `10-pseudo-visuals` | 72 | 72 / 0 / 0 | 72 / 0 / 0 | 72 / 0 / 0 | 72 / 0 / 0 | 72 / 0 / 0 | 72 / 0 / 0 |
| `11-media-responsive` | 40 | 40 / 0 / 0 | 40 / 0 / 0 | 40 / 0 / 0 | 40 / 0 / 0 | 40 / 0 / 0 | 40 / 0 / 0 |
| `12-controls-reftests` | 56 | 56 / 0 / 0 | 56 / 0 / 0 | 56 / 0 / 0 | 56 / 0 / 0 | 56 / 0 / 0 | 56 / 0 / 0 |
| `13-visibility-display` | 40 | 40 / 0 / 0 | 40 / 0 / 0 | 40 / 0 / 0 | 40 / 0 / 0 | 40 / 0 / 0 | 40 / 0 / 0 |
| `14-keyframes-fill` | 40 | 40 / 0 / 0 | 40 / 0 / 0 | 40 / 0 / 0 | 40 / 0 / 0 | 40 / 0 / 0 | 40 / 0 / 0 |
| `15-svg-viewbox` | 40 | 40 / 0 / 0 | 40 / 0 / 0 | 40 / 0 / 0 | 40 / 0 / 0 | 40 / 0 / 0 | 40 / 0 / 0 |
| `16-nested-scroll` | 40 | 40 / 0 / 0 | 40 / 0 / 0 | 40 / 0 / 0 | 40 / 0 / 0 | 40 / 0 / 0 | 40 / 0 / 0 |

## Missing coverage by engine

- `chromium`: complete coverage (1040 cases, 3931 boxes).
- `android`: complete coverage (1040 cases, 3931 boxes).
- `apple`: complete coverage (1040 cases, 3931 boxes).
- `windows`: complete coverage (1040 cases, 3931 boxes).

---

This report compares measured result files only. A model proof or generator expectation is not a runtime
conformance measurement; engines or cases without measurements are reported as missing, never as passing.
