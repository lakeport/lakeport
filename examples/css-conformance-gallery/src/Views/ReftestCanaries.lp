import GalleryData
import Domain.Interactions
import_css CanaryCss from "./ReftestCanaries.css"
/-!
# `Views.ReftestCanaries` — 16 W3C Red-Occlusion (`#ff0000` under `#16a34a`) Reftest Canaries

Every `.reftest-canary` mounts a `#ff0000` failure reference layer underneath a `#16a34a` test
subject computed via `calc()`, Flexbox `flex-grow` + `gap`, Flexbox weighted `flex-shrink * basis`,
CSS Grid `repeat(3, minmax(0, 1fr))` + `span 2`, Grid `1 / -1`, `aspect-ratio: 16 / 9`,
`position: absolute` 4-edge inset, `::before`/`::after` pseudo-elements, `var()` + `clamp()`,
`appearance: none` `<button>`, `position: sticky; top: 0`, explicit `box-sizing: content-box`,
Grid `repeat(auto-fit, minmax(48px, 1fr))` empty-track collapse, SVG viewBox intrinsic sizing
(typed SVG elements), `@keyframes` with `animation-fill-mode: forwards`, and a virtual-row slot whose
spacers come from the proved `Domain.canarySlot` window. Any visible red pixel is a layout failure;
the `LIVE` tag marks a mounted stage, not a measured pass (the oracle report decides that).
-/
namespace Views
open LakeportStyle GalleryData Domain

def ReftestCanaries (state : GalleryState) (compact : Bool := false) : StyledView GalleryEvent GalleryField :=
  let outline := state.canaryOutlines
  <section class="section-card">
    <div class="section-head">
      <div>
        <p class="section-kicker">W3C Reftest Protocol · Red-Occlusion Canaries</p>
        <h2 class="section-title">{canaryCount} Live Red-Occlusion Geometry Canaries</h2>
        {showIf (!compact)
          <p class="section-sub">
            Each stage places a solid #ff0000 red failure reference directly beneath a #16a34a green
            CSS-computed test box. Any 1px layout error immediately leaks visible red pixels.
          </p>}
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <span class="pill-badge">{canaryCount} Live Stages · Expect 0 Red px</span>
        <button class="btn-action" data-active={outline} onClick={.toggleCanaryOutlines}>
          {if outline then "Hide Card Highlight" else "Highlight Canary Cards"}
        </button>
        {showIf compact
          <button class="btn-action" onClick={.goTo .canaries}>Full Canary Lab →</button>}
      </div>
    </div>

    <div class={CanaryCss.canaryGrid}>
      <div class={CanaryCss.canaryCard} data-outline={outline}>
        <div class={cx ["reftest-canary", CanaryCss.canaryStage]} data-canary-id="01-calc">
          <div class={CanaryCss.redFull} />
          <div class={CanaryCss.greenCalc} />
        </div>
        <div class={CanaryCss.canaryMeta}>
          <span class={CanaryCss.canaryTitle}>01 · calc(% + rem)</span>
          <span class={CanaryCss.canaryPassTag}>LIVE</span>
        </div>
        {showIf (!compact) <p class={CanaryCss.canaryFormula}>calc(50% + 5rem) × calc(2rem + 32px) = 160×64</p>}
      </div>

      <div class={CanaryCss.canaryCard} data-outline={outline}>
        <div class={cx ["reftest-canary", CanaryCss.canaryStage]} data-canary-id="02-flex-grow-gap">
          <div class={CanaryCss.redLeft50} />
          <div class={CanaryCss.redRight100} />
          <div class={CanaryCss.flexGrowRow}>
            <div class={CanaryCss.greenGrowA} />
            <div class={CanaryCss.greenGrowB} />
          </div>
        </div>
        <div class={CanaryCss.canaryMeta}>
          <span class={CanaryCss.canaryTitle}>02 · Flex Grow + Gap</span>
          <span class={CanaryCss.canaryPassTag}>LIVE</span>
        </div>
        {showIf (!compact) <p class={CanaryCss.canaryFormula}>flex 1 0 20px + 8px gap + 1 0 68px = 52 + 8 + 100</p>}
      </div>

      <div class={CanaryCss.canaryCard} data-outline={outline}>
        <div class={cx ["reftest-canary", CanaryCss.canaryStage]} data-canary-id="03-flex-shrink">
          <div class={CanaryCss.redShrinkA} />
          <div class={CanaryCss.redShrinkB} />
          <div class={CanaryCss.flexShrinkRow}>
            <div class={CanaryCss.greenShrinkA} />
            <div class={CanaryCss.greenShrinkB} />
          </div>
        </div>
        <div class={CanaryCss.canaryMeta}>
          <span class={CanaryCss.canaryTitle}>03 · Weighted Shrink</span>
          <span class={CanaryCss.canaryPassTag}>LIVE</span>
        </div>
        {showIf (!compact) <p class={CanaryCss.canaryFormula}>0 2 140px + 0 1 70px in 160px → 100px + 60px</p>}
      </div>

      <div class={CanaryCss.canaryCard} data-outline={outline}>
        <div class={cx ["reftest-canary", CanaryCss.canaryStage]} data-canary-id="04-grid-span2">
          <div class={CanaryCss.redGridSpan2} />
          <div class={CanaryCss.redGridCol3} />
          <div class={CanaryCss.gridSpanRow}>
            <div class={CanaryCss.greenSpan2} />
            <div class={CanaryCss.greenCol3} />
          </div>
        </div>
        <div class={CanaryCss.canaryMeta}>
          <span class={CanaryCss.canaryTitle}>04 · Grid repeat + span 2</span>
          <span class={CanaryCss.canaryPassTag}>LIVE</span>
        </div>
        {showIf (!compact) <p class={CanaryCss.canaryFormula}>repeat(3, minmax(0, 1fr)) + 8px gap → 104px + 48px</p>}
      </div>

      <div class={CanaryCss.canaryCard} data-outline={outline}>
        <div class={cx ["reftest-canary", CanaryCss.canaryStage]} data-canary-id="05-grid-full">
          <div class={CanaryCss.redFull} />
          <div class={CanaryCss.gridSpanRow}>
            <div class={CanaryCss.greenGridFull} />
          </div>
        </div>
        <div class={CanaryCss.canaryMeta}>
          <span class={CanaryCss.canaryTitle}>05 · Grid 1 / -1 Span</span>
          <span class={CanaryCss.canaryPassTag}>LIVE</span>
        </div>
        {showIf (!compact) <p class={CanaryCss.canaryFormula}>grid-column: 1 / -1 full track bleed (160×64)</p>}
      </div>

      <div class={CanaryCss.canaryCard} data-outline={outline}>
        <div class={cx ["reftest-canary", CanaryCss.canaryStageAspect]} data-canary-id="06-aspect-16-9">
          <div class={CanaryCss.redAspect16x9} />
          <div class={CanaryCss.greenAspect16x9} />
        </div>
        <div class={CanaryCss.canaryMeta}>
          <span class={CanaryCss.canaryTitle}>06 · Aspect 16 / 9</span>
          <span class={CanaryCss.canaryPassTag}>LIVE</span>
        </div>
        {showIf (!compact) <p class={CanaryCss.canaryFormula}>width: 160px; aspect-ratio: 16 / 9 → 160×90</p>}
      </div>

      <div class={CanaryCss.canaryCard} data-outline={outline}>
        <div class={cx ["reftest-canary", CanaryCss.canaryStage]} data-canary-id="07-abs-inset">
          <div class={CanaryCss.redFull} />
          <div class={CanaryCss.greenInset} />
        </div>
        <div class={CanaryCss.canaryMeta}>
          <span class={CanaryCss.canaryTitle}>07 · Absolute Inset 0</span>
          <span class={CanaryCss.canaryPassTag}>LIVE</span>
        </div>
        {showIf (!compact) <p class={CanaryCss.canaryFormula}>position: absolute; top/right/bottom/left: 0</p>}
      </div>

      <div class={CanaryCss.canaryCard} data-outline={outline}>
        <div class={cx ["reftest-canary", CanaryCss.canaryStage]} data-canary-id="08-pseudo-before-after">
          <div class={CanaryCss.redFull} />
          <div class={CanaryCss.greenPseudoHost} />
        </div>
        <div class={CanaryCss.canaryMeta}>
          <span class={CanaryCss.canaryTitle}>08 · ::before + ::after</span>
          <span class={CanaryCss.canaryPassTag}>LIVE</span>
        </div>
        {showIf (!compact) <p class={CanaryCss.canaryFormula}>::before (0..80px) + ::after (80..160px) occlusion</p>}
      </div>

      <div class={CanaryCss.canaryCard} data-outline={outline}>
        <div class={cx ["reftest-canary", CanaryCss.canaryStage]} data-canary-id="09-var-clamp">
          <div class={CanaryCss.redFull} />
          <div class={CanaryCss.greenVarClamp} />
        </div>
        <div class={CanaryCss.canaryMeta}>
          <span class={CanaryCss.canaryTitle}>09 · var() + clamp()</span>
          <span class={CanaryCss.canaryPassTag}>LIVE</span>
        </div>
        {showIf (!compact) <p class={CanaryCss.canaryFormula}>clamp(120px, var(--target-w), 200px) = 160×64</p>}
      </div>

      <div class={CanaryCss.canaryCard} data-outline={outline}>
        <div class={cx ["reftest-canary", CanaryCss.canaryStage]} data-canary-id="10-control-appearance">
          <div class={CanaryCss.redFull} />
          <button class={CanaryCss.greenButtonControl} onClick={.toggleCanaryOutlines}>XXXX</button>
        </div>
        <div class={CanaryCss.canaryMeta}>
          <span class={CanaryCss.canaryTitle}>10 · Control Box Parity</span>
          <span class={CanaryCss.canaryPassTag}>LIVE</span>
        </div>
        {showIf (!compact) <p class={CanaryCss.canaryFormula}>button appearance: none border-box 160×64 + Ahem</p>}
      </div>

      <div class={CanaryCss.canaryCard} data-outline={outline}>
        <div class={cx ["reftest-canary", CanaryCss.canaryStage]} data-canary-id="11-sticky-header">
          <div class={CanaryCss.redFull} />
          <div class={CanaryCss.stickyScroller}>
            <div class={CanaryCss.stickyPull} />
            <div class={CanaryCss.greenSticky} />
          </div>
        </div>
        <div class={CanaryCss.canaryMeta}>
          <span class={CanaryCss.canaryTitle}>11 · Sticky Header</span>
          <span class={CanaryCss.canaryPassTag}>LIVE</span>
        </div>
        {showIf (!compact) <p class={CanaryCss.canaryFormula}>flow y = −64px; position: sticky; top: 0 → pinned at y = 0 (160×64)</p>}
      </div>

      <div class={CanaryCss.canaryCard} data-outline={outline}>
        <div class={cx ["reftest-canary", CanaryCss.canaryStage]} data-canary-id="12-content-box">
          <div class={CanaryCss.redFull} />
          <div class={CanaryCss.greenContentBox} />
        </div>
        <div class={CanaryCss.canaryMeta}>
          <span class={CanaryCss.canaryTitle}>12 · Content-Box</span>
          <span class={CanaryCss.canaryPassTag}>LIVE</span>
        </div>
        {showIf (!compact) <p class={CanaryCss.canaryFormula}>content-box 112×24 + 2×16 / 2×12 padding + 2×8 border = 160×64</p>}
      </div>

      <div class={CanaryCss.canaryCard} data-outline={outline}>
        <div class={cx ["reftest-canary", CanaryCss.canaryStage]} data-canary-id="13-grid-auto-fit">
          <div class={CanaryCss.redAutoFitA} />
          <div class={CanaryCss.redAutoFitB} />
          <div class={CanaryCss.autoFitRow}>
            <div class={CanaryCss.greenAutoFitCell} />
            <div class={CanaryCss.greenAutoFitCell} />
          </div>
        </div>
        <div class={CanaryCss.canaryMeta}>
          <span class={CanaryCss.canaryTitle}>13 · Grid auto-fit</span>
          <span class={CanaryCss.canaryPassTag}>LIVE</span>
        </div>
        {showIf (!compact) <p class={CanaryCss.canaryFormula}>auto-fit minmax(48px, 1fr): 3 tracks, empty 3rd collapses → 76 + 8 + 76</p>}
      </div>

      <div class={CanaryCss.canaryCard} data-outline={outline}>
        <div class={cx ["reftest-canary", CanaryCss.canaryStage]} data-canary-id="14-svg-intrinsic">
          <div class={CanaryCss.redFull} />
          <svg viewBox="0 0 160 64" class={CanaryCss.greenSvgIntrinsic}>
            <path d="M0 0H160V64H0Z" fill="#16a34a" />
          </svg>
        </div>
        <div class={CanaryCss.canaryMeta}>
          <span class={CanaryCss.canaryTitle}>14 · SVG Intrinsic</span>
          <span class={CanaryCss.canaryPassTag}>LIVE</span>
        </div>
        {showIf (!compact) <p class={CanaryCss.canaryFormula}>width: 160px; height: auto + viewBox 0 0 160 64 → intrinsic 160×64</p>}
      </div>

      <div class={CanaryCss.canaryCard} data-outline={outline}>
        <div class={cx ["reftest-canary", CanaryCss.canaryStage]} data-canary-id="15-keyframes-forwards">
          <div class={CanaryCss.redFull} />
          <div class={CanaryCss.greenKeyframesForwards} />
        </div>
        <div class={CanaryCss.canaryMeta}>
          <span class={CanaryCss.canaryTitle}>15 · @keyframes Forwards</span>
          <span class={CanaryCss.canaryPassTag}>LIVE</span>
        </div>
        {showIf (!compact) <p class={CanaryCss.canaryFormula}>base translateX(−160px) → @keyframes to translateX(0) + fill-mode: forwards</p>}
      </div>

      <div class={CanaryCss.canaryCard} data-outline={outline}>
        <div class={cx ["reftest-canary", CanaryCss.canaryStage]} data-canary-id="16-virtual-row-slot">
          <div class={CanaryCss.redFull} />
          <div class={CanaryCss.slotCanvas}
               --offset-y={s!"-{canarySlot.topPx canarySlotStart}px"}
               --spacer-h={s!"{canarySlot.topPx canarySlotStart}px"}
               --spacer-b={s!"{canarySlot.bottomPx canarySlotStart}px"}>
            <div class={CanaryCss.slotSpacerTop} />
            {(canarySlot.visibleRows canarySlotStart).map fun i =>
              (<div key={i} class={CanaryCss.greenSlotRow} data-row={s!"{i + 1}"} /> : KeyedView GalleryEvent GalleryField)}
            <div class={CanaryCss.slotSpacerBottom} />
          </div>
        </div>
        <div class={CanaryCss.canaryMeta}>
          <span class={CanaryCss.canaryTitle}>16 · Virtual Row Slot</span>
          <span class={CanaryCss.canaryPassTag}>LIVE</span>
        </div>
        {showIf (!compact) <p class={CanaryCss.canaryFormula}>spacer 96px + 2 × 32px rows + 160px = 320px; viewport y 96..160</p>}
      </div>
    </div>
  </section>

end Views
