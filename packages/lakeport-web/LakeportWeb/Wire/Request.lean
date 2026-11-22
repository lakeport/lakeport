import LakeportWeb.Wire2.ModelLaws
import LakeportWeb.Session2.Control
namespace Lakeport.Web.Wire.Request
open Lakeport Host.Protocol Session2 Wire2

/-- Current Nat-valued authoring boundary. No schema-one codec or old request
    normalizer remains; semantic payloads use current named canonical data. -/
inductive Error where
  | outOfRange | codec (error : Request2.Error)
  deriving Repr, DecidableEq

def payloadNumbers : Session2.Payload → List Nat
  | .capture serial gen _ compSeq _ _ => [serial,gen,compSeq]
  | .elementCapture serial gen _ => [serial,gen]
  | .ack gen commit => [gen,commit]
  | .presentationFailed gen | .recoverHostInvariant gen => [gen]
  | .named id _ => [id]
  | .drain | .retire | .initialize => []
def numbers (request : Session2.Request) : List Nat :=
  [request.epoch.owner,request.epoch.lifetime,request.epoch.reload,request.transportSeq] ++ payloadNumbers request.payload

def payloadImage : Session2.Payload → Request2.Payload
  | .capture serial gen kind compSeq text origin => .capture serial.toUInt32 gen.toUInt32 kind compSeq.toUInt32 text origin
  | .elementCapture serial gen event => .elementCapture serial.toUInt32 gen.toUInt32 event
  | .ack gen commit => .ack gen.toUInt32 commit.toUInt32
  | .presentationFailed gen => .presentationFailed gen.toUInt32
  | .recoverHostInvariant gen => .recoverHostInvariant gen.toUInt32
  | .named id bytes => .named id.toUInt32 bytes
  | .drain => .drain | .retire => .retire | .initialize => .initialize

def image (request : Session2.Request) : Except Error Request2.Structural.Request :=
  if (numbers request).all (fun value => decide (value < 2^32)) then
    .ok ⟨request.epoch.map Nat.toUInt32,request.transportSeq.toUInt32,payloadImage request.payload⟩
  else .error .outOfRange

/-- Pure widening preserves the entire raw field domain, including malformed captures. -/
def fieldsValue (fields : Request2.Structural.Request) : Session2.Request :=
  ⟨fields.epoch.map UInt32.toNat,fields.transportSeq.toNat,Model.widenPayload fields.payload⟩

def encode (request : Session2.Request) : Except Error DataCodec.Bytes := do
  let fields ← image request
  let checked ← (Request2.check fields).mapError Error.codec
  (Request2.encode checked).mapError Error.codec

def decode (bytes : DataCodec.Bytes) : Except Error Session2.Request := do
  let checked ← (Request2.decode bytes).mapError Error.codec
  pure (Model.request checked)

theorem image_bounds (request : Session2.Request) (checked : Request2.Structural.Request)
    (done : image request = .ok checked) :
    ∀ n ∈ numbers request, n < 2^32 := by
  unfold image at done
  split at done
  · rename_i bound
    simpa only [List.all_eq_true,decide_eq_true_eq] using bound
  · contradiction

theorem image_exact (request : Session2.Request) (checked : Request2.Structural.Request)
    (done : image request = .ok checked) : fieldsValue checked = request := by
  have bound := image_bounds request checked done
  have round : ∀ n ∈ numbers request, n.toUInt32.toNat = n := by
    intro n member
    exact Wire.Raw.nat_toUInt32_round n (bound n member)
  unfold image at done
  split at done
  · cases done
    rcases request with ⟨epoch,seq,payload⟩
    rcases epoch with ⟨owner,lifetime,reload⟩
    cases payload <;>
      simp_all [numbers,payloadNumbers,payloadImage,fieldsValue,Model.widenPayload,HostEpoch.map]
  · contradiction

theorem image_model (checked : Request2.Structural.Request) : image (fieldsValue checked) = .ok checked := by
  rcases checked with ⟨epoch,seq,payload⟩
  rcases epoch with ⟨owner,lifetime,reload⟩
  have bound (word : UInt32) : word.toNat < (4294967296 : Nat) := UInt32.toNat_lt word
  cases payload <;>
    simp [image,numbers,payloadNumbers,payloadImage,fieldsValue,Model.widenPayload,HostEpoch.map,
      bound,Nat.toUInt32,UInt32.ofNat_toNat]


/-- Current decoder canonicalness, with admission earned by the executed decoder. -/
theorem decode_exact (bytes : DataCodec.Bytes) (request : Session2.Request)
    (done : decode bytes = .ok request) : encode request = .ok bytes := by
  unfold decode at done
  cases decoded : Request2.decode bytes with
  | error error => simp [decoded,Except.mapError,bind,Except.bind] at done
  | ok checked =>
      simp only [decoded,Except.mapError,bind,Except.bind,pure,Except.pure] at done
      cases done
      have imaged : image (Model.request checked) = .ok checked.fields := image_model checked.fields
      simp only [encode,imaged,bind,Except.bind,Request2.check_complete,Except.mapError]
      rw [Request2.encode_decode bytes checked decoded]

/-- Encoding success earns semantic admission through the public checked boundary. -/
theorem encoded_image (request : Session2.Request) (bytes : DataCodec.Bytes)
    (encoded : encode request = .ok bytes) :
    request.payload.valid = true ∧ ∃ checked : Request2.Request,
      image request = .ok checked.fields ∧ Request2.encode checked = .ok bytes := by
  unfold encode at encoded
  obtain ⟨fields,imaged,rest⟩ := (DataCodec.except_bind_ok _ _ _).mp encoded
  obtain ⟨checked,admitted,packed⟩ := (DataCodec.except_bind_ok _ _ _).mp rest
  have admission : Request2.check fields = .ok checked := by
    cases h : Request2.check fields <;> simp_all [Except.mapError]
  have raw : Request2.encode checked = .ok bytes := by
    cases h : Request2.encode checked <;> simp_all [Except.mapError]
  have same := Request2.check_sound fields checked admission
  have exactValue : Model.request checked = request := by
    change fieldsValue checked.fields = request
    exact image_exact request checked.fields (same ▸ imaged)
  exact ⟨exactValue ▸ Model.request_valid checked,checked,same ▸ imaged,raw⟩

theorem decode_encode (request : Session2.Request) (bytes : DataCodec.Bytes)
    (encoded : encode request = .ok bytes) : decode bytes = .ok request := by
  obtain ⟨admitted,checked,imaged,raw⟩ := encoded_image request bytes encoded
  have decoded := Request2.decode_encode checked bytes raw
  have exactValue : Model.request checked = request := image_exact request checked.fields imaged
  simp [decode,decoded,exactValue,Except.mapError,bind,Except.bind]

theorem encode_size (request : Session2.Request) (bytes : DataCodec.Bytes)
    (encoded : encode request = .ok bytes) : bytes.length ≤ Wire.Raw.maxBytes := by
  obtain ⟨_,checked,_,raw⟩ := encoded_image request bytes encoded
  exact Request2.encode_size checked bytes raw

theorem decode_size (bytes : DataCodec.Bytes) (request : Session2.Request)
    (decoded : decode bytes = .ok request) : bytes.length ≤ Wire.Raw.maxBytes :=
  encode_size request bytes (decode_exact bytes request decoded)

/-- Overflow is rejected for every numeric request field, never wrapped. -/
theorem image_overflow (request : Session2.Request) (n : Nat)
    (member : n ∈ numbers request) (overflow : 2^32 ≤ n) : image request = .error .outOfRange := by
  unfold image
  split
  · rename_i fit
    have small : n < 2^32 := of_decide_eq_true ((List.all_eq_true.mp fit) n member)
    omega
  · rfl

end Lakeport.Web.Wire.Request
