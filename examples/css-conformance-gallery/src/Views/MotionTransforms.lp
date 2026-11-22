import GalleryData
import_css MotionCss from "./MotionTransforms.css"
/-!
# `Views.MotionTransforms` — Keyed `FLIP identity` FLIP Choreography, 2D Transforms & `@keyframes`
-/
namespace Views
open LakeportStyle GalleryData

def FlipTileView (tid : Nat) : StyledView GalleryEvent GalleryField :=
  let t := lookupTileMeta tid
  <div class={MotionCss.flipTile}
       flipId={s!"gallery-tile-{t.id}"}
       data-accent={t.accent}>
    <span class={MotionCss.tileTitle}>#{t.id} · {t.title}</span>
    <span class={MotionCss.tileSpec}>{t.spec}</span>
  </div>

def MotionTransforms (s : GalleryState) : StyledView GalleryEvent GalleryField :=
  let tm := s.transformMode
  let live := s.keyframesLive
  <section class="section-card">
    <div class="section-head">
      <div>
        <p class="section-kicker">Motion &amp; Compositor Choreography</p>
        <h2 class={cx ["section-title", "ahem-toggle-target"]}>
          Keyed FLIP identity FLIP Reordering, 2D Transforms, &amp; @keyframes
        </h2>
        <p class="section-sub">
          Lakeport's Web and native runtimes measure FLIP identity pre/post commit rects and animate
          layout permutations smoothly alongside hardware-composited transforms.
        </p>
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <button class="btn-action" data-active={true} onClick={.shuffleFlipTiles}>Shuffle FLIP Order</button>
        <button class="btn-action" onClick={.reverseFlipTiles}>Reverse Order</button>
        <button class="btn-action" data-active={live} onClick={.toggleKeyframes}>
          {if live then "@keyframes: Running" else "@keyframes: Paused"}
        </button>
      </div>
    </div>

    <div class={MotionCss.flipGrid}>
      {s.flipOrder.map fun tid =>
        (<FlipTileView key={tid} tid={tid} /> : KeyedView GalleryEvent GalleryField)}
    </div>

    <div class={MotionCss.motionRow}>
      <div class={MotionCss.stageCard}>
        <span class="section-kicker">2D Transform Matrix Presets</span>
        <div class="flex flex-wrap items-center gap-2">
          {TransformMode.all.map fun m =>
            (<button key={m.code}
                     class="btn-action"
                     data-active={tm == m}
                     onClick={.setTransformMode m}>
              {m.label}
            </button> : KeyedView GalleryEvent GalleryField)}
        </div>
        <div class={MotionCss.transformTarget} data-mode={tm.slug}>
          {tm.formula}
        </div>
      </div>

      <div class={MotionCss.stageCard}>
        <span class="section-kicker">Declarative @keyframes Loops (app.css)</span>
        <div class={MotionCss.keyframeStrip}>
          <span class={MotionCss.pulseOrb} data-live={if live then "true" else "false"}>
            pulse-canary (scale + opacity)
          </span>
          <span class={MotionCss.slidePuck} data-live={if live then "true" else "false"}>
            slide-meter (translateX)
          </span>
        </div>
      </div>
    </div>
  </section>

end Views
