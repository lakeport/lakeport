import GalleryData
import_css CascadeCss from "./CascadeSpec.css"
/-!
# `Views.CascadeSpec` — Categories 01, 02, & 03 (`@layer`, `!important` Inversion, `var()`, Specificity)
-/
namespace Views
open LakeportStyle GalleryData

def CascadeSpec (s : GalleryState) : StyledView GalleryEvent GalleryField :=
  let imp := s.cascadeImportant
  <section class="section-card">
    <div class="section-head">
      <div>
        <p class="section-kicker">Categories 01–03 · 138 Oracle Cases (48 + 42 + 48)</p>
        <h2 class={cx ["section-title", "ahem-toggle-target"]}>
          CSS Cascade Level 5 @layer, !important Inversion, var() &amp; Specificity
        </h2>
        <p class="section-sub">
          Normal cascade: @layer reset &lt; @layer components &lt; unlayered. Under !important, earlier
          layers invert and win: @layer reset !important beats @layer components !important!
        </p>
      </div>
      <button class="btn-action" data-active={imp} onClick={.toggleCascadeImportant}>
        {if imp then "Mode: !important Inversion ON" else "Toggle !important Layer Inversion"}
      </button>
    </div>

    <div class={CascadeCss.layerProbeBox} data-important={if imp then "true" else "false"}>
      {if imp
       then "ACTIVE WINNER: @layer reset !important (#16a34a green) beats later @layer components !important"
       else "ACTIVE WINNER: Unlayered normal rule (--color-primary indigo) beats @layer components & reset"}
    </div>

    <div class={CascadeCss.gridTwo}>
      <div class={CascadeCss.panel}>
        <h3 class={CascadeCss.panelTitle}>Category 02 · Custom Property Inheritance &amp; Fallbacks</h3>
        <div class={CascadeCss.varInheritParent}>
          <span>Parent container sets --color-accent: #0ea5e9</span>
          <div class={CascadeCss.varInheritChild}>
            Child inherits var(--color-accent, #ef4444) → 6px sky-blue border-left
          </div>
        </div>
      </div>

      <div class={CascadeCss.panel}>
        <h3 class={CascadeCss.panelTitle}>Category 03 · W3C (a, b, c) Compound Specificity</h3>
        <div class={CascadeCss.specStack}>
          <div class={CascadeCss.specRow}>
            (0, 1, 1) div.specRow — base tag + single class
          </div>
          <div class={CascadeCss.specRow} data-rank="class-attr">
            (0, 2, 1) div.specRow[data-rank] — adds attribute selector
          </div>
          <div class={CascadeCss.specRow} data-rank="class-attr" data-featured="true">
            (0, 3, 1) div.specRow[data-rank][data-featured=&quot;true&quot;] — highest specificity wins
          </div>
        </div>
      </div>
    </div>
  </section>

end Views
