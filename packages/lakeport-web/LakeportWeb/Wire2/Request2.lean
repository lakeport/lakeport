import LakeportWeb.Element.Structural
import LakeportWeb.Wire2.Pack
import LakeportWeb.Wire.Epochs
import LakeportHost.Protocol
namespace Lakeport.Web.Wire2.Request2
open Wire.Raw Host.Protocol

def schemaVersion : UInt32 := 3
inductive Payload where
  | capture (serial capturedGen : UInt32) (kind : EventKind) (compSeq : UInt32) (text : String) (origin : Origin)
  | elementCapture (serial capturedGen : UInt32) (event : ViewApi.ElementEvent)
  | ack (generation hostDeliveryCommit : UInt32)
  | presentationFailed (generation : UInt32)
  | recoverHostInvariant (generation : UInt32)
  | named (messageId : UInt32) (bytes : Bytes)
  | drain | retire | initialize
  deriving Repr, DecidableEq
inductive Error where
  | raw (reason : Wire.Raw.Error)
  | invalidSchema | invalidRecord | invalidKind | invalidOrigin | reservedWord
  | pack (reason : Pack.Error)
  deriving Repr, DecidableEq

namespace Structural
structure Request where
  epoch : Wire.Request.HostEpoch UInt32
  transportSeq : UInt32
  payload : Payload
  deriving Repr, DecidableEq

def kindCode : EventKind → UInt32
  | .click => 0 | .input => 1 | .compositionStart => 2 | .compositionUpdate => 3 | .compositionEnd => 4
def kindFromCode : UInt32 → Option EventKind
  | 0 => some .click | 1 => some .input | 2 => some .compositionStart
  | 3 => some .compositionUpdate | 4 => some .compositionEnd | _ => none
def originCode : Origin → UInt32
  | .captured => 0 | .resync => 1
def originFromCode : UInt32 → Option Origin
  | 0 => some .captured | 1 => some .resync | _ => none

def common (request : Request) : List UInt32 :=
  [request.epoch.owner,request.epoch.lifetime,request.epoch.reload,request.transportSeq,0]

def record (request : Request) : Except Error Wire.Raw.Record :=
  let h := common request
  match request.payload with
  | .capture serial gen kind compSeq text origin =>
      .ok ⟨0x2400,h++[gen,serial,kindCode kind,compSeq,originCode origin],[text],none⟩
  | .ack gen cid => .ok ⟨0x2401,h++[gen,cid],[],none⟩
  | .presentationFailed gen => .ok ⟨0x2402,h++[gen],[],none⟩
  | .recoverHostInvariant gen => .ok ⟨0x2403,h++[gen],[],none⟩
  | .named id bytes => do
      let packed ← (Pack.encode bytes).mapError Error.pack
      .ok ⟨0x2404,h++[id,packed.byteLength]++packed.words,[],none⟩
  | .drain => .ok ⟨0x2405,h,[],none⟩
  | .retire => .ok ⟨0x2406,h,[],none⟩
  | .initialize => .ok ⟨0x2407,h,[],none⟩
  | .elementCapture serial gen event => .ok ⟨0x2408,h++[gen,serial],[],some (ElementWire.Structural.eventToTerm event)⟩

def parseRecord (r : Wire.Raw.Record) : Except Error Request :=
  match r.tag,r.numbers,r.texts,r.payload with
  | 0x2400,[o,l,r,s,z,g,n,k,c,i],[text],none => do
      if z != 0 then .error .reservedWord else
      let some kind := kindFromCode k | .error .invalidKind
      let some origin := originFromCode i | .error .invalidOrigin
      .ok ⟨⟨o,l,r⟩,s,.capture n g kind c text origin⟩
  | 0x2401,[o,l,r,s,z,g,c],[],none =>
      if z != 0 then .error .reservedWord else .ok ⟨⟨o,l,r⟩,s,.ack g c⟩
  | 0x2402,[o,l,r,s,z,g],[],none =>
      if z != 0 then .error .reservedWord else .ok ⟨⟨o,l,r⟩,s,.presentationFailed g⟩
  | 0x2403,[o,l,r,s,z,g],[],none =>
      if z != 0 then .error .reservedWord else .ok ⟨⟨o,l,r⟩,s,.recoverHostInvariant g⟩
  | 0x2404,o::l::r::s::z::id::length::words,[],none => do
      if z != 0 then .error .reservedWord else
      let bytes ← (Pack.decode ⟨length,words⟩).mapError Error.pack
      .ok ⟨⟨o,l,r⟩,s,.named id bytes⟩
  | 0x2405,[o,l,r,s,z],[],none =>
      if z != 0 then .error .reservedWord else .ok ⟨⟨o,l,r⟩,s,.drain⟩
  | 0x2406,[o,l,r,s,z],[],none =>
      if z != 0 then .error .reservedWord else .ok ⟨⟨o,l,r⟩,s,.retire⟩
  | 0x2407,[o,l,r,s,z],[],none =>
      if z != 0 then .error .reservedWord else .ok ⟨⟨o,l,r⟩,s,.initialize⟩
  | 0x2408,[o,l,r,s,z,g,n],[],some t => do
      if z != 0 then .error .reservedWord else
      let some event := ElementWire.Structural.parseEvent t | .error .invalidRecord
      .ok ⟨⟨o,l,r⟩,s,.elementCapture n g event⟩
  | _,_,_,_ => .error .invalidRecord

def encode (request : Request) : Except Error Bytes := do
  let record ← record request
  (Wire.Raw.encode ⟨schemaVersion,[record]⟩).mapError Error.raw

def decodeFrame (frame : Wire.Raw.Frame) : Except Error Request :=
  if frame.schemaVersion != schemaVersion then .error .invalidSchema else
  match frame.records with
  | [record] => parseRecord record
  | _ => .error .invalidRecord

/-- Raw typed shape only; public decoding below adds payload admission before session gates. -/
def decode (bytes : Bytes) : Except Error Request := do
  let frame ← (Wire.Raw.decodeCount bytes).mapError Error.raw
  decodeFrame frame

theorem kind_code (kind : EventKind) : kindFromCode (kindCode kind) = some kind := by cases kind <;> rfl
theorem origin_code (origin : Origin) : originFromCode (originCode origin) = some origin := by cases origin <;> rfl

theorem wrong_schema (frame : Wire.Raw.Frame) (wrong : frame.schemaVersion ≠ schemaVersion) :
    decodeFrame frame = .error .invalidSchema := by simp [decodeFrame,wrong]

theorem encode_size (request : Request) (bytes : Bytes) (done : encode request = .ok bytes) :
    bytes.length ≤ Wire.Raw.maxBytes := by
  unfold encode at done
  cases checked : record request with
  | error error => simp [checked,bind,Except.bind] at done
  | ok r =>
      simp only [checked,bind,Except.bind] at done
      cases encoded : Wire.Raw.encode ⟨schemaVersion,[r]⟩ with
      | error error => simp [encoded,Except.mapError] at done
      | ok bs =>
          simp only [encoded,Except.mapError,Except.ok.injEq] at done
          subst bs
          exact (Wire.Raw.encode_size _ _ encoded).2

theorem kind_from (word : UInt32) (kind : EventKind) (done : kindFromCode word = some kind) :
    kindCode kind = word := by
  unfold kindFromCode at done
  split at done <;> cases done <;> rfl

theorem origin_from (word : UInt32) (origin : Origin) (done : originFromCode word = some origin) :
    originCode origin = word := by
  unfold originFromCode at done
  split at done <;> cases done <;> rfl

theorem record_roundtrip (request : Request) (r : Wire.Raw.Record) (done : record request = .ok r) :
    parseRecord r = .ok request := by
  rcases request with ⟨⟨o,l,reload⟩,seq,payload⟩
  cases payload with
  | named id bytes =>
      cases encoded : Pack.encode bytes with
      | error error => simp [record,encoded,bind,Except.bind,Except.mapError] at done
      | ok packed =>
          simp only [record,encoded,bind,Except.bind,Except.mapError] at done
          cases done
          have round := Pack.decode_encode bytes packed encoded
          simp [parseRecord,common,round,bind,Except.bind,Except.mapError]
  | capture serial gen kind compSeq text origin =>
      cases done
      simp [parseRecord,record,common,kind_code,origin_code]
  | elementCapture serial gen event =>
      cases done
      simp [parseRecord,record,common,ElementWire.Structural.parseEvent_roundtrip]
  | ack gen cid => cases done; rfl
  | presentationFailed gen => cases done; rfl
  | recoverHostInvariant gen => cases done; rfl
  | drain => cases done; rfl
  | retire => cases done; rfl
  | «initialize» => cases done; rfl

theorem decode_encode (request : Request) (bytes : Bytes) (done : encode request = .ok bytes) :
    decode bytes = .ok request := by
  unfold encode at done
  cases checked : record request with
  | error error => simp [checked,bind,Except.bind] at done
  | ok r =>
      simp only [checked,bind,Except.bind] at done
      cases encoded : Wire.Raw.encode ⟨schemaVersion,[r]⟩ with
      | error error => simp [encoded,Except.mapError] at done
      | ok bs =>
          simp only [encoded,Except.mapError,Except.ok.injEq] at done
          subst bs
          have parsed := record_roundtrip request r checked
          have raw := Wire.Raw.decode_encode _ _ encoded
          simpa [decode,Wire.Raw.decodeCount_eq,raw,Except.mapError,bind,Except.bind,decodeFrame,parsed]

theorem parseRecord_exact (r : Wire.Raw.Record) (request : Request)
    (done : parseRecord r = .ok request) : record request = .ok r := by
  have recover {α β γ : Type} (input : Except α β) (f : α → γ) (value : β)
      (h : input.mapError f = .ok value) : input = .ok value := by
    cases input <;> simp_all [Except.mapError]
  rcases r with ⟨tag,numbers,texts,payload⟩
  unfold parseRecord at done
  split at done
  · split at done
    · contradiction
    · split at done
      · rename_i kind kindDone
        split at done
        · rename_i origin originDone
          cases done
          have kindEq := kind_from _ kind kindDone
          have originEq := origin_from _ origin originDone
          simp_all [record,common]
        · contradiction
      · contradiction
  · split at done
    · contradiction
    · cases done; simp_all [record,common]
  · split at done
    · contradiction
    · cases done; simp_all [record,common]
  · split at done
    · contradiction
    · cases done; simp_all [record,common]
  · split at done
    · contradiction
    · simp only [bind,Except.bind,Except.mapError] at done
      split at done
      · contradiction
      · rename_i bytes packedDone
        cases done
        have packed := Pack.encode_decode _ bytes (recover _ Error.pack bytes packedDone)
        simp_all [record,common,bind,Except.bind,Except.mapError]
  · split at done
    · contradiction
    · cases done; simp_all [record,common]
  · split at done
    · contradiction
    · cases done; simp_all [record,common]
  · split at done
    · contradiction
    · cases done; simp_all [record,common]
  · split at done
    · contradiction
    · split at done
      · rename_i event parsed
        cases done
        simp_all [record,common,ElementWire.Structural.parseEvent_exact _ event parsed]
      · contradiction
  · contradiction

theorem decodeFrame_exact (f : Wire.Raw.Frame) (request : Request)
    (done : decodeFrame f = .ok request) :
    ∃ r, f = ⟨schemaVersion,[r]⟩ ∧ record request = .ok r := by
  rcases f with ⟨schema,records⟩
  unfold decodeFrame at done
  split at done
  · contradiction
  · split at done
    · rename_i r shape
      refine ⟨r,?_,parseRecord_exact r request done⟩
      simp_all
    · contradiction

theorem encode_decode (bytes : Bytes) (request : Request) (done : decode bytes = .ok request) :
    encode request = .ok bytes := by
  unfold decode at done
  cases decoded : Wire.Raw.decodeCount bytes with
  | error error => simp [decoded,Except.mapError,bind,Except.bind] at done
  | ok f =>
      simp only [decoded,Except.mapError,bind,Except.bind] at done
      obtain ⟨r,rfl,checked⟩ := decodeFrame_exact f request done
      have raw := Wire.Raw.decodeCount_exact bytes _ decoded
      rw [Wire.Raw.encodeTail_eq] at raw
      simp [encode,checked,raw,bind,Except.bind,Except.mapError]

theorem parseRecord_not_outOfRange (r : Wire.Raw.Record) :
    parseRecord r ≠ .error (.pack .outOfRange) := by
  have packed (image : Pack.Image) (success : Bytes → Request) :
      (do
        let bytes ← (Pack.decode image).mapError Error.pack
        pure (success bytes) : Except Error Request) ≠ .error (.pack .outOfRange) := by
    cases decoded : Pack.decode image with
    | error error =>
        intro h
        simp only [decoded,Except.mapError,bind,Except.bind] at h
        have same := Error.pack.inj (Except.error.inj h)
        subst error
        exact Pack.decode_not_outOfRange image decoded
    | ok bytes =>
        intro h
        cases h
  intro done
  unfold parseRecord at done
  split at done
  all_goals first
    | (solve | simp at done)
    | (split at done
       · simp at done
       · first
         | exact packed _ _ done
         | (repeat' split at done
            all_goals simp at done))

theorem decodeFrame_not_outOfRange (f : Wire.Raw.Frame) :
    decodeFrame f ≠ .error (.pack .outOfRange) := by
  unfold decodeFrame
  split
  · simp
  · split
    · exact parseRecord_not_outOfRange _
    · simp

theorem decode_not_outOfRange (bytes : Bytes) : decode bytes ≠ .error (.pack .outOfRange) := by
  cases decoded : Wire.Raw.decodeCount bytes with
  | error error => simp [decode,decoded,Except.mapError,bind,Except.bind]
  | ok f => simpa [decode,decoded,Except.mapError,bind,Except.bind] using decodeFrame_not_outOfRange f

def size (request : Request) : Nat :=
  match request.payload with
  | .capture _ _ _ _ text _ => 76+text.utf8ByteSize
  | .elementCapture _ _ e => 60 + Wire.Raw.payloadSize (some (ElementWire.Structural.eventToTerm e))
  | .ack _ _ => 60
  | .presentationFailed _ | .recoverHostInvariant _ => 56
  | .named _ bytes => 60+4*Pack.wordCount bytes.length
  | .drain | .retire | .initialize => 52

theorem record_size (request : Request) (r : Wire.Raw.Record) (done : record request = .ok r) :
    Wire.Raw.frameSize ⟨schemaVersion,[r]⟩ = size request := by
  rcases request with ⟨epoch,seq,payload⟩
  cases payload with
  | named id bytes =>
      cases encoded : Pack.encode bytes with
      | error error => simp [record,encoded,bind,Except.bind,Except.mapError] at done
      | ok packed =>
          simp only [record,encoded,bind,Except.bind,Except.mapError] at done
          cases done
          have length := (Pack.encode_length bytes packed encoded).2
          simp [Wire.Raw.frameSize,Wire.Raw.recordSize,Wire.Raw.payloadSize,common,length,size]
          omega
  | capture serial gen kind compSeq text origin =>
      cases done
      simp [Wire.Raw.frameSize,Wire.Raw.recordSize,Wire.Raw.textSize,Wire.Raw.payloadSize,common,size]
      omega
  | elementCapture serial gen event =>
      cases done
      simp [Wire.Raw.frameSize,Wire.Raw.recordSize,common,size]
      omega
  | ack gen cid => cases done; rfl
  | presentationFailed gen => cases done; rfl
  | recoverHostInvariant gen => cases done; rfl
  | drain => cases done; rfl
  | retire => cases done; rfl
  | «initialize» => cases done; rfl

theorem encode_size_exact (request : Request) (bytes : Bytes) (done : encode request = .ok bytes) :
    bytes.length = size request := by
  unfold encode at done
  cases checked : record request with
  | error error => simp [checked,bind,Except.bind] at done
  | ok r =>
      simp only [checked,bind,Except.bind] at done
      cases encoded : Wire.Raw.encode ⟨schemaVersion,[r]⟩ with
      | error error => simp [encoded,Except.mapError] at done
      | ok bs =>
          simp only [encoded,Except.mapError,Except.ok.injEq] at done
          subst bs
          exact (Wire.Raw.encode_size _ _ encoded).1.trans (record_size request r checked)

theorem decode_size_exact (bytes : Bytes) (request : Request) (done : decode bytes = .ok request) :
    bytes.length = size request := encode_size_exact request bytes (encode_decode bytes request done)


/-- Physical term admission is required only for the new structural payload. -/
def PayloadAdmitted (request : Request) : Prop :=
  match request.payload with
  | .elementCapture _ _ event => Wire.Raw.payloadAdmitted (some (ElementWire.Structural.eventToTerm event))
  | _ => True

theorem record_productive (request : Request) (within : size request ≤ Wire.Raw.maxBytes)
    (admitted : PayloadAdmitted request) :
    ∃ r, record request = .ok r ∧ Wire.Raw.encodable ⟨schemaVersion,[r]⟩ = true ∧
      Wire.Raw.frameSize ⟨schemaVersion,[r]⟩ = size request := by
  have criterion (f : Wire.Raw.Frame) (count : f.records.length ≤ 2^32-1)
      (capacity : Wire.Raw.frameSize f ≤ Wire.Raw.maxBytes)
      (entries : ∀ r ∈ f.records, (r.numbers.length ≤ 2^32-1 ∧ r.texts.length ≤ 2^32-1) ∧
        (∀ text ∈ r.texts, text.utf8ByteSize ≤ 2^32-1) ∧ Wire.Raw.payloadAdmitted r.payload) : Wire.Raw.encodable f = true := by
    change (decide (f.records.length ≤ 2^32-1) && decide (Wire.Raw.frameSize f ≤ Wire.Raw.maxBytes) &&
      f.records.all (fun r => decide (r.numbers.length ≤ 2^32-1) && decide (r.texts.length ≤ 2^32-1) &&
        r.texts.all (fun text => decide (text.utf8ByteSize ≤ 2^32-1)) && decide (Wire.Raw.payloadAdmitted r.payload))) = true
    simp only [Bool.and_eq_true,decide_eq_true_eq,List.all_eq_true]
    exact ⟨⟨count,capacity⟩,fun r member =>
      ⟨⟨(entries r member).1,(entries r member).2.1⟩,(entries r member).2.2⟩⟩
  rcases request with ⟨epoch,seq,payload⟩
  cases payload with
  | named id bytes =>
      have width : bytes.length < 2^32 := by
        simp only [size,Wire.Raw.maxBytes] at within
        unfold Pack.wordCount at within
        omega
      let packed : Pack.Image := ⟨bytes.length.toUInt32,Pack.words bytes⟩
      have packedDone : Pack.encode bytes = .ok packed := Pack.encode_productive bytes width
      let r : Wire.Raw.Record := ⟨0x2404,common ⟨epoch,seq,.named id bytes⟩++[id,packed.byteLength]++packed.words,[],none⟩
      have recorded : record ⟨epoch,seq,.named id bytes⟩ = .ok r := by
        simp [record,packedDone,bind,Except.bind,Except.mapError,r]
      refine ⟨r,recorded,?_,record_size _ r recorded⟩
      have countBound : Pack.wordCount bytes.length+7 ≤ 2^32-1 := by
        simp only [size,Wire.Raw.maxBytes] at within
        omega
      apply criterion _ (by change 1 ≤ 2^32-1; decide) (by rw [record_size _ r recorded]; exact within)
      intro actual member
      simp only [List.mem_singleton] at member
      subst actual
      simp [r,common,packed,Pack.words_count,Wire.Raw.payloadAdmitted]
      omega
  | capture serial gen kind compSeq text origin =>
      refine ⟨_,rfl,?_,record_size _ _ rfl⟩
      apply criterion _ (by change 1 ≤ 2^32-1; decide)
        (by rw [record_size ⟨epoch,seq,.capture serial gen kind compSeq text origin⟩ _ rfl]; exact within)
      intro actual member
      simp only [List.mem_singleton] at member
      subst actual
      simp [common,Wire.Raw.payloadAdmitted]
      simp only [size,Wire.Raw.maxBytes] at within
      omega
  | elementCapture serial gen event =>
      refine ⟨_,rfl,?_,record_size _ _ rfl⟩
      apply criterion _ (by change 1 ≤ 2^32-1; decide)
        (by rw [record_size ⟨epoch,seq,.elementCapture serial gen event⟩ _ rfl]; exact within)
      intro actual member
      simp only [List.mem_singleton] at member
      subst actual
      simpa [common,PayloadAdmitted] using admitted
  | ack gen cid => exact ⟨_,rfl,rfl,record_size _ _ rfl⟩
  | presentationFailed gen => exact ⟨_,rfl,rfl,record_size _ _ rfl⟩
  | recoverHostInvariant gen => exact ⟨_,rfl,rfl,record_size _ _ rfl⟩
  | drain => exact ⟨_,rfl,rfl,record_size _ _ rfl⟩
  | retire => exact ⟨_,rfl,rfl,record_size _ _ rfl⟩
  | «initialize» => exact ⟨_,rfl,rfl,record_size _ _ rfl⟩

theorem encode_productive (request : Request) (within : size request ≤ Wire.Raw.maxBytes)
    (admitted : PayloadAdmitted request) :
    ∃ bytes, encode request = .ok bytes ∧ bytes.length = size request := by
  obtain ⟨r,checked,encodable,geometry⟩ := record_productive request within admitted
  refine ⟨Wire.Raw.encodeBody ⟨schemaVersion,[r]⟩,?_,?_⟩
  · simp [encode,checked,Wire.Raw.encode,encodable,bind,Except.bind,Except.mapError]
  · exact (Wire.Raw.encodeBody_length _).trans geometry

end Structural
end Lakeport.Web.Wire2.Request2
namespace Lakeport.Web.Wire2.Request2
open Host.Protocol Wire.Raw

def Payload.valid : Payload → Bool
  | .capture _ _ kind compSeq text origin =>
      (if kind == .click then text.isEmpty && compSeq == 0 && origin == .captured else true) &&
      (if origin == .resync then kind == .input else true)
  | _ => true

structure Request where
  fields : Structural.Request
  valid : fields.payload.valid = true
  deriving Repr

def check (fields : Structural.Request) : Except Error Request :=
  if h : fields.payload.valid = true then .ok ⟨fields,h⟩ else .error .invalidRecord

def encode (request : Request) : Except Error Bytes := Structural.encode request.fields

def decode (bytes : Bytes) : Except Error Request := do
  let fields ← Structural.decode bytes
  check fields

def size (request : Request) : Nat := Structural.size request.fields
def PayloadAdmitted (request : Request) : Prop := Structural.PayloadAdmitted request.fields

@[ext] theorem Request.ext (a b : Request) (h : a.fields = b.fields) : a = b := by
  cases a; cases b; cases h; rfl

theorem check_complete (request : Request) : check request.fields = .ok request := by
  simp only [check,request.valid,dite_true]

theorem check_sound (fields : Structural.Request) (request : Request)
    (done : check fields = .ok request) : request.fields = fields := by
  unfold check at done
  split at done <;> cases done
  rfl

theorem check_refuses (fields : Structural.Request) (invalid : fields.payload.valid = false) :
    check fields = .error .invalidRecord := by simp [check,invalid]

theorem decode_sound (bytes : Bytes) (request : Request)
    (_done : decode bytes = .ok request) : request.fields.payload.valid = true := request.valid

theorem decode_encode (request : Request) (bytes : Bytes) (done : encode request = .ok bytes) :
    decode bytes = .ok request := by
  simp [decode,Structural.decode_encode request.fields bytes done,bind,Except.bind,check_complete]

theorem encode_decode (bytes : Bytes) (request : Request) (done : decode bytes = .ok request) :
    encode request = .ok bytes := by
  unfold decode at done
  cases h : Structural.decode bytes with
  | error e => simp [h,bind,Except.bind] at done
  | ok fields =>
    simp only [h,bind,Except.bind] at done
    have eq := check_sound fields request done
    exact Structural.encode_decode bytes request.fields (eq ▸ h)

theorem decode_not_outOfRange (bytes : Bytes) : decode bytes ≠ .error (.pack .outOfRange) := by
  unfold decode
  cases h : Structural.decode bytes with
  | error e =>
    simp only [bind,Except.bind]
    intro eq
    cases eq
    exact Structural.decode_not_outOfRange bytes h
  | ok fields => simp [bind,Except.bind,check]; split <;> simp

theorem encode_size (request : Request) (bytes : Bytes) (done : encode request = .ok bytes) :
    bytes.length ≤ Wire.Raw.maxBytes := Structural.encode_size request.fields bytes done

theorem encode_productive (request : Request) (within : size request ≤ Wire.Raw.maxBytes)
    (admitted : PayloadAdmitted request) :
    ∃ bytes, encode request = .ok bytes ∧ bytes.length = size request :=
  Structural.encode_productive request.fields within admitted

end Lakeport.Web.Wire2.Request2
namespace Lakeport.Web.Wire2.Request2

theorem decode_semantic_invalid (fields : Structural.Request) (bytes : Wire.Raw.Bytes)
    (encoded : Structural.encode fields = .ok bytes) (invalid : fields.payload.valid = false) :
    decode bytes = .error .invalidRecord := by
  simp [decode,Structural.decode_encode fields bytes encoded,bind,Except.bind,check_refuses fields invalid]

theorem decode_structural_error (bytes : Wire.Raw.Bytes) (error : Error)
    (bad : Structural.decode bytes = .error error) : decode bytes = .error error := by
  simp [decode,bad,bind,Except.bind]
end Lakeport.Web.Wire2.Request2
namespace Lakeport.Web.Wire2.Request2

theorem encode_size_exact (request : Request) (bytes : Wire.Raw.Bytes)
    (done : encode request = .ok bytes) : bytes.length = size request :=
  Structural.encode_size_exact request.fields bytes done

theorem decode_size_exact (bytes : Wire.Raw.Bytes) (request : Request)
    (done : decode bytes = .ok request) : bytes.length = size request :=
  encode_size_exact request bytes (encode_decode bytes request done)
end Lakeport.Web.Wire2.Request2
