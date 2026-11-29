import LakeportStyle.StyledView
import LakeportStyle.Reactive
import LakeportWeb.Entry2.Root
import LakeportWeb.Session2.App
import Lakeport.Producer.AppAdapter
import LakeportDataCodec.Payload
/-!
# `LakeportStyle.App` — one record for a styled Lakeport application

`StyledApp D Msg E F C` bundles what an app author writes (initial state, styled view, transitions,
codecs) and builds the concrete `Session2.Spec` used by the generic Entry2 production root in the
same shape as the accepted Workspace Board root (`experiments/taskboard-demo-v1`): a direct
`ProducerNeutral.Interface` over the app state in coordinator mode, accepted presses/edits/messages,
deferred drains, `Session2.App.unready`, profile `⟨⟨4,512⟩,⟨4,512⟩⟩`, fuel 64.

`create` / `step` are exported by the generated root as `lakeport_create` /
`lakeport_step`, behind the per-instance C runtime ABI.

`Named` holds the standard inbound named-message codecs:
* `dragDropId = 2` (Doc 136 §1.2): DataCodec payload, module epoch 0, code `.prod .nat .nat`
  (the DataCode of a pair — Doc 136 writes `.pair .nat .nat`), term
  `.pair (.nat dragPayloadId) (.nat dropZoneId)`.
* Nat payloads (code `.nat`) for acknowledgement messages and Nat command images.
-/
namespace LakeportStyle
open Lakeport Lakeport.Signals Lakeport.Web Lakeport.Web.Entry2
open Lakeport.DataCodec (Limits Bytes)

/-- Transition metadata type alias for `StyledApp` (`Producer.AppAdapter.Metadata`). -/
abbrev Meta := Producer.AppAdapter.Metadata
/-- Producer refusal type alias (`Producer.Refusal`). -/
abbrev Refusal := Producer.Refusal
/-- Command encoding error type alias (`Producer.CommandBytes.EncodeError`). -/
abbrev CommandError := Producer.CommandBytes.EncodeError
/-- Inbound named-message decode error type alias (`Session2.App.InboundError`). -/
abbrev InboundError := Session2.App.InboundError

/-- Top-level styled Lakeport application record wiring domain state `D`, inbound messages `Msg`,
    element event handlers `E`, text input fields `F`, and outbound commands `C` into Entry2. -/
structure StyledApp (D Msg E F C : Type) where
  /-- Construct the initial application state `D`. -/
  initial : Unit → D
  /-- Pure view projection from state `D` to a checked `StyledView E F`. -/
  view : D → StyledView E F
  /-- A subscribed element event, including its typed host payload. Commands are
      held until the host acknowledges the resulting presentation. -/
  handleEvent : D → E → ViewApi.ElementEvent → Option (D × List C)
  /-- Text edit; `none` ignores the edit (no commit). -/
  edit : D → F → String → Option (D × List C)
  /-- Inbound named message (already decoded by `decodeNamed`). -/
  message : D → Msg → D × List C
  /-- Decode an inbound named message `(messageId, payloadBytes)` into `Msg`. -/
  decodeNamed : Nat → Bytes → Except InboundError Msg
  /-- The assigned delivery identity is available before command encoding. -/
  commandImage : Lakeport.Host.Protocol.CommandId → C → Except CommandError Bytes
  /-- Monotonic application commit counter derived from state `D`. -/
  appCommit : D → Nat
  /-- UTF-8 application descriptor string (e.g. `"my-app/1"`). -/
  descriptor : String
  /-- Host epoch `(owner, lifetime, reload)` expected on wire frames. -/
  hostEpoch : Wire.Request.HostEpoch Nat := ⟨42, 1, 1⟩
  /-- Maximum view node count admitted in a rendered frame (default `65536`). -/
  nodeCapacity : Nat := 65536
  /-- Per-step command batch limits (`Session2.Profile`: `input` and `drain` `BatchBounds`).
      Exceeding `maxCount` rejects with `commandTooMany`; exceeding `maxTotalBytes` rejects with
      `commandTotalTooLarge`. Override this field when emitting effect payloads or batches larger than the default cap. -/
  profile : Session2.Profile := ⟨⟨4, 512⟩, ⟨4, 512⟩⟩
  /-- Maximum internal drain iterations per step (default `64`). -/
  fuel : Nat := 64

/-- Runtime Entry2 context type alias for a `StyledApp`. -/
abbrev Ctx (D Msg E F C : Type) := Entry2.Context D Msg Meta Refusal CommandError InboundError E F C

namespace StyledApp
variable {D Msg E F C : Type} (app : StyledApp D Msg E F C)

/-- The application fixes the domain and message types of its runtime context.
    This type projection adds no runtime application argument to `step`. -/
abbrev Context (_app : StyledApp D Msg E F C) := Ctx D Msg E F C

/-- Private handler and field values stay typed inside the checked semantic tree. -/
def render (d : D) : ViewApi.CheckedView E F := app.view d

/-- Build an accepted `ProducerNeutral.Decision` committing `(nextState, cmds)`. -/
def accepted (r : D × List C) : ProducerNeutral.Decision D C Meta Refusal :=
  .accepted r.1 r.2 ⟨.external, none⟩ true

/-- Build a no-commit `ProducerNeutral.Decision` indicating an ignored event or edit. -/
def ignored : ProducerNeutral.Decision D C Meta Refusal := .consumedNoCommit ⟨.rejected, none⟩

/-- Dispatch one `ProducerNeutral.Input` (`event`, `edit`, or `message`) through `app`. -/
def prepare (s : D) : ProducerNeutral.Input E F Msg → Nat → ProducerNeutral.Decision D C Meta Refusal
  | .event event payload, _ =>
    match app.handleEvent s event payload with
    | some next => accepted next
    | none => ignored
  | .edit field text, _ =>
    match app.edit s field text with
    | some r => accepted r
    | none => ignored
  | .message m, _ => accepted (app.message s m)

/-- Construct the `ProducerNeutral.Interface` backing `app.spec`. -/
def producer : ProducerNeutral.Interface D E F C Msg Meta Refusal where
  view := app.render
  readiness := fun _ => .acceptExternal
  prepare := app.prepare
  drain := fun _ _ => .notConsumed .deferred

/-- Lower `app` into the concrete `Session2.Spec` executed by the Entry2 runtime. -/
def spec : Session2.Spec D Msg Meta Refusal CommandError InboundError E F C where
  producer := app.producer
  unready := Session2.App.unready
  emptyDrain := .deferred
  consumedCause := fun _ => .denied
  commandImage := app.commandImage
  decodeNamed := app.decodeNamed
  fuel := app.fuel
  profile := app.profile
  mode := .coordinator
  appCommit := fun s => ⟨app.appCommit s⟩
  descriptor := app.descriptor.toUTF8.data.toList

/-- Initial context for the generated `lakeport_create` export. -/
def create (_ : Unit) : Except InitStage (Ctx D Msg E F C) :=
  Root.contextWith (.ok app.spec : Except Unit (Session2.Spec D Msg Meta Refusal CommandError InboundError E F C))
    (fun _ => (.ok (app.initial ()) : Except Unit D))
    (fun spec domain => ⟨spec, .pending ⟨app.hostEpoch, app.nodeCapacity, domain⟩⟩)

/-- One Entry2 admission of the complete semantic frame. -/
def step (ctx : Ctx D Msg E F C) (req : ByteArray) (publicCap heldCap : UInt32) : Stepped (Ctx D Msg E F C) :=
  Root.stepWith Entry2.appAdapter ctx req publicCap heldCap

theorem render_tree (d : D) :
    (app.render d).tree = (app.view d).tree := rfl

end StyledApp

/-! ## Standard named messages and command images -/

namespace Named

/-- Payload limits ⟨maxBytes, maxDepth, maxNatBytes⟩ (as the accepted Workspace Board root). -/
def limits : Limits := ⟨512, 32, 16, by decide⟩

/-- Doc 136 §1.2 drag-and-drop message id. -/
def dragDropId : Nat := 2

/-- LPDT `DataCode` for drag-and-drop named messages (`.prod .nat .nat`). -/
def dragDropCode : DataCode := .prod .nat .nat

/-- Build a drag-and-drop `Signals.Term` pairing `payload` and `zone`. -/
def dragDropTerm (payload zone : Nat) : Term := .pair (.nat payload) (.nat zone)

/-- Encode a drag-and-drop payload `(payload, zone)` into LPDT wire bytes (`moduleEpoch = 0`). -/
def encodeDragDrop (payload zone : Nat) : Except DataCodec.Error Bytes :=
  DataCodec.encodePayload limits ⟨0, dragDropCode, dragDropTerm payload zone⟩

/-- `(dragPayloadId, dropZoneId)` of a drag-and-drop message body. -/
def decodeDragDrop (bytes : Bytes) : Except InboundError (Nat × Nat) := do
  let p ← (DataCodec.decodePayload limits bytes).mapError .codec
  if p.moduleEpoch != 0 then throw .wrongModuleEpoch
  match p.code, p.term with
  | .prod .nat .nat, .pair (.nat a) (.nat b) => pure (a, b)
  | _, _ => throw (.codec .badTag)

/-- Encode a single `Nat` into LPDT wire bytes (`moduleEpoch = 0`, `Named.limits`). -/
def encodeNat (n : Nat) : Except DataCodec.Error Bytes := DataCodec.encodePayload limits ⟨0, .nat, .nat n⟩

/-- Decode a single `Nat` from LPDT wire bytes (`moduleEpoch = 0`, `Named.limits`). -/
def decodeNat (bytes : Bytes) : Except InboundError Nat := do
  let p ← (DataCodec.decodePayload limits bytes).mapError .codec
  if p.moduleEpoch != 0 then throw .wrongModuleEpoch
  match p.code, p.term with
  | .nat, .nat n => pure n
  | _, _ => throw (.codec .badTag)

/-- Command image for `.nat n` commands (DataCodec payload, module epoch 0). -/
def natCommandImage : Term → Except CommandError Bytes
  | .nat n => (encodeNat n).mapError .codec
  | _ => .error .notCommand

end Named

/-! ## Incremental Reactive / Memoized Production Applications -/

/-- Production reactive/memoized `StyledApp` builder.
    Instead of recomputing the full `StyledView` tree on every tick, `ReactiveStyledApp`
    projects a `DecidableEq` view slice `S`, caches the rendered `StyledView` in a
    kernel-proved `MemoCell` alongside component-local slots (`ComponentStore`),
    lifecycle hook reconciliation (`LifecycleIntent`), synchronous `LayoutChannel`,
    and subtree `ErrorBoundary` states.

    `toStyledApp` compiles directly into the standard Entry2 `StyledApp` runtime with
    kernel-proved observational equivalence (`toStyledApp_render_eq_full`) to full re-render. -/
structure ReactiveStyledApp (D S LocalS Msg E F C : Type) [DecidableEq S] where
  initial : Unit → D
  project : D → S
  renderSlice : S → StyledView E F
  handleEvent : D → E → ViewApi.ElementEvent → Option (D × List C)
  edit : D → F → String → Option (D × List C)
  message : D → Msg → D × List C
  decodeNamed : Nat → Bytes → Except InboundError Msg
  commandImage : Lakeport.Host.Protocol.CommandId → C → Except CommandError Bytes
  appCommit : D → Nat
  descriptor : String
  hostEpoch : Wire.Request.HostEpoch Nat := ⟨42, 1, 1⟩
  nodeCapacity : Nat := 65536
  profile : Session2.Profile := ⟨⟨4, 512⟩, ⟨4, 512⟩⟩
  fuel : Nat := 64

namespace ReactiveStyledApp

variable {D S LocalS Msg E F C : Type} [DecidableEq S]

/-- State type of a `ReactiveStyledApp` wrapping domain state `D` and memoized view cache. -/
abbrev State (app : ReactiveStyledApp D S LocalS Msg E F C) :=
  ReactiveViewState D S LocalS E F app.project app.renderSlice

/-- Lower a `ReactiveStyledApp` into a production Entry2 `StyledApp` whose `view`
    is an `O(1)` cached `MemoCell` projection and whose transitions reuse cached
    views whenever `project d` is unchanged. -/
def toStyledApp (app : ReactiveStyledApp D S LocalS Msg E F C) :
    StyledApp (app.State) Msg E F C where
  initial := fun u => ReactiveViewState.init app.project app.renderSlice (app.initial u)
  view := ReactiveViewState.view
  handleEvent := fun st ev payload =>
    (app.handleEvent st.domain ev payload).map fun (d', cmds) => (st.transition d', cmds)
  edit := fun st fld text =>
    (app.edit st.domain fld text).map fun (d', cmds) => (st.transition d', cmds)
  message := fun st msg =>
    let (d', cmds) := app.message st.domain msg
    (st.transition d', cmds)
  decodeNamed := app.decodeNamed
  commandImage := app.commandImage
  appCommit := fun st => app.appCommit st.domain
  descriptor := app.descriptor
  hostEpoch := app.hostEpoch
  nodeCapacity := app.nodeCapacity
  profile := app.profile
  fuel := app.fuel

/-- Unmemoized reference full-re-render `StyledApp` for observational equivalence proofs. -/
def fullStyledApp (app : ReactiveStyledApp D S LocalS Msg E F C) : StyledApp D Msg E F C where
  initial := app.initial
  view := fun d => app.renderSlice (app.project d)
  handleEvent := app.handleEvent
  edit := app.edit
  message := app.message
  decodeNamed := app.decodeNamed
  commandImage := app.commandImage
  appCommit := app.appCommit
  descriptor := app.descriptor
  hostEpoch := app.hostEpoch
  nodeCapacity := app.nodeCapacity
  profile := app.profile
  fuel := app.fuel

/-- Initial Entry2 context for the memoized reactive app. -/
def create (app : ReactiveStyledApp D S LocalS Msg E F C) (u : Unit) :
    Except InitStage (Ctx (app.State) Msg E F C) :=
  app.toStyledApp.create u

/-- Observational equivalence: rendering from the memoized `ReactiveStyledApp` is
    identical (`=`) to full re-render on every reachable state. -/
theorem toStyledApp_render_eq_full (app : ReactiveStyledApp D S LocalS Msg E F C)
    (st : app.State) :
    app.toStyledApp.render st = app.fullStyledApp.render st.domain :=
  ReactiveViewState.view_eq_fullRender st

theorem toStyledApp_init_render_eq_full (app : ReactiveStyledApp D S LocalS Msg E F C) (u : Unit) :
    app.toStyledApp.render (app.toStyledApp.initial u) =
      app.fullStyledApp.render (app.fullStyledApp.initial u) :=
  toStyledApp_render_eq_full app (app.toStyledApp.initial u)

/-- On an event transition whose projected view slice is unchanged, the memoized
    `StyledApp` reuses `st.cachedView` pointer-identically with zero re-renders
    and zero lifecycle churn. -/
theorem toStyledApp_handleEvent_hit_reuses_view (app : ReactiveStyledApp D S LocalS Msg E F C)
    (st : app.State) (ev : E) (payload : ViewApi.ElementEvent)
    (d' : D) (cmds : List C)
    (hstep : app.handleEvent st.domain ev payload = some (d', cmds))
    (hslice : app.project d' = app.project st.domain) :
    ∃ st', app.toStyledApp.handleEvent st ev payload = some (st', cmds) ∧
      st'.domain = d' ∧
      st'.cachedView = st.cachedView ∧
      st'.recomputeCount = st.recomputeCount ∧
      st'.pendingLifecycle = [] := by
  refine ⟨st.transition d', ?_, ?_, ?_⟩
  · simp [toStyledApp, hstep]
  · exact ReactiveViewState.transition_domain st d' st.components st.layout st.boundaries
  · exact ReactiveViewState.transition_cache_hit st d' hslice

end ReactiveStyledApp

/-- Production two-level keyed-list incremental `StyledApp` backed by `MemoKeyedList`
    so dynamic list updates reuse unchanged rows in `O(1)` lockstep while preserving
    observational equivalence to full re-render. -/
structure KeyedReactiveStyledApp (D Header Item Msg E F C : Type)
    [DecidableEq Header] [DecidableEq Item] where
  initial : Unit → D
  projectHeader : D → Header
  projectItems : D → List Item
  keyOf : Item → Nat
  renderRow : Item → StyledView E F
  composeShell : Header → List (KeyedView E F) → StyledView E F
  handleEvent : D → E → ViewApi.ElementEvent → Option (D × List C)
  edit : D → F → String → Option (D × List C)
  message : D → Msg → D × List C
  decodeNamed : Nat → Bytes → Except InboundError Msg
  commandImage : Lakeport.Host.Protocol.CommandId → C → Except CommandError Bytes
  appCommit : D → Nat
  descriptor : String
  hostEpoch : Wire.Request.HostEpoch Nat := ⟨42, 1, 1⟩
  nodeCapacity : Nat := 65536
  profile : Session2.Profile := ⟨⟨4, 512⟩, ⟨4, 512⟩⟩
  fuel : Nat := 64

namespace KeyedReactiveStyledApp

variable {D Header Item Msg E F C : Type} [DecidableEq Header] [DecidableEq Item]

/-- State type of a `KeyedReactiveStyledApp` holding domain state `D`, cached header, and `MemoKeyedList`. -/
abbrev State (app : KeyedReactiveStyledApp D Header Item Msg E F C) :=
  KeyedReactiveViewState D Header Item E F
    app.projectHeader app.projectItems app.keyOf app.renderRow app.composeShell

/-- Lower a `KeyedReactiveStyledApp` into a standard Entry2 `StyledApp` reusing unchanged keyed rows. -/
def toStyledApp (app : KeyedReactiveStyledApp D Header Item Msg E F C) :
    StyledApp (app.State) Msg E F C where
  initial := fun u =>
    KeyedReactiveViewState.init app.projectHeader app.projectItems app.keyOf app.renderRow app.composeShell (app.initial u)
  view := fun st => st.cachedView
  handleEvent := fun st ev payload =>
    (app.handleEvent st.domain ev payload).map fun (d', cmds) => (st.transition d', cmds)
  edit := fun st fld text =>
    (app.edit st.domain fld text).map fun (d', cmds) => (st.transition d', cmds)
  message := fun st msg =>
    let (d', cmds) := app.message st.domain msg
    (st.transition d', cmds)
  decodeNamed := app.decodeNamed
  commandImage := app.commandImage
  appCommit := fun st => app.appCommit st.domain
  descriptor := app.descriptor
  hostEpoch := app.hostEpoch
  nodeCapacity := app.nodeCapacity
  profile := app.profile
  fuel := app.fuel

theorem toStyledApp_render_eq_full (app : KeyedReactiveStyledApp D Header Item Msg E F C)
    (st : app.State) :
    app.toStyledApp.render st =
      KeyedReactiveViewState.fullRender app.projectHeader app.projectItems
        app.keyOf app.renderRow app.composeShell st.domain :=
  KeyedReactiveViewState.cachedView_eq_fullRender st

end KeyedReactiveStyledApp

end LakeportStyle
