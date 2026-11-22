import LakeportWeb.Wire2.ValueLaws
namespace Lakeport.Web.Wire2.Reply2.Structural
open Wire.Raw

theorem presented_roundtrip (value : Presented) (record : Record) (done : presentedRecord value = .ok record) :
    parsePresented record = .ok value := by
  unfold presentedRecord at done
  cases encoded : Pack.encode value.bytes with
  | error error => simp [encoded,Except.mapError,bind,Except.bind] at done
  | ok packed =>
      simp only [encoded,Except.mapError,bind,Except.bind] at done
      cases done
      simp [parsePresented,Pack.decode_encode value.bytes packed encoded,Except.mapError]

theorem presented_exact (record : Record) (value : Presented) (done : parsePresented record = .ok value) :
    presentedRecord value = .ok record := by
  rcases record with ⟨tag,numbers,texts,payload⟩
  unfold parsePresented at done
  split at done
  · rename_i cid index length words tagEq numbersEq textsEq payloadEq
    obtain ⟨bytes,parsed,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp done
    have decoded : Pack.decode ⟨length,words⟩ = .ok bytes := by
      cases decoded : Pack.decode ⟨length,words⟩ <;> simp_all [Except.mapError]
    have encoded := Pack.encode_decode ⟨length,words⟩ bytes decoded
    change Except.ok (Presented.mk cid index bytes) = .ok value at finished
    cases finished
    simp_all [presentedRecord,encoded,Except.mapError,bind,Except.bind]
  · contradiction

theorem presented_size (value : Presented) (record : Record) (done : presentedRecord value = .ok record) :
    recordSize record = packedRecordSize 3 value.bytes.length := by
  unfold presentedRecord at done
  cases encoded : Pack.encode value.bytes with
  | error error => simp [encoded,Except.mapError,bind,Except.bind] at done
  | ok packed =>
      simp only [encoded,Except.mapError,bind,Except.bind] at done
      cases done
      have length := (Pack.encode_length value.bytes packed encoded).2
      simp [Wire.Raw.payloadSize,recordSize,packedRecordSize,packedWords,length,Pack.wordCount,Nat.add_comm,Nat.add_left_comm,Nat.add_assoc] <;> omega

theorem presented_tag (value : Presented) (record : Record) (done : presentedRecord value = .ok record) :
    record.tag = 0x2620 := by
  unfold presentedRecord at done
  cases encoded : Pack.encode value.bytes with
  | error error => simp [encoded,Except.mapError,bind,Except.bind] at done
  | ok packed => simp only [encoded,Except.mapError,bind,Except.bind] at done; cases done; rfl

theorem appInfo_roundtrip (value : AppInfo) (record : Record) (done : appInfoRecord value = .ok record) :
    parseAppInfo record = .ok value := by
  unfold appInfoRecord at done
  cases encoded : Pack.encode value.descriptor with
  | error error => simp [encoded,Except.mapError,bind,Except.bind] at done
  | ok packed =>
      simp only [encoded,Except.mapError,bind,Except.bind] at done
      cases done
      simp [parseAppInfo,mode_code,Pack.decode_encode value.descriptor packed encoded,Except.mapError,bind,Except.bind]

theorem appInfo_exact (record : Record) (value : AppInfo) (done : parseAppInfo record = .ok value) :
    appInfoRecord value = .ok record := by
  rcases record with ⟨tag,numbers,texts,payload⟩
  unfold parseAppInfo at done
  split at done
  · rename_i modeWord length words tagEq numbersEq textsEq payloadEq
    split at done
    · rename_i decodedMode modeDone
      obtain ⟨bytes,parsed,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp done
      have decoded : Pack.decode ⟨length,words⟩ = .ok bytes := by
        cases decoded : Pack.decode ⟨length,words⟩ <;> simp_all [Except.mapError]
      have encoded := Pack.encode_decode ⟨length,words⟩ bytes decoded
      change Except.ok (AppInfo.mk decodedMode bytes) = .ok value at finished
      cases finished
      simp_all [appInfoRecord,encoded,mode_from modeWord decodedMode modeDone,Except.mapError,bind,Except.bind]
    · contradiction
  · contradiction

theorem appInfo_size (value : AppInfo) (record : Record) (done : appInfoRecord value = .ok record) :
    recordSize record = packedRecordSize 2 value.descriptor.length := by
  unfold appInfoRecord at done
  cases encoded : Pack.encode value.descriptor with
  | error error => simp [encoded,Except.mapError,bind,Except.bind] at done
  | ok packed =>
      simp only [encoded,Except.mapError,bind,Except.bind] at done
      cases done
      have length := (Pack.encode_length value.descriptor packed encoded).2
      simp [Wire.Raw.payloadSize,recordSize,packedRecordSize,packedWords,length,Pack.wordCount,Nat.add_comm,Nat.add_left_comm,Nat.add_assoc] <;> omega

theorem appInfo_tag (value : AppInfo) (record : Record) (done : appInfoRecord value = .ok record) :
    record.tag = 0x2640 := by
  unfold appInfoRecord at done
  cases encoded : Pack.encode value.descriptor with
  | error error => simp [encoded,Except.mapError,bind,Except.bind] at done
  | ok packed => simp only [encoded,Except.mapError,bind,Except.bind] at done; cases done; rfl
end Lakeport.Web.Wire2.Reply2.Structural
