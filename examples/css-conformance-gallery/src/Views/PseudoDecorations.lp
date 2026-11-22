import GalleryData
import_css PseudoCss from "./PseudoDecorations.css"
/-!
# `Views.PseudoDecorations` — Category 10: `::before`/`::after`, Gradients, Shadows & Radii (36 Cases)
-/
namespace Views
open LakeportStyle GalleryData

def PseudoDecorations (s : GalleryState) : StyledView GalleryEvent GalleryField :=
  let glow := s.pseudoGlow
  <section class="section-card">
    <div class="section-head">
      <div>
        <p class="section-kicker">Category 10 · 36 Oracle Cases</p>
        <h2 class={cx ["section-title", "ahem-toggle-target"]}>
          Generated ::before / ::after Boxes, Gradients, Multi-Shadow, &amp; Per-Corner Radii
        </h2>
      </div>
      <button class="btn-action" data-active={glow} onClick={.togglePseudoGlow}>
        {if glow then "Multi-Shadow Ring: ON" else "Multi-Shadow Ring: OFF"}
      </button>
    </div>

    <div class={PseudoCss.surfaceGrid}>
      <div class={PseudoCss.pseudoCard}>
        <h3 class={PseudoCss.cardTitle}>::before Accent Rail + ::after Pill</h3>
        <p class={PseudoCss.cardSub}>
          Both pseudo-elements generate real layout boxes with independent positioning and paint order.
        </p>
      </div>

      <div class={PseudoCss.gradientLinear}>
        <span class={PseudoCss.cardTitle}>linear-gradient(135deg, …)</span>
        <span class={PseudoCss.cardSub}>3-stop multi-color angle interpolation</span>
      </div>

      <div class={PseudoCss.gradientRadial} data-glow={if glow then "true" else "false"}>
        <span class={PseudoCss.cardTitle}>radial-gradient + Asymmetric Radius</span>
        <span class={PseudoCss.cardSub}>border-radius: 20px 6px 20px 6px + layered box-shadow</span>
      </div>
    </div>
  </section>

end Views
