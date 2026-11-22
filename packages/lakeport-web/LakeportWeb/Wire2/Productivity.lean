import LakeportWeb.Wire2.ReplyFrameLaws
import LakeportWeb.Wire2.SnapshotLaws
namespace Lakeport.Web.Wire2.EncoderProductivity
open Lakeport.DataCodec

theorem mapM_productive (forward : α → Except ε β) (values : List α)
    (one : ∀ value ∈ values, ∃ image, forward value = .ok image) :
    ∃ images, values.mapM forward = .ok images := by
  induction values with
  | nil => exact ⟨[],rfl⟩
  | cons value values ih =>
      obtain ⟨image,first⟩ := one value (by simp)
      obtain ⟨tail,rest⟩ := ih (fun item member => one item (by simp [member]))
      exact ⟨image::tail,by simp [List.mapM_cons,first,rest]⟩
end Lakeport.Web.Wire2.EncoderProductivity

namespace Lakeport.Web.Wire2.Reply2.Structural
open Wire.Raw

theorem presented_productive (value : Presented) (range : value.bytes.length < 2^32) :
    ∃ record, presentedRecord value = .ok record := by
  have pack := Pack.encode_productive value.bytes range
  exact ⟨⟨0x2620,[value.commitId,value.index,value.bytes.length.toUInt32] ++ Pack.words value.bytes,[],none⟩,
    by simp [presentedRecord,pack,Except.mapError,bind,Except.bind]⟩

theorem metadata_productive (value : Metadata) (range : metadataCodeSize value < 2^32) :
    ∃ record, metadataRecord value = .ok record := by
  have bound : (metadataBytes value).length < 2^32 := by simpa only [metadata_bytes_size] using range
  have pack := Pack.encode_productive (metadataBytes value) bound
  exact ⟨⟨0x2630,metadataPrefix value ++ Pack.words (metadataBytes value),[],none⟩,
    by simp [metadataRecord,pack,Except.mapError,bind,Except.bind]⟩

theorem appInfo_productive (value : AppInfo) (range : value.descriptor.length < 2^32) :
    ∃ record, appInfoRecord value = .ok record := by
  have pack := Pack.encode_productive value.descriptor range
  exact ⟨⟨0x2640,[modeCode value.mode,value.descriptor.length.toUInt32] ++ Pack.words value.descriptor,[],none⟩,
    by simp [appInfoRecord,pack,Except.mapError,bind,Except.bind]⟩

theorem frame_presented_range (message : Message) (image : Presented) (member : image ∈ message.presented)
    (fit : frameSize message ≤ Wire.Raw.maxBytes) : image.bytes.length < 2^32 := by
  have lower := RawLaws.packed_size_bound 3 image.bytes.length
  have one := RawLaws.member_le_sum (message.presented.map (fun image => packedRecordSize 3 image.bytes.length))
    (packedRecordSize 3 image.bytes.length) (List.mem_map.mpr ⟨image,member,rfl⟩)
  change frameSize message ≤ 2^31-1 at fit
  unfold frameSize at fit
  omega

theorem frame_appInfo_range (message : Message) (info : AppInfo) (present : message.appInfo = some info)
    (fit : frameSize message ≤ Wire.Raw.maxBytes) : info.descriptor.length < 2^32 := by
  have lower := RawLaws.packed_size_bound 2 info.descriptor.length
  change frameSize message ≤ 2^31-1 at fit
  unfold frameSize at fit
  rw [present] at fit
  dsimp only at fit
  omega

/-- Public construction productivity comes only from the complete Nat need. -/
theorem records_productive (message : Message) (fit : frameSize message ≤ Wire.Raw.maxBytes) :
    ∃ rows, records message = .ok rows := by
  obtain ⟨images,imagesDone⟩ := EncoderProductivity.mapM_productive presentedRecord message.presented
    (fun image member => presented_productive image (frame_presented_range message image member fit))
  have metadataExists : ∃ rows, metadataRows message.metadata = .ok rows := by
    cases present : message.metadata with
    | none => exact ⟨[],rfl⟩
    | some value =>
        have bound := frame_metadata_fit message value present fit
        change metadataCodeSize value ≤ 2^31-1 at bound
        obtain ⟨record,encoded⟩ := metadata_productive value (by omega)
        exact ⟨[record],by simp [metadataRows,encoded,bind,Except.bind]⟩
  have infoExists : ∃ rows, appInfoRows message.appInfo = .ok rows := by
    cases present : message.appInfo with
    | none => exact ⟨[],rfl⟩
    | some value =>
        obtain ⟨record,encoded⟩ := appInfo_productive value (frame_appInfo_range message value present fit)
        exact ⟨[record],by simp [appInfoRows,encoded,bind,Except.bind]⟩
  obtain ⟨metadata,metadataDone⟩ := metadataExists
  obtain ⟨info,infoDone⟩ := infoExists
  refine ⟨[headerRecord message.header] ++ message.ops.map opRecord ++ images ++ metadata ++ info,?_⟩
  rw [records_factored]
  simp [imagesDone,metadataDone,infoDone,bind,Except.bind]

/-- The checked physical payload domain, in addition to the byte ceiling. -/
def PayloadAdmitted (message : Message) : Prop :=
  ∀ rows, records message = .ok rows → ∀ r ∈ rows, Wire.Raw.payloadAdmitted r.payload

theorem encode_productive (message : Message) (fit : frameSize message ≤ Wire.Raw.maxBytes)
    (admitted : PayloadAdmitted message) :
    ∃ bytes, encode message = .ok bytes := by
  obtain ⟨rows,encoded⟩ := records_productive message fit
  have rawFit : Wire.Raw.frameSize ⟨3,rows⟩ ≤ Wire.Raw.maxBytes := by rw [records_size message rows encoded];exact fit
  have raw := RawLaws.frame_encodable_of_size ⟨3,rows⟩ rawFit (admitted rows encoded)
  exact ⟨Wire.Raw.encodeBody ⟨3,rows⟩,by
    simp [encode,show ¬frameSize message > Wire.Raw.maxBytes by omega,encoded,Wire.Raw.encode,raw,
      Except.mapError,bind,Except.bind]⟩

theorem encode_succeeds_iff (message : Message) :
    (∃ bytes, encode message = .ok bytes) ↔
      frameSize message ≤ Wire.Raw.maxBytes ∧ PayloadAdmitted message := by
  constructor
  · rintro ⟨bytes,done⟩
    have size := encode_size_exact message bytes done
    refine ⟨by omega, ?_⟩
    intro rows rowsDone
    unfold encode at done
    split at done
    · contradiction
    · rw [rowsDone] at done
      simp only [bind, Except.bind] at done
      have raw : Wire.Raw.encodable ⟨3,rows⟩ = true := by
        unfold Wire.Raw.encode at done
        split at done
        · assumption
        · contradiction
      exact Wire.Raw.encodable_payload _ raw
  · rintro ⟨fit,admitted⟩
    exact encode_productive message fit admitted
theorem encode_refuses_payload (message : Message) (outside : ¬ PayloadAdmitted message) :
    ∀ bytes, encode message ≠ .ok bytes := by
  intro bytes done
  exact outside ((encode_succeeds_iff message).mp ⟨bytes,done⟩).2

theorem encode_productive_payloadFree (message : Message)
    (fit : frameSize message ≤ Wire.Raw.maxBytes)
    (free : ∀ rows, records message = .ok rows → ∀ r ∈ rows, r.payload = none) :
    ∃ bytes, encode message = .ok bytes := by
  apply encode_productive message fit
  intro rows done r member
  rw [free rows done r member]
  trivial

end Lakeport.Web.Wire2.Reply2.Structural

namespace Lakeport.Web.Wire2.Snapshot
open Wire.Raw

theorem image_productive (bytes : Bytes) (range : bytes.length < 2^32) :
    ∃ record, imageRecord bytes = .ok record := by
  have pack := Pack.encode_productive bytes range
  exact ⟨⟨0x2701,bytes.length.toUInt32 :: Pack.words bytes,[],none⟩,
    by simp [imageRecord,pack,Except.mapError,bind,Except.bind]⟩

theorem images_payload_none (images : List Bytes) (rows : List Record)
    (encoded : images.mapM imageRecord = .ok rows) : ∀ r ∈ rows, r.payload = none := by
  induction images generalizing rows with
  | nil => simp at encoded; subst rows; simp
  | cons b bs ih =>
    rw [List.mapM_cons] at encoded
    obtain ⟨row, first, rest⟩ := (Lakeport.DataCodec.except_bind_ok _ _ _).mp encoded
    obtain ⟨tail, last, eq⟩ := (Lakeport.DataCodec.except_bind_ok _ _ _).mp rest
    cases eq
    intro r hr
    rcases List.mem_cons.mp hr with same | hr
    · subst r
      unfold imageRecord at first
      cases h : Pack.encode b <;> simp_all [Except.mapError, bind, Except.bind]
      cases first
      rfl
    · exact ih tail last r hr

theorem frame_image_range (message : Message) (image : Bytes) (member : image ∈ message.images)
    (fit : frameSize message ≤ Wire.Raw.maxBytes) : image.length < 2^32 := by
  have lower := RawLaws.packed_size_bound 1 image.length
  have one := RawLaws.member_le_sum (message.images.map (fun bytes => Reply2.Structural.packedRecordSize 1 bytes.length))
    (Reply2.Structural.packedRecordSize 1 image.length) (List.mem_map.mpr ⟨image,member,rfl⟩)
  change frameSize message ≤ 2^31-1 at fit
  unfold frameSize at fit
  omega

theorem encode_productive (message : Message) (valid : Valid message)
    (fit : frameSize message ≤ Wire.Raw.maxBytes) : ∃ bytes, encode message = .ok bytes := by
  obtain ⟨rows,encoded⟩ := EncoderProductivity.mapM_productive imageRecord message.images
    (fun image member => image_productive image (frame_image_range message image member fit))
  have rawFit : Wire.Raw.frameSize ⟨3,headerRecord message.binding :: rows⟩ ≤ Wire.Raw.maxBytes := by
    rw [rows_size message rows encoded]
    exact fit
  have raw := RawLaws.frame_encodable_of_size ⟨3,headerRecord message.binding :: rows⟩ rawFit (by
    intro r member
    rcases List.mem_cons.mp member with same | member
    · subst r; trivial
    · rw [images_payload_none message.images rows encoded r member]; trivial)
  exact ⟨Wire.Raw.encodeBody ⟨3,headerRecord message.binding :: rows⟩,by
    simp [encode,valid.1,valid.2,show ¬frameSize message > Wire.Raw.maxBytes by omega,encoded,Wire.Raw.encode,raw,
      Except.mapError,bind,Except.bind]⟩

theorem encode_succeeds_iff (message : Message) :
    (∃ bytes, encode message = .ok bytes) ↔ Valid message ∧ frameSize message ≤ Wire.Raw.maxBytes := by
  constructor
  · rintro ⟨bytes,done⟩
    have valid := encode_valid message bytes done
    have size := encode_size_exact message bytes done
    exact ⟨valid,by omega⟩
  · rintro ⟨valid,fit⟩
    exact encode_productive message valid fit
end Lakeport.Web.Wire2.Snapshot
