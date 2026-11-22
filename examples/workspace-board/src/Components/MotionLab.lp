import Domain.Motion
import UiKit.Badge
import_css MotionCss from "./MotionLab.css"
/-!
# `Components.MotionLab` — cross-target CSS Motion Lab

Showcases all three motion subsystems side-by-side on Web (`bundle.css` + Web Animations FLIP) and
Android (`bundle.lpcss` + `ValueAnimator`):
1. `FLIP identity` shared-identity FLIP layout grid (`Shuffle FLIP`, `Reverse`, `Rotate`, `Morph Grid`),
2. interactive 2D CSS `transform` & `cubic-bezier(0.22, 1, 0.36, 1)` transition stage,
3. live `@keyframes` (`lp-pulse`, `lp-float`, `lp-spin`) telemetry strip with pause/resume control.
-/
namespace Components
open LakeportStyle Domain.Motion UiKit

def MotionLab {E F : Type} (state : MotionState) (lift : MotionEvent → E) : StyledView E F :=
  <section class={MotionCss.lab}>
    <div class={MotionCss.telemetry}>
      <div class={MotionCss.telemetryGroup}>
        <span class={MotionCss.orbBadge}>
          <span class={MotionCss.pulseOrb} data-running={state.pulseLive} />
          <span>lp-pulse · 1.8s</span>
        </span>
        <span class={MotionCss.orbBadge}>
          <span class={MotionCss.floatOrb} data-running={state.pulseLive} />
          <span>lp-float · 2.4s</span>
        </span>
        <span class={MotionCss.orbBadge}>
          <span class={MotionCss.spinOrb} data-running={state.pulseLive} />
          <span>lp-spin · 4.2s</span>
        </span>
        <Badge label={if state.pulseLive then "Keyframes live" else "Keyframes paused"}
               tone={if state.pulseLive then "success" else "neutral"} dot={true} />
      </div>
      <button class={MotionCss.controlBtn} data-active={!state.pulseLive} onClick={lift .togglePulse}>
        {if state.pulseLive then "Pause Keyframes" else "Resume Keyframes"}
      </button>
    </div>

    <div class={MotionCss.columns}>
      <div class={MotionCss.panel}>
        <div class={MotionCss.panelHead}>
          <div>
            <p class={MotionCss.kicker}>Subsystem 01 · Shared Identity</p>
            <h2 class={MotionCss.panelTitle}>FLIP Layout Grid</h2>
            <p class={MotionCss.panelSub}>6 keyed FLIP identity tiles · {state.shuffles} choreographed transitions</p>
          </div>
          <Badge label={if state.wideGrid then "Featured 2-col" else "Compact grid"} tone="info" />
        </div>
        <div class={MotionCss.controls}>
          <button class={MotionCss.controlBtn} data-active={true} onClick={lift .shuffle}>Shuffle FLIP</button>
          <button class={MotionCss.controlBtn} onClick={lift .reverse}>Reverse</button>
          <button class={MotionCss.controlBtn} onClick={lift .rotate}>Rotate</button>
          <button class={MotionCss.controlBtn} data-active={state.wideGrid} onClick={lift .toggleGrid}>Morph Grid</button>
        </div>
        <div class={MotionCss.tileGrid} data-wide={state.wideGrid}>
          {state.tiles.map fun t =>
            (<div key={t.id} class={MotionCss.tile} flipId={s!"motion-tile-{t.id}"} data-accent={t.accent} data-wide={state.wideGrid && t.id == 1}>
              <div class={MotionCss.tileTop}>
                <span class={MotionCss.tileIndex}>0{t.id}</span>
                <span class={MotionCss.tileDot} data-accent={t.accent} />
              </div>
              <h3 class={MotionCss.tileTitle}>{t.title}</h3>
              <p class={MotionCss.tileSub}>{t.subtitle}</p>
            </div> : KeyedView E F)}
        </div>
      </div>

      <div class={MotionCss.panel}>
        <div class={MotionCss.panelHead}>
          <div>
            <p class={MotionCss.kicker}>Subsystem 02 · Spring Curves</p>
            <h2 class={MotionCss.panelTitle}>Transform &amp; Cubic-Bezier Stage</h2>
            <p class={MotionCss.panelSub}>cubic-bezier(0.22, 1, 0.36, 1) · 380ms transform + 280ms color</p>
          </div>
          <Badge label={state.preset.name} tone="accent" dot={true} />
        </div>
        <div class={MotionCss.controls}>
          {TransformPreset.all.map fun p =>
            (<button key={p.code} class={MotionCss.controlBtn} data-active={state.preset == p}
                    onClick={lift (.setPreset p)}>{p.name}</button> : KeyedView E F)}
        </div>
        <div class={MotionCss.stageArena}>
          <div class={MotionCss.stageCard} data-preset={state.preset.slug}>
            <span class={MotionCss.stageTag}>Preset · {state.preset.name}</span>
            <h3 class={MotionCss.stageTitle}>Hardware-Accelerated Surface</h3>
            <p class={MotionCss.stageFormula}>{state.preset.cssFormula}</p>
          </div>
        </div>
      </div>
    </div>
  </section>

end Components
