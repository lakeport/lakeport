import LakeportWeb.Wire.Raw
namespace Lakeport.Web.Wire2.Reject
open Wire.Raw

inductive Transport where
  | malformed | epoch | sequence | deadTarget | disabled | wrongKind | oldValueGeneration | compositionSequence | busy | desync | wrongPhase | wrongAckPhase | wrongAckGeneration | wrongAckCommit | wrongRecoveryGeneration | retired
  deriving Repr, DecidableEq
def Transport.code : Transport → UInt32
  | .malformed => 0
  | .epoch => 1
  | .sequence => 2
  | .deadTarget => 3
  | .disabled => 4
  | .wrongKind => 5
  | .oldValueGeneration => 6
  | .compositionSequence => 7
  | .busy => 8
  | .desync => 9
  | .wrongPhase => 10
  | .wrongAckPhase => 11
  | .wrongAckGeneration => 12
  | .wrongAckCommit => 13
  | .wrongRecoveryGeneration => 14
  | .retired => 15
def Transport.fromCode : UInt32 → Option Transport
  | 0 => some .malformed
  | 1 => some .epoch
  | 2 => some .sequence
  | 3 => some .deadTarget
  | 4 => some .disabled
  | 5 => some .wrongKind
  | 6 => some .oldValueGeneration
  | 7 => some .compositionSequence
  | 8 => some .busy
  | 9 => some .desync
  | 10 => some .wrongPhase
  | 11 => some .wrongAckPhase
  | 12 => some .wrongAckGeneration
  | 13 => some .wrongAckCommit
  | 14 => some .wrongRecoveryGeneration
  | 15 => some .retired
  | _ => none
theorem Transport.from_code (value : Transport) : fromCode (code value) = some value := by cases value <;> rfl

inductive Refusal where
  | busy | halted | deferred | routeWrongCode | routeUnknownCode | routeNoncanonical | routeStale | activationMissingCode | activationParameterCode | activationParameterIllTyped | unsupportedEvent | legacyEmptyDrain | legacyUnready
  deriving Repr, DecidableEq
def Refusal.code : Refusal → UInt32
  | .busy => 0
  | .halted => 1
  | .deferred => 2
  | .routeWrongCode => 3
  | .routeUnknownCode => 4
  | .routeNoncanonical => 5
  | .routeStale => 6
  | .activationMissingCode => 7
  | .activationParameterCode => 8
  | .activationParameterIllTyped => 9
  | .unsupportedEvent => 10
  | .legacyEmptyDrain => 258
  | .legacyUnready => 259
def Refusal.fromCode : UInt32 → Option Refusal
  | 0 => some .busy
  | 1 => some .halted
  | 2 => some .deferred
  | 3 => some .routeWrongCode
  | 4 => some .routeUnknownCode
  | 5 => some .routeNoncanonical
  | 6 => some .routeStale
  | 7 => some .activationMissingCode
  | 8 => some .activationParameterCode
  | 9 => some .activationParameterIllTyped
  | 10 => some .unsupportedEvent
  | 258 => some .legacyEmptyDrain
  | 259 => some .legacyUnready
  | _ => none
theorem Refusal.from_code (value : Refusal) : fromCode (code value) = some value := by cases value <;> rfl

inductive CodecError where
  | truncated | badMagic | badVersion | badTag | nonCanonicalNat | malformedUTF8 | trailingBytes | tooLarge | tooDeep | natTooWide
  deriving Repr, DecidableEq
def CodecError.code : CodecError → UInt32
  | .truncated => 0
  | .badMagic => 1
  | .badVersion => 2
  | .badTag => 3
  | .nonCanonicalNat => 4
  | .malformedUTF8 => 5
  | .trailingBytes => 6
  | .tooLarge => 7
  | .tooDeep => 8
  | .natTooWide => 9
def CodecError.fromCode : UInt32 → Option CodecError
  | 0 => some .truncated
  | 1 => some .badMagic
  | 2 => some .badVersion
  | 3 => some .badTag
  | 4 => some .nonCanonicalNat
  | 5 => some .malformedUTF8
  | 6 => some .trailingBytes
  | 7 => some .tooLarge
  | 8 => some .tooDeep
  | 9 => some .natTooWide
  | _ => none
theorem CodecError.from_code (value : CodecError) : fromCode (code value) = some value := by cases value <;> rfl

inductive Resource where
  | allocationExhausted | wireValueOutOfRange | identifierExhausted
  deriving Repr, DecidableEq
def Resource.code : Resource → UInt32
  | .allocationExhausted => 0
  | .wireValueOutOfRange => 1
  | .identifierExhausted => 2
def Resource.fromCode : UInt32 → Option Resource
  | 0 => some .allocationExhausted
  | 1 => some .wireValueOutOfRange
  | 2 => some .identifierExhausted
  | _ => none
theorem Resource.from_code (value : Resource) : fromCode (code value) = some value := by cases value <;> rfl

inductive RequestDecode where
  | rawTooLarge | rawTruncated | rawBadMagic | rawBadVersion | rawMalformedUTF8 | rawTrailingBytes | rawImpossibleCount | invalidSchema | invalidRecord | invalidKind | invalidOrigin | reservedWord | packWrongCount | packNonzeroPadding | rawMalformedPayload
  deriving Repr, DecidableEq
def RequestDecode.code : RequestDecode → UInt32
  | .rawTooLarge => 0
  | .rawTruncated => 1
  | .rawBadMagic => 2
  | .rawBadVersion => 3
  | .rawMalformedUTF8 => 4
  | .rawTrailingBytes => 5
  | .rawImpossibleCount => 6
  | .invalidSchema => 7
  | .invalidRecord => 8
  | .invalidKind => 9
  | .invalidOrigin => 10
  | .reservedWord => 11
  | .packWrongCount => 12
  | .rawMalformedPayload => 14
  | .packNonzeroPadding => 13
def RequestDecode.fromCode : UInt32 → Option RequestDecode
  | 0 => some .rawTooLarge
  | 1 => some .rawTruncated
  | 2 => some .rawBadMagic
  | 3 => some .rawBadVersion
  | 4 => some .rawMalformedUTF8
  | 5 => some .rawTrailingBytes
  | 6 => some .rawImpossibleCount
  | 7 => some .invalidSchema
  | 8 => some .invalidRecord
  | 9 => some .invalidKind
  | 10 => some .invalidOrigin
  | 11 => some .reservedWord
  | 12 => some .packWrongCount
  | 14 => some .rawMalformedPayload
  | 13 => some .packNonzeroPadding
  | _ => none
theorem RequestDecode.from_code (value : RequestDecode) : fromCode (code value) = some value := by cases value <;> rfl

/-- Closed finite wire DTO. Model Nats are narrowed separately and checked. -/
inductive Reason where
  | transport (reason : Transport)
  | refused (reason : Refusal)
  | inboundCodec (error : CodecError)
  | wrongModuleEpoch
  | commandTooMany
  | commandNotCommand (index : UInt32)
  | commandCodec (index : UInt32) (error : CodecError)
  | commandTotalTooLarge
  | resource (reason : Resource)
  | capacity (needPublic needHeld : UInt32)
  | requestDecode (reason : RequestDecode)
  deriving Repr, DecidableEq

inductive Error where
  | raw (reason : Wire.Raw.Error)
  | invalidSchema | invalidRecord | invalidCode | reservedWord
  deriving Repr, DecidableEq

def fields : Reason → UInt32 × UInt32 × UInt32 × UInt32
  | .transport reason => (0,reason.code,0,0)
  | .refused reason => (1,reason.code,0,0)
  | .inboundCodec error => (2,error.code,0,0)
  | .wrongModuleEpoch => (3,0,0,0)
  | .commandTooMany => (4,0,0,0)
  | .commandNotCommand index => (5,0,index,0)
  | .commandCodec index error => (6,error.code,index,0)
  | .commandTotalTooLarge => (7,0,0,0)
  | .resource reason => (8,reason.code,0,0)
  | .capacity publicNeed heldNeed => (9,0,publicNeed,heldNeed)
  | .requestDecode reason => (10,reason.code,0,0)

def record (reason : Reason) : Wire.Raw.Record :=
  let (kind,code,a,b) := fields reason
  ⟨0x2500,[kind,code,a,b,0,0],[],none⟩

def parseFields : UInt32 → UInt32 → UInt32 → UInt32 → Option Reason
  | 0,code,0,0 => (Transport.fromCode code).map Reason.transport
  | 1,code,0,0 => (Refusal.fromCode code).map Reason.refused
  | 2,code,0,0 => (CodecError.fromCode code).map Reason.inboundCodec
  | 3,0,0,0 => some .wrongModuleEpoch
  | 4,0,0,0 => some .commandTooMany
  | 5,0,index,0 => some (.commandNotCommand index)
  | 6,code,index,0 => (CodecError.fromCode code).map (Reason.commandCodec index)
  | 7,0,0,0 => some .commandTotalTooLarge
  | 8,code,0,0 => (Resource.fromCode code).map Reason.resource
  | 9,0,publicNeed,heldNeed => some (.capacity publicNeed heldNeed)
  | 10,code,0,0 => (RequestDecode.fromCode code).map Reason.requestDecode
  | _,_,_,_ => none

def parseRecord (r : Wire.Raw.Record) : Except Error Reason :=
  match r.tag,r.numbers,r.texts,r.payload with
  | 0x2500,[kind,code,a,b,z1,z2],[],none =>
      if z1 != 0 || z2 != 0 then .error .reservedWord else
      match parseFields kind code a b with
      | none => .error .invalidCode
      | some reason => .ok reason
  | _,_,_,_ => .error .invalidRecord

def frame (reason : Reason) : Wire.Raw.Frame := ⟨3,[record reason]⟩
def encode (reason : Reason) : Except Error Bytes :=
  (Wire.Raw.encode (frame reason)).mapError Error.raw

def decodeFrame (f : Wire.Raw.Frame) : Except Error Reason :=
  if f.schemaVersion != 3 then .error .invalidSchema else
  match f.records with
  | [r] => parseRecord r
  | _ => .error .invalidRecord

def decode (bytes : Bytes) : Except Error Reason := do
  let f ← (Wire.Raw.decodeCount bytes).mapError Error.raw
  decodeFrame f

/-- No ordinary fault record exists. The future exported boundary retains the
    terminal empty-output sentinel; this value is not a recoverable rejection. -/
def terminalFaultSentinel : Bytes × Bytes := ([],[])

theorem terminalFault_empty : terminalFaultSentinel = ([],[]) := rfl

theorem frame_size (reason : Reason) : Wire.Raw.frameSize (frame reason) = 56 := by
  cases reason <;> rfl

theorem fields_roundtrip (reason : Reason) :
    let (kind,code,a,b) := fields reason
    parseFields kind code a b = some reason := by
  cases reason <;> simp [fields,parseFields,Transport.from_code,Refusal.from_code,CodecError.from_code,Resource.from_code,RequestDecode.from_code]

theorem record_roundtrip (reason : Reason) : parseRecord (record reason) = .ok reason := by
  cases reason <;> simp [parseRecord,record,fields,parseFields,Transport.from_code,Refusal.from_code,CodecError.from_code,Resource.from_code,RequestDecode.from_code]

theorem Transport.code_from (word : UInt32) (value : Transport) (done : fromCode word = some value) :
    code value = word := by
  unfold fromCode at done
  split at done <;> cases done <;> rfl

theorem Refusal.code_from (word : UInt32) (value : Refusal) (done : fromCode word = some value) :
    code value = word := by
  unfold fromCode at done
  split at done <;> cases done <;> rfl

theorem CodecError.code_from (word : UInt32) (value : CodecError) (done : fromCode word = some value) :
    code value = word := by
  unfold fromCode at done
  split at done <;> cases done <;> rfl

theorem Resource.code_from (word : UInt32) (value : Resource) (done : fromCode word = some value) :
    code value = word := by
  unfold fromCode at done
  split at done <;> cases done <;> rfl

theorem RequestDecode.code_from (word : UInt32) (value : RequestDecode) (done : fromCode word = some value) :
    code value = word := by
  unfold fromCode at done
  split at done <;> cases done <;> rfl

theorem parseFields_exact (kind code a b : UInt32) (reason : Reason)
    (done : parseFields kind code a b = some reason) : fields reason = (kind,code,a,b) := by
  have transport (word : UInt32) (r : Reason)
      (h : (Transport.fromCode word).map Reason.transport = some r) : fields r = (0,word,0,0) := by
    obtain ⟨v,hv,rfl⟩ := Option.map_eq_some_iff.mp h
    simp [fields,Transport.code_from word v hv]
  have refused (word : UInt32) (r : Reason)
      (h : (Refusal.fromCode word).map Reason.refused = some r) : fields r = (1,word,0,0) := by
    obtain ⟨v,hv,rfl⟩ := Option.map_eq_some_iff.mp h
    simp [fields,Refusal.code_from word v hv]
  have inbound (word : UInt32) (r : Reason)
      (h : (CodecError.fromCode word).map Reason.inboundCodec = some r) : fields r = (2,word,0,0) := by
    obtain ⟨v,hv,rfl⟩ := Option.map_eq_some_iff.mp h
    simp [fields,CodecError.code_from word v hv]
  have command (word index : UInt32) (r : Reason)
      (h : (CodecError.fromCode word).map (Reason.commandCodec index) = some r) : fields r = (6,word,index,0) := by
    obtain ⟨v,hv,rfl⟩ := Option.map_eq_some_iff.mp h
    simp [fields,CodecError.code_from word v hv]
  have resource (word : UInt32) (r : Reason)
      (h : (Resource.fromCode word).map Reason.resource = some r) : fields r = (8,word,0,0) := by
    obtain ⟨v,hv,rfl⟩ := Option.map_eq_some_iff.mp h
    simp [fields,Resource.code_from word v hv]
  have request (word : UInt32) (r : Reason)
      (h : (RequestDecode.fromCode word).map Reason.requestDecode = some r) : fields r = (10,word,0,0) := by
    obtain ⟨v,hv,rfl⟩ := Option.map_eq_some_iff.mp h
    simp [fields,RequestDecode.code_from word v hv]
  unfold parseFields at done
  split at done
  all_goals first
    | exact transport _ _ done
    | exact refused _ _ done
    | exact inbound _ _ done
    | exact command _ _ _ done
    | exact resource _ _ done
    | exact request _ _ done
    | cases done <;> rfl

theorem parseRecord_exact (r : Wire.Raw.Record) (reason : Reason)
    (done : parseRecord r = .ok reason) : record reason = r := by
  rcases r with ⟨tag,numbers,texts,payload⟩
  unfold parseRecord at done
  split at done
  · split at done
    · contradiction
    · split at done
      · contradiction
      · rename_i decoded fieldsDone
        have exactFields := parseFields_exact _ _ _ _ decoded fieldsDone
        cases done
        simp_all [record]
  · contradiction


theorem frame_encodable (reason : Reason) : Wire.Raw.encodable (frame reason) = true := by
  cases reason <;> rfl

theorem encode_productive (reason : Reason) : encode reason = .ok (Wire.Raw.encodeBody (frame reason)) := by
  simp [encode,Wire.Raw.encode,frame_encodable,Except.mapError]

theorem decodeFrame_exact (f : Wire.Raw.Frame) (reason : Reason)
    (done : decodeFrame f = .ok reason) : f = frame reason := by
  rcases f with ⟨schema,records⟩
  unfold decodeFrame at done
  split at done
  · contradiction
  · split at done
    · rename_i r shape
      have parsed := parseRecord_exact r reason done
      simp_all [frame]
    · contradiction

theorem decode_encode (reason : Reason) (bytes : Bytes) (done : encode reason = .ok bytes) :
    decode bytes = .ok reason := by
  cases encoded : Wire.Raw.encode (frame reason) with
  | error error => simp [encode,encoded,Except.mapError] at done
  | ok bs =>
      simp only [encode,encoded,Except.mapError,Except.ok.injEq] at done
      subst bs
      have raw := Wire.Raw.decode_encode _ _ encoded
      simp [decode,Wire.Raw.decodeCount_eq,raw,Except.mapError,bind,Except.bind,decodeFrame,frame,record_roundtrip]

theorem encode_decode (bytes : Bytes) (reason : Reason) (done : decode bytes = .ok reason) :
    encode reason = .ok bytes := by
  unfold decode at done
  cases decoded : Wire.Raw.decodeCount bytes with
  | error error => simp [decoded,Except.mapError,bind,Except.bind] at done
  | ok f =>
      simp only [decoded,Except.mapError,bind,Except.bind] at done
      have shape := decodeFrame_exact f reason done
      subst f
      have raw := Wire.Raw.decodeCount_exact bytes _ decoded
      rw [Wire.Raw.encodeTail_eq] at raw
      simp [encode,raw,Except.mapError]

theorem encode_size_exact (reason : Reason) (bytes : Bytes) (done : encode reason = .ok bytes) :
    bytes.length = 56 := by
  cases encoded : Wire.Raw.encode (frame reason) with
  | error error => simp [encode,encoded,Except.mapError] at done
  | ok bs =>
      simp only [encode,encoded,Except.mapError,Except.ok.injEq] at done
      subst bs
      exact (Wire.Raw.encode_size _ _ encoded).1.trans (frame_size reason)

theorem decode_size_exact (bytes : Bytes) (reason : Reason) (done : decode bytes = .ok reason) :
    bytes.length = 56 := encode_size_exact reason bytes (encode_decode bytes reason done)
end Lakeport.Web.Wire2.Reject
