import LakeportWeb.Wire2.ModelLaws
namespace Lakeport.Web.Wire2.Model
open Lakeport

def wideDisposition : Reply2.Structural.Disposition → App.Disposition
  | .external => .external
  | .observer => .observer
  | .adminConsumed => .adminConsumed
  | .skipped => .skipped
  | .rejected => .rejected
  | .deferred => .deferred
  | .halted => .halted
  | .hostRejected => .hostRejected

theorem wide_disposition (value : App.Disposition) : wideDisposition (disposition value) = value := by cases value <;> rfl

def wideDomainDiagnostic : Reply2.Structural.DomainDiagnostic → App.DomainDiagnostic
  | .denied => .denied
  | .counterCap => .counterCap
  | .formRequired => .formRequired
  | .staleEpoch => .staleEpoch
  | .staleReply => .staleReply
  | .unsupportedSchema => .unsupportedSchema
  | .keyReuse => .keyReuse
  | .duplicate => .duplicate
  | .missingOwner => .missingOwner

theorem wide_domainDiagnostic (value : App.DomainDiagnostic) : wideDomainDiagnostic (domainDiagnostic value) = value := by cases value <;> rfl

def wideDeclarationDiagnostic : Reply2.Structural.DeclarationDiagnostic → App.DeclarationDiagnostic
  | .deadOwner => .deadOwner
  | .unboundOwner => .unboundOwner
  | .deadTarget => .deadTarget
  | .unboundTarget => .unboundTarget
  | .unknownReaction => .unknownReaction
  | .unknownCode => .unknownCode
  | .targetCode => .targetCode
  | .parameter => .parameter
  | .capacity => .capacity
  | .invariant => .invariant

theorem wide_declarationDiagnostic (value : App.DeclarationDiagnostic) : wideDeclarationDiagnostic (declarationDiagnostic value) = value := by cases value <;> rfl

def wideAbortCategory : Reply2.Structural.AbortCategory → App.AbortCategory
  | .domain reason => .domain (wideDomainDiagnostic reason)
  | .subscription reason => .subscription (wideDeclarationDiagnostic reason)
  | .rejected => .rejected | .semantic => .semantic | .fuel => .fuel
  | .schema => .schema | .invalidView => .invalidView | .resource => .resource

theorem wide_abortCategory (value : App.AbortCategory) : wideAbortCategory (abortCategory value) = value := by
  cases value <;> simp [abortCategory,wideAbortCategory,wide_domainDiagnostic,wide_declarationDiagnostic]

def wideSubject : Reply2.Structural.Subject → App.SubjectDesc
  | .none => .none
  | .oldLive value => .oldLive (wideOldLive value)
  | .tentative index => .tentative index.toNat

theorem subject_exact (value : App.SubjectDesc) (image : Reply2.Structural.Subject)
    (done : subject value = .ok image) : wideSubject image = value := by
  cases value with
  | none => cases done; rfl
  | oldLive value =>
      unfold subject at done
      obtain ⟨imageValue,projected,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp done
      change Except.ok (Reply2.Structural.Subject.oldLive imageValue) = .ok image at finished
      cases finished
      simp [wideSubject,oldLive_exact value imageValue projected]
  | tentative index =>
      unfold subject at done
      obtain ⟨word,projected,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp done
      change Except.ok (Reply2.Structural.Subject.tentative word) = .ok image at finished
      cases finished
      simp [wideSubject,narrow_exact index word projected]

def wideDiagnostic (value : Reply2.Structural.Diagnostic) : App.ExternalAbort :=
  ⟨wideAbortCategory value.category,value.step.toNat,wideSubject value.subject⟩

theorem diagnostic_exact (value : App.ExternalAbort) (image : Reply2.Structural.Diagnostic)
    (done : diagnostic value = .ok image) : wideDiagnostic image = value := by
  unfold diagnostic at done
  obtain ⟨word,stepDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
  obtain ⟨subjectImage,subjectDone,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  change Except.ok (Reply2.Structural.Diagnostic.mk (abortCategory value.category) word subjectImage) = .ok image at finished
  cases finished
  unfold wideDiagnostic
  rw [wide_abortCategory,narrow_exact _ _ stepDone,subject_exact _ _ subjectDone]

def wideAppMetadata : Reply2.Structural.Metadata → Option Producer.AppAdapter.Metadata
  | .legacy _ => none
  | .app disposition diagnostic => some ⟨wideDisposition disposition,diagnostic.map wideDiagnostic⟩

theorem appMetadata_exact (value : Producer.AppAdapter.Metadata) (image : Reply2.Structural.Metadata)
    (done : appMetadata value = .ok image) : wideAppMetadata image = some value := by
  rcases value with ⟨dispositionValue,diagnosticValue⟩
  cases diagnosticValue with
  | none =>
      change Except.ok (Reply2.Structural.Metadata.app (disposition dispositionValue) none) = .ok image at done
      cases done
      simp [wideAppMetadata,wide_disposition]
  | some diagnosticValue =>
      cases projected : diagnostic diagnosticValue with
      | error error => simp [appMetadata,projected,Option.mapM,Except.map,bind,Except.bind] at done
      | ok diagnosticImage =>
          simp only [appMetadata,Option.mapM_some,projected,Except.map,bind,Except.bind] at done
          change Except.ok (Reply2.Structural.Metadata.app (disposition dispositionValue) (some diagnosticImage)) = .ok image at done
          cases done
          simp [wideAppMetadata,wide_disposition,diagnostic_exact _ _ projected]

theorem appMetadata_injective_on_success (left right : Producer.AppAdapter.Metadata) (image : Reply2.Structural.Metadata)
    (leftDone : appMetadata left = .ok image) (rightDone : appMetadata right = .ok image) : left = right := by
  have l := appMetadata_exact left image leftDone
  have r := appMetadata_exact right image rightDone
  exact Option.some.inj (l.symm.trans r)

def wideLegacyMetadata : Reply2.Structural.Metadata → Option Session2.Legacy.Metadata
  | .app .. => none
  | .legacy .accepted => some .accepted
  | .legacy .denied => some .denied
  | .legacy .noHandler => some .noHandler

theorem legacyMetadata_exact (value : Session2.Legacy.Metadata) :
    legacyMetadata value = .ok (.legacy (match value with
      | .accepted => .accepted | .denied => .denied | .noHandler => .noHandler)) := by cases value <;> rfl

theorem legacyMetadata_roundtrip (value : Session2.Legacy.Metadata) (image : Reply2.Structural.Metadata)
    (done : legacyMetadata value = .ok image) : wideLegacyMetadata image = some value := by
  cases value <;> cases done <;> rfl
end Lakeport.Web.Wire2.Model
