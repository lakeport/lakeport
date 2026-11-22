import LakeportWeb.Wire2.Reject
namespace Lakeport.Web.Wire2.RejectX
open Wire.Raw

def tableRevision : Nat := 1
inductive LegacyInbound where
  | wrongCode | malformed | unknownId
  deriving Repr, DecidableEq

def LegacyInbound.code : LegacyInbound → UInt32
  | .wrongCode => 256 | .malformed => 257 | .unknownId => 258

def LegacyInbound.fromCode : UInt32 → Option LegacyInbound
  | 256 => some .wrongCode | 257 => some .malformed | 258 => some .unknownId | _ => none

inductive Reason where
  | base (reason : Reject.Reason)
  | legacyInbound (reason : LegacyInbound)
  deriving Repr, DecidableEq

def fields : Reason → UInt32 × UInt32 × UInt32 × UInt32
  | .base reason => Reject.fields reason
  | .legacyInbound reason => (11,reason.code,0,0)

def parseFields (kind code a b : UInt32) : Option Reason :=
  match Reject.parseFields kind code a b with
  | some reason => some (.base reason)
  | none => match kind,a,b with
      | 11,0,0 => (LegacyInbound.fromCode code).map .legacyInbound
      | _,_,_ => none

def record (reason : Reason) : Record :=
  let (kind,code,a,b) := fields reason
  ⟨0x2500,[kind,code,a,b,0,0],[],none⟩

def parseRecord (r : Record) : Except Reject.Error Reason :=
  match r.tag,r.numbers,r.texts,r.payload with
  | 0x2500,[kind,code,a,b,z1,z2],[],none =>
      if z1 != 0 || z2 != 0 then .error .reservedWord else
      match parseFields kind code a b with
      | none => .error .invalidCode | some reason => .ok reason
  | _,_,_,_ => .error .invalidRecord

def frame (reason : Reason) : Frame := ⟨3,[record reason]⟩
def encode (reason : Reason) : Except Reject.Error Bytes :=
  (Wire.Raw.encode (frame reason)).mapError Reject.Error.raw

def decodeFrame (frame : Frame) : Except Reject.Error Reason :=
  if frame.schemaVersion != 3 then .error .invalidSchema else
  match frame.records with
  | [record] => parseRecord record
  | _ => .error .invalidRecord

def decode (bytes : Bytes) : Except Reject.Error Reason := do
  let frame ← (Wire.Raw.decodeCount bytes).mapError Reject.Error.raw
  decodeFrame frame

theorem LegacyInbound.from_code (value : LegacyInbound) : fromCode (code value) = some value := by
  cases value <;> rfl

theorem LegacyInbound.code_from (word : UInt32) (value : LegacyInbound) (done : fromCode word = some value) :
    code value = word := by
  unfold fromCode at done
  split at done <;> cases done <;> rfl

theorem base_kind_bound (reason : Reject.Reason) : (Reject.fields reason).1.toNat ≤ 10 := by
  cases reason <;> simp [Reject.fields]

theorem base_kind11 (code a b : UInt32) : Reject.parseFields 11 code a b = none := rfl

theorem fields_roundtrip (reason : Reason) :
    parseFields (fields reason).1 (fields reason).2.1 (fields reason).2.2.1 (fields reason).2.2.2 = some reason := by
  cases reason with
  | base reason =>
    cases reason <;> simp [fields,parseFields,Reject.fields,Reject.parseFields,
      Reject.Transport.from_code,Reject.Refusal.from_code,Reject.CodecError.from_code,
      Reject.Resource.from_code,Reject.RequestDecode.from_code]
  | legacyInbound reason => simp [fields,parseFields,base_kind11,LegacyInbound.from_code]

theorem parseFields_exact (kind code a b : UInt32) (reason : Reason)
    (done : parseFields kind code a b = some reason) : fields reason = (kind,code,a,b) := by
  unfold parseFields at done
  cases parsed : Reject.parseFields kind code a b with
  | some base =>
      simp only [parsed,Option.some.injEq] at done
      subst reason
      exact Reject.parseFields_exact kind code a b base parsed
  | none =>
      simp only [parsed] at done
      split at done
      · obtain ⟨value,found,rfl⟩ := Option.map_eq_some_iff.mp done
        simp_all [fields,LegacyInbound.code_from code value found]
      · contradiction

theorem record_roundtrip (reason : Reason) : parseRecord (record reason) = .ok reason := by
  simp [parseRecord,record,fields_roundtrip]

theorem parseRecord_exact (r : Record) (reason : Reason) (done : parseRecord r = .ok reason) : record reason = r := by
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

theorem frame_size (reason : Reason) : Wire.Raw.frameSize (frame reason) = 56 := by
  cases reason <;> rfl

theorem frame_encodable (reason : Reason) : Wire.Raw.encodable (frame reason) = true := by
  cases reason with
  | base reason => cases reason <;> rfl
  | legacyInbound reason => rfl

theorem encode_productive (reason : Reason) : encode reason = .ok (Wire.Raw.encodeBody (frame reason)) := by
  simp [encode,Wire.Raw.encode,frame_encodable,Except.mapError]

theorem decodeFrame_exact (f : Frame) (reason : Reason) (done : decodeFrame f = .ok reason) : f = frame reason := by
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
  have raw : Wire.Raw.encode (frame reason) = .ok bytes := by
    unfold encode at done
    cases encoded : Wire.Raw.encode (frame reason) <;> simp_all [Except.mapError]
  have round := Wire.Raw.decode_encode (frame reason) bytes raw
  simp [decode,Wire.Raw.decodeCount_eq,round,Except.mapError,bind,Except.bind,decodeFrame,frame,record_roundtrip]

theorem encode_decode (bytes : Bytes) (reason : Reason) (done : decode bytes = .ok reason) :
    encode reason = .ok bytes := by
  unfold decode at done
  cases parsed : Wire.Raw.decodeCount bytes with
  | error error => simp [parsed,Except.mapError,bind,Except.bind] at done
  | ok f =>
      simp only [parsed,Except.mapError,bind,Except.bind] at done
      have shape := decodeFrame_exact f reason done
      have raw := Wire.Raw.decodeCount_exact bytes f parsed
      rw [Wire.Raw.encodeTail_eq] at raw
      simp [encode,← shape,raw,Except.mapError]

theorem encode_size_exact (reason : Reason) (bytes : Bytes) (done : encode reason = .ok bytes) : bytes.length = 56 := by
  have raw : Wire.Raw.encode (frame reason) = .ok bytes := by
    unfold encode at done
    cases encoded : Wire.Raw.encode (frame reason) <;> simp_all [Except.mapError]
  exact (Wire.Raw.encode_size _ _ raw).1.trans (frame_size reason)

theorem decode_size_exact (bytes : Bytes) (reason : Reason) (done : decode bytes = .ok reason) : bytes.length = 56 :=
  encode_size_exact reason bytes (encode_decode bytes reason done)

theorem base_encode (reason : Reject.Reason) : encode (.base reason) = Reject.encode reason := rfl

theorem base_decode_iff (bytes : Bytes) (reason : Reject.Reason) :
    decode bytes = .ok (.base reason) ↔ Reject.decode bytes = .ok reason := by
  constructor
  · intro done
    have encoded := encode_decode bytes (.base reason) done
    rw [base_encode] at encoded
    exact Reject.decode_encode reason bytes encoded
  · intro done
    have encoded := Reject.encode_decode bytes reason done
    rw [← base_encode] at encoded
    exact decode_encode (.base reason) bytes encoded

theorem old_reader_rejects_new (reason : LegacyInbound) (bytes : Bytes)
    (done : encode (.legacyInbound reason) = .ok bytes) : Reject.decode bytes = .error .invalidCode := by
  have raw : Wire.Raw.encode (frame (.legacyInbound reason)) = .ok bytes := by
    unfold encode at done
    cases encoded : Wire.Raw.encode (frame (.legacyInbound reason)) <;> simp_all [Except.mapError]
  have parsed := Wire.Raw.decode_encode _ _ raw
  simp [Reject.decode,Wire.Raw.decodeCount_eq,parsed,Except.mapError,bind,Except.bind,
    Reject.decodeFrame,frame,record,fields,Reject.parseRecord,base_kind11]

theorem parseFields_none_base (kind code a b : UInt32)
    (none : parseFields kind code a b = Option.none) : Reject.parseFields kind code a b = Option.none := by
  cases parsed : Reject.parseFields kind code a b with
  | none => rfl
  | some reason => simp [parseFields,parsed] at none

theorem parseRecord_error_base (record : Record) (error : Reject.Error)
    (done : parseRecord record = .error error) : Reject.parseRecord record = .error error := by
  rcases record with ⟨tag,numbers,texts,payload⟩
  unfold parseRecord at done
  split at done
  · rename_i kind code a b z1 z2 tagEq numbersEq textsEq payloadEq
    split at done
    · cases done; simp_all [Reject.parseRecord]
    · rename_i reserved
      cases parsed : parseFields kind code a b with
      | none =>
          have base := parseFields_none_base kind code a b parsed
          simp only [parsed] at done
          cases done
          simp_all [Reject.parseRecord]
      | some reason => simp [parsed] at done
  · simp_all [Reject.parseRecord]

theorem decodeFrame_error_base (frame : Frame) (error : Reject.Error)
    (done : decodeFrame frame = .error error) : Reject.decodeFrame frame = .error error := by
  rcases frame with ⟨schema,records⟩
  unfold decodeFrame at done
  split at done
  · cases done; simp_all [Reject.decodeFrame]
  · split at done
    · rename_i r shape
      have base := parseRecord_error_base r error done
      simp_all [Reject.decodeFrame]
    · simp_all [Reject.decodeFrame]

theorem decode_error_base (bytes : Bytes) (error : Reject.Error)
    (done : decode bytes = .error error) : Reject.decode bytes = .error error := by
  unfold decode at done
  cases parsed : Wire.Raw.decodeCount bytes with
  | error raw =>
      simp only [parsed,Except.mapError,bind,Except.bind,Except.error.injEq] at done
      subst error
      simp [Reject.decode,parsed,Except.mapError,bind,Except.bind]
  | ok frame =>
      simp only [parsed,Except.mapError,bind,Except.bind] at done
      have base := decodeFrame_error_base frame error done
      simp [Reject.decode,parsed,Except.mapError,bind,Except.bind,base]
end Lakeport.Web.Wire2.RejectX
