import GalleryData
import_css TypoCss from "./TypographyAhem.css"
/-!
# `Views.TypographyAhem` — Category 09: Deterministic W3C `Ahem.ttf` Metrics (42 Oracle Cases)
-/
namespace Views
open LakeportStyle GalleryData

def TypographyAhem (s : GalleryState) : StyledView GalleryEvent GalleryField :=
  let px := s.ahemFontPx
  let pxAttr := if px == 16 then "16" else if px == 24 then "24" else "20"
  let fourEmW := px * 4
  <section class="section-card">
    <div class="section-head">
      <div>
        <p class="section-kicker">Category 09 · 42 Oracle Cases · assets/fonts/Ahem.ttf</p>
        <h2 class="section-title">
          Deterministic 1000-upem Ahem Font: Exact Integer Glyph &amp; Line Boxes
        </h2>
        <p class="section-sub">
          Ahem defines unitsPerEm = 1000, ascent = 800, descent = -200, lineGap = 0, and advanceWidth = 1000.
          At {px}px/1, 4 glyphs (&quot;XXXX&quot;) measure an exact {fourEmW}px × {px}px box across platforms.
        </p>
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <button class="btn-action" data-active={px == 16} onClick={.setAhemFontPx 16}>16px (64×16)</button>
        <button class="btn-action" data-active={px == 20} onClick={.setAhemFontPx 20}>20px (80×20)</button>
        <button class="btn-action" data-active={px == 24} onClick={.setAhemFontPx 24}>24px (96×24)</button>
      </div>
    </div>

    <div class={TypoCss.specimenGrid}>
      <div class={TypoCss.specimenCard}>
        <span class={TypoCss.cardCaption}>01 · Exact 1em Square Run (&quot;XXXX&quot; → {fourEmW}×{px}px)</span>
        <div class={TypoCss.ahemBox} data-ahem-probe="four-em" data-px={pxAttr}>XXXX</div>
        <span class={TypoCss.cardCaption}>Ascent +0.8em (&quot;E&quot;) + Descent -0.2em (&quot;p&quot;)</span>
        <div class={TypoCss.ahemBox} data-px={pxAttr}>XpEX</div>
      </div>

      <div class={TypoCss.specimenCard}>
        <span class={TypoCss.cardCaption}>02 · Half-Leading line-height: 1.5 + letter-spacing: 4px</span>
        <div class={TypoCss.ahemHalfLeading} data-px={pxAttr}>XXXX</div>
        <span class={TypoCss.cardCaption}>Line box height = 1.5 × {px}px; tracking adds +4px per glyph</span>
      </div>

      <div class={TypoCss.specimenCard}>
        <span class={TypoCss.cardCaption}>03 · Deterministic Word Wrap in 120px Column</span>
        <div class={TypoCss.ahemWrapColumn} data-px={pxAttr}>XXXX XXX XXXX</div>
        <span class={TypoCss.cardCaption}>Space U+0020 has zero ink &amp; exact 1em advance</span>
      </div>
    </div>
  </section>

end Views
