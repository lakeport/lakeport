import LegacyDifferential
import LakeportWeb.Wire2.ModelRejectLaws
import LakeportWeb.Wire2.ModelRejectX
import LakeportWeb.Wire2.InboundLaws
namespace LegacyWire
open Lakeport Lakeport.Web Lakeport.Web.Session2 Lakeport.Web.Wire2
open LegacyDifferential

def inbound : InboundError → RejectX.Reason
  | .codec error => .base (.inboundCodec (Model.codecError error))
  | .wrongEpoch => .base .wrongModuleEpoch
  | .wrongCode => .legacyInbound .wrongCode
  | .malformed => .legacyInbound .malformed
  | .unknownId => .legacyInbound .unknownId

abbrev Rejection := Session2.Reject Legacy.Refusal Producer.CommandBytes.EncodeError InboundError

def reject : Rejection → Except Model.Error RejectX.Reason
  | .transport reason => .ok (.base (.transport (Model.transport reason)))
  | .refused reason => .ok (.base (.refused (Model.legacyRefusal reason)))
  | .inbound error => .ok (inbound error)
  | .command error => (Model.commandFailure error).map RejectX.Reason.base
  | .resource reason => .ok (.base (.resource (Model.resource reason)))
  | .capacity publicNeed heldNeed => do
      let publicWord ← Model.narrow publicNeed
      let heldWord ← Model.narrow heldNeed
      pure (.base (.capacity publicWord heldWord))

theorem inbound_injective (left right : InboundError) (same : inbound left = inbound right) : left = right := by
  cases left <;> cases right <;> simp_all [inbound]
  case codec.codec left right => exact Model.codecError_injective left right same

theorem inbound_productive (error : InboundError) : reject (.inbound error) = .ok (inbound error) := rfl

def wideInbound : RejectX.Reason → Option InboundError
  | .base (.inboundCodec error) => some (.codec (Model.wideCodecError error))
  | .base .wrongModuleEpoch => some .wrongEpoch
  | .legacyInbound .wrongCode => some .wrongCode
  | .legacyInbound .malformed => some .malformed
  | .legacyInbound .unknownId => some .unknownId
  | _ => none

theorem wide_inbound (error : InboundError) : wideInbound (inbound error) = some error := by
  cases error <;> simp [inbound,wideInbound,Model.wide_codecError]

def wideReject : RejectX.Reason → Option Rejection
  | .base (.transport reason) => some (.transport (Model.wideTransport reason))
  | .base (.refused reason) => (Model.wideLegacyRefusal reason).map Session2.Reject.refused
  | .base (.commandTooMany) => some (.command .tooMany)
  | .base (.commandNotCommand index) => some (.command (.command index.toNat .notCommand))
  | .base (.commandCodec index error) => some (.command (.command index.toNat (.codec (Model.wideCodecError error))))
  | .base (.commandTotalTooLarge) => some (.command .totalTooLarge)
  | .base (.resource reason) => some (.resource (Model.wideResource reason))
  | .base (.capacity publicNeed heldNeed) => some (.capacity publicNeed.toNat heldNeed.toNat)
  | value => (wideInbound value).map Session2.Reject.inbound

theorem reject_exact (value : Rejection) (image : RejectX.Reason) (done : reject value = .ok image) :
    wideReject image = some value := by
  cases value with
  | transport reason => cases done; simp [wideReject,Model.wide_transport]
  | refused reason => cases done; simp [wideReject,Model.wide_legacyRefusal]
  | resource reason => cases done; simp [wideReject,Model.wide_resource]
  | inbound error => cases error <;> cases done <;> simp [wideReject,inbound,wideInbound,Model.wide_codecError]
  | command error => cases error with
    | tooMany => cases done; rfl
    | totalTooLarge => cases done; rfl
    | command index error =>
      cases checked : Model.narrow index with
      | error error => simp [reject,Model.commandFailure,checked,Except.map,bind,Except.bind] at done
      | ok word => cases error <;>
          simp only [reject,Model.commandFailure,checked,Except.map,bind,Except.bind] at done <;>
          cases done <;> simp [wideReject,Model.narrow_exact _ _ checked,Model.wide_codecError]
  | capacity publicNeed heldNeed =>
      unfold reject at done
      obtain ⟨publicWord,publicDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
      obtain ⟨heldWord,heldDone,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
      change Except.ok (RejectX.Reason.base (.capacity publicWord heldWord)) = .ok image at finished
      cases finished
      simp [wideReject,Model.narrow_exact _ _ publicDone,Model.narrow_exact _ _ heldDone]

theorem reject_injective_on_success (left right : Rejection) (image : RejectX.Reason)
    (leftDone : reject left = .ok image) (rightDone : reject right = .ok image) : left = right :=
  Option.some.inj ((reject_exact left image leftDone).symm.trans (reject_exact right image rightDone))

theorem inbound_refusal_disjoint (error : InboundError) (reason : Legacy.Refusal) :
    inbound error ≠ .base (.refused (Model.legacyRefusal reason)) := by
  cases error <;> simp [inbound]

theorem expected_epoch_is_schema_epoch : ReactiveApp.schema.moduleEpoch.value = 0 := rfl

/-- The translation domain is successful bounded encoding, never all Nat values. -/
theorem encoded_external_roundtrip (external : MigrationConsumer.Input.External) (bytes : DataCodec.Bytes)
    (encoded : DataCodec.encodePayload limits (externalPayload external) = .ok bytes) :
    let id := match external with | .baseReply .. => 0 | .rowReply .. => 1
    decodeNamed id bytes = .ok external := by
  have decoded := DataCodec.encoded_payload_roundtrip limits (externalPayload external) bytes encoded
  cases external <;>
    simp [decodeNamed,decoded,externalPayload,tuple5,tuple6,code5,code6,Except.mapError,bind,Except.bind]

theorem translate_external_roundtrip (message : MigrationConsumer.Input.FirstPortMessage) (external : MigrationConsumer.Input.External)
    (request : Session2.Request) (payload : message.payload = .external external)
    (translated : translate message = some request) :
    ∃ id bytes, request.payload = .named id bytes ∧ decodeNamed id bytes = .ok external := by
  unfold translate at translated
  rw [payload] at translated
  cases encoded : DataCodec.encodePayload limits (externalPayload external) with
  | error error => simp [encoded,Except.toOption,bind,Option.bind] at translated
  | ok bytes =>
      simp only [encoded,Except.toOption,bind,Option.bind] at translated
      have equal := Option.some.inj translated
      subst request
      refine ⟨_,bytes,rfl,?_⟩
      have roundtrip := encoded_external_roundtrip external bytes encoded
      cases external <;> exact roundtrip

def BadBaseShape : Signals.Term → Prop
  | .pair (.nat _) (.pair (.nat _) (.pair (.nat _) (.pair (.nat _) (.nat _)))) => False
  | _ => True

def BadRowShape : Signals.Term → Prop
  | .pair (.nat _) (.pair (.nat _) (.pair (.nat _) (.pair (.nat _) (.pair (.nat _) (.nat _))))) => False
  | _ => True

theorem decodeNamed_codec_iff (id : Nat) (bytes : DataCodec.Bytes) (error : DataCodec.Error) :
    decodeNamed id bytes = .error (.codec error) ↔ DataCodec.decodePayload limits bytes = .error error := by
  cases decoded : DataCodec.decodePayload limits bytes with
  | error reason => simp [decodeNamed,decoded,Except.mapError,bind,Except.bind]
  | ok payload =>
      simp only [decodeNamed,decoded,Except.mapError,bind,Except.bind]
      all_goals repeat first | split | simp_all

theorem decodeNamed_wrongEpoch_iff (id : Nat) (bytes : DataCodec.Bytes) :
    decodeNamed id bytes = .error .wrongEpoch ↔
      ∃ payload, DataCodec.decodePayload limits bytes = .ok payload ∧ payload.moduleEpoch ≠ 0 := by
  cases decoded : DataCodec.decodePayload limits bytes with
  | error error => simp [decodeNamed,decoded,Except.mapError,bind,Except.bind]
  | ok payload =>
      simp only [decodeNamed,decoded,Except.mapError,bind,Except.bind]
      all_goals repeat first | split | simp_all

theorem decodeNamed_unknownId_iff (id : Nat) (bytes : DataCodec.Bytes) :
    decodeNamed id bytes = .error .unknownId ↔
      ∃ payload, DataCodec.decodePayload limits bytes = .ok payload ∧ payload.moduleEpoch = 0 ∧ id ≠ 0 ∧ id ≠ 1 := by
  cases decoded : DataCodec.decodePayload limits bytes with
  | error error => simp [decodeNamed,decoded,Except.mapError,bind,Except.bind]
  | ok payload =>
      simp only [decodeNamed,decoded,Except.mapError,bind,Except.bind]
      all_goals repeat first | split | simp_all

theorem decodeNamed_wrongCode_iff (id : Nat) (bytes : DataCodec.Bytes) :
    decodeNamed id bytes = .error .wrongCode ↔
      ∃ payload, DataCodec.decodePayload limits bytes = .ok payload ∧ payload.moduleEpoch = 0 ∧
        ((id = 0 ∧ payload.code ≠ code5) ∨ (id = 1 ∧ payload.code ≠ code6)) := by
  cases decoded : DataCodec.decodePayload limits bytes with
  | error error => simp [decodeNamed,decoded,Except.mapError,bind,Except.bind]
  | ok payload =>
      simp only [decodeNamed,decoded,Except.mapError,bind,Except.bind]
      all_goals repeat first | split | simp_all

theorem decodeNamed_malformed_iff (id : Nat) (bytes : DataCodec.Bytes) :
    decodeNamed id bytes = .error .malformed ↔
      ∃ payload, DataCodec.decodePayload limits bytes = .ok payload ∧ payload.moduleEpoch = 0 ∧
        ((id = 0 ∧ payload.code = code5 ∧ BadBaseShape payload.term) ∨
         (id = 1 ∧ payload.code = code6 ∧ BadRowShape payload.term)) := by
  cases decoded : DataCodec.decodePayload limits bytes with
  | error error => simp [decodeNamed,decoded,Except.mapError,bind,Except.bind]
  | ok payload =>
      simp only [decodeNamed,decoded,Except.mapError,bind,Except.bind]
      all_goals repeat first | split | simp_all [BadBaseShape,BadRowShape]

theorem actual_named_inbound_rejection
    (mounted : Producer.CommandBytes.Mounted ReactiveApp.schema) (descriptor : DataCodec.Bytes)
    (old : Ready (makeSpec mounted descriptor)) (request : Session2.Request) (verdict : EncodeVerdict)
    (id : Nat) (bytes : DataCodec.Bytes) (error : InboundError)
    (payload : request.payload = .named id bytes) (idle : old.machine.phase = .idle)
    (epoch : request.epoch.toCore = old.machine.epoch) (sequence : request.transportSeq = old.machine.nextTransportSeq)
    (decoded : decodeNamed id bytes = .error error) (nonpreflight : verdict ≠ .preflight) :
    step (makeSpec mounted descriptor) (.ready old) request verdict = .rejected (.ready old) (.inbound error) := by
  exact Model.step_named_inbound (makeSpec mounted descriptor) old request verdict id bytes error
    payload idle epoch sequence rfl decoded nonpreflight
end LegacyWire
