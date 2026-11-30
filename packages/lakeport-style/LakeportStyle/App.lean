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
deferred drains, `Session2.App.unready`, `defaultProfile` (`⟨⟨64, 131072⟩, ⟨64, 131072⟩⟩`), fuel 64.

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

/-- Default initial host public reply buffer capacity (`[lakeport.web.caps].publicCap`
    and Android/Apple/Linux/Windows initial public cap = 256 KiB). -/
def defaultPublicCap : Nat := 262144

/-- Default initial host held snapshot buffer capacity (`[lakeport.web.caps].heldCap`
    and Android/Apple/Linux/Windows initial held cap = 256 KiB). -/
def defaultHeldCap : Nat := 262144

/-- Default per-step command batch profile for `StyledApp`, `ReactiveStyledApp`, and
    `KeyedReactiveStyledApp`: 64 commands and 131,072 bytes (128 KiB) total encoded
    command bytes per `input` or `drain` step.

    ### Derivation against wire, codec, and host limits
    - **Realistic step workload:** A routed startup or sync step commonly loads KV state,
      issues several HTTP requests, starts timers/WebSockets, or flushes queued writes
      (>4 commands), and a single HTTP POST JSON body or KV write easily exceeds 512 bytes.
      64 commands / 128 KiB covers startup fan-out and full 64 KiB single-effect bodies
      plus LPDT framing in one step.
    - **Held Snapshot frame (`Wire2.Snapshot.frameSize` vs `defaultHeldCap = 262,144`):**
      `16` (raw frame header) + `52` (`0x2700` header record) + per command
      `packedRecordSize 1 len = 20 + 4 * ((len + 3) / 4) ≤ 23 + len`.
      Worst case: `68 + 23 * 64 + 131,072 = 132,612` bytes ≤ `262,144` bytes
      (**129,532 bytes / 49.4% headroom**, zero capacity-retry round trips).
    - **Public ACK Reply2 frame (`Wire2.Reply2.Structural.frameSize` vs `defaultPublicCap = 262,144`):**
      `16` (raw frame header) + `88` (`0x2600` header record) + `76` (plain `0x2630`
      metadata record) + per released command
      `packedRecordSize 3 len = 28 + 4 * ((len + 3) / 4) ≤ 31 + len`.
      Worst case: `180 + 31 * 64 + 131,072 = 133,236` bytes ≤ `262,144` bytes
      (**128,908 bytes / 49.2% headroom**, zero capacity-retry round trips).
    - **Effect codec (`LakeportEffects.effectLimits`):** `1,048,576` bytes (1 MiB) per
      single LPDT effect payload; `131,072 ≤ 1,048,576`.
    - **Raw wire frame (`Wire.Raw.maxBytes`):** `2,147,483,647` bytes (`2^31 - 1`).
    - Apps needing larger per-step batches can override `profile` on the app record; if a
      larger batch exceeds the initial 256 KiB host cap, hosts automatically grow-and-retry
      on RejectX `capacity` (kind 9), or `[lakeport.web.caps]` can be raised to match. -/
def defaultProfile : Session2.Profile := ⟨⟨64, 131072⟩, ⟨64, 131072⟩⟩

/-- Worst-case `Wire2.Snapshot.frameSize` for a command batch admitted by `bounds`. -/
def maxHeldSnapshotBytes (bounds : Producer.CommandBytes.BatchBounds) : Nat :=
  68 + 23 * bounds.maxCount + bounds.maxTotalBytes

/-- Worst-case ACK `Wire2.Reply2.Structural.frameSize` (empty ops + plain metadata +
    released commands) for a command batch admitted by `bounds`. -/
def maxAckReplyBytes (bounds : Producer.CommandBytes.BatchBounds) : Nat :=
  180 + 31 * bounds.maxCount + bounds.maxTotalBytes

private theorem packedRecordSize_le (fixed len : Nat) :
    Wire2.Reply2.Structural.packedRecordSize fixed len ≤ 16 + 4 * fixed + 3 + len := by
  unfold Wire2.Reply2.Structural.packedRecordSize Wire2.Reply2.Structural.packedWords
  omega

private theorem sum_packedRecordSize_le (fixed : Nat) (images : List Bytes) :
    (images.map (fun b => Wire2.Reply2.Structural.packedRecordSize fixed b.length)).sum ≤
      (16 + 4 * fixed + 3) * images.length + Wire2.Snapshot.byteTotal images := by
  induction images with
  | nil => simp [Wire2.Snapshot.byteTotal]
  | cons b bs ih =>
    simp only [List.map_cons, List.sum_cons, List.length_cons, Wire2.Snapshot.byteTotal,
      Nat.mul_succ] at *
    have h1 := packedRecordSize_le fixed b.length
    omega

/-- Any held command snapshot admitted by `bounds` has `Wire2.Snapshot.frameSize` at most
    `maxHeldSnapshotBytes bounds`. -/
theorem snapshot_frameSize_le_maxHeldSnapshotBytes
    (bounds : Producer.CommandBytes.BatchBounds) (msg : Wire2.Snapshot.Message)
    (hCount : msg.images.length ≤ bounds.maxCount)
    (hTotal : Wire2.Snapshot.byteTotal msg.images ≤ bounds.maxTotalBytes) :
    Wire2.Snapshot.frameSize msg ≤ maxHeldSnapshotBytes bounds := by
  have hHdr : Wire.Raw.recordSize (Wire2.Snapshot.headerRecord msg.binding) = 52 := by
    simp [Wire2.Snapshot.headerRecord, Wire.Raw.recordSize, Wire.Raw.payloadSize]
  have hSum :
      (msg.images.map (fun b => Wire2.Reply2.Structural.packedRecordSize 1 b.length)).sum ≤
        23 * msg.images.length + Wire2.Snapshot.byteTotal msg.images :=
    sum_packedRecordSize_le 1 msg.images
  unfold Wire2.Snapshot.frameSize maxHeldSnapshotBytes
  rw [hHdr]
  omega

/-- Any ACK Reply2 message (no view ops, no appInfo, plain metadata) releasing commands
    admitted by `bounds` has `Wire2.Reply2.Structural.frameSize` at most
    `maxAckReplyBytes bounds`. -/
theorem ack_reply_frameSize_le_maxAckReplyBytes
    (bounds : Producer.CommandBytes.BatchBounds) (msg : Wire2.Reply2.Structural.Message)
    (hOps : msg.ops = [])
    (hAppInfo : msg.appInfo = none)
    (hMeta : match msg.metadata with
      | none => True
      | some m => Wire2.Reply2.Structural.metadataCodeSize m = 0)
    (hCount : msg.presented.length ≤ bounds.maxCount)
    (hTotal : (msg.presented.map (fun p => p.bytes.length)).sum ≤ bounds.maxTotalBytes) :
    Wire2.Reply2.Structural.frameSize msg ≤ maxAckReplyBytes bounds := by
  have hHdr : Wire.Raw.recordSize (Wire2.Reply2.Structural.headerRecord msg.header) = 88 := by
    unfold Wire2.Reply2.Structural.headerRecord Wire.Raw.recordSize Wire.Raw.payloadSize
    cases msg.header.held <;> cases msg.header.undispatched <;>
      simp [Wire2.Reply2.Structural.summaryNumbers]
  have hPres :
      (msg.presented.map (fun p =>
        Wire2.Reply2.Structural.packedRecordSize 3 p.bytes.length)).sum ≤
      31 * msg.presented.length + (msg.presented.map (fun p => p.bytes.length)).sum := by
    have h := sum_packedRecordSize_le 3 (msg.presented.map (·.bytes))
    simpa [List.map_map, Function.comp_def, Wire2.Snapshot.byteTotal] using h
  unfold Wire2.Reply2.Structural.frameSize maxAckReplyBytes
  rw [hHdr, hOps, hAppInfo]
  simp only [List.map_nil, List.sum_nil]
  cases hm : msg.metadata with
  | none =>
    dsimp only
    omega
  | some m =>
    simp only [hm] at hMeta
    have hM : Wire2.Reply2.Structural.packedRecordSize 15
        (Wire2.Reply2.Structural.metadataCodeSize m) = 76 := by
      simp [hMeta, Wire2.Reply2.Structural.packedRecordSize, Wire2.Reply2.Structural.packedWords]
    dsimp only
    rw [hM]
    omega

/-- `defaultProfile` provably fits inside the default 256 KiB host caps (`defaultPublicCap`,
    `defaultHeldCap`), the 1 MiB effect LPDT limit, and `Wire.Raw.maxBytes` for both
    `input` and `drain` call classes. -/
theorem defaultProfile_fits_defaultCaps :
    maxHeldSnapshotBytes defaultProfile.input ≤ defaultHeldCap ∧
    maxHeldSnapshotBytes defaultProfile.drain ≤ defaultHeldCap ∧
    maxAckReplyBytes defaultProfile.input ≤ defaultPublicCap ∧
    maxAckReplyBytes defaultProfile.drain ≤ defaultPublicCap ∧
    defaultProfile.input.maxTotalBytes ≤ 1048576 ∧
    defaultProfile.drain.maxTotalBytes ≤ 1048576 ∧
    maxAckReplyBytes defaultProfile.input ≤ Wire.Raw.maxBytes := by
  decide

#guard maxHeldSnapshotBytes defaultProfile.input ≤ defaultHeldCap
#guard maxHeldSnapshotBytes defaultProfile.drain ≤ defaultHeldCap
#guard maxAckReplyBytes defaultProfile.input ≤ defaultPublicCap
#guard maxAckReplyBytes defaultProfile.drain ≤ defaultPublicCap
#guard defaultProfile.input.maxCount == 64
#guard defaultProfile.input.maxTotalBytes == 131072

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
      `commandTotalTooLarge`. Default `defaultProfile` (64 commands / 128 KiB per step; see its derivation). Override this field for larger batches. -/
  profile : Session2.Profile := defaultProfile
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
  profile : Session2.Profile := defaultProfile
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
  profile : Session2.Profile := defaultProfile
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
