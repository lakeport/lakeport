import GalleryData
import_css FlexCss from "./FlexboxSuite.css"
/-!
# `Views.FlexboxSuite` — Category 05: Flexbox Layout Engine (68 Oracle Cases)
-/
namespace Views
open LakeportStyle GalleryData

def FlexboxSuite (s : GalleryState) : StyledView GalleryEvent GalleryField :=
  let j := s.flexJustify
  let col := s.flexColumn
  <section class="section-card">
    <div class="section-head">
      <div>
        <p class="section-kicker">Category 05 · 68 Oracle Cases</p>
        <h2 class={cx ["section-title", "ahem-toggle-target"]}>
          CSS Flexbox §9.7 Resolving Flexible Lengths, Justify &amp; Auto Margins
        </h2>
        <p class="section-sub">
          Test all 6 justify-content distribution modes, row/column axis switching, W3C weighted
          shrink-factor × flex-basis freeze loops, and margin-left: auto alignment.
        </p>
      </div>
      <button class="btn-action" data-active={col} onClick={.toggleFlexDirection}>
        Axis: {if col then "column" else "row"}
      </button>
    </div>

    <div class="flex flex-wrap items-center gap-2">
      {FlexJustify.all.map fun mode =>
        (<button key={mode.code}
                 class="btn-action"
                 data-active={j == mode}
                 onClick={.setFlexJustify mode}>
          {mode.cssName}
        </button> : KeyedView GalleryEvent GalleryField)}
    </div>

    <div class={FlexCss.flexArena}
         data-dir={if col then "column" else "row"}
         data-justify={j.cssName}>
      <div class={FlexCss.chipItem}>Alpha · 1</div>
      <div class={FlexCss.chipItem}>Beta · 2</div>
      <div class={FlexCss.chipItem}>Gamma · 3</div>
    </div>

    <div class={FlexCss.twoCol}>
      <div class={FlexCss.subBox}>
        <h3 class={FlexCss.subTitle}>Weighted Shrink (flex: 0 2 180px + 0 1 120px in 240px)</h3>
        <p class="section-sub">Scaled weights: 360 : 120 (3 : 1) → loses 45px &amp; 15px → 135px + 105px</p>
        <div class={FlexCss.shrinkTrack}>
          <div class={FlexCss.shrinkHeavy}>135px (shrink 2)</div>
          <div class={FlexCss.shrinkLight}>105px (shrink 1)</div>
        </div>
      </div>

      <div class={FlexCss.subBox}>
        <h3 class={FlexCss.subTitle}>Free-Space Absorption via margin-left: auto</h3>
        <div class={FlexCss.autoMarginRow}>
          <span class="pill-badge">Leading Item</span>
          <span class={FlexCss.autoPushed}>margin-left: auto → Right Pinned</span>
        </div>
      </div>
    </div>
  </section>

end Views
