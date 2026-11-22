import LakeportWeb.Wire2.ReplyOrderLaws
import LakeportWeb.Wire2.RawLaws
namespace Lakeport.Web.Wire2.Reply2.Structural
open Wire.Raw

theorem frame_metadata_fit (message : Message) (value : Metadata)
    (present : message.metadata = some value) (fit : frameSize message ≤ Wire.Raw.maxBytes) : MetadataFits value := by
  have bound := RawLaws.packed_size_bound 15 (metadataCodeSize value)
  unfold frameSize at fit
  rw [present] at fit
  dsimp only at fit
  unfold MetadataFits
  omega

def optionalMetadataSize : Option Metadata → Nat
  | none => 0 | some value => packedRecordSize 15 (metadataCodeSize value)
def optionalAppInfoSize : Option AppInfo → Nat
  | none => 0 | some value => packedRecordSize 2 value.descriptor.length

private theorem metadata_size_nondependent (value : Option Metadata) (rows : List Record)
    (image : MetadataRows value rows) : (rows.map recordSize).sum = optionalMetadataSize value := by
  cases value with
  | none => cases image; rfl
  | some value =>
      obtain ⟨record,encoded,rfl⟩ := image
      simp [optionalMetadataSize,metadata_size value record encoded]

private theorem appInfo_size_nondependent (value : Option AppInfo) (rows : List Record)
    (image : AppInfoRows value rows) : (rows.map recordSize).sum = optionalAppInfoSize value := by
  cases value with
  | none => cases image; rfl
  | some value =>
      obtain ⟨record,encoded,rfl⟩ := image
      simp [optionalAppInfoSize,appInfo_size value record encoded]

theorem records_size (message : Message) (rows : List Record) (done : records message = .ok rows) :
    Wire.Raw.frameSize ⟨3,rows⟩ = frameSize message := by
  obtain ⟨images,metadata,info,imagesDone,metadataDone,infoDone,rfl⟩ := records_image message rows done
  have imageSize := CodecSupport.mapM_size presentedRecord (fun image => packedRecordSize 3 image.bytes.length)
    recordSize presented_size message.presented images imagesDone
  have metadataSize := metadata_size_nondependent message.metadata metadata metadataDone
  have infoSize := appInfo_size_nondependent message.appInfo info infoDone
  simp only [Wire.Raw.frameSize,← List.sum_eq_foldl,List.map_append,List.sum_append,List.map_cons,List.map_nil,
    List.sum_cons,List.sum_nil,List.map_map]
  rw [imageSize,metadataSize,infoSize]
  change 16 + (recordSize (headerRecord message.header) + 0 +
    (message.ops.map (fun op => recordSize (opRecord op))).sum +
    (message.presented.map (fun image => packedRecordSize 3 image.bytes.length)).sum +
    optionalMetadataSize message.metadata + optionalAppInfoSize message.appInfo) =
    16 + recordSize (headerRecord message.header) +
    (message.ops.map (fun op => recordSize (opRecord op))).sum +
    (message.presented.map (fun image => packedRecordSize 3 image.bytes.length)).sum +
    optionalMetadataSize message.metadata + optionalAppInfoSize message.appInfo
  simp only [Nat.add_zero,Nat.add_assoc]

theorem records_roundtrip (message : Message) (rows : List Record) (done : records message = .ok rows)
    (fit : ∀ value, message.metadata = some value → MetadataFits value) :
    decodeFrame ⟨3,rows⟩ = .ok message := by
  obtain ⟨images,metadata,info,imagesDone,metadataDone,infoDone,rfl⟩ := records_image message rows done
  have imagesTag := mapM_forall presentedRecord (fun record => record.tag = 0x2620)
    presented_tag message.presented images imagesDone
  have metadataTag := metadataRows_tag message.metadata metadata metadataDone
  have infoTag := appInfoRows_tag message.appInfo info infoDone
  have noOps : ∀ record ∈ images++metadata++info, isOp record = false := by
    intro record member
    rcases List.mem_append.mp member with left | inInfo
    · rcases List.mem_append.mp left with inImages | inMetadata
      · simp [isOp,imagesTag record inImages]
      · simp [isOp,metadataTag record inMetadata]
    · simp [isOp,infoTag record inInfo]
  have noPresented : ∀ record ∈ metadata++info, record.tag ≠ 0x2620 := by
    intro record member
    rcases List.mem_append.mp member with inMetadata | inInfo
    · simp [metadataTag record inMetadata]
    · simp [infoTag record inInfo]
  have noMetadata : ∀ record ∈ info, record.tag ≠ 0x2630 := by
    intro record member
    simp [infoTag record member]
  have opsRead := readOps_prefix message.ops (images++metadata++info) (readOps_stop _ noOps)
  have imagesRead := readPresented_prefix message.presented images (metadata++info) imagesDone (readPresented_stop _ noPresented)
  have metadataRead := readMetadata_prefix message.metadata metadata info metadataDone fit (readMetadata_stop _ noMetadata)
  have infoRead : readAppInfo info = .ok (message.appInfo,[]) := by
    simpa only [List.append_nil] using readAppInfo_prefix message.appInfo info [] infoDone rfl
  simp only [List.append_assoc] at opsRead imagesRead metadataRead infoRead ⊢
  simp [decodeFrame,header_roundtrip,opsRead,imagesRead,metadataRead,infoRead,bind,Except.bind]

/-- The actual ordered decoder reconstructs the exact canonical frame. -/
theorem decodeFrame_image (frame : Frame) (message : Message) (done : decodeFrame frame = .ok message) :
    ∃ rows, records message = .ok rows ∧ frame = ⟨3,rows⟩ := by
  rcases frame with ⟨schema,sourceRecords⟩
  unfold decodeFrame at done
  split at done
  · contradiction
  · rename_i schemaEq
    split at done
    · contradiction
    · rename_i head tail recordShape
      obtain ⟨header,headerDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
      obtain ⟨opsPair,opsDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
      rcases opsPair with ⟨ops,afterOps⟩
      obtain ⟨imagesPair,imagesDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
      rcases imagesPair with ⟨images,afterImages⟩
      obtain ⟨metadataPair,metadataDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
      rcases metadataPair with ⟨metadata,afterMetadata⟩
      obtain ⟨infoPair,infoDone,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
      rcases infoPair with ⟨info,afterInfo⟩
      dsimp only at finished
      split at finished
      · contradiction
      · rename_i eof
        have empty : afterInfo = [] := by
          cases shape : afterInfo with
          | nil => rfl
          | cons record rest => simp [shape] at eof
        subst afterInfo
        change Except.ok (Message.mk header ops images metadata info) = .ok message at finished
        cases finished
        have headerEq := header_exact head header headerDone
        have opsEq := readOps_exact tail ops afterOps opsDone
        obtain ⟨imageRows,imageEncoded,imagesEq⟩ := readPresented_exact afterOps images afterImages imagesDone
        obtain ⟨metadataRows,metadataImage,metadataEq⟩ := readMetadata_exact afterImages metadata afterMetadata metadataDone
        obtain ⟨infoRows,infoImage,infoEq⟩ := readAppInfo_exact afterMetadata info [] infoDone
        refine ⟨[headerRecord header] ++ ops.map opRecord ++ imageRows ++ metadataRows ++ infoRows,?_,?_⟩
        · rw [records_factored]
          simp [imageEncoded,metadataRows_encode metadata metadataRows metadataImage,
            appInfoRows_encode info infoRows infoImage,bind,Except.bind]
        · simp_all [List.append_assoc]

theorem decode_encode (message : Message) (bytes : Bytes) (done : encode message = .ok bytes) :
    decode bytes = .ok message := by
  unfold encode at done
  split at done
  · contradiction
  · rename_i fit
    have frameFit : frameSize message ≤ Wire.Raw.maxBytes := by omega
    obtain ⟨rows,rowsDone,encoded⟩ := (DataCodec.except_bind_ok _ _ _).mp done
    have raw : Wire.Raw.encode ⟨3,rows⟩ = .ok bytes := by
      cases checked : Wire.Raw.encode ⟨3,rows⟩ <;> simp_all [Except.mapError]
    have parsed := Wire.Raw.decode_encode _ _ raw
    have round := records_roundtrip message rows rowsDone (fun value present => frame_metadata_fit message value present frameFit)
    simp [decode,Wire.Raw.decodeCount_eq,parsed,Except.mapError,bind,Except.bind,round]

theorem encode_decode (bytes : Bytes) (message : Message) (done : decode bytes = .ok message) :
    encode message = .ok bytes := by
  unfold decode at done
  cases decoded : Wire.Raw.decodeCount bytes with
  | error error => simp [decoded,Except.mapError,bind,Except.bind] at done
  | ok frame =>
      simp only [decoded,Except.mapError,bind,Except.bind] at done
      obtain ⟨rows,encoded,shape⟩ := decodeFrame_image frame message done
      have raw := Wire.Raw.decodeCount_exact bytes frame decoded
      rw [Wire.Raw.encodeTail_eq] at raw
      subst frame
      have size := Wire.Raw.encode_size _ _ raw
      have fit : frameSize message ≤ Wire.Raw.maxBytes := by
        rw [← records_size message rows encoded,← size.1]
        exact size.2
      simp [encode,show ¬frameSize message > Wire.Raw.maxBytes by omega,encoded,raw,Except.mapError,bind,Except.bind]

theorem encode_size_exact (message : Message) (bytes : Bytes) (done : encode message = .ok bytes) :
    bytes.length = frameSize message ∧ bytes.length ≤ Wire.Raw.maxBytes := by
  unfold encode at done
  split at done
  · contradiction
  · obtain ⟨rows,rowsDone,encoded⟩ := (DataCodec.except_bind_ok _ _ _).mp done
    have raw : Wire.Raw.encode ⟨3,rows⟩ = .ok bytes := by
      cases checked : Wire.Raw.encode ⟨3,rows⟩ <;> simp_all [Except.mapError]
    have size := Wire.Raw.encode_size _ _ raw
    rw [records_size message rows rowsDone] at size
    exact size

theorem decode_size_exact (bytes : Bytes) (message : Message) (done : decode bytes = .ok message) :
    bytes.length = frameSize message ∧ bytes.length ≤ Wire.Raw.maxBytes :=
  encode_size_exact message bytes (encode_decode bytes message done)
end Lakeport.Web.Wire2.Reply2.Structural
