import LakeportSession.Supervisor.DriverRollbackRequestCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem fault_remount_absent (s : Supervisor.State) (token : Token) (origins : List OriginId) :
    Directive.remount token origins ∉ (fault s).directives := by
  unfold fault
  dsimp only
  split <;> simp

theorem trapped_remount_image (s : Supervisor.State) (response token : Token)
    (failure : CallFailure) (origins : List OriginId)
    (emitted : .remount token origins ∈ (Supervisor.prepare s (.trapped response failure)).directives) :
    ∃ reload, (Supervisor.prepare s (.trapped response failure)).state = rollbackImage s reload ∧
      (Supervisor.prepare s (.trapped response failure)).error = some .appContractFault ∧
      token = rollbackToken s reload ∧ origins = [] := by
  have source := emitted
  simp only [Supervisor.prepare] at source ⊢
  split at source
  · rename_i firstGuard
    simp only [ite_eq_left firstGuard]
    cases retained : s.reload with
    | none => simp only [retained] at source; exact False.elim (fault_remount_absent s token origins source)
    | some reload =>
      simp only [retained] at source ⊢
      split at source
      · exact False.elim (fault_remount_absent s token origins source)
      · rename_i revertGuard
        simp only [ite_eq_right revertGuard]
        have member : .remount token origins ∈ (reloadStep s (.revert reload.candidate.id)).directives := by
          simpa using source
        obtain ⟨actual,stored,normal,tokenEq,empty⟩ := revert_request_source s reload.candidate.id token origins member
        have same : actual = reload := by rw [retained] at stored; exact Option.some.inj stored.symm
        subst actual
        refine ⟨reload,?_,by trivial,tokenEq,empty⟩
        rw [normal]
        rfl
  · rename_i firstGuard
    simp only [ite_eq_right firstGuard]
    split at source
    · exact False.elim (fault_remount_absent s token origins source)
    · split at source <;> simp_all [ok,reject]
/-- Actual trap/timeout rollback emission retrieves its correlated empty-origin
remount request even though the result remains an app contract fault. -/
theorem receive_trapped_remount_request (s : State) (response token : Token)
    (failure : CallFailure) (origins : List OriginId)
    (emitted : .remount token origins ∈ (receive s (.trapped response failure)).directives) :
    ∃ pub, peekRemount (receive s (.trapped response failure)).state token = some ⟨token,pub,[]⟩ ∧
      pub.origins = [] ∧ origins = [] := by
  have rawEmitted := finish_authority_source s.core (Supervisor.prepare s.core (.trapped response failure)) 0
    (.remount token origins) token.binding emitted rfl
  obtain ⟨reload,image,faulted,tokenEq,empty⟩ := trapped_remount_image s.core response token failure origins rawEmitted
  exact publish_rollback_image_request s _ reload image
    (by rw [faulted]; rfl) token origins tokenEq empty emitted
end LakeportSession.Supervisor.Driver
