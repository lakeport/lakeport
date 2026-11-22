import LakeportWeb.Wire2.SnapshotDecode
import LakeportWeb.Wire2.CodecSupport
namespace Lakeport.Web.Wire2.Snapshot
open Wire.Raw

def Valid (message : Message) : Prop :=
  message.binding.count.toNat = message.images.length ∧
  message.binding.imageBytes.toNat = byteTotal message.images

theorem header_roundtrip (binding : Binding) : parseHeader (headerRecord binding) = .ok binding := by
  cases binding; rfl

theorem header_exact (record : Record) (binding : Binding) (done : parseHeader record = .ok binding) :
    headerRecord binding = record := by
  rcases record with ⟨tag,numbers,texts,payload⟩
  unfold parseHeader at done
  split at done
  · cases done; simp_all [headerRecord]
  · contradiction

theorem image_roundtrip (bytes : Bytes) (record : Record) (done : imageRecord bytes = .ok record) :
    parseImage record = .ok bytes := by
  unfold imageRecord at done
  cases encoded : Pack.encode bytes with
  | error error => simp [encoded,Except.mapError,bind,Except.bind] at done
  | ok packed =>
      simp only [encoded,Except.mapError,bind,Except.bind] at done
      cases done
      simp [parseImage,Pack.decode_encode bytes packed encoded,Except.mapError]

theorem image_exact (record : Record) (bytes : Bytes) (done : parseImage record = .ok bytes) :
    imageRecord bytes = .ok record := by
  rcases record with ⟨tag,numbers,texts,payload⟩
  unfold parseImage at done
  split at done
  · rename_i length words tagEq numbersEq textsEq payloadEq
    have parsed : Pack.decode ⟨length,words⟩ = .ok bytes := by
      cases decoded : Pack.decode ⟨length,words⟩ <;> simp_all [Except.mapError]
    have encoded := Pack.encode_decode ⟨length,words⟩ bytes parsed
    simp_all [imageRecord,encoded,Except.mapError,bind,Except.bind]
  · contradiction

theorem image_size (bytes : Bytes) (record : Record) (done : imageRecord bytes = .ok record) :
    recordSize record = Reply2.Structural.packedRecordSize 1 bytes.length := by
  unfold imageRecord at done
  cases encoded : Pack.encode bytes with
  | error error => simp [encoded,Except.mapError,bind,Except.bind] at done
  | ok packed =>
      simp only [encoded,Except.mapError,bind,Except.bind] at done
      cases done
      have length := (Pack.encode_length bytes packed encoded).2
      simp [recordSize,Reply2.Structural.packedRecordSize,Reply2.Structural.packedWords,payloadSize,length,Pack.wordCount,Nat.add_comm]

theorem rows_size (message : Message) (records : List Record)
    (done : message.images.mapM imageRecord = .ok records) :
    Wire.Raw.frameSize ⟨3,headerRecord message.binding :: records⟩ = frameSize message := by
  have sizes := CodecSupport.mapM_size imageRecord (fun b => Reply2.Structural.packedRecordSize 1 b.length)
    recordSize image_size message.images records done
  simp only [Wire.Raw.frameSize,← List.sum_eq_foldl,List.map_cons,List.sum_cons]
  rw [sizes]
  simp only [frameSize]
  omega

theorem encode_valid (message : Message) (bytes : Bytes) (done : encode message = .ok bytes) : Valid message := by
  unfold encode at done
  split at done
  · contradiction
  · rename_i count
    split at done
    · contradiction
    · rename_i total
      exact ⟨by omega,by omega⟩

theorem decodeFrame_valid (frame : Frame) (message : Message) (done : decodeFrame frame = .ok message) : Valid message := by
  unfold decodeFrame at done
  split at done
  · contradiction
  · split at done
    · contradiction
    · rename_i r rest shape
      obtain ⟨binding,headerDone,more⟩ := (Lakeport.DataCodec.except_bind_ok _ _ _).mp done
      obtain ⟨images,imagesDone,more⟩ := (Lakeport.DataCodec.except_bind_ok _ _ _).mp more
      split at more
      · contradiction
      · rename_i count
        split at more
        · contradiction
        · rename_i total
          change Except.ok (Message.mk binding images) = .ok message at more
          cases more
          change binding.count.toNat = images.length ∧ binding.imageBytes.toNat = byteTotal images
          exact ⟨by omega,by omega⟩

theorem decode_encode (message : Message) (bytes : Bytes) (done : encode message = .ok bytes) :
    decode bytes = .ok message := by
  have valid := encode_valid message bytes done
  unfold encode at done
  split at done
  · contradiction
  · split at done
    · contradiction
    · split at done
      · contradiction
      · obtain ⟨records,rowsDone,encoded⟩ := (Lakeport.DataCodec.except_bind_ok _ _ _).mp done
        have raw : Wire.Raw.encode ⟨3,headerRecord message.binding::records⟩ = .ok bytes := by
          cases rawDone : Wire.Raw.encode ⟨3,headerRecord message.binding::records⟩ <;> simp_all [Except.mapError]
        have parsed := Wire.Raw.decode_encode _ _ raw
        have rows := CodecSupport.mapM_roundtrip imageRecord parseImage image_roundtrip message.images records rowsDone
        simp [decode,Wire.Raw.decodeCount_eq,parsed,Except.mapError,bind,Except.bind,
          decodeFrame,header_roundtrip,rows,valid.1,valid.2]

/-- Actual decoder reconstructs canonical row encodings, without replay checks. -/
theorem decodeFrame_image (frame : Frame) (message : Message) (done : decodeFrame frame = .ok message) :
    ∃ records, message.images.mapM imageRecord = .ok records ∧
      frame = ⟨3,headerRecord message.binding :: records⟩ := by
  rcases frame with ⟨schema,records⟩
  unfold decodeFrame at done
  split at done
  · contradiction
  · rename_i schemaEq
    split at done
    · contradiction
    · rename_i r rest shape
      obtain ⟨binding,headerDone,more⟩ := (Lakeport.DataCodec.except_bind_ok _ _ _).mp done
      obtain ⟨images,imagesDone,more⟩ := (Lakeport.DataCodec.except_bind_ok _ _ _).mp more
      split at more
      · contradiction
      · split at more
        · contradiction
        · change Except.ok (Message.mk binding images) = .ok message at more
          cases more
          have headerEq := header_exact r binding headerDone
          have rows := CodecSupport.mapM_roundtrip parseImage imageRecord image_exact rest images imagesDone
          exact ⟨rest,rows,by simp_all⟩

theorem encode_decode (bytes : Bytes) (message : Message) (done : decode bytes = .ok message) :
    encode message = .ok bytes := by
  unfold decode at done
  cases decoded : Wire.Raw.decodeCount bytes with
  | error error => simp [decoded,Except.mapError,bind,Except.bind] at done
  | ok frame =>
      simp only [decoded,Except.mapError,bind,Except.bind] at done
      have valid := decodeFrame_valid frame message done
      obtain ⟨records,rows,shape⟩ := decodeFrame_image frame message done
      have raw := Wire.Raw.decodeCount_exact bytes frame decoded
      rw [Wire.Raw.encodeTail_eq] at raw
      subst frame
      have rawSize := Wire.Raw.encode_size _ _ raw
      have size : frameSize message ≤ Wire.Raw.maxBytes := by
        rw [← rows_size message records rows,← rawSize.1]
        exact rawSize.2
      simp [encode,valid.1,valid.2,show ¬frameSize message > Wire.Raw.maxBytes by omega,
        rows,raw,Except.mapError,bind,Except.bind]

theorem encode_size_exact (message : Message) (bytes : Bytes) (done : encode message = .ok bytes) :
    bytes.length = frameSize message ∧ bytes.length ≤ Wire.Raw.maxBytes := by
  unfold encode at done
  split at done
  · contradiction
  · split at done
    · contradiction
    · split at done
      · contradiction
      · obtain ⟨records,rows,encoded⟩ := (Lakeport.DataCodec.except_bind_ok _ _ _).mp done
        have raw : Wire.Raw.encode ⟨3,headerRecord message.binding::records⟩ = .ok bytes := by
          cases checked : Wire.Raw.encode ⟨3,headerRecord message.binding::records⟩ <;> simp_all [Except.mapError]
        have size := Wire.Raw.encode_size _ _ raw
        rw [rows_size message records rows] at size
        exact size

theorem decode_size_exact (bytes : Bytes) (message : Message) (done : decode bytes = .ok message) :
    bytes.length = frameSize message ∧ bytes.length ≤ Wire.Raw.maxBytes :=
  encode_size_exact message bytes (encode_decode bytes message done)

theorem optional_absent : encodeOptional none = .ok [] ∧ decodeOptional [] = .ok none := ⟨rfl,rfl⟩

theorem present_empty_productive (binding : Binding) :
    encodeOptional (some ⟨{binding with count := 0, imageBytes := 0},[]⟩) =
      .ok (Wire.Raw.encodeBody ⟨3,[headerRecord {binding with count := 0,imageBytes := 0}]⟩) := by
  rfl

theorem present_empty_size (binding : Binding) :
    ∃ bytes, encodeOptional (some ⟨{binding with count := 0,imageBytes := 0},[]⟩) = .ok bytes ∧ bytes.length = 68 := by
  refine ⟨_,present_empty_productive binding,?_⟩
  have size := encode_size_exact ⟨{binding with count := 0,imageBytes := 0},[]⟩ _ (present_empty_productive binding)
  simpa [frameSize,headerRecord,recordSize,payloadSize] using size.1

theorem encoded_nonempty (message : Message) (bytes : Bytes) (done : encode message = .ok bytes) : bytes ≠ [] := by
  have size := (encode_size_exact message bytes done).1
  simp only [frameSize,headerRecord,recordSize,List.length_cons,List.length_nil,List.map_nil,List.sum_nil,
    List.foldl_nil] at size
  intro empty
  simp only [empty,List.length_nil] at size
  omega

theorem optional_decode_encode (message : Option Message) (bytes : Bytes)
    (done : encodeOptional message = .ok bytes) : decodeOptional bytes = .ok message := by
  cases message with
  | none => cases done; rfl
  | some message =>
      have encoded : encode message = .ok bytes := done
      have nonempty := encoded_nonempty message bytes encoded
      simp [decodeOptional,List.isEmpty_iff,nonempty,decode_encode message bytes encoded]

theorem optional_encode_decode (bytes : Bytes) (message : Option Message)
    (done : decodeOptional bytes = .ok message) : encodeOptional message = .ok bytes := by
  unfold decodeOptional at done
  split at done
  · rename_i empty
    have nil : bytes = [] := by simpa using empty
    cases done
    subst bytes
    rfl
  · cases parsed : decode bytes with
    | error error => simp [parsed,bind,Except.bind] at done
    | ok value =>
      simp only [parsed,bind,Except.bind] at done
      change Except.ok (some value) = .ok message at done
      cases done
      exact encode_decode bytes value parsed
end Lakeport.Web.Wire2.Snapshot
