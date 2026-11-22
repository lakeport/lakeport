import GalleryData
import_css CtrlCss from "./ControlsAppearance.css"
/-!
# `Views.ControlsAppearance` — Category 12: `appearance: none` Form Control Parity (28 Oracle Cases)
-/
namespace Views
open LakeportStyle GalleryData

def ControlsAppearance (s : GalleryState) : StyledView GalleryEvent GalleryField :=
  let dis := s.controlDisabled
  <section class="section-card">
    <div class="section-head">
      <div>
        <p class="section-kicker">Category 12 · 28 Oracle Cases &amp; W3C Control Reftests</p>
        <h2 class={cx ["section-title", "ahem-toggle-target"]}>
          appearance: none &lt;button&gt;, &lt;input&gt;, &amp; &lt;textarea&gt; Cross-Engine Box Parity
        </h2>
        <p class="section-sub">
          Stripping UA chrome via appearance: none + box-sizing: border-box ensures form controls
          resolve identical pixel rects to plain &lt;div&gt; boxes across Chromium, Desktop, Android, and iOS.
        </p>
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <button class="btn-action" data-active={dis} onClick={.toggleControlDisabled}>
          {if dis then "State: :disabled ON" else "Toggle :disabled Pseudo-Class"}
        </button>
        <button class="btn-action" onClick={.resetControlTexts}>Reset Sample Text</button>
      </div>
    </div>

    <div class={CtrlCss.controlsGrid}>
      <div class={CtrlCss.formCol}>
        <span class={CtrlCss.fieldLabel}>Single-Line &lt;input&gt; (height: 42px · border-box)</span>
        <input class={CtrlCss.parityInput}
               label="Control parity sample input"
               placeholder="Type to test controlled input parity…"
               disabled={dis}
               value={s.controlSample}
               field={.controlSample} />

        <span class={CtrlCss.fieldLabel}>Multi-Line &lt;textarea&gt; (min-height: 92px · border-box)</span>
        <textarea class={CtrlCss.parityTextarea}
                  label="Control parity sample notes"
                  placeholder="Type multi-line notes…"
                  disabled={dis}
                  value={s.controlNotes}
                  field={.controlNotes} />
      </div>

      <div class={CtrlCss.formCol}>
        <span class={CtrlCss.fieldLabel}>appearance: none &lt;button&gt; (220 × 42px exact)</span>
        <button class={CtrlCss.parityButton}
                disabled={dis}
                onClick={.resetControlTexts}>
          Reset Control Values
        </button>

        <div class={CtrlCss.readoutBox}>
          Live Signal Mirror — Input ({s.controlSample.length} chars): {s.controlSample}
        </div>
        <div class={CtrlCss.readoutBox}>
          Textarea ({s.controlNotes.length} chars): {s.controlNotes}
        </div>
      </div>
    </div>
  </section>

end Views
