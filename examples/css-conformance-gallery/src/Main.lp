import LakeportRouter
import LakeportEffects
import Routes
import GalleryData
import Views.Header
import Views.Overview
import Views.CascadeSpec
import Views.MathUnits
import Views.FlexboxSuite
import Views.GridSuite
import Views.BoxSizingAspect
import Views.PositionZIndex
import Views.TypographyAhem
import Views.PseudoDecorations
import Views.MotionTransforms
import Views.ControlsAppearance
import Views.ReftestCanaries
import Views.InteractionsLab
import Views.EffectsPanel
import Domain.Interactions
/-!
# `Main` — Lakeport CSS Conformance Gallery Entry Point

Wires all 14 typed `GalleryRoute` views (`LawfulUrlCodec`), the responsive `DrawerShell` &
`RouterShell` (`LakeportRouter`), and typed host effects (`LakeportEffects`: `EffectIdGen`,
`encodeEffectReqBytes`, `decodeEffectNamed?` on
`EFFECT_RESPONSE_ID = 5`), and inbound
pointer drag-and-drop (`Named.dragDropId = 2`, payload `(dragPayloadId, dropZoneId)`) decoded into
`Msg.dropped` and applied by the pure `Domain.dropOnZone`.

Zero `sorry`, zero `Float`, zero `Std.*` / `Lean.*` / `Lake.*` imports.
-/
namespace Main
open Lakeport.Signals LakeportStyle LakeportRouter LakeportEffects Routes GalleryData Views Domain
open Lakeport.DataCodec (Bytes)

abbrev GV := StyledView GalleryEvent GalleryField

/-! ## Outbound `LakeportEffects` Dispatch Helpers -/

def emitEffect (s : GalleryState) (req : EffectReq) (idGen' : EffectIdGen) (summary : String) :
    GalleryState × List EffectReq :=
  let fx := s.effects
  let fx' : EffectsState := {
    fx with
    idGen := idGen'
    sentCount := fx.sentCount + 1
    lastReq := summary
  }
  ({ s with effects := fx', commitRev := s.commitRev + 1 }, [req])

def applyGalleryEvent (s : GalleryState) : GalleryEvent → GalleryState × List EffectReq
  | .goTo r =>
    ({ s with router := navigateGalleryRoute (s.router.setDrawer false) r }, [])
  | .toggleDrawer =>
    ({ s with router := s.router.toggleDrawer }, [])
  | .closeDrawer =>
    ({ s with router := s.router.setDrawer false }, [])
  | .stepBack =>
    ({ s with router := s.router.applyBack }, [])
  | .cycleTheme =>
    ({ s with theme := s.theme.next }, [])
  | .toggleAhemMode =>
    ({ s with ahemMode := !s.ahemMode }, [])
  | .clearSearch =>
    ({ s with searchQuery := "" }, [])
  | .toggleCascadeImportant =>
    ({ s with cascadeImportant := !s.cascadeImportant }, [])
  | .setMathStep step =>
    ({ s with mathStep := step }, [])
  | .setFlexJustify j =>
    ({ s with flexJustify := j }, [])
  | .toggleFlexDirection =>
    ({ s with flexColumn := !s.flexColumn }, [])
  | .setGridFlow g =>
    ({ s with gridFlow := g }, [])
  | .toggleBoxSizing =>
    ({ s with contentBoxMode := !s.contentBoxMode }, [])
  | .setAspectPreset a =>
    ({ s with aspectPreset := a }, [])
  | .toggleZOrder =>
    ({ s with zFrontSwapped := !s.zFrontSwapped }, [])
  | .setAhemFontPx px =>
    ({ s with ahemFontPx := px }, [])
  | .togglePseudoGlow =>
    ({ s with pseudoGlow := !s.pseudoGlow }, [])
  | .shuffleFlipTiles =>
    ({ s with flipOrder := shuffleList s.flipOrder }, [])
  | .reverseFlipTiles =>
    ({ s with flipOrder := s.flipOrder.reverse }, [])
  | .setTransformMode m =>
    ({ s with transformMode := m }, [])
  | .toggleKeyframes =>
    ({ s with keyframesLive := !s.keyframesLive }, [])
  | .toggleControlDisabled =>
    ({ s with controlDisabled := !s.controlDisabled }, [])
  | .resetControlTexts =>
    ({ s with
       controlSample := "Lakeport appearance:none parity"
       controlNotes := "Identical border-box metrics across Web, Desktop, Android, and iOS." }, [])
  | .toggleCanaryOutlines =>
    ({ s with canaryOutlines := !s.canaryOutlines }, [])
  | .dndReset =>
    ({ s with dnd := DndState.initial }, [])
  | .dndAdvance itemId =>
    ({ s with dnd := advanceItem s.dnd itemId }, [])
  | .vtJump row =>
    ({ s with vtStart := jumpStart row }, [])
  | .vtPagePrev =>
    ({ s with vtStart := pageStart s.vtStart false }, [])
  | .vtPageNext =>
    ({ s with vtStart := pageStart s.vtStart true }, [])
  | .fxSaveSnapshot =>
    let snap := encodeSnapshot s
    let (req, g') := s.effects.idGen.kvSet kvStorageKey snap
    let s1 := { s with effects := { s.effects with kvLastValue := snap, kvStatus := s!"Saving #{req.reqId}…" } }
    emitEffect s1 req g' s!"kvSet(#{req.reqId}, {kvStorageKey})"
  | .fxLoadSnapshot =>
    let (req, g') := s.effects.idGen.kvGet kvStorageKey
    emitEffect s req g' s!"kvGet(#{req.reqId}, {kvStorageKey})"
  | .fxDeleteSnapshot =>
    let (req, g') := s.effects.idGen.kvDelete kvStorageKey
    emitEffect s req g' s!"kvDelete(#{req.reqId}, {kvStorageKey})"
  | .fxStartBenchmarkTimer =>
    let ms := s.effects.timerMs
    let (req, g') := s.effects.idGen.sleepMs ms
    let s1 := { s with effects := { s.effects with timerInFlight := some req.reqId } }
    emitEffect s1 req g' s!"sleepMs(#{req.reqId}, {ms}ms)"
  | .fxSetTimerMs ms =>
    ({ s with effects := { s.effects with timerMs := ms } }, [])
  | .fxCopySummaryJson =>
    let payload := conformanceSummaryJson s
    let (req, g') := s.effects.idGen.clipboardWrite payload
    let s1 := { s with effects := { s.effects with clipboardStatus := s!"Dispatching #{req.reqId} ({payload.length}B)…" } }
    emitEffect s1 req g' s!"clipboardWrite(#{req.reqId}, {payload.length} bytes)"
  | .fxTriggerHaptic =>
    let st := s.effects.hapticStyle
    let (req, g') := s.effects.idGen.haptic st
    emitEffect s req g' s!"haptic(#{req.reqId}, {st.asString})"
  | .fxCycleHapticStyle =>
    ({ s with effects := { s.effects with hapticStyle := nextHapticStyle s.effects.hapticStyle } }, [])
  | .fxProbeHttp =>
    let url := s.effects.httpUrl
    let (req, g') := s.effects.idGen.httpGet url
    let s1 := { s with effects := { s.effects with httpStatus := s!"GET {url} (req #{req.reqId})…" } }
    emitEffect s1 req g' s!"httpGet(#{req.reqId}, {url})"

def applyGalleryEdit (s : GalleryState) (f : GalleryField) (text : String) :
    Option (GalleryState × List EffectReq) :=
  match f with
  | .search => some ({ s with searchQuery := text }, [])
  | .controlSample => some ({ s with controlSample := text }, [])
  | .controlNotes => some ({ s with controlNotes := text }, [])
  | .httpProbeUrl => some ({ s with effects := { s.effects with httpUrl := text } }, [])

/-! ## Inbound Host Responses (`EFFECT_RESPONSE_ID = 5` & `LakeportRouter`) -/

inductive Msg where
  | effectResp (resp : EffectResp)
  | dropped (itemId zone : Nat)
  | router (msg : RouterMsg)

def applyEffectResp (s : GalleryState) (resp : EffectResp) : GalleryState :=
  let fx := s.effects
  let baseFx := { fx with ackCount := fx.ackCount + 1 }
  match resp with
  | .httpResult reqId status body =>
    { s with effects := {
        baseFx with
        lastResp := s!"httpResult(#{reqId}, status={status}, {body.length}B)"
        httpStatus := s!"HTTP {status} · {body.length} bytes (#{reqId})" } }
  | .kvValue reqId (.ok (some val)) =>
      let sRestored := applyDecodedSnapshot s val
      { sRestored with effects := {
          baseFx with
          lastResp := s!"kvValue(#{reqId}, found=true)"
          kvLastValue := val
          kvStatus := s!"Restored snapshot (#{reqId}): {val}" } }
  | .kvValue reqId (.ok none) =>
      { s with effects := {
          baseFx with
          lastResp := s!"kvValue(#{reqId}, found=false)"
          kvStatus := s!"No stored value for key (#{reqId})" } }
  | .kvAck reqId key (.ok ()) =>
    { s with effects := {
        baseFx with
        lastResp := s!"kvAck(#{reqId}, {key})"
        kvStatus := s!"Storage API accepted {key} (ack #{reqId})" } }
  | .timerFired reqId =>
    { s with effects := {
        baseFx with
        lastResp := s!"timerFired(#{reqId})"
        timerRuns := fx.timerRuns + 1
        timerInFlight := none } }
  | .clipboardAck reqId (.ok ()) =>
    { s with effects := {
        baseFx with
        lastResp := s!"clipboardAck(#{reqId})"
        clipboardStatus := s!"Clipboard API accepted JSON summary (ack #{reqId})" } }
  | .hapticAck reqId (.ok ()) =>
    { s with effects := {
        baseFx with
        lastResp := s!"hapticAck(#{reqId})"
        hapticCount := fx.hapticCount + 1 } }
  | .kvValue reqId (.error e) | .kvAck reqId _ (.error e) =>
    { s with effects := { baseFx with kvStatus := s!"Storage refused (#{reqId}): {repr e}" } }
  | .clipboardAck reqId (.error e) =>
    { s with effects := { baseFx with clipboardStatus := s!"Clipboard refused (#{reqId}): {repr e}" } }
  | .hapticAck reqId (.error e) =>
    { s with effects := { baseFx with lastResp := s!"Haptic refused (#{reqId}): {repr e}" } }
  -- The gallery does not issue these effects. Do not count unsolicited stream
  -- events or plugin results as acknowledgements of its controls.
  | .wsOpened _ _ | .wsMessage _ _ _ | .wsSent _ _ | .wsClosed _ _ _
  | .httpResponse _ _ _ _ | .httpStreamChunk _ _ _ | .httpStreamEnd _ _ _
  | .httpCancelled _ _ | .wsBinary _ _ _ | .pluginResult _ _
  | .pluginError _ _ _ | .pluginEvent _ _ _ => s

def decodeNamed (id : Nat) (bytes : Bytes) : Except InboundError Msg :=
  match decodeEffectNamed? id bytes with
  | some res => res.map Msg.effectResp
  | none =>
    if id == Named.dragDropId then
      (Named.decodeDragDrop bytes).map fun p => Msg.dropped p.1 p.2
    else
      match decodeRouterNamed? id bytes with
      | some r => r.map Msg.router
      | none => .error (.codec .badTag)

/-! ## Route View Switch & Shell -/

def activeRouteView (s : GalleryState) : GV :=
  match s.router.activeRoute with
  | .overview => Overview s
  | .cascade => CascadeSpec s
  | .mathUnits => MathUnits s
  | .flexbox => FlexboxSuite s
  | .grid => GridSuite s
  | .boxAspect => BoxSizingAspect s
  | .positionZ => PositionZIndex s
  | .typography => TypographyAhem s
  | .pseudoDecor => PseudoDecorations s
  | .motion => MotionTransforms s
  | .controls => ControlsAppearance s
  | .canaries => ReftestCanaries s false
  | .interactions => InteractionsLab s
  | .effects => EffectsPanel s

def drawerItems (s : GalleryState) : List (TabItem GalleryEvent) :=
  GalleryRoute.all.map fun r =>
    { key := r.code
      label := r.label
      badge := some (routeCodec.formatPath r)
      active := s.router.activeRoute == r
      onPress := .goTo r }

def appView (s : GalleryState) : GV :=
  <RouterShell url={s.router.currentUrl routeCodec} canBack={s.router.canGoBack}>
    <div class="gallery-shell"
         data-theme={s.theme.attrVal}
         data-ahem={if s.ahemMode then "true" else "false"}>
      <Header s={s} />
      <main class="gallery-workspace">
        <EffectsBar s={s} />
        {activeRouteView s}
      </main>
      <footer class="gallery-footer">
        <span>Lakeport CSS Conformance Gallery · {suiteCaseLabel}-Case Suite · {targetCount} Native &amp; Web Targets · LawfulUrlCodec ✓</span>
        <span>Zero Float Wasm32 · Deterministic 1000-upem Ahem · LakeportEffects Epoch 1</span>
      </footer>
      {showIf s.router.drawerOpen
        <DrawerShell title="CSS Conformance Sections"
                     subtitle={s!"Active: {s.router.currentUrl routeCodec}"}
                     onClose={.closeDrawer}
                     items={drawerItems s}
                     footerNote="14 Deep-Linked Routes · Verified LawfulUrlCodec" />}
    </div>
  </RouterShell>

def applyNavigateUrl (s : GalleryState) (url : String) : GalleryState :=
  match parseLocation url with
  | some l => { s with router := (navigateGalleryRoute (s.router.setDrawer false) l.route).withLocation l }
  | none => s

def app : StyledApp GalleryState Msg GalleryEvent GalleryField EffectReq where
  initial := fun _ => initialState
  view := appView
  handleEvent := fun s handler _ => some (applyGalleryEvent s handler)
  edit := applyGalleryEdit
  message := fun s m =>
    match m with
    | .effectResp resp => (applyEffectResp s resp, [])
    | .dropped itemId zone => ({ s with dnd := dropOnZone s.dnd itemId zone }, [])
    | .router (.navigate url) => (applyNavigateUrl s url, [])
    | .router .back => ({ s with router := s.router.applyBack }, [])
  decodeNamed := decodeNamed
  commandImage := fun _ req => (encodeEffectReqBytes req).mapError .codec
  appCommit := fun s => s.commitRev
  descriptor := "css-conformance-gallery/1"

end Main
