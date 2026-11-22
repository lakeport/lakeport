import LakeportWeb.Wire2.ValueLaws
import LakeportWeb.Wire2.CodeLaws
namespace Lakeport.Web.Wire2.Reply2.Structural
open Wire.Raw

def MetadataFits (value : Metadata) : Prop := metadataCodeSize value ≤ Wire.Raw.maxBytes

theorem metadata_prefix_length (value : Metadata) : (metadataPrefix value).length = 15 := by
  cases value with
  | legacy value => rfl
  | app disposition diagnostic => cases diagnostic with
    | none => rfl
    | some diagnostic => cases subjectEq : diagnostic.subject <;> simp [metadataPrefix,subjectEq]

theorem metadata_bytes_size (value : Metadata) : (metadataBytes value).length = metadataCodeSize value := by
  cases value with
  | legacy value => rfl
  | app disposition diagnostic => cases diagnostic with
    | none => rfl
    | some diagnostic => cases subjectEq : diagnostic.subject <;>
        simp [metadataBytes,subjectBytes,metadataCodeSize,subjectCodeSize,subjectEq,DataCodec.code_into,DataCodec.code_size]

theorem metadata_size (value : Metadata) (record : Record) (done : metadataRecord value = .ok record) :
    recordSize record = packedRecordSize 15 (metadataCodeSize value) := by
  unfold metadataRecord at done
  cases encoded : Pack.encode (metadataBytes value) with
  | error error => simp [encoded,Except.mapError,bind,Except.bind] at done
  | ok packed =>
      simp only [encoded,Except.mapError,bind,Except.bind] at done
      cases done
      have length := (Pack.encode_length _ _ encoded).2
      simp [Wire.Raw.payloadSize,recordSize,packedRecordSize,packedWords,metadata_prefix_length,length,Pack.wordCount,metadata_bytes_size]

theorem metadata_tag (value : Metadata) (record : Record) (done : metadataRecord value = .ok record) :
    record.tag = 0x2630 := by
  unfold metadataRecord at done
  cases encoded : Pack.encode (metadataBytes value) with
  | error error => simp [encoded,Except.mapError,bind,Except.bind] at done
  | ok packed => simp only [encoded,Except.mapError,bind,Except.bind] at done; cases done; rfl

theorem metadata_roundtrip (value : Metadata) (record : Record)
    (fit : MetadataFits value) (done : metadataRecord value = .ok record) : parseMetadata record = .ok value := by
  have emptyPack : Pack.encode [] = .ok ⟨0,[]⟩ := rfl
  cases value with
  | legacy value =>
      simp only [metadataRecord,metadataBytes,emptyPack,Except.mapError,bind,Except.bind] at done
      cases done
      simp [metadataPrefix,parseMetadata,legacy_code]
  | app disposition diagnostic => cases diagnostic with
    | none =>
        simp only [metadataRecord,metadataBytes,emptyPack,Except.mapError,bind,Except.bind] at done
        cases done
        simp [metadataPrefix,parseMetadata,disposition_code]
    | some diagnostic =>
      rcases diagnostic with ⟨category,step,subject⟩
      cases subject with
      | none =>
          simp only [metadataRecord,metadataBytes,subjectBytes,emptyPack,Except.mapError,bind,Except.bind] at done
          cases done
          cases category <;>
            simp [metadataPrefix,parseMetadata,categoryCode,categoryFromCode,disposition_code,domain_code,declaration_code]
      | tentative index =>
          simp only [metadataRecord,metadataBytes,subjectBytes,emptyPack,Except.mapError,bind,Except.bind] at done
          cases done
          cases category <;>
            simp [metadataPrefix,parseMetadata,categoryCode,categoryFromCode,disposition_code,domain_code,declaration_code]
      | oldLive handle =>
          have codeFit : DataCodec.codeSize handle.outputCode ≤ Wire.Raw.maxBytes := fit
          simp only [metadataRecord,metadataBytes,subjectBytes] at done
          cases encoded : Pack.encode (DataCodec.codeInto handle.outputCode []) with
          | error error => simp [encoded,Except.mapError,bind,Except.bind] at done
          | ok packed =>
              simp only [encoded,Except.mapError,bind,Except.bind] at done
              have length := (Pack.encode_length _ _ encoded).1
              rw [DataCodec.code_into,List.append_nil,DataCodec.code_size] at length
              have wordEq : packed.byteLength = (DataCodec.codeSize handle.outputCode).toUInt32 := by
                have exactWord := congrArg Nat.toUInt32 length
                simpa only [Nat.toUInt32,UInt32.ofNat_toNat] using exactWord
              cases done
              cases category <;>
                simp [metadataPrefix,parseMetadata,categoryCode,categoryFromCode,disposition_code,domain_code,declaration_code,
                  ← wordEq,Pack.decode_encode _ _ encoded,diagnostic_code_roundtrip handle.outputCode codeFit,
                  Except.mapError,bind,Except.bind]

theorem metadata_exact (record : Record) (value : Metadata) (done : parseMetadata record = .ok value) :
    metadataRecord value = .ok record := by
  have emptyPack : Pack.encode [] = .ok ⟨0,[]⟩ := rfl
  rcases record with ⟨tag,numbers,texts,payload⟩
  unfold parseMetadata at done
  split at done
  · rename_i word tagEq numbersEq textsEq payloadEq
    cases parsed : legacyFromCode word with
    | none => simp [parsed] at done
    | some legacy =>
        simp only [parsed] at done
        cases done
        have exactCode := legacy_from word legacy parsed
        simp_all [metadataRecord,metadataPrefix,metadataBytes,emptyPack,Except.mapError,bind,Except.bind]
  · rename_i word tagEq numbersEq textsEq payloadEq
    cases parsed : dispositionFromCode word with
    | none => simp [parsed] at done
    | some disposition =>
        simp only [parsed] at done
        cases done
        have exactCode := disposition_from word disposition parsed
        simp_all [metadataRecord,metadataPrefix,metadataBytes,emptyPack,Except.mapError,bind,Except.bind]
  · rename_i disp categoryWord detail step subject graph moduleWord namespaceId owner index gen tentative length words tagEq numbersEq textsEq payloadEq
    split at done
    · rename_i disposition dispositionDone
      split at done
      · rename_i category categoryDone
        have dispositionEq := disposition_from disp disposition dispositionDone
        have categoryEq := category_from categoryWord detail category categoryDone
        split at done
        · cases done
          simp_all [metadataRecord,metadataPrefix,metadataBytes,subjectBytes,emptyPack,Except.mapError,bind,Except.bind]
        · cases done
          simp_all [metadataRecord,metadataPrefix,metadataBytes,subjectBytes,emptyPack,Except.mapError,bind,Except.bind]
        · obtain ⟨bytes,packDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
          obtain ⟨code,codeDone,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
          have decoded : Pack.decode ⟨length,words⟩ = .ok bytes := by
            cases parsed : Pack.decode ⟨length,words⟩ <;> simp_all [Except.mapError]
          have encoded := Pack.encode_decode ⟨length,words⟩ bytes decoded
          have codeImage := diagnostic_code_converse bytes code codeDone
          have codeLength : (DataCodec.codeInto code []).length = DataCodec.codeSize code := by
            simp [DataCodec.code_into,DataCodec.code_size]
          have sizeEq : DataCodec.codeSize code = length.toNat := by
            rw [← codeLength,codeImage]
            exact (Pack.decode_image _ _ decoded).2.2.2
          have wordEq : (DataCodec.codeSize code).toUInt32 = length := by
            rw [sizeEq]
            simp [Nat.toUInt32,UInt32.ofNat_toNat]
          cases finished
          simp_all [metadataRecord,metadataPrefix,metadataBytes,subjectBytes,codeImage,wordEq,encoded,
            Except.mapError,bind,Except.bind]
        · contradiction
      · contradiction
    · contradiction
  · contradiction
end Lakeport.Web.Wire2.Reply2.Structural
