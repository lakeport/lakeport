import MigrationConsumer
import LakeportWeb.Session2.Legacy
import Lakeport.Producer.CommandBytes
import AppEvidenceFixtures
namespace LegacyDifferential
open Lakeport Lakeport.App Lakeport.Producer Lakeport.Signals Lakeport.DataCodec
open Lakeport.Host Lakeport.Host.Protocol Lakeport.Host.Renderer
open Lakeport.Web.Session2
set_option maxRecDepth 20000
set_option maxHeartbeats 8000000

/-- The independent AppSlice host handler remains the decision authority. -/
def sourceConsumer := Web.MigrationConsumer.app
abbrev consumer := sourceConsumer
theorem mapped_valid (state : AppSlice.State) :
    (consumer.view state).valid = true := by
  simp [consumer,sourceConsumer,Web.MigrationConsumer.app,AppSlice.view,ViewApi.View.valid,ViewApi.View.map,ViewApi.ElementProps.map,ViewApi.ElementContent.map,ViewApi.View.group,ViewApi.ElementProps.valid,ViewApi.ElementContent.allowsChildren,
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
def decodeNamed (id : Nat) (bytes : Bytes) : Except InboundError Web.MigrationConsumer.Input.External := do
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
abbrev ConcreteSpec := Spec Domain Web.MigrationConsumer.Input.External Legacy.Metadata Legacy.Refusal CommandBytes.EncodeError InboundError AppSlice.Event AppSlice.Field AppSlice.Command

def mounted : Except CommandBytes.MountError (CommandBytes.Mounted ReactiveApp.schema) := CommandBytes.mount _ limits

theorem command_image (mounted : CommandBytes.Mounted ReactiveApp.schema) (command : AppSlice.Command) :
    CommandBytes.encodeCommand mounted (ReactiveApp.schema.commandRepr.toTerm command) =
      (encodePayload mounted.limits (CommandBytes.commandPayload ReactiveApp.schema (ReactiveApp.schema.commandRepr.toTerm command))).mapError CommandBytes.EncodeError.codec :=
  CommandBytes.typed_encode mounted command

/-- No old clock is asserted: Legacy.Domain.transactions counts accepted adapter transactions. -/
def makeSpec (mounted : CommandBytes.Mounted ReactiveApp.schema) (descriptor : Bytes) : ConcreteSpec :=
  Legacy.specification consumer (fun _ command => CommandBytes.encodeCommand mounted (ReactiveApp.schema.commandRepr.toTerm command)) decodeNamed descriptor profile 128 .publicOnly

/-- Test authoring for the current transport-independent Consumer adapter. No old wire decoder is involved. -/
def withInitial (epoch : Web.Wire.Request.HostEpoch Nat) (capacity : Nat)
    (test : (mounted : CommandBytes.Mounted ReactiveApp.schema) →
      (spec : ConcreteSpec) → Domain → State spec → Bool) : Bool :=
  mounted.toOption.any fun image =>
    (Legacy.initial consumer).toOption.any fun domain =>
      let spec := makeSpec image []
      test image spec domain (.pending ⟨epoch,capacity,domain⟩)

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
def externalPayload : Web.MigrationConsumer.Input.External → DataCodec.Payload
  | .baseReply epoch ticket value => ⟨0,code5,tuple5 epoch.owner epoch.lifetime epoch.reload ticket value⟩
  | .rowReply epoch key serial value => ⟨0,code6,tuple6 epoch.owner epoch.lifetime epoch.reload key serial value⟩

def translate (message : Web.MigrationConsumer.Input.FirstPortMessage) : Option Web.Session2.Request := do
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

def newObservation {spec : ConcreteSpec} : Delivery spec → Option Observation
  | .installed candidate => some ⟨candidate.outcome,candidate.ops,candidate.presented.map (fun image => (image.id,image.bytes))⟩
  | .rejected _ (.transport reason) => some ⟨.transportRejected reason,[],[]⟩
  | .rejected _ (.resource reason) => some ⟨.rendererResourceRejected reason,[],[]⟩
  | .rejected _ (.capacity ..) => some ⟨.replyTooLarge,[],[]⟩
  | _ => none

def same (left right : Observation) : Bool :=
  decide (left.outcome = right.outcome) && decide (left.ops = right.ops) && decide (left.issued = right.issued)

-- The archived schema-1 differential runner is retained in the migration receipt.
-- It is not claimed to compile or establish current runtime conformance.
end LegacyDifferential
