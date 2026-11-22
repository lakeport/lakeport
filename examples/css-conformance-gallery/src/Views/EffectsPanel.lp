import LakeportEffects
import GalleryData
import_css EffectsCss from "./EffectsPanel.css"
/-!
# `Views.EffectsPanel` — Interactive `LakeportEffects` Persistence & Host I/O Bar + Full Lab

Exercises the original typed `EffectReq` / `EffectResp` capabilities (`EFFECT_RESPONSE_ID = 5`,
`EffectReq.withFallbackCommandImage`):
- `kvSet` / `kvGet` / `kvDelete` persisting & restoring active route, filter query, theme, and Ahem mode
- `sleepMs` benchmark timer with live acknowledgement readout
- `clipboardWrite` exporting the JSON conformance summary
- `haptic` feedback (`HapticStyle` cycling + trigger)
- `httpGet` live status probe
-/
namespace Views
open LakeportStyle LakeportEffects GalleryData

def EffectsBar (s : GalleryState) : StyledView GalleryEvent GalleryField :=
  let fx := s.effects
  <section class={EffectsCss.bar} data-effects-bar="true">
    <div class={EffectsCss.barTop}>
      <div class={EffectsCss.barTitleRow}>
        <span class={EffectsCss.barKicker}>LakeportEffects · LPDT Epoch 1</span>
        <span class="pill-badge" data-tone="primary">
          Sent {fx.sentCount} · Acked {fx.ackCount} · nextId #{fx.idGen.nextId}
        </span>
        <span class={EffectsCss.barStatus}>{fx.lastReq}</span>
      </div>

      <div class={EffectsCss.barActions}>
        <button class="btn-action" data-effect-action="kv-save" onClick={.fxSaveSnapshot}>
          KV Save State
        </button>
        <button class="btn-action" data-effect-action="kv-load" onClick={.fxLoadSnapshot}>
          KV Restore
        </button>
        <button class="btn-action" data-effect-action="sleep-timer" onClick={.fxStartBenchmarkTimer}>
          Timer ({fx.timerMs}ms · {fx.timerRuns})
        </button>
        <button class="btn-action" data-effect-action="clipboard" onClick={.fxCopySummaryJson}>
          Copy JSON Summary
        </button>
        <button class="btn-action" data-effect-action="haptic" onClick={.fxTriggerHaptic}>
          Haptic ({fx.hapticStyle.asString})
        </button>
        <button class="btn-action" data-effect-action="http-probe" onClick={.fxProbeHttp}>
          HTTP Probe
        </button>
      </div>
    </div>
  </section>

def EffectsPanel (s : GalleryState) : StyledView GalleryEvent GalleryField :=
  let fx := s.effects
  <section class="section-card">
    <div class="section-head">
      <div>
        <p class="section-kicker">Typed Host Effects SDK · EFFECT_RESPONSE_ID = {EFFECT_RESPONSE_ID}</p>
        <h2 class="section-title">LakeportEffects Persistence, Timer, Clipboard, Haptics &amp; HTTP</h2>
        <p class="section-sub">
          Outbound EffectReq commands encode through EffectReq.withFallbackCommandImage (moduleEpoch = 1)
          and correlate monotonically via EffectIdGen (nextId = {fx.idGen.nextId}).
        </p>
      </div>
      <span class="pill-badge" data-tone="pass">
        Commands: {fx.sentCount} · Acks: {fx.ackCount}
      </span>
    </div>

    <div class={EffectsCss.monoReadout}>
      Last Outbound: {fx.lastReq} — Last Inbound: {fx.lastResp}
    </div>

    <div class={EffectsCss.effectsGrid}>
      <div class={EffectsCss.card}>
        <h3 class={EffectsCss.cardTitle}>01 · Key-Value State Persistence (kvSet / kvGet / kvDelete)</h3>
        <p class={EffectsCss.cardDesc}>
          Key: {kvStorageKey} · Snapshot: {encodeSnapshot s}
        </p>
        <div class={EffectsCss.monoReadout}>Status: {fx.kvStatus}</div>
        <div class="flex flex-wrap items-center gap-2">
          <button class="btn-action" data-active={true} onClick={.fxSaveSnapshot}>kvSet Snapshot</button>
          <button class="btn-action" onClick={.fxLoadSnapshot}>kvGet Restore</button>
          <button class="btn-action" onClick={.fxDeleteSnapshot}>kvDelete Clear</button>
        </div>
      </div>

      <div class={EffectsCss.card}>
        <h3 class={EffectsCss.cardTitle}>02 · Benchmark Timer (sleepMs → timerFired)</h3>
        <p class={EffectsCss.cardDesc}>
          Emits EffectReq.sleepMs and counts completed timer acknowledgements ({fx.timerRuns} completed).
        </p>
        <div class="flex flex-wrap items-center gap-2">
          <button class="btn-action" data-active={fx.timerMs == 80} onClick={.fxSetTimerMs 80}>80ms</button>
          <button class="btn-action" data-active={fx.timerMs == 120} onClick={.fxSetTimerMs 120}>120ms</button>
          <button class="btn-action" data-active={fx.timerMs == 250} onClick={.fxSetTimerMs 250}>250ms</button>
          <button class="btn-action" data-active={true} onClick={.fxStartBenchmarkTimer}>
            Run Benchmark Timer ({fx.timerMs}ms)
          </button>
        </div>
      </div>

      <div class={EffectsCss.card}>
        <h3 class={EffectsCss.cardTitle}>03 · Clipboard Export &amp; Tactile Haptics</h3>
        <p class={EffectsCss.cardDesc}>
          Copies deterministic JSON conformance summary &amp; dispatches typed HapticStyle ({fx.hapticStyle.asString}).
        </p>
        <div class={EffectsCss.monoReadout}>
          Clipboard: {fx.clipboardStatus} · Haptic Acks: {fx.hapticCount}
        </div>
        <div class="flex flex-wrap items-center gap-2">
          <button class="btn-action" data-active={true} onClick={.fxCopySummaryJson}>clipboardWrite JSON</button>
          <button class="btn-action" onClick={.fxCycleHapticStyle}>Style: {fx.hapticStyle.asString}</button>
          <button class="btn-action" onClick={.fxTriggerHaptic}>Trigger Haptic</button>
        </div>
      </div>

      <div class={EffectsCss.card}>
        <h3 class={EffectsCss.cardTitle}>04 · HTTP Probe (EffectReq.httpGet → httpResult)</h3>
        <p class={EffectsCss.cardDesc}>
          Dispatches typed HTTP GET probe and displays inbound status / payload telemetry.
        </p>
        <div class="flex flex-wrap items-center gap-2">
          <input class={EffectsCss.urlInput}
                 label="HTTP probe URL"
                 placeholder="/index.html"
                 value={fx.httpUrl}
                 field={.httpProbeUrl} />
          <button class="btn-action" data-active={true} onClick={.fxProbeHttp}>Send httpGet</button>
        </div>
        <div class={EffectsCss.monoReadout}>HTTP Probe: {fx.httpStatus}</div>
      </div>
    </div>
  </section>

end Views
