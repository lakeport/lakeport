import LakeportSession.Supervisor.DriverReceive
import LakeportSession.Supervisor.TargetPolicy
import LakeportSession.Supervisor.CallProgress
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem finish_targets (s : Supervisor.State) (r : Supervisor.Result) (nonce : Nat) :
    targetsAllowed (finishCore s r nonce).state (finishCore s r nonce).directives = true := by
  unfold finishCore
  dsimp only
  split
  · rfl
  · rw [TargetPolicy.targets_append, Bool.and_eq_true]
    exact ⟨TargetPolicy.ordinary_allowed _ _ (TargetPolicy.admitted_allowed s r),
      TargetPolicy.journal_allowed _ _ _ _⟩

theorem finish_no_barred_target (s : Supervisor.State) (r : Supervisor.Result) (nonce : Nat)
    (d : Directive) (binding : Binding) (emitted : d ∈ (finishCore s r nonce).directives)
    (authority : d.admissionAuthority = some binding) :
    binding.instanceId ∉ (finishCore s r nonce).state.quarantined ∧
    binding.instanceId ∉ (finishCore s r nonce).state.retiredInstances := by
  have allowed := finish_targets s r nonce
  have single : targetAllowed (finishCore s r nonce).state d = true :=
    List.all_eq_true.mp allowed d emitted
  exact TargetPolicy.allowed_authority _ d binding authority single

theorem finish_progress (s : Supervisor.State) (r : Supervisor.Result) (nonce : Nat)
    (progress : Calls.Progress s r.state) : Calls.Progress s (finishCore s r nonce).state := by
  unfold finishCore
  dsimp only
  split
  · exact Calls.preserved s s rfl
  · rcases TargetPolicy.admitted_fields s r with kept | failed
    · exact Calls.transport s r.state _ progress kept.2.2.2.1 kept.2.2.1
    · apply Calls.no_flight s _
      exact failed.2.2.2.1

theorem finish_exclusive (s : Supervisor.State) (r : Supervisor.Result) (nonce : Nat)
    (old : Calls.Exclusive s) (proposal : Calls.Exclusive r.state) :
    Calls.Exclusive (finishCore s r nonce).state := by
  unfold finishCore
  dsimp only
  split
  · exact old
  · unfold admitProposal
    dsimp only
    split
    · exact proposal
    · exact Calls.exclusive_fault s

theorem finish_rejection_frame (s : Supervisor.State) (r : Supervisor.Result) (nonce : Nat)
    (ordinary : ((finishCore s r nonce).error.isSome && (finishCore s r nonce).error != some .appContractFault) = true) :
    (finishCore s r nonce).state = s := by
  unfold finishCore at *
  by_cases rejected : (r.error.isSome && r.error != some .appContractFault) = true
  · simp only [if_pos rejected] at *
  · simp only [if_neg rejected] at *
    rcases TargetPolicy.admitted_fields s r with kept | failed
    · rw [kept.2.2.2.2.2] at ordinary
      exact False.elim (rejected ordinary)
    · rw [failed.2.2.2.2.2] at ordinary
      simp at ordinary

theorem publish_core (s : State) (r : Supervisor.Result) (nonce : Nat) :
    (publish s r nonce).state.core = (finishCore s.core r nonce).state := by
  dsimp only [publish]
  unfold adoptCore
  split
  · rename_i ordinary
    exact (finish_rejection_frame s.core r nonce ordinary).symm
  · rfl

def Safe (old : State) (result : Result) : Prop :=
  targetsAllowed result.state.core result.directives = true ∧
  result.state.core.broker = LakeportSession.run old.core.broker result.actions

theorem publish_safe (s : State) (r : Supervisor.Result) (nonce : Nat) : Safe s (publish s r nonce) := by
  unfold Safe
  rw [publish_core]
  exact ⟨finish_targets s.core r nonce,finish_broker s.core r nonce⟩
theorem denied_safe (s : State) (error : Error) : Safe s (denied s error) := ⟨rfl,rfl⟩
theorem unchanged_safe (s : State) : Safe s (unchanged s) := ⟨rfl,rfl⟩


end LakeportSession.Supervisor.Driver
