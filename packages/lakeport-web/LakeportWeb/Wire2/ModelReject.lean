import LakeportWeb.Wire2.Model
namespace Lakeport.Web.Wire2.Model
open Lakeport Host Host.Protocol Host.Renderer

def transport : Machine.TransportReject → Reject.Transport
  | .legacy .malformed => .malformed | .legacy .epoch => .epoch | .legacy .sequence => .sequence
  | .legacy .deadTarget => .deadTarget | .legacy .disabled => .disabled | .legacy .wrongKind => .wrongKind
  | .legacy .oldValueGeneration => .oldValueGeneration | .legacy .compositionSequence => .compositionSequence
  | .legacy .busy => .busy | .legacy .desync => .desync
  | .wrongPhase => .wrongPhase | .wrongAckPhase => .wrongAckPhase
  | .wrongAckGeneration => .wrongAckGeneration | .wrongAckCommit => .wrongAckCommit
  | .wrongRecoveryGeneration => .wrongRecoveryGeneration | .retired => .retired

def resource : Machine.ResourceReason → Reject.Resource
  | .allocationExhausted => .allocationExhausted
  | .wireValueOutOfRange => .wireValueOutOfRange
  | .identifierExhausted => .identifierExhausted

def codecError : DataCodec.Error → Reject.CodecError
  | .truncated => .truncated | .badMagic => .badMagic | .badVersion => .badVersion | .badTag => .badTag
  | .nonCanonicalNat => .nonCanonicalNat | .malformedUTF8 => .malformedUTF8 | .trailingBytes => .trailingBytes
  | .tooLarge => .tooLarge | .tooDeep => .tooDeep | .natTooWide => .natTooWide

def appRefusal : Producer.Refusal → Reject.Refusal
  | .unsupportedEvent => .unsupportedEvent
  | .busy => .busy | .halted => .halted | .deferred => .deferred
  | .route .wrongCode => .routeWrongCode | .route .unknownCode => .routeUnknownCode
  | .route .noncanonical => .routeNoncanonical | .route .stale => .routeStale
  | .activation .missingCode => .activationMissingCode
  | .activation .parameterCode => .activationParameterCode
  | .activation .parameterIllTyped => .activationParameterIllTyped

def legacyRefusal : Session2.Legacy.Refusal → Reject.Refusal
  | .emptyDrain => .legacyEmptyDrain | .unready => .legacyUnready

def appInbound : Session2.App.InboundError → Reject.Reason
  | .codec error => .inboundCodec (codecError error)
  | .wrongModuleEpoch => .wrongModuleEpoch

def commandFailure : Session2.BatchFailure Producer.CommandBytes.EncodeError → Except Error Reject.Reason
  | .tooMany => .ok .commandTooMany
  | .totalTooLarge => .ok .commandTotalTooLarge
  | .command index error => do
      let index ← narrow index
      match error with
      | .notCommand => pure (.commandNotCommand index)
      | .codec error => pure (.commandCodec index (codecError error))

def appReject : Session2.Reject Producer.Refusal Producer.CommandBytes.EncodeError Session2.App.InboundError →
    Except Error Reject.Reason
  | .transport reason => .ok (.transport (transport reason))
  | .refused reason => .ok (.refused (appRefusal reason))
  | .inbound error => .ok (appInbound error)
  | .command error => commandFailure error
  | .resource reason => .ok (.resource (resource reason))
  | .capacity publicNeed heldNeed => do
      let publicNeed ← narrow publicNeed
      let heldNeed ← narrow heldNeed
      pure (.capacity publicNeed heldNeed)

/-- Decoder-only table excludes Pack.outOfRange; Request2.decode_not_outOfRange
    supplies the actual decoder image restriction. Encoder failures are separate. -/
def requestDecode : Request2.Error → Option Reject.RequestDecode
  | .raw .tooLarge => some .rawTooLarge | .raw .truncated => some .rawTruncated
  | .raw .badMagic => some .rawBadMagic | .raw .badVersion => some .rawBadVersion
  | .raw .malformedUTF8 => some .rawMalformedUTF8 | .raw .trailingBytes => some .rawTrailingBytes
  | .raw .malformedPayload => some .rawMalformedPayload
  | .raw .impossibleCount => some .rawImpossibleCount
  | .invalidSchema => some .invalidSchema | .invalidRecord => some .invalidRecord
  | .invalidKind => some .invalidKind | .invalidOrigin => some .invalidOrigin
  | .reservedWord => some .reservedWord
  | .pack .wrongCount => some .packWrongCount | .pack .nonzeroPadding => some .packNonzeroPadding
  | .pack .outOfRange => none

end Lakeport.Web.Wire2.Model
