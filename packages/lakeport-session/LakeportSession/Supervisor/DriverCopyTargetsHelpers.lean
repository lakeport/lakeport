import LakeportSession.Supervisor.DriverCopyBindings
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety

/-- A possible automatic candidate retirement cannot name the live retained
copy's app authority. Candidate identity follows the correlated profile proof. -/
theorem retirement_excludes_current_copy (s : State) (next : Supervisor.State) (copy : Copy)
    (binding : CopyCurrentBinding s.core) (healthy : ProfileHealthy s) (health : LocalPausedInv s.core)
    (stored : s.core.copying = some copy) :
    copy.token.binding.instanceId ∉ retirementIds (candidateRetirement s.core next) := by
  cases retained : s.core.reload with
  | none => simp only [candidateRetirement,retained,retirementIds,List.not_mem_nil,not_false_eq_true,List.filterMap_nil]
  | some reload =>
    have unpaused := copying_unpaused s.core copy health stored
    have fresh := profile_unpaused_candidate_fresh s reload healthy retained unpaused
    apply retirement_excludes_other s.core next reload _ retained
    rw [binding copy stored]
    exact Ne.symm fresh

theorem copy_authority_plan_quiet_inherited (s : State) (result : Supervisor.Result)
    (binding : CopyCurrentBinding s.core) (healthy : ProfileHealthy s) (health : LocalPausedInv s.core)
    (inherited : ∀ copy, result.state.copying = some copy → s.core.copying = some copy)
    (quarantines : quarantineIds result.directives = []) (retirements : retirementIds result.directives = []) :
    CopyAuthorityPlan s.core result := by
  intro copy pending
  have stored := inherited copy pending
  refine Or.inr ⟨copy,stored,rfl,?_,?_⟩
  · rw [TargetPolicy.quarantineIds_append,quarantines,retirement_no_quarantine]
    exact List.not_mem_nil
  · rw [TargetPolicy.retirementIds_append,retirements,List.nil_append]
    exact retirement_excludes_current_copy s result.state copy binding healthy health stored

theorem copy_authority_plan_quiet (s : State) (result : Supervisor.Result)
    (binding : CopyCurrentBinding s.core) (healthy : ProfileHealthy s) (health : LocalPausedInv s.core)
    (copying : result.state.copying = s.core.copying)
    (quarantines : quarantineIds result.directives = []) (retirements : retirementIds result.directives = []) :
    CopyAuthorityPlan s.core result :=
  copy_authority_plan_quiet_inherited s result binding healthy health
    (fun _ pending => copying.symm.trans pending) quarantines retirements

theorem copy_authority_plan_fault (s : Supervisor.State) : CopyAuthorityPlan s (fault s) := by
  unfold fault
  dsimp only
  split <;> exact copy_authority_plan_empty s _ rfl
end LakeportSession.Supervisor.Driver
