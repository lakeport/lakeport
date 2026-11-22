import LakeportWeb.ReferenceCommand
import LakeportWeb.Session2.Legacy
import LakeportWeb.Entry2.ByteArrayBridge
import LakeportWeb.Session2.CommandAssignment
namespace Lakeport.Web.ConsumerCodec
open Lakeport Signals DataCodec Host.Protocol Session2 Wire2 Entry2
inductive InboundError where
  | codec (error : DataCodec.Error)
  | wrongEpoch | wrongCode | malformed | unknownId
  deriving Repr, DecidableEq

def code5 : DataCode := .prod .nat (.prod .nat (.prod .nat (.prod .nat .nat)))
def code6 : DataCode := .prod .nat (.prod .nat (.prod .nat (.prod .nat (.prod .nat .nat))))
def limits : Limits := ⟨Wire.Raw.maxBytes,128,16,by decide⟩
def decodeNamed (id : Nat) (bytes : Bytes) : Except InboundError Reference.External := do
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


def externalId : Reference.External → Nat
  | .baseReply .. => 0 | .rowReply .. => 1

def externalPayload : Reference.External → DataCodec.Payload
  | .baseReply epoch request value => ⟨0,code5,
      .pair (.nat epoch.owner) (.pair (.nat epoch.lifetime) (.pair (.nat epoch.reload)
        (.pair (.nat request) (.nat value))))⟩
  | .rowReply epoch key serial value => ⟨0,code6,
      .pair (.nat epoch.owner) (.pair (.nat epoch.lifetime) (.pair (.nat epoch.reload)
        (.pair (.nat key) (.pair (.nat serial) (.nat value)))))⟩

theorem external_roundtrip (external : Reference.External) (bytes : Bytes)
    (encoded : encodePayload limits (externalPayload external) = .ok bytes) :
    decodeNamed (externalId external) bytes = .ok external := by
  have decoded := encoded_payload_roundtrip limits (externalPayload external) bytes encoded
  cases external <;> simp [decodeNamed,decoded,externalId,externalPayload,code5,code6,Except.mapError,Except.bind]

/-- Bounded authoring for the original application ticket fields. Canonical
    payload construction itself remains total over arbitrary Nat domain values. -/
def externalNumbers : Reference.External → List Nat
  | .baseReply epoch request value => [epoch.owner,epoch.lifetime,epoch.reload,request,value]
  | .rowReply epoch key serial value => [epoch.owner,epoch.lifetime,epoch.reload,key,serial,value]
def encodeExternal (external : Reference.External) : Except Reference.CommandBody.EncodeError Bytes :=
  if (externalNumbers external).all (fun n => decide (n < 2^32)) then
    (encodePayload limits (externalPayload external)).mapError Reference.CommandBody.EncodeError.codec
  else .error .outOfRange

theorem encodeExternal_roundtrip (external : Reference.External) (bytes : Bytes)
    (encoded : encodeExternal external = .ok bytes) : decodeNamed (externalId external) bytes = .ok external := by
  unfold encodeExternal at encoded
  split at encoded
  · apply external_roundtrip external bytes
    cases h : encodePayload limits (externalPayload external) <;> simp_all [Except.mapError]
  · contradiction

def commandImage (mapper : CommandId → C → Reference.CommandBody) (id : CommandId) (command : C) :
    Except Reference.CommandBody.EncodeError Bytes :=
  Reference.CommandBody.image limits mapper id command

def inbound : InboundError → RejectX.Reason
  | .codec error => .base (.inboundCodec (Model.codecError error))
  | .wrongEpoch => .base .wrongModuleEpoch
  | .wrongCode => .legacyInbound .wrongCode
  | .malformed => .legacyInbound .malformed
  | .unknownId => .legacyInbound .unknownId

def rejection : Session2.Reject Legacy.Refusal Reference.CommandBody.EncodeError InboundError →
    Except Model.Error RejectX.Reason
  | .transport reason => .ok (.base (.transport (Model.transport reason)))
  | .refused reason => .ok (.base (.refused (Model.legacyRefusal reason)))
  | .inbound error => .ok (inbound error)
  | .command .tooMany => .ok (.base .commandTooMany)
  | .command .totalTooLarge => .ok (.base .commandTotalTooLarge)
  | .command (.command _ .outOfRange) => .ok (.base (.resource .wireValueOutOfRange))
  | .command (.command index (.codec error)) => do
      let word ← Model.narrow index
      pure (.base (.commandCodec word (Model.codecError error)))
  | .resource reason => .ok (.base (.resource (Model.resource reason)))
  | .capacity publicNeed heldNeed => do
      let publicWord ← Model.narrow publicNeed
      let heldWord ← Model.narrow heldNeed
      pure (.base (.capacity publicWord heldWord))

def adapter : Adapter Legacy.Metadata Legacy.Refusal Reference.CommandBody.EncodeError InboundError :=
  ⟨Model.legacyMetadata,rejection⟩

/-- Actual reference consumers use the same ID-aware encoder during commit,
    snapshot and ACK release. The mapper has no independence requirement. -/
def specification (consumer : Reference.Consumer D E F C Reference.External)
    (mapper : CommandId → C → Reference.CommandBody) (profile : Profile)
    (fuel : Nat) (mode : Mode) :=
  Legacy.specification consumer (commandImage mapper) decodeNamed [] profile fuel mode
theorem image_fields (mapper : CommandId → C → Reference.CommandBody)
    (id : CommandId) (command : C) (bytes : Bytes)
    (encoded : commandImage mapper id command = .ok bytes) :
    (decodePayload limits bytes).toOption.bind (fun payload => Reference.CommandBody.fromTerm payload.term) =
      some (mapper id command) :=
  Reference.CommandBody.encoded_fields limits (mapper id command) bytes encoded

theorem images_decode (image : C → Except ε Bytes) (decode : Bytes → Option A) (value : C → A)
    (inverse : ∀ term bytes, image term = .ok bytes → decode bytes = some (value term))
    (terms : List C) (bytes : List Bytes) (related : Images image terms bytes) :
    bytes.map decode = terms.map (fun term => some (value term)) := by
  induction terms generalizing bytes with
  | nil => cases bytes <;> simp_all [Images]
  | cons term terms ih =>
      cases bytes with
      | nil => contradiction
      | cons byte rest => simp [inverse term byte related.1, ih rest related.2]

/-- Every application body field is recovered from the actual ordered encoded batch;
    arbitrary dependence on both assigned ID coordinates is retained. -/
theorem batch_fields (consumer : Reference.Consumer D E F C Reference.External)
    (mapper : CommandId → C → Reference.CommandBody) (profile : Profile)
    (fuel : Nat) (mode : Mode) (kind : CallClass) (commit : CommitId)
    (terms : List C) (bytes : List Bytes)
    (encoded : (specification consumer mapper profile fuel mode).batch kind commit terms = .ok bytes) :
    bytes.map (fun bytes => (decodePayload limits bytes).toOption.bind
      (fun payload => Reference.CommandBody.fromTerm payload.term)) =
    (assignedTerms commit terms).map (fun pair => some (mapper pair.1 pair.2)) := by
  apply images_decode (specification consumer mapper profile fuel mode).assignedImage
  · intro pair bytes encoded
    exact image_fields mapper pair.1 pair.2 bytes encoded
  · exact batch_images _ _ _ _ encoded

/-- Actual batch success earns all body-field u32 bounds; Model checks envelope IDs separately. -/
theorem batch_field_bounds (consumer : Reference.Consumer D E F C Reference.External)
    (mapper : CommandId → C → Reference.CommandBody) (profile : Profile)
    (fuel : Nat) (mode : Mode) (kind : CallClass) (commit : CommitId)
    (terms : List C) (bytes : List Bytes)
    (encoded : (specification consumer mapper profile fuel mode).batch kind commit terms = .ok bytes) :
    ∀ pair ∈ assignedTerms commit terms, Reference.CommandBody.bounded (mapper pair.1 pair.2) = true := by
  have related := batch_images _ _ _ _ encoded
  have encodable := images_encodable _ _ _ related
  intro pair member
  obtain ⟨bytes,done⟩ := encodable pair member
  exact (Reference.CommandBody.encoded_exact limits (mapper pair.1 pair.2) bytes done).1

end Lakeport.Web.ConsumerCodec
