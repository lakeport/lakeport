import GalleryData
import_css GridCss from "./GridSuite.css"
/-!
# `Views.GridSuite` — Category 06: CSS Grid Track Sizing & Dense Placement (68 Oracle Cases)
-/
namespace Views
open LakeportStyle GalleryData

def GridSuite (s : GalleryState) : StyledView GalleryEvent GalleryField :=
  let flow := s.gridFlow
  <section class="section-card">
    <div class="section-head">
      <div>
        <p class="section-kicker">Category 06 · 68 Oracle Cases</p>
        <h2 class={cx ["section-title", "ahem-toggle-target"]}>
          CSS Grid: repeat(3, minmax(0, 1fr)), span 2, 1 / -1, &amp; row dense
        </h2>
        <p class="section-sub">
          Notice how switching between auto-flow: row and auto-flow: row dense backfills Cell #4
          into the empty column-2/3 slot left ahead of wide span-2 Cell #2!
        </p>
      </div>
      <div class="flex flex-wrap items-center gap-2">
        {GridFlowMode.all.map fun g =>
          (<button key={g.code}
                   class="btn-action"
                   data-active={flow == g}
                   onClick={.setGridFlow g}>
            {g.label}
          </button> : KeyedView GalleryEvent GalleryField)}
      </div>
    </div>

    <div class={GridCss.gridArena} data-flow={flow.slug}>
      {showIf (flow == .fullSpan)
        <div class={cx [GridCss.cell, GridCss.cellFull]}>
          <span>Banner Track · grid-column: 1 / -1</span>
          <span>Spans All 3 fr Columns</span>
        </div>}
      <div class={GridCss.cell}>
        <span>Cell #1 (1fr)</span>
        <span>col 1</span>
      </div>
      <div class={cx [GridCss.cell, GridCss.cellWide]}>
        <span>Cell #2 · grid-column: span 2 (wraps to row 2 in sparse mode)</span>
        <span>2fr + gap</span>
      </div>
      <div class={cx [GridCss.cell, GridCss.cellWide]}>
        <span>Cell #3 · grid-column: span 2</span>
        <span>2fr + gap</span>
      </div>
      <div class={cx [GridCss.cell, GridCss.cellAccent]}>
        <span>Cell #4 (1fr) — backfills row 1 col 2 under row dense!</span>
        <span>dense probe</span>
      </div>
      <div class={GridCss.cell}>
        <span>Cell #5 (1fr)</span>
        <span>auto</span>
      </div>
    </div>
  </section>

end Views
