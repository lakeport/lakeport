import GalleryData
import_css MathCss from "./MathUnits.css"
/-!
# `Views.MathUnits` — Category 04: `calc()`, `min()`, `max()`, & `clamp()` Across Units (54 Cases)
-/
namespace Views
open LakeportStyle GalleryData

def MathUnits (s : GalleryState) : StyledView GalleryEvent GalleryField :=
  let st := s.mathStep
  let stepAttr := if st == 0 then "0" else if st == 2 then "2" else "1"
  <section class="section-card">
    <div class="section-head">
      <div>
        <p class="section-kicker">Category 04 · 54 Oracle Cases</p>
        <h2 class={cx ["section-title", "ahem-toggle-target"]}>
          CSS Math Functions: calc(), min(), max(), &amp; clamp()
        </h2>
        <p class="section-sub">
          Switch the reference container width (280px / 420px / 640px) to observe live percentage,
          rem, and pixel clamping transitions identically across browser and native layout engines.
        </p>
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <button class="btn-action" data-active={st == 0} onClick={.setMathStep 0}>Container 280px</button>
        <button class="btn-action" data-active={st == 1} onClick={.setMathStep 1}>Container 420px</button>
        <button class="btn-action" data-active={st == 2} onClick={.setMathStep 2}>Container 640px</button>
      </div>
    </div>

    <div class={MathCss.stageWrap}>
      <div class={MathCss.rulerContainer} data-step={stepAttr}>
        <div class={MathCss.barCalc}>calc(50% + 4rem)</div>
        <div class={MathCss.barMin}>min(85%, 260px)</div>
        <div class={MathCss.barMax}>max(40%, 180px)</div>
        <div class={MathCss.barClamp}>clamp(160px, calc(45% + 2rem), 320px)</div>
      </div>
    </div>
  </section>

end Views
