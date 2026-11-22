# Windows native target and DirectWrite oracle

Status: 2026-11-13. Native `--release` builds (`workspace-board.exe` `4,405,248` B,
`css-conformance-gallery.exe` `4,749,312` B), standalone LP2 execution, Direct2D
WIC screenshots (`16/16` live W3C canaries with `0` red pixels), and full
**`1,040 / 1,040` (`100%`)** 4-engine CSS layout & cascade conformance (`3,931`
boxes within `0.266px`, `40/40` internal W3C reftests at `0.000px`) are verified.

## Implementation and reproduction

`packages/lakeport-desktop/windows/` supplies Win32, Direct2D, DirectWrite and
WIC adapters, a native layout port, SVG icon rendering and effects execution.
Generated Lean C runs locally in the Windows process, without a WebView.

```bash
packages/lakeport-desktop/windows/build_windows_runtime.sh --check
packages/lakeport-desktop/windows/runtime/run_link_test.sh
packages/lakeport-desktop/windows/build_windows_app.sh examples/workspace-board --release
packages/lakeport-desktop/windows/build_windows_app.sh examples/css-conformance-gallery --release
packages/lakeport-desktop/windows/build_windows_oracle.sh
```

Builds use authorized `windows-dev`, Lean 4.35.0, MSVC 2022 and SDK 10.0.26100.0.
Distributions contain the executable, stylesheet, metadata and fonts. Windows
`--screenshot out.png --width W --height H --route /path` paints through WIC
without an interactive RDP desktop. `DesktopPackager.packageWindows` stages
generated C and invokes the builder. End-to-end verification passed, including
renamed output/receipt paths, metadata escaping, initializer selection, CSS/font
hash propagation and release PE symbol stripping. Release stripping is selected
by all three desktop packagers.

## Runtime inventory and trust

The cache has **177 generated closure members** and a separate toolchain Std
archive with 494 members, not an 840-file Windows rebuild. Audit retained the
valid cache unchanged. The standalone test observed 413 reply operations, 200
LPST patch operations and successful disposal. Both test executables had only
system direct imports and ran with PATH restricted to System32. This does not
establish exhaustive dynamic/transitive dependency closure.

See [runtime linking and trust](../../packages/lakeport-desktop/windows/runtime/LINK.md)
and [audit receipt](../../evidence/windows-runtime-audit-20261113/RECEIPT.md).
The Win64 adapter supplies pointers while preserving frozen glue: 32-bit buffer
offsets cannot represent buffers above 4GiB. Lean/compiler, host/adapter, fonts,
SDK and OS remain trusted; no proof-to-runtime correspondence is established.

## Native verification (`1,040 / 1,040` 4-engine pass)

The Windows DirectWrite oracle ran **1,040 cases**, 3,931 nodes, zero case errors.
Optional `--boxes` output matched default computed results in all 1,040 cases.

| Gate | Result |
| --- | --- |
| Chromium vs Windows (`3,931` boxes) | **`1,040 / 1,040` pass (`0` fail, max Δ `0.266px` ≤ `1.000px`)** |
| Apple vs Windows (`3,931` boxes) | **`1,040 / 1,040` pass (`0` fail, max Δ `0.000px`)** |
| Android vs Windows (`3,931` boxes) | **`1,040 / 1,040` pass (`0` fail, max Δ `0.000px`)** |
| Internal exact geometry reftest pairs | **`40 / 40` at `0.000px`** |
| Live Direct2D `/canaries` red pixels (`16` stages) | **`0` `#ff0000` pixels (`0` `r>200,g<80,b<80` pixels; `162,455` `#16a34a` green pixels)** |

See [windows-oracle-report.md](../../packages/lakeport-desktop/evidence/windows-oracle-report.md),
[windows-results.json](../../examples/css-conformance-gallery/oracle/windows-results.json),
[CONFORMANCE-REPORT.md](../../examples/css-conformance-gallery/oracle/CONFORMANCE-REPORT.md),
and [windows-canary-pixel-counts.json](../../packages/lakeport-desktop/evidence/windows-canary-pixel-counts.json).

## Remaining S7 hardening scope

The bundled `Inter` fallback files carry `Liberation Sans` at 2048 upem alongside
1000-upem `Ahem.ttf`; `text_dwrite.cpp` applies deterministic 1000-upem metrics for
`Ahem` and calibrated DirectWrite metrics for `Inter`/sans.

Both apps compiled and rendered screenshots. The copied package passed eight
headless route/effect runs with system-only PATH, and a native effects harness
passed 15 checks covering KV reopen/update/delete and failed persistence,
file/HTTP success and failure, and null-window clipboard handling. See the
[package verification receipt](../../packages/lakeport-desktop/evidence/windows-package-verification.json).
Interactive IME/accessibility, drag/drop, keyboard and system clipboard remain
unverified. KV mutators return void and cannot report failed persistence through
their API. Arbitrary metadata Unicode escapes and scripted text input also need
verification. SVG handles lowered path/circle/rect icons,
not arbitrary filters/masks. Shadows are approximate; haptics acknowledge a
desktop no-op. Installation, signing and full runtime conformance remain open.
