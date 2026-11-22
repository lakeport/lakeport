import LakeportWeb.Wire2.ModelLaws
namespace Lakeport.Web.Wire2.Model
open Lakeport Host Host.Protocol Host.Renderer

def wideCodecError : Reject.CodecError → DataCodec.Error
  | .truncated => .truncated | .badMagic => .badMagic | .badVersion => .badVersion | .badTag => .badTag
  | .nonCanonicalNat => .nonCanonicalNat | .malformedUTF8 => .malformedUTF8 | .trailingBytes => .trailingBytes
  | .tooLarge => .tooLarge | .tooDeep => .tooDeep | .natTooWide => .natTooWide

theorem wide_codecError (value : DataCodec.Error) : wideCodecError (codecError value) = value := by cases value <;> rfl

theorem codecError_injective (left right : DataCodec.Error) (same : codecError left = codecError right) : left = right := by
  simpa only [wide_codecError] using congrArg wideCodecError same

def wideTransport : Reject.Transport → Machine.TransportReject
  | .malformed => .legacy .malformed | .epoch => .legacy .epoch | .sequence => .legacy .sequence
  | .deadTarget => .legacy .deadTarget | .disabled => .legacy .disabled | .wrongKind => .legacy .wrongKind
  | .oldValueGeneration => .legacy .oldValueGeneration | .compositionSequence => .legacy .compositionSequence
  | .busy => .legacy .busy | .desync => .legacy .desync
  | .wrongPhase => .wrongPhase | .wrongAckPhase => .wrongAckPhase
  | .wrongAckGeneration => .wrongAckGeneration | .wrongAckCommit => .wrongAckCommit
  | .wrongRecoveryGeneration => .wrongRecoveryGeneration | .retired => .retired

theorem wide_transport (value : Machine.TransportReject) : wideTransport (transport value) = value := by
  cases value with
  | legacy reason => cases reason <;> rfl
  | _ => rfl

def wideResource : Reject.Resource → Machine.ResourceReason
  | .allocationExhausted => .allocationExhausted | .wireValueOutOfRange => .wireValueOutOfRange
  | .identifierExhausted => .identifierExhausted

theorem wide_resource (value : Machine.ResourceReason) : wideResource (resource value) = value := by cases value <;> rfl

def wideAppRefusal : Reject.Refusal → Option Producer.Refusal
  | .unsupportedEvent => some .unsupportedEvent
  | .busy => some .busy | .halted => some .halted | .deferred => some .deferred
  | .routeWrongCode => some (.route .wrongCode) | .routeUnknownCode => some (.route .unknownCode)
  | .routeNoncanonical => some (.route .noncanonical) | .routeStale => some (.route .stale)
  | .activationMissingCode => some (.activation .missingCode)
  | .activationParameterCode => some (.activation .parameterCode)
  | .activationParameterIllTyped => some (.activation .parameterIllTyped)
  | .legacyEmptyDrain | .legacyUnready => none

theorem wide_appRefusal (value : Producer.Refusal) : wideAppRefusal (appRefusal value) = some value := by
  cases value with
  | route error => cases error <;> rfl
  | activation error => cases error <;> rfl
  | _ => rfl

def wideLegacyRefusal : Reject.Refusal → Option Session2.Legacy.Refusal
  | .legacyEmptyDrain => some .emptyDrain | .legacyUnready => some .unready
  | _ => none

theorem wide_legacyRefusal (value : Session2.Legacy.Refusal) : wideLegacyRefusal (legacyRefusal value) = some value := by cases value <;> rfl

theorem wide_legacyRefusal_app_none (value : Producer.Refusal) : wideLegacyRefusal (appRefusal value) = none := by
  cases value with
  | route error => cases error <;> rfl
  | activation error => cases error <;> rfl
  | _ => rfl

theorem refusal_families_disjoint (app : Producer.Refusal) (legacy : Session2.Legacy.Refusal) :
    appRefusal app ≠ legacyRefusal legacy := by
  intro same
  have image := congrArg wideLegacyRefusal same
  rw [wide_legacyRefusal_app_none,wide_legacyRefusal] at image
  contradiction

abbrev AppRejection := Session2.Reject Producer.Refusal Producer.CommandBytes.EncodeError Session2.App.InboundError

def wideAppReject : Reject.Reason → Option AppRejection
  | .transport reason => some (.transport (wideTransport reason))
  | .refused reason => (wideAppRefusal reason).map Session2.Reject.refused
  | .inboundCodec error => some (.inbound (.codec (wideCodecError error)))
  | .wrongModuleEpoch => some (.inbound .wrongModuleEpoch)
  | .commandTooMany => some (.command .tooMany)
  | .commandNotCommand index => some (.command (.command index.toNat .notCommand))
  | .commandCodec index error => some (.command (.command index.toNat (.codec (wideCodecError error))))
  | .commandTotalTooLarge => some (.command .totalTooLarge)
  | .resource reason => some (.resource (wideResource reason))
  | .capacity publicNeed heldNeed => some (.capacity publicNeed.toNat heldNeed.toNat)
  | .requestDecode _ => none

theorem appReject_exact (value : AppRejection) (image : Reject.Reason) (done : appReject value = .ok image) :
    wideAppReject image = some value := by
  cases value with
  | transport reason => cases done; simp [wideAppReject,wide_transport]
  | refused reason => cases done; simp [wideAppReject,wide_appRefusal]
  | inbound error => cases error <;> cases done <;> simp [wideAppReject,appInbound,wide_codecError]
  | resource reason => cases done; simp [wideAppReject,wide_resource]
  | command error => cases error with
    | tooMany => cases done; rfl
    | totalTooLarge => cases done; rfl
    | command index error =>
      cases checked : narrow index with
      | error error => simp [appReject,commandFailure,checked,bind,Except.bind] at done
      | ok word =>
        cases error <;> simp only [appReject,commandFailure,checked,bind,Except.bind] at done <;>
          cases done <;> simp [wideAppReject,narrow_exact index word checked,wide_codecError]
  | capacity publicNeed heldNeed =>
      unfold appReject at done
      obtain ⟨publicWord,publicDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
      obtain ⟨heldWord,heldDone,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
      change Except.ok (Reject.Reason.capacity publicWord heldWord) = .ok image at finished
      cases finished
      simp [wideAppReject,narrow_exact _ _ publicDone,narrow_exact _ _ heldDone]

theorem appReject_injective_on_success (left right : AppRejection) (image : Reject.Reason)
    (leftDone : appReject left = .ok image) (rightDone : appReject right = .ok image) : left = right := by
  exact Option.some.inj ((appReject_exact left image leftDone).symm.trans (appReject_exact right image rightDone))
end Lakeport.Web.Wire2.Model
