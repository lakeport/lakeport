import LegacyReference
import LakeportWeb.Session2.Legacy
import Lakeport.Producer.CommandBytes
import AppEvidenceFixtures
namespace LegacyDifferential
open Lakeport Lakeport.App Lakeport.Producer Lakeport.Signals Lakeport.DataCodec
open Lakeport.Host Lakeport.Host.Protocol Lakeport.Host.Renderer
open Lakeport.Web.Session2
set_option maxRecDepth 20000
set_option maxHeartbeats 8000000

def sourceConsumer := Web.Consumers.app

/-- Preserve the source consumer decisions directly; its schema-1 command DTO is
    not part of the generic session interface. -/
def consumer : Web.Reference.Consumer AppSlice.State AppSlice.Event AppSlice.Field
    AppSlice.Command Web.Wire.Request.External where
  initial := sourceConsumer.initial
  domainInv := sourceConsumer.domainInv
  initialInvariant := sourceConsumer.initialInvariant
  view := sourceConsumer.view
  initialViewValid := sourceConsumer.initialViewValid
  routeField := sourceConsumer.routeField
  onEvent := fun d h e => match sourceConsumer.onEvent d h e with
    | .denied => .denied
    | .noHandler => .noHandler
    | .accepted a => .accepted ⟨a.nextDomain, a.nextInvariant, a.nextViewValid, a.commands⟩
  onExternal := fun d h e => match sourceConsumer.onExternal d h e with
    | .denied => .denied
    | .noHandler => .noHandler
    | .accepted a => .accepted ⟨a.nextDomain, a.nextInvariant, a.nextViewValid, a.commands⟩
theorem mapped_valid (state : AppSlice.State) :
    (consumer.view state).valid = true := by
  simp [consumer,sourceConsumer,Web.Consumers.app,AppSlice.view,ViewApi.View.valid,ViewApi.View.map,
    ViewApi.Counter.view,ViewApi.Form.view,ViewApi.KeyedList.view,ViewApi.keyed,
    ViewApi.KeyedList.children,ViewApi.KeyedList.rowView]
  simpa [ViewApi.KeyedList.children,List.map_map,Function.comp_def] using
    ViewApi.KeyedList.unique_children (AppSlice.listState state)

theorem check_mapped (state : AppSlice.State) :
    ∃ checked, ViewApi.checkView (consumer.view state) = some checked := by
  unfold ViewApi.checkView
  split
  · exact ⟨_,rfl⟩
  · rename_i failed
    exact False.elim (failed (mapped_valid state))

inductive InboundError where
  | codec (error : DataCodec.Error)
  | wrongEpoch | wrongCode | malformed | unknownId
  deriving Repr, DecidableEq

def code5 : DataCode := .prod .nat (.prod .nat (.prod .nat (.prod .nat .nat)))
def code6 : DataCode := .prod .nat (.prod .nat (.prod .nat (.prod .nat (.prod .nat .nat))))
def limits : Limits := ⟨65536,128,16,by decide⟩
def decodeNamed (id : Nat) (bytes : Bytes) : Except InboundError Web.Wire.Request.External := do
  let payload ← (decodePayload limits bytes).mapError InboundError.codec
  if payload.moduleEpoch != 0 then .error .wrongEpoch
  else if id == 0 then
    if payload.code != code5 then .error .wrongCode else
    match payload.term with
    | .pair (.nat owner) (.pair (.nat lifetime) (.pair (.nat reload) (.pair (.nat ticket) (.nat value)))) =>
        .ok (.baseReply ⟨owner,lifetime,reload⟩ ticket value)
    | _ => .error .malformed
  else if id == 1 then
    if payload.code != code6 then .error .wrongCode else
    match payload.term with
    | .pair (.nat owner) (.pair (.nat lifetime) (.pair (.nat reload) (.pair (.nat key) (.pair (.nat serial) (.nat value))))) =>
        .ok (.rowReply ⟨owner,lifetime,reload⟩ key serial value)
    | _ => .error .malformed
  else .error .unknownId

def profile : Profile := ⟨⟨1024,1048576⟩,⟨0,0⟩⟩
abbrev Domain := Legacy.Domain consumer
abbrev ConcreteSpec := Spec Domain Web.Wire.Request.External Legacy.Metadata Legacy.Refusal CommandBytes.EncodeError InboundError AppSlice.Event AppSlice.Field AppSlice.Command

def mounted : Except CommandBytes.MountError (CommandBytes.Mounted ReactiveApp.schema) := CommandBytes.mount _ limits

theorem command_image (mounted : CommandBytes.Mounted ReactiveApp.schema) (command : AppSlice.Command) :
    CommandBytes.encodeCommand mounted (ReactiveApp.schema.commandRepr.toTerm command) =
      (encodePayload mounted.limits (CommandBytes.commandPayload ReactiveApp.schema (ReactiveApp.schema.commandRepr.toTerm command))).mapError CommandBytes.EncodeError.codec :=
  CommandBytes.typed_encode mounted command

/-- No old clock is asserted: Legacy.Domain.transactions counts accepted adapter transactions. -/
def makeSpec (mounted : CommandBytes.Mounted ReactiveApp.schema) (descriptor : Bytes) : ConcreteSpec :=
  Legacy.specification consumer (fun command => CommandBytes.encodeCommand mounted (ReactiveApp.schema.commandRepr.toTerm command)) decodeNamed descriptor profile 128 .publicOnly

-- Concrete LPDT request literals are frozen independently before this fixture executes.
def baseBytes : Bytes := [76, 80, 68, 84, 1, 0, 0, 0, 0, 0, 0, 0, 6, 2, 6, 2, 6, 2, 6, 2, 2, 8, 3, 2, 0, 0, 0, 231, 3, 8, 3, 0, 0, 0, 0, 8, 3, 0, 0, 0, 0, 8, 3, 1, 0, 0, 0, 1, 3, 1, 0, 0, 0, 7]
def rowBytes : Bytes := [76, 80, 68, 84, 1, 0, 0, 0, 0, 0, 0, 0, 6, 2, 6, 2, 6, 2, 6, 2, 6, 2, 2, 8, 3, 1, 0, 0, 0, 7, 8, 3, 0, 0, 0, 0, 8, 3, 0, 0, 0, 0, 8, 3, 1, 0, 0, 0, 1, 8, 3, 1, 0, 0, 0, 1, 3, 1, 0, 0, 0, 7]

/-- Exact host operations and ordered command images from the original typed consumer. -/
structure Observation where
  outcome : Machine.Outcome
  ops : List Host.Op
  issued : List (CommandId × Bytes)


def corpusRequestsV1 : List (Nat × Bytes) := [(20000, [1]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 7, 4, 0, 0, 4, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 0, 0, 6, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 1, 0, 0, 0, 99, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 0, 0, 6, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 4, 0, 0, 9, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 2, 0, 0, 0, 1, 0, 0, 0, 14, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]), (92, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 0, 0, 6, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 3, 0, 0, 0, 2, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 0, 0, 6, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 3, 0, 0, 0, 2, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 4, 4, 0, 0, 9, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 4, 0, 0, 0, 7, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 42, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 0, 0, 6, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 5, 0, 0, 0, 3, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 4, 4, 0, 0, 9, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 6, 0, 0, 0, 7, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 99, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 4, 0, 0, 9, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 7, 0, 0, 0, 3, 0, 0, 0, 5, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 9, 0, 0, 0, 65, 0, 239, 187, 191, 244, 143, 191, 191])]

def corpusRequestsV2 : List (Nat × Bytes) := [(20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 7, 4, 0, 0, 4, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 0, 0, 6, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 4, 0, 0, 9, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 2, 0, 0, 0, 1, 0, 0, 0, 6, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 4, 0, 0, 9, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 3, 0, 0, 0, 1, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 0, 0, 6, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 4, 0, 0, 0, 2, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 4, 0, 0, 9, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 5, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 0, 0, 6, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 6, 0, 0, 0, 3, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 4, 0, 0, 9, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 7, 0, 0, 0, 3, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 0, 0, 6, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 8, 0, 0, 0, 4, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 4, 0, 0, 9, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 9, 0, 0, 0, 4, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 0, 0, 6, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 10, 0, 0, 0, 5, 0, 0, 0, 4, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 4, 0, 0, 9, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 11, 0, 0, 0, 5, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 0, 0, 6, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 12, 0, 0, 0, 6, 0, 0, 0, 5, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 4, 0, 0, 9, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 13, 0, 0, 0, 6, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 0, 0, 6, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 14, 0, 0, 0, 7, 0, 0, 0, 6, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 4, 0, 0, 9, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 15, 0, 0, 0, 7, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 0, 0, 6, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 16, 0, 0, 0, 8, 0, 0, 0, 7, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 4, 0, 0, 9, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 17, 0, 0, 0, 8, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 0, 0, 6, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 18, 0, 0, 0, 9, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 4, 0, 0, 9, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 19, 0, 0, 0, 9, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 0, 0, 6, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 20, 0, 0, 0, 10, 0, 0, 0, 9, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 4, 0, 0, 9, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 21, 0, 0, 0, 10, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 0, 0, 6, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 22, 0, 0, 0, 11, 0, 0, 0, 10, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 4, 0, 0, 9, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 23, 0, 0, 0, 11, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 4, 0, 0, 9, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 23, 0, 0, 0, 11, 0, 0, 0, 5, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 65]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 0, 0, 6, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 24, 0, 0, 0, 12, 0, 0, 0, 11, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 4, 0, 0, 9, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 25, 0, 0, 0, 12, 0, 0, 0, 5, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 2, 0, 0, 0, 65, 100]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 0, 0, 6, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 26, 0, 0, 0, 13, 0, 0, 0, 12, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 4, 0, 0, 9, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 27, 0, 0, 0, 13, 0, 0, 0, 5, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 3, 0, 0, 0, 65, 100, 97]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 0, 0, 6, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 28, 0, 0, 0, 14, 0, 0, 0, 13, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 4, 0, 0, 9, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 29, 0, 0, 0, 14, 0, 0, 0, 6, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 0, 0, 6, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 30, 0, 0, 0, 15, 0, 0, 0, 14, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 4, 0, 0, 9, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 31, 0, 0, 0, 15, 0, 0, 0, 10, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]), (20000, [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 0, 0, 6, 0, 0, 0, 11, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 32, 0, 0, 0, 16, 0, 0, 0, 15, 0, 0, 0, 0, 0, 0, 0])]

def tuple5 (a b c d e : Nat) : Term := .pair (.nat a) (.pair (.nat b) (.pair (.nat c) (.pair (.nat d) (.nat e))))
def tuple6 (a b c d e f : Nat) : Term := .pair (.nat a) (.pair (.nat b) (.pair (.nat c) (.pair (.nat d) (.pair (.nat e) (.nat f)))))
def externalPayload : Web.Wire.Request.External → DataCodec.Payload
  | .baseReply epoch ticket value => ⟨0,code5,tuple5 epoch.owner epoch.lifetime epoch.reload ticket value⟩
  | .rowReply epoch key serial value => ⟨0,code6,tuple6 epoch.owner epoch.lifetime epoch.reload key serial value⟩

def translate (message : Web.Wire.Request.FirstPortMessage) : Option Web.Session2.Request := do
  let payload ← match message.payload with
    | .initialize => some Payload.initialize
    | .retire => some Payload.retire
    | .capture serial gen kind compSeq text origin => some (.capture serial gen kind compSeq text origin)
    | .ack generation commit => some (.ack generation commit)
    | .presentationFailed generation => some (.presentationFailed generation)
    | .recoverHostInvariant generation => some (.recoverHostInvariant generation)
    | .external external => do
        let bytes ← (encodePayload limits (externalPayload external)).toOption
        let id := match external with | .baseReply .. => 0 | .rowReply .. => 1
        some (.named id bytes)
  some ⟨message.epoch,message.transportSeq,payload⟩

def oldObservation (mounted : CommandBytes.Mounted ReactiveApp.schema) : Web.Session.Delivery sourceConsumer → Option Observation
  | .copied _ outcome ops issued _ => do
      let images ← issued.mapM fun item => do
        let bytes ← (CommandBytes.encodeCommand mounted (ReactiveApp.schema.commandRepr.toTerm item.command)).toOption
        some (item.id,bytes)
      some ⟨outcome,ops,images⟩
  | _ => none

def newObservation {spec : ConcreteSpec} : Delivery spec → Option Observation
  | .installed candidate => some ⟨candidate.outcome,candidate.ops,candidate.presented.map (fun image => (image.id,image.bytes))⟩
  | .rejected _ (.transport reason) => some ⟨.transportRejected reason,[],[]⟩
  | .rejected _ (.resource reason) => some ⟨.rendererResourceRejected reason,[],[]⟩
  | .rejected _ (.capacity ..) => some ⟨.replyTooLarge,[],[]⟩
  | _ => none

def same (left right : Observation) : Bool :=
  decide (left.outcome = right.outcome) && decide (left.ops = right.ops) && decide (left.issued = right.issued)

def oldNext : Web.Session.Delivery sourceConsumer → Web.Session.State sourceConsumer
  | .copied next _ _ _ _ => next
  | .preflight prior | .internalFault prior _ => prior

def withInitial (host : Web.Wire.Request.HostEpoch Nat) (capacity : Nat)
    (test : (mounted : CommandBytes.Mounted ReactiveApp.schema) → (spec : ConcreteSpec) →
      Web.Session.State sourceConsumer → State spec → Bool) : Bool :=
  mounted.toOption.any fun mounted =>
    (CommandBytes.encodeDescriptor limits (CommandBytes.configurationOf ReactiveApp.schema mounted.limits)).toOption.any fun descriptor =>
      (Legacy.initial consumer).toOption.any fun genesis =>
        let spec := makeSpec mounted descriptor
        let old : Web.Session.State sourceConsumer := .pending (Web.Session.PendingMount.create sourceConsumer host.toCore capacity)
        let next : State spec := .pending ⟨host,capacity,genesis⟩
        test mounted spec old next

def pairStep (mounted : CommandBytes.Mounted ReactiveApp.schema) (spec : ConcreteSpec)
    (old : Web.Session.State sourceConsumer) (next : State spec) (message : Web.Wire.Request.FirstPortMessage)
    (cap : Nat) (verdict : EncodeVerdict) : Option (Web.Session.State sourceConsumer × State spec) := do
  let translated ← translate message
  let oldResult := Web.Session.step sourceConsumer cap old message
  let newResult := step spec next translated verdict
  let a ← oldObservation mounted oldResult
  let b ← newObservation newResult
  if same a b then some (oldNext oldResult,newResult.state) else none

/-- Raw malformed input is intentionally outside typed Session2.step: the historical
    schema1 decoder must reject it, and both typed states remain their initial values. -/
def corpusRun (mounted : CommandBytes.Mounted ReactiveApp.schema) (spec : ConcreteSpec)
    (expectedTyped expectedRaw expectedCapacity : Nat)
    (old : Web.Session.State sourceConsumer) (next : State spec)
    (position typed raw capacity : Nat) : List (Nat × Bytes) → Bool
  | [] => typed == expectedTyped && raw == expectedRaw && capacity == expectedCapacity
  | (cap,bytes)::rest =>
      match Web.Wire.Request.decode bytes with
      | .error _ =>
          if expectedRaw == 1 && position == 0 && bytes == [1] && raw == 0 then
            corpusRun mounted spec expectedTyped expectedRaw expectedCapacity old next (position+1) typed (raw+1) capacity rest
          else false
      | .ok message =>
          let modeledCapacity := cap == 92
          let verdict := if modeledCapacity then EncodeVerdict.capacity 0 0 else .ok
          if modeledCapacity && !(expectedCapacity == 1 && position == 5) then false else
          match pairStep mounted spec old next message cap verdict with
          | none => false
          | some (old,next) => corpusRun mounted spec expectedTyped expectedRaw expectedCapacity old next
              (position+1) (typed+1) raw (capacity + (if modeledCapacity then 1 else 0)) rest

def corpus : Bool := withInitial ⟨11,2,3⟩ 512 fun mounted spec old next =>
  corpusRun mounted spec 10 1 1 old next 0 0 0 0 corpusRequestsV1 &&
  corpusRun mounted spec 34 0 0 old next 0 0 0 0 corpusRequestsV2

def reference (index : Nat) : Bool := withInitial LegacyReference.host 256 fun mounted spec old next =>
  let boot : Web.Wire.Request.FirstPortMessage := ⟨LegacyReference.host,0,.initialize⟩
  let ack : Web.Wire.Request.FirstPortMessage := ⟨LegacyReference.host,1,.ack 1 0⟩
  match pairStep mounted spec old next boot 65536 .ok with
  | none => false
  | some (old,next) => match pairStep mounted spec old next ack 65536 .ok with
    | none => false
    | some (old,next) =>
        let payload : Option (Web.Wire.Request.Payload Web.Wire.Request.External) :=
          if index == 0 then some (.external (.baseReply ⟨999,0,0⟩ 1 7))
          else if index == 1 then some (.external (.rowReply ⟨7,0,0⟩ 1 1 7))
          else match old with
            | .pending _ => none
            | .ready ready =>
                (ready.machine.replica.replica.mounted.labels.filterMap fun (id,_,node) =>
                  match node with | .input _ text _ => some (.capture id.serial 1 .input 0 text .resync) | _ => none).head?
        match payload with
        | none => false
        | some payload =>
            match pairStep mounted spec old next ⟨LegacyReference.host,2,payload⟩ 65536 .ok with
            | none => false
            | some _ => true

#eval corpus
#eval reference 0
#eval reference 1
#eval reference 2
#eval (decodeNamed 0 baseBytes).toOption.any (fun value => decide (value = .baseReply ⟨999,0,0⟩ 1 7))
#eval (decodeNamed 1 rowBytes).toOption.any (fun value => decide (value = .rowReply ⟨7,0,0⟩ 1 1 7))
end LegacyDifferential
