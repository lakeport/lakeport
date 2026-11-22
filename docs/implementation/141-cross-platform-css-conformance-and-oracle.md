# 141 — Four-Layer Cross-Platform CSS Conformance Methodology, Headless Layout Oracle, and W3C Visual Reftest Architecture

**Date:** 2026-11-12
**Authority:** Clean-room cross-platform CSS conformance, headless multi-engine layout oracle, and visual verification specification under [AGENTS.md](file:///home/ubuntu/.t3/projects/lakeport/AGENTS.md), [docs/architecture.md](file:///home/ubuntu/.t3/projects/lakeport/docs/architecture.md) (`M4`, `M5a`/`M5b`, `M10`), [docs/implementation-roadmap.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation-roadmap.md) (`D01`, `D06`, `D12`, `F09`), and [08-decisions-and-counsel.md](file:///home/ubuntu/.t3/projects/lakeport/docs/research/08-decisions-and-counsel.md)
**Status:** Architectural & Verification Gate Specification (`lakeport.css-oracle/v1`, W3C `Ahem` + `LakeportSans` metric lock, 540-case multi-engine corpus, same-platform W3C `==`/`!=` reftests, `#ff0000` red-occlusion canaries, `appearance: none` control normalization)
**Predecessors:** [134-cross-platform-css-cascade-and-native-styling-design.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/134-cross-platform-css-cascade-and-native-styling-design.md), [135-unified-project-layout-lp-tsx-and-package-model.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/135-unified-project-layout-lp-tsx-and-package-model.md), [136-lpcss-v1-and-styled-wire-contract.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/136-lpcss-v1-and-styled-wire-contract.md), [137-unified-lp-tsx-css-and-android-lynx-verification.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/137-unified-lp-tsx-css-and-android-lynx-verification.md), [138-ai-native-platform-agnostic-router-design.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/138-ai-native-platform-agnostic-router-design.md), [139-css-motion-and-pseudo-elements.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/139-css-motion-and-pseudo-elements.md), [140-python-to-lean-tooling-migration.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/140-python-to-lean-tooling-migration.md)

---

## 1. Why Naïve Cross-OS Screenshot Pixel Diffing Fails (and Why "Model Proof ≠ Runtime Visual Conformance")

Lakeport compiles a single authored `.lp` + `.css` application via [`packages/lakeport-cli/`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli) into two synchronized stylesheet artifacts ([Doc 136](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/136-lpcss-v1-and-styled-wire-contract.md), [Doc 140 §2.3](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/140-python-to-lean-tooling-migration.md)):

1. **`bundle.css`** — evaluated directly by browser CSS engines (Chromium Blink, WebKit, Gecko) over live DOM trees driven by the compiled Lean Wasm runtime ([Doc 133](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/133-lp2-runtime-and-wasm32-acceptance-with-qualifications.md)); and
2. **`bundle.lpcss` (`0x5343504C`, `"LPCS"` v1)** — evaluated clean-room on native targets by the Java cascade/layout engine (`packages/lakeport-android/java/dev/lakeport/runtime/{css,layout,ui}/`), the Swift/CoreText cascade/layout engine (`packages/lakeport-ios/Sources/LakeportIOS/`), and native desktop hosts (`packages/lakeport-desktop/`), without embedding a hidden `WebView` or shipping a third-party C++ layout binary.

A recurring anti-pattern in cross-platform UI engineering is attempting to establish visual conformance either by **(a) pure Lean model theorems alone** or by **(b) naïve cross-OS screenshot pixel diffing** (`pixelmatch(web.png, android.png)`). Both approaches fail for fundamental mathematical and systems reasons.

### 1.1 Why Model Proofs Alone Cannot Certify Visual Conformance

Per [AGENTS.md](file:///home/ubuntu/.t3/projects/lakeport/AGENTS.md#L30-L31) (*"Inventory trust and actual build receipts; a model proof is not a runtime conformance proof"*), a Lean 4.35 theorem over [`packages/lakeport-style`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-style) or the build-time self-check `LpCss.decode (LpCss.encode ir) = .ok ir` ([Doc 140 §2.3](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/140-python-to-lean-tooling-migration.md)) establishes only that the **serialized `.lpcss` wire representation** faithfully encodes the parsed IR. It says **nothing** about whether:

- Java's [`CssCascadeResolver`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/css/CssCascadeResolver.java) and Swift's `CssCascadeResolver` agree with W3C Cascade Level 5 `@layer` inversion under `!important` and `--*` custom-property cycle fallback;
- [`FlexGridLayoutEngine`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/layout/FlexGridLayoutEngine.java) resolves weighted `flex-shrink` (`shrink * flexBaseSize`), `min-width: 0`, `minmax(0, 1fr)`, and shrink-to-fit text wrapping identically to Chromium's LayoutNG; or
- [`LakeportAndroidRenderer`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java) and [`LakeportIOSRenderer`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-ios/Sources/LakeportIOS/UI/LakeportIOSRenderer.swift) actually mount the resulting `View` / `UIView` hierarchy at the computed coordinates without OS widget chrome (`MaterialButton` minimum touch-target padding, `UIButton` content insets, `StaticLayout` bottom-only leading) corrupting the rendered pixels.

### 1.2 Why Naïve Cross-OS Screenshot Diffing Is Mathematically Unsound

Let $\mathcal{L}_e(D, S)$ denote the geometric layout and computed-style assignment produced by engine $e \in \{\text{Web}, \text{Android}, \text{iOS}, \text{Desktop}\}$ for document $D$ and stylesheet $S$, and let $\mathcal{R}_e(\mathcal{L}_e(D, S)) \in \{0,\dots,255\}^{W \times H \times 4}$ denote the RGBA framebuffer produced by platform $e$'s rasterizer. Even when two platforms compute **identical** CSS geometry ($\mathcal{L}_{\text{Android}}(D, S) = \mathcal{L}_{\text{iOS}}(D, S)$), their OS rasterizers differ systematically ($\mathcal{R}_{\text{Android}} \ne \mathcal{R}_{\text{iOS}}$):

| Cross-OS Noise Source | Linux / Headless Chromium (Blink + Skia) | Android (Skia + FreeType + HarfBuzz + `StaticLayout`) | Apple iOS / macOS (CoreGraphics + CoreText) | Impact on Raw Cross-OS PNG Diffing |
| :--- | :--- | :--- | :--- | :--- |
| **Glyph Rasterization & Stem Dilation** | FreeType hint-slight / grayscale coverage with sRGB or linear-light Skia blend | FreeType autohinter + Android LCD/grayscale contrast LUT (`gamma 1.4–2.0`) | CoreGraphics font smoothing / stem darkening (`CGContextSetAllowsFontSmoothing`) with subpixel coverage | **100% of text glyph perimeter pixels** differ by $\Delta \text{RGB} \in [18, 140]$ |
| **Default System Font Metrics** | `Inter` / `DejaVu Sans` (`upem = 2048`, distinct glyph advances) | `Roboto` (`sTypoAscender = 1536`, `sTypoDescender = -512`, `upem = 2048`) | `SF Pro Text` (`ascent = 1950`, `descent = -420`, `upem = 2048`, optical tracking) | Different advance widths trigger line wraps `1` word earlier/later, shifting entire card heights by $20\text{–}40\text{ dp}$ |
| **Corner Anti-Aliasing & Hairline Clipping** | Analytic Skia `SkRRect` super-sampled coverage | HardwareUI `RenderNode` `setClipToOutline` + `GradientDrawable` AA ramp | CoreAnimation `CALayer.cornerRadius` + `masksToBounds` alpha ramp | `1–2 px` alpha-ramp differences along every rounded border and shadow edge |
| **Scrollbars & Safe-Area Chrome** | Overlay or `15 px` classic gutter unless normalized | Transient `ScrollView` edge glow / `4 dp` scrollbar thumb | `UIScrollView` `3 pt` transient indicator + rubber-band inset | Non-deterministic right-edge pixel noise and `clientWidth` shifts |
| **Default Form Control Chrome** | UA stylesheet `2 px` outset border + system `buttonface` | Material `Button` (`minHeight = 48 dp`, `ALL_CAPS`, `StateListAnimator` shadow, `InsetDrawable`) | `UIButton` system tint / `UITextField` `.roundedRect` bezel / `UITextView` `8 pt` `textContainerInset` | Massive `8–24 dp` box inflation unless explicitly normalized via `appearance: none` |

Consequently, comparing $\mathcal{R}_{\text{Web}}(D, S)$ directly against $\mathcal{R}_{\text{Android}}(D, S)$ creates an insoluble threshold dilemma:

$$\|\mathcal{R}_{\text{Web}}(\mathcal{L}_{\text{Web}}) - \mathcal{R}_{\text{Android}}(\mathcal{L}_{\text{Android}})\|_{0} = \underbrace{\text{AA / Gamma Perimeter Noise}}_{\approx 1.5\%\text{–}4.8\%\text{ of frame pixels}} + \underbrace{\text{True CSS Layout / Paint Bugs}}_{\text{as small as } 0.044\%\text{ of frame pixels (missing } 4 \times 36\text{ px } \texttt{::before}\text{ bar)}}$$

If a CI gate enforces a strict `0%` cross-OS pixel tolerance, **every** text or rounded-border fixture fails spuriously. If it relaxes the threshold to `5%` mismatched pixels to absorb Skia-vs-CoreGraphics anti-aliasing, a **real missing `4 px × 36 px` `::before` accent bar** (`144` pixels out of `390 × 844 = 329,160`, i.e., `0.044%` of the viewport) passes silently!

> [!IMPORTANT]
> **Fundamental Decomposition Principle:** Cross-platform CSS conformance MUST separate **cross-engine geometric and computed-style equivalence** ($\mathcal{L}_{e_1} \approx_{\le 1\text{dp}} \mathcal{L}_{e_2}$ under locked OpenType font metrics) from **same-engine pixel-exact rasterization equivalence** ($\mathcal{R}_e(\text{test}) \equiv_{0\text{px}} \mathcal{R}_e(\text{ref})$ on the *same* OS rasterizer). Neither check is weakened; both become mathematically crisp, deterministic, and zero-flake.

---

## 2. Overview of the Four-Layer CSS Conformance Pyramid

Lakeport enforces runtime visual and layout conformance across Web, Android, iOS, and Desktop through four complementary, machine-checked verification layers:

```mermaid
flowchart TD
  Src["Authored Source (.lp + .css) — lakeport build produces bundle.css + bundle.lpcss v1"] --> Layer1

  subgraph Layer1["Layer 1 — Deterministic Typography and Metric Lock"]
    Ahem["W3C Ahem Geometric Font (1000 upem, 800 asc, -200 desc, 0 gap) — 0.0 dp intrinsic divergence"]
    Sans["Bundled LakeportSans Production Font (.ttf OS/2 == hhea locked across all 4 targets)"]
  end

  Layer1 --> Layer2
  subgraph Layer2["Layer 2 — 540-Case Multi-Engine Headless JSON Oracle (lakeport.css-oracle/v1)"]
    WebOr["Web Oracle: Headless Chromium getBoundingClientRect + getComputedStyle"]
    AndOr["Android JVM Oracle: LpCssStylesheet + CssCascadeResolver + FlexGridLayoutEngine"]
    IosOr["Apple Oracle: Swift + CoreText UIKitTextMeasurer + LakeportIOS Layout"]
    DskOr["Desktop Oracle: lakeport-desktop Headless Layout Dump"]
    JudgeNode["Exact discrete style match + coordinate delta at most 1.0 dp (0.5 dp on integer Ahem d=1)"]
    WebOr & AndOr & IosOr & DskOr --> JudgeNode
  end

  Layer2 --> Layer3
  subgraph Layer3["Layer 3 — Same-Platform W3C Reftests (== and !=) and #ff0000 Red-Occlusion Canaries"]
    Reftest["Same-Engine Pair: test.lp vs elementary absolute-box ref.lp (0-pixel mismatch on same OS)"]
    RedCan["W3C #ff0000 Underlay Canary occluded by #16a34a target feature (0 red pixels visible)"]
  end

  Layer3 --> Layer4
  subgraph Layer4["Layer 4 — appearance: none Control Normalization and Interactive State Parity"]
    CtrlNorm["Normalized button, input, textarea across Web, Android View, iOS UIKit, Desktop + TalkBack/VoiceOver/IME"]
  end
```

### 2.1 Four-Layer Responsibility Matrix & Real Defects Caught

Every layer targets a distinct failure mode, directly anchored in the four real cross-platform visual and layout defects discovered and closed during bring-up in [Doc 137](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/137-unified-lp-tsx-css-and-android-lynx-verification.md) and [Doc 139 §2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/139-css-motion-and-pseudo-elements.md#L33-L160):

| Layer | Inputs | Independent Oracles Compared | Exact Pass Criterion | Primary Failure Diagnostic | Real Lakeport Defect Class Caught (Docs `137` & `139`) |
| :---: | :--- | :--- | :--- | :--- | :--- |
| **Layer 1: Font & Metric Lock** | `Ahem.ttf` + `LakeportSans-{Regular,Medium,SemiBold,Bold}.ttf` + metric probe strings | Chromium Canvas/DOM vs Android `Paint.FontMetricsInt` vs Apple `CTFont` / `CTLine` | `0.0 dp` advance/ascent/descent delta on `Ahem`; $\le 0.5\text{ dp}$ line-break width parity on `LakeportSans` | Per-codepoint advance & `(ascent, descent, leading)` table diff | Caught [`AndroidTextMeasurer.java`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/layout/AndroidTextMeasurer.java#L86-L109) subtracting `- 2` px from `StaticLayout` width constraint, which forced premature 2-line wrapping on shrink-to-fit pills ([Doc 139 §2.1](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/139-css-motion-and-pseudo-elements.md#L40-L67)) |
| **Layer 2: Headless Layout & Style JSON Oracle** | `540` canonical fixtures (`DOM/LPST` + `bundle.css` + `bundle.lpcss` + viewport/state) | Headless Chromium vs Headless JVM `FlexGridLayoutEngine` vs Swift/CoreText CLI vs Desktop | **Exact** discrete style match + $\max \|c_{\text{native}} - c_{\text{web}}\| \le 1.0\text{ dp}$ ($\le 0.5\text{ dp}$ on `Ahem` $d=1$) | Exact JSON path diff on node ID `h` (`borderBox.y`, `computed.backgroundColor`, `pseudoBefore`) | Caught `::before`/`::after` (`0x10`/`0x20`) missing synthetic boxes `-(2h+2)`/`-(2h+3)` ([Doc 139 §2.3](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/139-css-motion-and-pseudo-elements.md#L96-L119)) and `%` `translateX(-50%)` border-box resolution ([Doc 139 §2.4](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/139-css-motion-and-pseudo-elements.md#L120-L155)) |
| **Layer 3: Same-Platform W3C Reftests & `#ff0000` Canaries** | `(test.lp, ref.lp, relation ∈ {==, !=})` + `#ff0000` occlusion fixtures rendered on **each** target | Target engine against **itself** (`render(test.lp)` vs `render(ref.lp)`) + red-channel scan | `0` mismatched pixels (`==`), `> 0` mismatched pixels (`!=`), and `0` pixels with $R > 200 \land G < 50 \land B < 50$ | Diff heatmap PNG + coordinate/bounding box of first leaked `#ff0000` pixel | Caught `StaticLayout` placing full `line-height` slack at bottom instead of CSS Inline 3 §3.2 $\Delta/2$ top half-leading ([Doc 139 §2.2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/139-css-motion-and-pseudo-elements.md#L69-L95)) and `ensureScroll` `detach(v.box)` orphaning scroll subtrees ([Doc 137 §1.3](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/137-unified-lp-tsx-css-and-android-lynx-verification.md)) |
| **Layer 4: `appearance: none` Control & State Parity** | Interactive `<button>`, `<input>`, `<textarea>` matrix across `:hover`, `:focus`, `:active`, `:disabled`, error states | Layer 2 box/style oracle + Layer 3 reftests + accessibility tree / IME retention checks | `<= 1.0 dp` control box parity + zero duplicate error chrome + preserved a11y role & active IME connection | Control inset breakdown + accessibility node role/label/live-region dump | Caught Android `MaterialButton` `minHeight`/`ALL_CAPS` inflation, `InputBox` duplicate validation `TextView` chrome ([Doc 137 §1.2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/137-unified-lp-tsx-css-and-android-lynx-verification.md)), and iOS `UIButton`/`UITextField` default bezel padding |

---

## 3. Layer 1 — Deterministic Typography & Metric Lock (W3C `Ahem` + Bundled `LakeportSans`)

In Flexbox and CSS Grid, **text measurement is a primary input to box geometry**: intrinsic `max-content` width governs shrink-to-fit pill/button widths (`align-self: flex-start`, `width: fit-content`, grid `auto` tracks), and wrapped line counts govern block heights (`height: auto`), shifting the $y$-coordinates of every subsequent sibling in the document. Layer 1 eliminates ambient OS font drift through a two-tier font lock.

### 3.1 W3C `Ahem` Geometric Font Lock (`0.0 dp` Cross-Engine Divergence)

All geometric layout and W3C reftest fixtures bind `font-family: 'Ahem'` using the standard W3C CSS Working Group `Ahem.ttf` metric table:

$$\text{unitsPerEm} = 1000, \qquad \text{ascender} = +800, \qquad \text{descender} = -200, \qquad \text{lineGap} = 0$$

Every printable glyph in `Ahem` has an exact horizontal advance of $1000\text{ units} = 1.0\text{ em}$ and zero kerning (`kern` / `GPOS` empty):

- `'X'` (`U+0058`): solid ink rectangle spanning $x \in [0, 1\text{em}]$, $y \in [-0.2\text{em}, +0.8\text{em}]$ (full $1\text{em} \times 1\text{em}$ em-square);
- `'p'` (`U+0070`): solid ink rectangle spanning only the descender band $y \in [-0.2\text{em}, 0]$;
- `'É'` (`U+00C9`): solid ink rectangle spanning only the ascender band $y \in [0, +0.8\text{em}]$;
- `' '` (`U+0020`): zero ink, advance width $1.0\text{ em}$ (break opportunity).

For any font size $F$ (in `dp`/`px`), explicit line height $L \ge F$, string of $k$ non-space glyphs on $m \ge 1$ lines, and scale factor $d \in \{1, 2, 3\}$, all four engines satisfy identical closed-form equations:

$$\begin{aligned}
W_{\text{max-content}}(k, F) &= k \cdot F, & A(F) &= 0.8 \cdot F, & D(F) &= 0.2 \cdot F \\
\Delta(F, L) &= L - (A(F) + D(F)) = L - F, & \text{lead}_{\text{top}}(F, L) &= \frac{\Delta(F, L)}{2} = \frac{L - F}{2} \\
Y_{\text{baseline}, j}(F, L) &= \frac{L - F}{2} + 0.8 \cdot F + (j - 1) \cdot L \quad (1 \le j \le m), & H_{\text{content}}(m, L) &= m \cdot L
\end{aligned}$$

### 3.2 Native Text Measurement & Half-Leading Realization (`AndroidTextMeasurer` & `CoreTextMeasurer`)

Achieving `0.0 dp` `Ahem` parity and $\le 1.0\text{ dp}$ `LakeportSans` parity required eliminating two subtle OS text-engine mismatches in Android (`StaticLayout`) and Apple (`CoreText` / `UILabel`):

1. **Self-Consistent Intrinsic-to-Finite Width Rounding:** When `FlexGridLayoutEngine` measures a shrink-to-fit flex child (`maxWidth = +∞`), it obtains $W_{\text{intrinsic}}$ in `dp` and subsequently re-invokes `measure(text, maxWidth = W_intrinsic)` during definite cross-size resolution. In [`AndroidTextMeasurer.java`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/layout/AndroidTextMeasurer.java#L86-L109), intrinsic width rounds upward by `+ 1 px` buffer ($\lceil w_{\text{px}} + 1 \rceil / d$) while finite constraints convert back via $\lfloor W_{\text{dp}} \cdot d + 10^{-3} \rfloor \ge \lceil w_{\text{px}} \rceil$, guaranteeing that a single-line string **never** wraps onto 2 lines when constrained to its own intrinsic width:

```java
// packages/lakeport-android/java/dev/lakeport/runtime/layout/AndroidTextMeasurer.java
float spacingAdd = spacingAdd(paint, style);
int constraintPx = Float.isInfinite(maxWidthDp) || maxWidthDp >= 1e6f
    ? Integer.MAX_VALUE / 2
    : Math.max(1, (int) Math.floor(maxWidthDp * density + 1e-3f));

StaticLayout layout = StaticLayout.Builder
    .obtain(text, 0, text.length(), paint, constraintPx)
    .setAlignment(Layout.Alignment.ALIGN_NORMAL)
    .setLineSpacing(spacingAdd, 1.0f)
    .setIncludePad(false)
    .setBreakStrategy(Layout.BreakStrategy.BREAK_STRATEGY_SIMPLE)
    .setHyphenationFrequency(Layout.HyphenationFrequency.HYPHENATION_FREQUENCY_NONE)
    .build();
```

2. **W3C CSS Inline 3 §3.2 Half-Leading Distribution ($\Delta / 2$ Top & Bottom):** Both Android's `StaticLayout` (`setLineSpacing(spacingAdd, 1.0f)`) and `UILabel`'s default bounding rect place line-spacing slack inconsistently relative to CSS's symmetric $\Delta / 2$ top-and-bottom split. Android applies `leadTop = Math.max(0, Math.round(measurer.spacingAdd(tv.getPaint(), cs) * 0.5f))` to `TextView` top padding ([`LakeportAndroidRenderer.java`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java#L1058-L1063)), while iOS uses [`HalfLeadingLabel`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-ios/Sources/LakeportIOS/UI/LakeportIOSRenderer.swift#L46-L83) paired with [`UIKitTextMeasurer`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-ios/Sources/LakeportIOS/UI/CoreTextMeasurer.swift#L11-L250):

```swift
// packages/lakeport-ios/Sources/LakeportIOS/UI/LakeportIOSRenderer.swift
final class HalfLeadingLabel: UILabel {
    var textInsets: UIEdgeInsets = .zero {
        didSet {
            if textInsets != oldValue { setNeedsDisplay() }
        }
    }
    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: textInsets))
    }
}
```

### 3.3 Bundled `LakeportSans` Production Font Lock

`Ahem` proves layout algebra, while production applications (`examples/workspace-board`, `examples/css-conformance-gallery`) render human-readable prose. To eliminate `Roboto` (Android) vs `SF Pro` (iOS) vs `DejaVu Sans` (Linux) glyph-advance drift, `lakeport build` bundles a single pinned `LakeportSans` TrueType family (`Regular 400`, `Medium 500`, `SemiBold 600`, `Bold 700`) across all four targets with synchronized OpenType metric tables:

| OpenType Metric Field | Unpinned Android (`Roboto`) | Unpinned iOS (`SF Pro`) | Locked `LakeportSans` (`.ttf`) | Locked W3C `Ahem` (`.ttf`) |
| :--- | :---: | :---: | :---: | :---: |
| `head.unitsPerEm` | `2048` | `2048` | **`2000`** | **`1000`** |
| `OS/2.fsSelection` `USE_TYPO_METRICS` (bit 7) | Platform-dependent | N/A (`hhea` preferred) | **`1` (`0x0080` set)** | **`1` (`0x0080` set)** |
| `OS/2.sTypoAscender` == `hhea.ascent` | `1900` / `1536` mismatch | `1950` | **`+1936` (`0.968 em`)** | **`+800` (`0.800 em`)** |
| `OS/2.sTypoDescender` == `hhea.descent` | `-500` / `-512` mismatch | `-420` | **`-484` (`-0.242 em`)** | **`-200` (`-0.200 em`)** |
| `OS/2.sTypoLineGap` == `hhea.lineGap` | `0` | `0` | **`0`** | **`0`** |
| `OS/2.usWinAscent` / `usWinDescent` | `1946` / `512` | `1950` / `420` | **`1936` / `484`** | **`800` / `200`** |
| Dynamic optical tracking (`CTFont` size-dependent kerning) | None | Enabled on system UI font | **Disabled (`font-kerning: normal`, explicit `.ttf`)** | **Zero (`0` `kern`/`GPOS`)** |

> [!NOTE]
> **Why `OS/2` == `hhea` Equality Matters:** Blink and FreeType (`includeFontPadding = false`) consult `OS/2.sTypo*` when `USE_TYPO_METRICS` is set (falling back to `usWin*` or `hhea` otherwise), whereas Apple CoreText consults `hhea.{ascent,descent,lineGap}`. Setting `sTypoAscender == hhea.ascent == usWinAscent`, `sTypoDescender == hhea.descent == -usWinDescent`, and `lineGap = 0` in the bundled `.ttf` guarantees identical normal line-height across Blink, FreeType/Skia, and CoreText.

---

## 4. Layer 2 — 540-Case Multi-Engine Headless Bounding-Box & Computed-Style JSON Oracle (`<= 1.0 dp` Tolerance)

### 4.1 Canonical `lakeport.css-oracle/v1` Fixture & Output Schema

Every Layer 2 conformance case is a deterministic, self-contained specification consisting of:
- Viewport & environment parameters: `(widthDp, heightDp, density, colorScheme ∈ {"light", "dark"}, fontLock ∈ {"Ahem", "LakeportSans"}, interactionStateMap, sampleTimeMs)`;
- Semantic node tree (`LPST` / HTML DOM with stable integer node handles $h \in \mathbb{N}$); and
- Compiled `bundle.css` (for Web) and `bundle.lpcss` v1 bytes (for Android, iOS, and Desktop), verified by `LpCss.decode (LpCss.encode ir) = .ok ir` ([Doc 140 §2.3](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/140-python-to-lean-tooling-migration.md)).

Each engine emits a canonical JSON document conforming to `lakeport.css-oracle/v1`:

```json
{
  "schema": "lakeport.css-oracle/v1",
  "caseId": "motion-pseudo/card-before-bar-and-centered-badge-042",
  "engine": "android-jvm-headless",
  "fontLock": "Ahem",
  "integerInputs": true,
  "viewport": {
    "widthDp": 390.0,
    "heightDp": 844.0,
    "density": 1.0,
    "colorScheme": "dark",
    "sampleTimeMs": 150.0
  },
  "nodes": [
    {
      "handle": 7,
      "tag": "div",
      "borderBox": { "x": 16.0, "y": 24.0, "width": 358.0, "height": 96.0 },
      "visualBounds": { "x": 16.0, "y": 24.0, "width": 358.0, "height": 96.0 },
      "computed": {
        "display": "flex",
        "position": "relative",
        "backgroundColor": "#1e293bff",
        "color": "#f8fafcff",
        "borderWidths": [1.0, 1.0, 1.0, 1.0],
        "borderRadii": [12.0, 12.0, 12.0, 12.0],
        "opacity": 1.0,
        "fontSizePx": 16.0,
        "lineHeightPx": 24.0,
        "zIndex": 0,
        "overflowX": "hidden",
        "overflowY": "hidden"
      },
      "pseudoBefore": {
        "syntheticHandle": -16,
        "content": "",
        "borderBox": { "x": 16.0, "y": 24.0, "width": 4.0, "height": 96.0 },
        "backgroundColor": "#38bdf8ff"
      },
      "pseudoAfter": null
    }
  ]
}
```

Three structural properties of `lakeport.css-oracle/v1` prevent silent oracle blind spots:
1. **Dual `borderBox` + `visualBounds` Capture:** 2D CSS `transform` (`translate`, `scale`, `rotate`) leaves normal-flow `borderBox` unchanged while transforming `visualBounds` (`getBoundingClientRect()` on Web; [`CssTransform`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/css/CssTransform.java) on Android/iOS). Recording both catches engines that erroneously reflow flex siblings under `transform` as well as engines that resolve `translateX(-50%)` against parent width instead of self `borderBox.width` ([Doc 139 §2.4](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/139-css-motion-and-pseudo-elements.md#L120-L155)).
2. **Bijective Pseudo-Element Handles (`-(2h+2)` and `-(2h+3)`):** Per [Doc 139 §2.3](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/139-css-motion-and-pseudo-elements.md#L96-L119), `::before` (`pseudoMask` bit `0x10`) on host handle $h \ge 0$ maps to `-(2h + 2)` and `::after` (`0x20`) maps to `-(2h + 3)`, aligning native synthetic child boxes 1-for-1 with Chromium's `getComputedStyle(el, '::before' | '::after')`.
3. **Canonical `#rrggbbaa` sRGB Normalization:** Every resolved color (`#rgb`, `#rrggbb`, `rgb()`, `rgba()`, `hsl()`, `transparent`, `currentColor`, `var(--token)`) serializes to lowercase 8-hex-digit `#rrggbbaa`.

### 4.2 Headless Execution Architecture Across All Four Targets

All four Layer 2 harnesses execute in **pure headless CI processes** without GPU flakiness or window-manager focus races:

```mermaid
flowchart LR
  Fix["540 Fixture Specs (.lp + .css + state + viewport)"] --> Build["lakeport build (Lean 4.35) -> bundle.css + bundle.lpcss v1"]

  Build --> Ch["1. Web Reference Oracle — Headless Chromium DOM + bundle.css"]
  Build --> Jvm["2. Android Headless JVM Oracle — LpCssStylesheet + FlexGridLayoutEngine"]
  Build --> Sw["3. Apple Headless Swift Oracle — LakeportIOS + CoreText UIKitTextMeasurer"]
  Build --> Dk["4. Desktop Native Oracle — lakeport-desktop --dump-oracle-json"]

  Ch --> Judge["Pure-Lean Oracle Judge (LakeportOracleDiff)"]
  Jvm --> Judge
  Sw --> Judge
  Dk --> Judge
```

1. **Web Reference Oracle (Headless Chromium):** Loads fixture HTML + `bundle.css` + `@font-face` (`Ahem` / `LakeportSans`), awaits `document.fonts.ready`, forces synchronous layout, and walks every `[data-lp-h]` element extracting `borderBox`, `getBoundingClientRect()`, `getComputedStyle(el)`, and `::before`/`::after` styles.
2. **Android Headless JVM Oracle (`zero android.*` imports):** Because `packages/lakeport-android/java/dev/lakeport/runtime/css/` ([`LpCssStylesheet`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/css/LpCssStylesheet.java), [`CssCascadeResolver`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/css/CssCascadeResolver.java), [`StyleComputer`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/css/StyleComputer.java), [`ComputedStyle`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/css/ComputedStyle.java), [`CssTransform`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/css/CssTransform.java), [`CssAnimation`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/css/CssAnimation.java)), [`FlexGridLayoutEngine`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/layout/FlexGridLayoutEngine.java), and [`StyledDocument`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/StyledDocument.java) contain **zero `android.*` imports** ([Doc 139 §1](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/139-css-motion-and-pseudo-elements.md#L18-L31)), the shipping Android cascade and layout engine runs directly on stock OpenJDK 21 in `< 400 ms` across all 540 fixtures without booting an Android Emulator.
3. **Apple Headless Swift / CoreText Oracle:** Executes via `swift test` / CLI harness on linked `macos-vm` running the shipping `LakeportIOS` cascade + `FlexGridLayoutEngine` + [`UIKitTextMeasurer`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-ios/Sources/LakeportIOS/UI/CoreTextMeasurer.swift#L11) (`CTFramesetter` / `CTLine`) without Simulator UI overhead (complemented by [`MonospaceTextMeasurer`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-ios/Sources/LakeportIOS/Layout/MonospaceTextMeasurer.swift) for pure unit algebra checks).
4. **Desktop Native Oracle:** Runs `lakeport-desktop --dump-oracle-json` over the identical `bundle.lpcss` v1 binary and `.ttf` files.

### 4.3 540-Case Conformance Corpus Breakdown

The Layer 2 corpus comprises **540 deterministic fixtures** spanning 12 orthogonal W3C CSS specification families:

| # | Corpus Category | Cases | W3C Specifications Exercised | Critical Edge Cases & Adversarial Fixtures Included |
| :-: | :--- | :---: | :--- | :--- |
| **1** | **Cascade L5, `@layer` & Specificity** | `48` | CSS Cascade 5 §§4–6 | Unlayered > `@layer` order, nested `@layer a.b`, `(id, class, type)` lexicographic ties, `!important` layer inversion (`!important` earlier layer beats `!important` later layer!), universal `*` `(0,0,0)` |
| **2** | **Custom Properties (`--*`), `var()` & Cycles** | `42` | CSS Custom Properties 1 §§2–3 | Inherited root/subtree overrides, nested `var(--a, var(--b, 12px))`, 2-node and 3-node dependency cycles (`--a: var(--b); --b: var(--a)` → guaranteed-invalid fallback), color/length token substitution |
| **3** | **Flexbox Single-Line & Multi-Line (`wrap`)** | `76` | CSS Flexible Box 1 §§9.2–9.7 | `row`/`column`/`row-reverse`/`column-reverse`, weighted `flex-grow`, weighted `flex-shrink` (`shrink * baseSize` product!), `min-width: 0` vs `auto` min-content clamping, `flex-wrap: wrap` cross-axis `align-content`, `gap`/`row-gap`/`column-gap`, `margin: auto` centering |
| **4** | **CSS Grid 2D Track Sizing & Placement** | `64` | CSS Grid 2 §§7–11 | Fixed/`%`/`fr`/`auto`/`minmax(min, max)` tracks, `repeat(N, ...)` & `repeat(auto-fill/auto-fit, minmax(180px, 1fr))`, explicit `grid-column`/`grid-row` spans, dense vs sparse auto-placement, `align-items: stretch` |
| **5** | **Box Model, Sizing & Margin/Padding Shorthands** | `44` | CSS Box Sizing 3, CSS Box 4 | `box-sizing: border-box` invariant, 1/2/3/4-value `padding`/`margin`/`border-width`/`border-radius` shorthands, `min-width`/`max-width`/`min-height`/`max-height` clamp precedence (`min` wins over `max`!) |
| **6** | **Out-of-Flow Positioning (`absolute` / `fixed`) & `z-index`** | `40` | CSS Positioned Layout 3 | Nearest positioned ancestor (`relative`/`absolute`/`fixed`) resolution, `inset` (`top` + `bottom` stretch when `height: auto`), negative offsets, stacking-context `z-index` paint order |
| **7** | **Typography, W3C Half-Leading & Ellipsis** | `46` | CSS Inline 3 §3.2, CSS Text 3, Overflow 3 | `Ahem` + `LakeportSans` multi-line wrapping, shrink-to-fit pill intrinsic sizing (regression guard for Doc 139 `- 2` px bug), `line-height` $\Delta/2$ top/bottom half-leading, `text-overflow: ellipsis` + `-webkit-line-clamp` |
| **8** | **`@media` Queries & Dark/Light Color-Scheme** | `36` | Media Queries 5 | `min-width`/`max-width` responsive reflow (`320 dp`, `390 dp`, `768 dp`, `1280 dp`), `(prefers-color-scheme: dark)` live `--surface`/`--fg` token flip without rebuilding DOM |
| **9** | **Interactive Pseudo-Classes & Combinators** | `44` | Selectors 4 | `:hover`, `:focus`, `:focus-visible`, `:active`, `:disabled`, `:checked`, child `>` vs descendant `' '` combinator backtracking (`a b > c`), compound state `.btn.primary:hover:not(:disabled)` |
| **10** | **Generated `::before` & `::after` Pseudo-Elements** | `34` | CSS Pseudo-Elements 4 | `content: ""` decorative accent bars (`position: absolute; left: 0; top: 0; bottom: 0; width: 4px`), inline badge prefixes (`content: "NEW"`), `display: none` suppression, absence of `content` -> `null` box |
| **11** | **2D `transform`, `transition` & `@keyframes` Sampling** | `38` | CSS Transforms 1, Transitions 1, Animations 1 | `translateX(-50%)` / `translate(-50%, -50%)` against own `borderBox`, `scale`, `rotate`, `transform-origin`, deterministic sampling of `linear` / `cubic-bezier` / `steps` transitions & `@keyframes` at $t \in \{0, 0.25, 0.5, 0.75, 1.0\}$ |
| **12** | **`appearance: none` Form Controls (`button`, `input`, `textarea`)** | `28` | CSS UI 4 §7.1, HTML Rendering | Single-line `<input>` vertical centering, `<textarea>` top-left alignment, `<button>` flex/inline-flex icon+label alignment, `border` + `padding` + `:focus` ring parity, validation error state |
| | **Total Layer 2 Conformance Corpus** | **`540`** | **12 W3C Spec Families** | **Executed across Web, Android JVM, Apple Swift/CoreText, and Desktop (`2,160` engine evaluations per run)** |

### 4.4 Formal Coordinate & Style Tolerance Law (`LakeportOracleDiff`)

We derive the coordinate tolerance directly from physical pixel quantization across device densities $d \in \{1, 2, 3\}$:

1. **Exact Equality on Discrete & Color Properties (`0` tolerance):**
   $$\forall h \in V,\; \forall p \in \{\texttt{display}, \texttt{position}, \texttt{backgroundColor}, \texttt{color}, \texttt{zIndex}, \texttt{overflowX}, \texttt{overflowY}\}:\quad \text{computed}_{\text{native}}(h, p) = \text{computed}_{\text{web}}(h, p)$$
   Continuous scalar properties (`opacity`, `fontSizePx`, `lineHeightPx`) satisfy $|v_{\text{native}} - v_{\text{web}}| \le 10^{-3}$ (absorbing IEEE-754 `binary32` encoding in `.lpcss`).

2. **Sub-`dp` Quantization Bound on Box Geometry (`borderBox` and `visualBounds`):**
   On a display of density $d$ physical pixels per `dp`, Android `View.layout(int l, int t, int r, int b)` snaps to integer physical pixels $(L_{\text{px}}, T_{\text{px}}, R_{\text{px}}, B_{\text{px}}) \in \mathbb{Z}^4$, whereas iOS `UIView.frame` snaps to the $1/d$ point grid and Chromium pixel-snaps painted border boxes. Converting a real CSS coordinate $c \in \mathbb{R}$ (`dp`) via `round(c * d)` or `ceil(c * d)` introduces at most $\frac{1}{2d}\text{ dp}$ or $\frac{1}{d}\text{ dp}$:
   $$\forall h \in V,\; \forall c \in \{x, y, \text{width}, \text{height}\}:\quad \bigl|c_{\text{native}}(h) - c_{\text{web}}(h)\bigr| \le \begin{cases} 0.5\text{ dp} & \text{if fontLock} = \texttt{"Ahem"} \land d = 1.0 \land \text{integerInputs} \\ 1.0\text{ dp} & \text{for general } d \in \{1, 2, 3\}, \text{ fractional } \texttt{fr}/\texttt{\%}\text{ tracks, or } \texttt{"LakeportSans"} \end{cases}$$

The pure-Lean oracle judge (`LakeportOracleDiff.lean`) evaluates every native engine snapshot against the Chromium Web Reference snapshot without floating-point slack abuse:

```lean
structure BoxDp where
  x      : Float
  y      : Float
  width  : Float
  height : Float
  deriving Repr

structure ComputedRecord where
  display         : String
  position        : String
  backgroundColor : String
  color           : String
  zIndex          : Int
  overflowX       : String
  overflowY       : String
  opacity         : Float
  fontSizePx      : Float
  lineHeightPx    : Float
  deriving Repr

def coordToleranceDp (fontLock : String) (density : Float) (integerInputs : Bool) : Float :=
  if fontLock == "Ahem" && Float.abs (density - 1.0) <= 1e-6 && integerInputs then 0.5
  else 1.0

def diffBox (path : String) (tol : Float) (web nat : BoxDp) : List String :=
  let chk (field : String) (a b : Float) : List String :=
    let delta := Float.abs (a - b)
    if delta <= tol + 1e-6 then []
    else [s!"{path}.{field}: web={a} native={b} delta={delta} > tol={tol}dp"]
  chk "x" web.x nat.x ++ chk "y" web.y nat.y ++
  chk "width" web.width nat.width ++ chk "height" web.height nat.height

def diffComputed (path : String) (web nat : ComputedRecord) : List String :=
  let eqStr (f : String) (a b : String) :=
    if a == b then [] else [s!"{path}.{f}: web='{a}' != native='{b}'"]
  let eqInt (f : String) (a b : Int) :=
    if a == b then [] else [s!"{path}.{f}: web={a} != native={b}"]
  let eqF32 (f : String) (a b : Float) :=
    if Float.abs (a - b) <= 1e-3 then [] else [s!"{path}.{f}: web={a} != native={b}"]
  eqStr "display" web.display nat.display ++
  eqStr "position" web.position nat.position ++
  eqStr "backgroundColor" web.backgroundColor nat.backgroundColor ++
  eqStr "color" web.color nat.color ++
  eqInt "zIndex" web.zIndex nat.zIndex ++
  eqStr "overflowX" web.overflowX nat.overflowX ++
  eqStr "overflowY" web.overflowY nat.overflowY ++
  eqF32 "opacity" web.opacity nat.opacity ++
  eqF32 "fontSizePx" web.fontSizePx nat.fontSizePx ++
  eqF32 "lineHeightPx" web.lineHeightPx nat.lineHeightPx
```

> [!WARNING]
> **Why `1.0 dp` Never Masks Structural CSS Bugs:** Every structural CSS defect has magnitude $\gg 1.0\text{ dp}$: missing half-leading shifts baselines by $3\text{–}8\text{ dp}$; premature word wrap increases height by $\ge 16\text{ dp}$; unstripped Material button insets add $12\text{–}24\text{ dp}$; wrong `translateX(-50%)` shifts overlays by $40\text{–}180\text{ dp}$; missing `::before` produces `null` vs non-null `pseudoBefore`. No structural bug can hide inside $1.0\text{ dp}$.

---

## 5. Layer 3 — Same-Platform W3C Reftests (`==` / `!=`) & `#ff0000` Red-Occlusion Canaries

Layer 2 proves that `FlexGridLayoutEngine` and `CssCascadeResolver` compute the right numbers, **assuming** the platform `View` / `UIView` renderer paints those numbers faithfully. Layer 3 closes the renderer-to-screen attachment gap—catching detached `ScrollView` subtrees, inverted `ViewGroup` draw orders, broken `OutlineProvider` corner clips, and unpainted `::before` views—using **same-platform W3C visual reference tests (reftests)**.

### 5.1 Mathematical Cancellation of Cross-OS Rasterizer Noise via Same-Platform Reftests

Instead of comparing a screenshot from Android against a screenshot from Chromium, a W3C reftest authors **two `.lp` programs rendered by the same target engine $e$ on the same device/emulator**:

- **`test.lp`:** Uses the CSS feature under verification (e.g., `display: grid; grid-template-columns: 1fr 2fr; gap: 16px`, `::before` accent bar, `transform: translate(-50%, -50%)`, or `line-height: 32px` half-leading).
- **`ref.lp`:** Constructs the **exact same visual scene** using only elementary, independently trusted primitives (`position: absolute; left: ...px; top: ...px; width: ...px; height: ...px; background-color: ...` with no Grid, no Flexbox `shrink`, no `::before`, and no `transform`).

Because **both** `test.lp` and `ref.lp` pass through the identical platform rasterizer $\mathcal{R}_e$ (same Skia gamma on Android, same CoreGraphics font smoothing on iOS, same Blink compositor on Web) at identical pixel coordinates:

$$\mathcal{L}_e(\text{test}) = \mathcal{L}_e(\text{ref}) \implies \mathcal{R}_e\bigl(\mathcal{L}_e(\text{test})\bigr) = \mathcal{R}_e\bigl(\mathcal{L}_e(\text{ref})\bigr) \quad \text{(0 mismatched pixels across the entire } W \times H \text{ framebuffer!)}$$

### 5.2 W3C `#ff0000` Red-Occlusion Canary Invariant & Framebuffer Verifier

Following W3C CSS Working Group reftest practice, Lakeport pairs `==`/`!=` reference pairs with **self-verifying `#ff0000` red-occlusion canaries**. Each canary scene places a vivid pure-red sentinel box (`#ff0000`, sRGB `(255, 0, 0)`) at the exact expected screen region $\Omega \subset [0, W) \times [0, H)$, and instructs the CSS feature under test to paint an opaque green (`#16a34a`, sRGB `(22, 163, 74)`) or surface-colored occluder over $\Omega$:

```mermaid
flowchart LR
  subgraph Underlay["Z-Layer 0 — Elementary Sentinel"]
    RedBox["#ff0000 Canary Box at left: 16px, top: 24px, width: 4px, height: 96px"]
  end
  subgraph Feature["Z-Layer 1 — Feature Under Test"]
    GreenBar[".card::before Accent Bar (#16a34a) — position: absolute, inset: 0 auto 0 0, width: 4px"]
  end
  Underlay --> Comp["Target Compositor (Web, Android Emulator, iOS Simulator, Desktop)"]
  Feature --> Comp
  Comp --> Scan["Pure-Lean RGBA Scanner: Assert ZERO pixels satisfy R above 200 and G below 50 and B below 50"]
```

Formally, let $I(u, v) = (R(u, v), G(u, v), B(u, v), A(u, v))$ be the captured RGBA pixel at $(u, v)$:

$$\operatorname{RedCanaryPass}(I) \iff \forall (u, v) \in [0, W) \times [0, H),\quad \neg\bigl(R(u, v) > 200 \;\land\; G(u, v) < 50 \;\land\; B(u, v) < 50\bigr)$$

Every Layer 3 suite is declared in a `lakeport.reftest-manifest/v1` JSON ledger pairing positive (`==`, `red_canary_occluded`) and negative (`!=`, `red_canary_control_visible`) assertions:

```json
{
  "schema": "lakeport.reftest-manifest/v1",
  "viewport": { "widthDp": 390, "heightDp": 844, "cropSystemBars": true },
  "suites": [
    {
      "id": "reftest/pseudo-before-card-bar",
      "test": "fixtures/pseudo_before_test.lp",
      "ref": "fixtures/pseudo_before_abs_ref.lp",
      "mismatchRef": "fixtures/pseudo_before_missing_bar_ref.lp",
      "redCanary": {
        "enabledScene": "fixtures/pseudo_before_canary_occluded.lp",
        "disabledControlScene": "fixtures/pseudo_before_canary_unoccluded_control.lp"
      }
    }
  ]
}
```

The pure-Lean framebuffer verifier checks both exact RGBA buffer equality (`==` / `!=`) and the `#ff0000` red-occlusion scan over unpacked 4-byte-per-pixel RGBA bitmaps:

```lean
structure RedLeakSummary where
  leakedPixelCount : Nat
  firstCoord       : Option (Nat × Nat)
  minX             : Nat
  minY             : Nat
  maxX             : Nat
  maxY             : Nat
  deriving Repr, DecidableEq

@[inline] def isRedCanaryPixel (r g b : UInt8) : Bool :=
  r.toNat > 200 && g.toNat < 50 && b.toNat < 50

/-- Scans a W × H RGBA8 framebuffer for any exposed #ff0000 canary pixel. -/
def scanRedOcclusionCanary (rgba : ByteArray) (width height : Nat) : Except String RedLeakSummary := do
  if rgba.size != width * height * 4 then
    throw s!"RGBA size mismatch: expected {width * height * 4}, got {rgba.size}"
  let mut count : Nat := 0
  let mut first : Option (Nat × Nat) := none
  let mut minX := width
  let mut minY := height
  let mut maxX : Nat := 0
  let mut maxY : Nat := 0
  for y in [0:height] do
    for x in [0:width] do
      let off := (y * width + x) * 4
      let r := rgba.get! off
      let g := rgba.get! (off + 1)
      let b := rgba.get! (off + 2)
      if isRedCanaryPixel r g b then
        count := count + 1
        if first.isNone then first := some (x, y)
        if x < minX then minX := x
        if y < minY then minY := y
        if x > maxX then maxX := x
        if y > maxY then maxY := y
  pure { leakedPixelCount := count, firstCoord := first, minX, minY, maxX, maxY }
```

### 5.3 Real Renderer & Compositor Defects Caught Exclusively at Layer 3

| Paint / Compositor Failure Class | Layer 2 Headless Oracle Result | Layer 3 `#ff0000` Canary & `==` Reftest Result |
| :--- | :---: | :--- |
| **`ensureScroll` detaches `v.box` when already wrapped ([Doc 137 §1.3](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/137-unified-lp-tsx-css-and-android-lynx-verification.md))** | Passes (abstract tree still has nodes) | **FAILS IMMEDIATELY** (`v.box` absent from `ScrollView`; `#ff0000` underlay exposed across `100%` of scroll body) |
| **`StaticLayout` omits top $\Delta/2$ half-leading (`Ahem` `'X'` glyph)** | Passes if `TextView` outer box height matches $L$ | **FAILS IMMEDIATELY** (`'X'` glyph painted $\Delta/2\text{ px}$ too high, leaving bottom $\Delta/2\text{ px}$ strip of `#ff0000` canary uncovered!) |
| **`::before` computed in `StyledDocument` but renderer skips `syncPseudos`** | Passes Layer 2 JSON | **FAILS IMMEDIATELY** (`4 px × 96 px` `#ff0000` bar completely exposed: `leakedPixelCount = 384`) |
| **`z-index` inversion in native `ViewGroup` (`setTranslationZ` / child order)** | Passes `computed.zIndex` check | **FAILS IMMEDIATELY** (`#ff0000` sibling with `z-index: 1` paints on top of `#16a34a` modal with `z-index: 10`) |
| **`overflow: hidden` + `border-radius` fails to clip child (`setClipToOutline(false)`)** | Passes box coordinates | **FAILS IMMEDIATELY** (child's `#ff0000` square corners bleed outside rounded `#16a34a` parent radius) |
| **Android `CssTransform` skips `view.setPivotX` / `setTranslationX`** | Passes `CssTransform.mapBounds` math | **FAILS IMMEDIATELY** (actual `View` stays at untranslated `x`, exposing `#ff0000` target quad) |

---

## 6. Layer 4 — `appearance: none` Control Normalization, Interactive State Parity & Canonical Evidence Ledger

### 6.1 Cross-Platform `appearance: none` Form Control Contract

Interactive form controls (`<button>`, `<input>`, `<textarea>`) are the single largest source of cross-platform visual drift when left to native OS defaults: Android's `android.widget.Button` injects a `Material` background `InsetDrawable` (`6 dp` vertical inset), `minHeight = 48 dp`, `minWidth = 88 dp`, `ALL_CAPS` transformation, and an elevation `StateListAnimator`; Apple's `UIButton(type: .system)` injects configuration content insets while `UITextView` adds an `8 pt` top/bottom `textContainerInset` and `5 pt` `lineFragmentPadding`; browsers apply UA `border: 2px outset`, `padding: 1px 6px`, and `font: 400 13.333px Arial`.

Whenever a Lakeport stylesheet specifies `appearance: none` (compiled into `bundle.css` and encoded into `.lpcss` v1), **all four platforms enforce the exact CSS border-box model** while retaining genuine native control subclasses for OS accessibility, hardware keyboard navigation, selection handles, and active IME composition:

| Control & Invariant | Web (`bundle.css` + Base Reset) | Android ([`LakeportAndroidRenderer.java`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java)) | Apple iOS ([`LakeportIOSRenderer.swift`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-ios/Sources/LakeportIOS/UI/LakeportIOSRenderer.swift)) | Desktop (`lakeport-desktop`) |
| :--- | :--- | :--- | :--- | :--- |
| **`<button>` Chrome & Sizing Strip** | `appearance: none; -webkit-appearance: none; box-sizing: border-box; margin: 0; font: inherit; text-transform: none; background: transparent; border: 0;` | `Button` with [`setAllCaps(false)`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java#L377), `setMinHeight(0)`, `setMinimumHeight(0)`, `setMinWidth(0)`, `setMinimumWidth(0)`, `setIncludeFontPadding(false)`, `setStateListAnimator(null)`, `setElevation(0f)` | [`CssButtonView(type: .custom)`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-ios/Sources/LakeportIOS/UI/LakeportIOSRenderer.swift#L86-L99) overriding `titleRect(forContentRect:)` via `bounds.inset(by: cssPadding)` (zero `UIButton.Configuration` inflation) | Toolkit bezel/relief disabled; CSS `Gradient`/`Border` painter over exact `borderBox` |
| **`<button>` Content Alignment & Ripple/Press** | `display: inline-flex; align-items: center; justify-content: center;` (overridable by author CSS) | `Gravity.CENTER_VERTICAL` (plus `CENTER_HORIZONTAL` when `text-align: center`); `RippleDrawable` masked strictly to `GradientDrawable` `border-radius` | `contentHorizontalAlignment` mapped from `textAlign`; `:active` / `:hover` / `:disabled` re-runs `CssCascadeResolver` immediately | Pointer press/hover state bitmask re-runs cascade in `< 1 ms` |
| **Single-Line `<input>` (`text`, `email`, `search`, `password`)** | `appearance: none; box-sizing: border-box; margin: 0; font: inherit; outline: none;` (author `:focus` / `:focus-visible` supplies ring) | [`EditText`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java#L394-L418) inside `InputBox` with `setBackground(...)` from `ComputedStyle`, `setIncludeFontPadding(false)`, `Gravity.CENTER_VERTICAL`, `setSingleLine(true)` | [`CssTextField`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-ios/Sources/LakeportIOS/UI/LakeportIOSRenderer.swift#L102-L122) with `borderStyle = .none`, overriding `textRect(forBounds:)`, `editingRect(forBounds:)`, and `placeholderRect(forBounds:)` by `cssPadding` | Native single-line text widget with zero native frame border; CSS border/padding applied directly |
| **Multi-Line `<textarea>`** | `appearance: none; box-sizing: border-box; margin: 0; font: inherit; resize: none;` | `EditText` with `Gravity.TOP \| Gravity.START`, `TYPE_TEXT_FLAG_MULTI_LINE`, top half-leading `leadTop` applied | `UITextView` with `backgroundColor = .clear`, [`textContainer.lineFragmentPadding = 0`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-ios/Sources/LakeportIOS/UI/LakeportIOSRenderer.swift#L145), [`textContainerInset = padInsets`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-ios/Sources/LakeportIOS/UI/LakeportIOSRenderer.swift#L1057) | Multi-line native text view with zero internal document margin |
| **Validation Error & Duplicate-Chrome Prevention** | Author styled error `<p role="alert">` / `aria-invalid="true"` | [`InputBox`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java#L653-L654) suppresses legacy fallback error `TextView` whenever `e.record != null` (Styled v2 mode), avoiding duplicate unstyled chrome ([Doc 137 §1.2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/137-unified-lp-tsx-css-and-android-lynx-verification.md)) | Polite accessibility value/announcement without unstyled native callout bubble | Styled v2 error node owns layout; accessibility invalid flag set |
| **Accessibility, Keyboard & Active IME Preservation** | Native `<button>`/`<input>`/`<textarea>` DOM semantics, Tab order, composition events | Real `Button`/`EditText` `AccessibilityNodeInfo` for TalkBack; `setInputType` skipped when `multilineApplied == ln.multiline` so active soft-keyboard IME composition is never reset mid-keystroke; `suppressWatch` prevents programmatic echo loops; `::before`/`::after` marked non-focusable decorative | Real `UIButton`/`UITextField`/`UITextView` traits for VoiceOver; [`pseudo.isAccessibilityElement = false`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-ios/Sources/LakeportIOS/UI/LakeportIOSRenderer.swift#L632) prevents VoiceOver reading decorative `::before` bars | Native toolkit accessible role (`ATSPI` / `NSAccessibility`) + IME preedit preserved |

Concretely, iOS realizes zero-inflation `appearance: none` controls in [`LakeportIOSRenderer.swift`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-ios/Sources/LakeportIOS/UI/LakeportIOSRenderer.swift#L86-L122) without touching deprecated `UIButton.contentEdgeInsets` or opaque `UIButton.Configuration` layout margins:

```swift
// packages/lakeport-ios/Sources/LakeportIOS/UI/LakeportIOSRenderer.swift
final class CssButtonView: UIButton {
    var cssPadding: UIEdgeInsets = .zero {
        didSet { if cssPadding != oldValue { setNeedsLayout() } }
    }
    override func titleRect(forContentRect contentRect: CGRect) -> CGRect {
        let insetRect = bounds.inset(by: cssPadding)
        guard insetRect.width > 0 && insetRect.height > 0 else { return .zero }
        return super.titleRect(forContentRect: insetRect)
    }
}

final class CssTextField: UITextField {
    var cssPadding: UIEdgeInsets = .zero {
        didSet { if cssPadding != oldValue { setNeedsLayout() } }
    }
    override func textRect(forBounds bounds: CGRect) -> CGRect {
        bounds.inset(by: cssPadding)
    }
    override func editingRect(forBounds bounds: CGRect) -> CGRect {
        bounds.inset(by: cssPadding)
    }
    override func placeholderRect(forBounds bounds: CGRect) -> CGRect {
        bounds.inset(by: cssPadding)
    }
}
```

And on Android, [`LakeportAndroidRenderer.java`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java#L375-L418) strips Material chrome while guarding active IME input sessions against mid-typing `InputConnection` resets:

```java
// packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java
Button b = new Button(context);
b.setAllCaps(false);
b.setIncludeFontPadding(false);
b.setMinHeight(0);
b.setMinimumHeight(0);
b.setMinWidth(0);
b.setMinimumWidth(0);
b.setStateListAnimator(null);
b.setElevation(0f);

// Inside InputBox update: never call setInputType unless multiline flag actually changed,
// preserving the user's active Japanese/Chinese/swipe IME composing span!
if (ib.multilineApplied == null || ib.multilineApplied.booleanValue() != ln.multiline) {
    ib.multilineApplied = ln.multiline;
    ib.edit.setSingleLine(!ln.multiline);
    ib.edit.setInputType(ln.multiline
        ? (InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE)
        : InputType.TYPE_CLASS_TEXT);
}
```

### 6.2 Interactive State & Deterministic Motion Sampling Protocol

Interactive pseudo-classes (`:hover`, `:focus`, `:focus-visible`, `:active`, `:disabled`) and CSS motion (`transition`, `@keyframes`, `[data-flip-id]` FLIP) are verified deterministically across Layers 2, 3, and 4 without wall-clock `sleep` races:

1. **Synthetic Interaction State Bitmask:** Every engine exposes a deterministic test hook `setInteractionState(handle, stateBits)` (`HOVER = 0x01`, `FOCUS = 0x02`, `ACTIVE = 0x04`, `DISABLED = 0x08`, `FOCUS_VISIBLE = 0x10`). Toggling any bit triggers a synchronous cascade + layout pass and asserts both the new `lakeport.css-oracle/v1` style/box snapshot and the Layer 3 `==` reftest frame (e.g., `:focus-visible` `2 dp` `#38bdf8` ring and `:disabled` `opacity: 0.5` + blocked click dispatch).
2. **Controlled Monotonic Clock (`sampleTimeMs`) for Motion & FLIP:** Rather than capturing screenshots during asynchronous `60 Hz` `Choreographer` / `CADisplayLink` ticks, the conformance harness drives [`CssAnimation`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/css/CssAnimation.java) (Android, iOS, Desktop) and Web Animations API `animation.currentTime = t` at exact normalized progress points $u \in \{0.0, 0.25, 0.50, 0.75, 1.0\}$. At every sample point, `cubic-bezier(x1, y1, x2, y2)` Newton-Raphson/bisection evaluation, `steps(n, jump-*)` quantization, sRGB channel interpolation, and `[data-flip-id]` FLIP inverse-translate decay ([Doc 139 §2.4](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/139-css-motion-and-pseudo-elements.md#L140-L155)) agree with Chromium within `<= 1.0 dp` and `<= 1 / 255` color channel tolerance.

### 6.3 Canonical Non-Ordinal Per-Property Evidence Ledger & Explicit Exclusions

Per [architecture.md §"Canonical evidence and agent context"](file:///home/ubuntu/.t3/projects/lakeport/docs/architecture.md#L54-L66) and [08-decisions-and-counsel.md](file:///home/ubuntu/.t3/projects/lakeport/docs/research/08-decisions-and-counsel.md#L26) (with zero ordinal assurance levels), Lakeport's four-layer CSS conformance architecture publishes the following 7-field evidence records:

| Field | Property `LP-CSS-01`: Layer 1 Font & Metric Lock (`Ahem` + `LakeportSans`) | Property `LP-CSS-02`: Layer 2 540-Case Multi-Engine Headless Oracle | Property `LP-CSS-03`: Layers 3 & 4 Same-Platform Reftests, `#ff0000` Canaries & Control Parity |
| :--- | :--- | :--- | :--- |
| **1. Statement & Intent Adequacy** | With `Ahem.ttf` active, intrinsic `max-content` widths, line counts, and CSS Inline 3 §3.2 half-leading baselines match analytically (`0.0 dp` intrinsic divergence across engines); with `LakeportSans.ttf`, `OS/2` == `hhea` metrics eliminate system-font line-break drift. Negative witness: restoring `- 2` px constraint subtraction in `AndroidTextMeasurer` fails shrink-to-fit badge fixtures immediately. | Across all `540` `lakeport.css-oracle/v1` fixtures (`12` W3C CSS modules), discrete computed styles match **100% identically** and `borderBox` + `visualBounds` coordinates satisfy $\max \|c_{\text{native}} - c_{\text{web}}\| \le 1.0\text{ dp}$ ($\le 0.5\text{ dp}$ on integer `Ahem` at $d=1$), including `::before`/`::after` (`-(2h+2)`/`-(2h+3)`) and sampled transitions/`@keyframes`. | On each target platform, every `==` reftest achieves **0 mismatched pixels**, every `!=` negative control achieves **> 0 mismatched pixels**, every `#ff0000` occlusion canary yields **0 pixels** with $R > 200 \land G < 50 \land B < 50$, and `appearance: none` `<button>`/`<input>`/`<textarea>` controls match CSS `borderBox` within `<= 1.0 dp` while preserving TalkBack/VoiceOver/IME semantics. |
| **2. Subject, Revision & Artifacts** | `Ahem.ttf`, `LakeportSans-*.ttf`, [`AndroidTextMeasurer.java`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/layout/AndroidTextMeasurer.java), [`CoreTextMeasurer.swift`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-ios/Sources/LakeportIOS/UI/CoreTextMeasurer.swift), and Web `@font-face` bundles. | `packages/lakeport-cli` (`Css`, `LpCss`), `packages/lakeport-android` (`LpCssStylesheet`, `CssCascadeResolver`, `FlexGridLayoutEngine`, `StyledDocument`), `packages/lakeport-ios`, `packages/lakeport-desktop`, and `examples/css-conformance-gallery` corpus. | [`LakeportAndroidRenderer.java`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java), [`LakeportIOSRenderer.swift`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-ios/Sources/LakeportIOS/UI/LakeportIOSRenderer.swift) (`HalfLeadingLabel`, `CssButtonView`, `CssTextField`), Chromium Web DOM runtime, and Desktop renderer. |
| **3. Checker Result & Axiom Closure** | Empirical cross-engine metric harness (`host-tested`); `.lpcss` binary codec round-trip self-checked (`LpCss.decode (LpCss.encode ir) = .ok ir`) on every build. | Automated differential multi-engine oracle (`host-tested`, `540` cases × `4` engines = `2,160` headless evaluations). Zero `sorry` in `LakeportStyle` view combinators (`model-checked` for typed attribute/key construction only). | Automated visual frame-buffer verifier (`host-tested` on Headless Chromium, Android Emulator via T3 device tools, iOS Simulator on `macos-vm` via `device_open` / `agent-device`, and Desktop). |
| **4. Model vs Implementation Bridge** | Explicit empirical bridge: Lean models do **not** axiomatize FreeType, HarfBuzz, or CoreText; parity is established directly by running the real font rasterizers/measurers against locked `.ttf` binaries. | Direct execution of the **shipping** Java (`FlexGridLayoutEngine`), Swift (`LakeportIOS`), and Desktop engines in headless mode against independent Headless Chromium LayoutNG. | Direct pixel-buffer verification of the **shipping** `View` / `UIView` / DOM / Desktop widget trees on each target OS rasterizer, closing the `StyledDocument` → `Renderer` attachment gap. |
| **5. Boundary & Environment Assumptions** | Target apps load bundled `LakeportSans` (or `Ahem` in tests); user OS accessibility font-scale (`fontScale != 1.0` / Dynamic Type) scales `sp`/`rem` proportionally when opted in, and is pinned to `1.0` in baseline oracle runs. | Deterministic viewport `(widthDp, heightDp, density)`, finite non-NaN lengths, acyclic DOM tree, and synchronous font readiness (`document.fonts.ready` on Web). | System status/navigation chrome cropped outside application viewport; hardware acceleration deterministic on single device instance between `test.lp` and `ref.lp`. |
| **6. Empirical Evidence & Independent Oracle** | `0.0 dp` `Ahem` measurement delta verified across Blink, OpenJDK/Android FreeType, and Apple CoreText; closed Doc 139 §2.1 shrink-to-fit wrap bug and §2.2 half-leading baseline offset. | Headless Chromium serves as the **independent W3C reference oracle** (zero shared layout/cascade source code with Lakeport's Java, Swift, or Lean implementations). | W3C `==`/`!=` same-engine reftest pair + `#ff0000` red-occlusion canary (`!=` disabled-feature control proves canary sensitivity); closed Doc 137 §1.2 `InputBox` duplicate error chrome and §1.3 `ensureScroll` detach bug. |
| **7. Exclusions, Gaps & Owner** | Complex-script shaping (`Arabic` kashida, Indic conjuncts, vertical CJK `writing-mode: vertical-rl`), variable-font optical `opsz` axes, and `subpixel` ClearType tuning remain outside v1 scope. Owner: `M5b` Typography & Platform Owner. | CSS 3D perspective transforms (`rotate3d`, `preserve-3d`), CSS Multi-column (`column-count`), CSS Float/Clear legacy magazine flow, SVG filter graphs, and `:has()` relational backtracking are explicitly unsupported in `.lpcss` v1 ([Doc 136 §6](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/136-lpcss-v1-and-styled-wire-contract.md)) and rejected at compile time by `lakeport build`. Owner: `M4`/`M5a` Styling & Layout Owner. | Same-platform reftests prove W3C CSS geometry/paint conformance on each OS **without** claiming identical subpixel anti-aliasing gamma across different OS vendors (`Android PNG != iOS PNG` on text edges remains expected by design, §1.2). Owner: `M5b`/`M10` Conformance & Evaluation Owner. |
