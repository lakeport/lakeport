import GalleryData
import_css PosCss from "./PositionZIndex.css"
/-!
# `Views.PositionZIndex` — Category 08: Positioning & Z-Index Stacking (42 Oracle Cases)
-/
namespace Views
open LakeportStyle GalleryData

def PositionZIndex (s : GalleryState) : StyledView GalleryEvent GalleryField :=
  let swapped := s.zFrontSwapped
  <section class="section-card">
    <div class="section-head">
      <div>
        <p class="section-kicker">Category 08 · 42 Oracle Cases</p>
        <h2 class={cx ["section-title", "ahem-toggle-target"]}>
          Containing Blocks, 4-Edge Absolute Inset, &amp; z-index Paint Order
        </h2>
        <p class="section-sub">
          Toggle z-index elevation to promote Layer A (z-index: 10 → 30) above Layer B (z-index: 20)
          inside a position: relative containing block.
        </p>
      </div>
      <button class="btn-action" data-active={swapped} onClick={.toggleZOrder}>
        {if swapped then "Layer A Promoted (z-index: 30 > 20)" else "Promote Layer A to Front"}
      </button>
    </div>

    <div class={PosCss.stage}>
      <div class={PosCss.insetBackdrop}>
        Absolute 4-Edge Inset Frame (top: 16px; right: 16px; bottom: 16px; left: 16px)
      </div>
      <div class={PosCss.cornerPin}>Pinned top: 24px · right: 28px</div>
      <div class={PosCss.layerIndigo} data-swapped={if swapped then "true" else "false"}>
        Layer A · Indigo (z-index: {if swapped then "30" else "10"})
      </div>
      <div class={PosCss.layerEmerald}>
        Layer B · Emerald (z-index: 20)
      </div>
    </div>
  </section>

end Views
