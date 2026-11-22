import GalleryData
import_css BoxCss from "./BoxSizingAspect.css"
/-!
# `Views.BoxSizingAspect` — Category 07: Box Sizing & Aspect Ratio (48 Oracle Cases)
-/
namespace Views
open LakeportStyle GalleryData

def BoxSizingAspect (s : GalleryState) : StyledView GalleryEvent GalleryField :=
  let cbox := s.contentBoxMode
  let ratio := s.aspectPreset
  <section class="section-card">
    <div class="section-head">
      <div>
        <p class="section-kicker">Category 07 · 48 Oracle Cases</p>
        <h2 class={cx ["section-title", "ahem-toggle-target"]}>
          Box Model Geometry (border-box vs content-box) &amp; Intrinsic aspect-ratio
        </h2>
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <button class="btn-action" data-active={cbox} onClick={.toggleBoxSizing}>
          box-sizing: {if cbox then "content-box (244px outer)" else "border-box (200px outer)"}
        </button>
        {AspectPreset.all.map fun a =>
          (<button key={a.code}
                   class="btn-action"
                   data-active={ratio == a}
                   onClick={.setAspectPreset a}>
            {a.label}
          </button> : KeyedView GalleryEvent GalleryField)}
      </div>
    </div>

    <div class={BoxCss.gridTwo}>
      <div class={BoxCss.panel}>
        <span class="section-kicker">width: 200px · padding: 16px · border: 6px</span>
        <div class={BoxCss.boxSpecimen} data-sizing={if cbox then "content-box" else "border-box"}>
          {if cbox
           then "content-box → 200 + 32 + 12 = 244px outer width"
           else "border-box → exact 200px outer width (156px content)"}
        </div>
      </div>

      <div class={BoxCss.panel}>
        <span class="section-kicker">width: 224px · aspect-ratio: {ratio.label} · max-height: 200px</span>
        <div class={BoxCss.aspectFrame} data-ratio={ratio.slug}>
          <span>aspect-ratio: {ratio.label}</span>
          <span>
            {match ratio with
             | .widescreen => "224 × 126 px"
             | .classic => "224 × 168 px"
             | .square => "224 × 200 px (clamped by max-height: 200px)"}
          </span>
        </div>
      </div>
    </div>
  </section>

end Views
