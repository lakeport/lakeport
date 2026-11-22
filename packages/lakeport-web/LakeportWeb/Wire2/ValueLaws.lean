import LakeportWeb.Wire2.ReplyDecode
namespace Lakeport.Web.Wire2.Reply2.Structural
open Wire.Raw

theorem bool_code (value : Bool) : boolFromCode (boolCode value) = some value := by cases value <;> rfl
theorem noCommit_code (value : NoCommit) : noCommitFromCode (noCommitCode value) = some value := by cases value <;> rfl
theorem phase_code (value : Phase) : phaseFromCode (phaseCode value) = some value := by cases value <;> rfl
theorem readiness_code (value : Readiness) : readinessFromCode (readinessCode value) = some value := by cases value <;> rfl
theorem mode_code (value : Mode) : modeFromCode (modeCode value) = some value := by cases value <;> rfl
theorem disposition_code (value : Disposition) : dispositionFromCode (dispositionCode value) = some value := by cases value <;> rfl
theorem domain_code (value : DomainDiagnostic) : domainFromCode (domainCode value) = some value := by cases value <;> rfl
theorem declaration_code (value : DeclarationDiagnostic) : declarationFromCode (declarationCode value) = some value := by cases value <;> rfl
theorem legacy_code (value : LegacyMetadata) : legacyFromCode (legacyCode value) = some value := by cases value <;> rfl

theorem category_code (value : AbortCategory) :
    categoryFromCode (categoryCode value).1 (categoryCode value).2 = some value := by
  cases value <;> simp [categoryCode,categoryFromCode,domain_code,declaration_code]

theorem outcome_code (value : Outcome) :
    outcomeFromCode (outcomeCode value).1 (outcomeCode value).2 = some value := by
  cases value <;> simp [outcomeCode,outcomeFromCode,noCommit_code]

theorem bool_from (word : UInt32) (value : Bool) (done : boolFromCode word = some value) : boolCode value = word := by
  unfold boolFromCode at done
  split at done <;> cases done <;> rfl

theorem noCommit_from (word : UInt32) (value : NoCommit) (done : noCommitFromCode word = some value) : noCommitCode value = word := by
  unfold noCommitFromCode at done
  split at done <;> cases done <;> rfl

theorem phase_from (word : UInt32) (value : Phase) (done : phaseFromCode word = some value) : phaseCode value = word := by
  unfold phaseFromCode at done
  split at done <;> cases done <;> rfl

theorem readiness_from (word : UInt32) (value : Readiness) (done : readinessFromCode word = some value) : readinessCode value = word := by
  unfold readinessFromCode at done
  split at done <;> cases done <;> rfl

theorem mode_from (word : UInt32) (value : Mode) (done : modeFromCode word = some value) : modeCode value = word := by
  unfold modeFromCode at done
  split at done <;> cases done <;> rfl

theorem disposition_from (word : UInt32) (value : Disposition) (done : dispositionFromCode word = some value) : dispositionCode value = word := by
  unfold dispositionFromCode at done
  split at done <;> cases done <;> rfl

theorem domain_from (word : UInt32) (value : DomainDiagnostic) (done : domainFromCode word = some value) : domainCode value = word := by
  unfold domainFromCode at done
  split at done <;> cases done <;> rfl

theorem declaration_from (word : UInt32) (value : DeclarationDiagnostic) (done : declarationFromCode word = some value) : declarationCode value = word := by
  unfold declarationFromCode at done
  split at done <;> cases done <;> rfl

theorem legacy_from (word : UInt32) (value : LegacyMetadata) (done : legacyFromCode word = some value) : legacyCode value = word := by
  unfold legacyFromCode at done
  split at done <;> cases done <;> rfl

theorem outcome_from (kind reason : UInt32) (value : Outcome)
    (done : outcomeFromCode kind reason = some value) : outcomeCode value = (kind,reason) := by
  unfold outcomeFromCode at done
  split at done
  · cases parsed : noCommitFromCode reason with
    | none => simp [parsed] at done
    | some cause =>
      simp only [parsed,Option.map_some,Option.some.injEq] at done
      subst value
      simp [outcomeCode,noCommit_from reason cause parsed]
  all_goals cases done <;> rfl

theorem category_from (kind detail : UInt32) (value : AbortCategory)
    (done : categoryFromCode kind detail = some value) : categoryCode value = (kind,detail) := by
  unfold categoryFromCode at done
  split at done
  · cases parsed : domainFromCode detail with
    | none => simp [parsed] at done
    | some reason =>
      simp only [parsed,Option.map_some,Option.some.injEq] at done
      subst value
      simp [categoryCode,domain_from detail reason parsed]
  · cases parsed : declarationFromCode detail with
    | none => simp [parsed] at done
    | some reason =>
      simp only [parsed,Option.map_some,Option.some.injEq] at done
      subst value
      simp [categoryCode,declaration_from detail reason parsed]
  all_goals cases done <;> rfl

theorem optional_roundtrip (value : Option UInt32) :
    optionalFromCode (optionalCode value).1 (optionalCode value).2 = some value := by cases value <;> rfl

theorem error_roundtrip (value : Option String) :
    errorFromCode (errorCode value).1 (errorCode value).2 = some value := by cases value <;> rfl

theorem optional_from (present word : UInt32) (value : Option UInt32)
    (done : optionalFromCode present word = some value) : optionalCode value = (present,word) := by
  unfold optionalFromCode at done
  split at done <;> cases done <;> rfl

theorem error_from (present : UInt32) (word : String) (value : Option String)
    (done : errorFromCode present word = some value) : errorCode value = (present,word) := by
  unfold errorFromCode at done
  split at done <;> cases done <;> rfl


theorem summary_from (present cid count : UInt32) (value : Option Summary)
    (done : summaryFromCode present cid count = some value) :
    summaryNumbers value = [present,cid,count] := by
  unfold summaryFromCode at done
  split at done <;> cases done <;> rfl

theorem header_roundtrip (value : Header) : parseHeader (headerRecord value) = .ok value := by
  rcases value with ⟨o,⟨owner,lifetime,reload⟩,gen,cid,seq,p,released,held,undispatched,consumed,ready⟩
  cases held <;> cases undispatched <;> cases o <;>
    simp [headerRecord,summaryNumbers,parseHeader,outcomeCode,outcomeFromCode,
      noCommit_code,phase_code,bool_code,readiness_code,summaryFromCode]

theorem op_roundtrip (value : Op) : parseOp (opRecord value) = some value := by
  cases value <;> simp [opRecord,parseOp,bool_code,optional_roundtrip,error_roundtrip,
    ElementWire.props,ElementWire.Structural.parseProps_roundtrip,
    ElementWire.Structural.valueWrite_roundtrip,ElementWire.Structural.option_apply_some]

theorem op_exact (record : Record) (value : Op) (done : parseOp record = some value) :
    opRecord value = record := by
  rcases record with ⟨tag,numbers,texts,payload⟩
  unfold parseOp at done
  split at done
  · cases done; simp_all [opRecord]
  · cases done; simp_all [opRecord]
  · rename_i id present parent index tagEq numbersEq textsEq payloadEq
    cases parsed : optionalFromCode present parent with
    | none => simp [parsed] at done
    | some p =>
      simp only [parsed,Option.map_some,Option.some.injEq] at done
      subst value
      simp_all [opRecord,optional_from present parent p parsed]
  · cases done; simp_all [opRecord]
  · rename_i id t _ _ _ _
    cases parsed : ElementWire.Structural.parseProps t with
    | none => simp [parsed] at done
    | some p =>
      simp only [parsed,Option.map_some,Option.some.injEq] at done
      subst value
      simp_all [opRecord,ElementWire.props,ElementWire.Structural.parseProps_exact t p parsed]
  · rename_i id t policy _ _ _ _
    cases parsed : ElementWire.Structural.parseProps t with
    | none =>
      rw [parsed] at done
      change none = some value at done
      contradiction
    | some p =>
      cases policyDone : ElementWire.Structural.getValueWrite policy with
      | none =>
        rw [parsed,policyDone] at done
        change none = some value at done
        contradiction
      | some write =>
        rw [parsed,policyDone] at done
        change some (.setElement id p write) = some value at done
        cases done
        simp_all [opRecord,ElementWire.props,ElementWire.Structural.parseProps_exact t p parsed,
          ElementWire.Structural.valueWrite_exact policy write policyDone]
  all_goals contradiction
end Lakeport.Web.Wire2.Reply2.Structural
