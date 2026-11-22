import LakeportSession.Supervisor.DriverSlotCopied
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem finalized_target_fault_binding (s : Supervisor.State) (directives : List Directive) :
    (withRetirements s (targetAdmissionFault s directives)).state.binding = s.binding :=
  TargetPolicy.fault_binding s

theorem finalized_target_fault_quarantines (s : Supervisor.State) (directives : List Directive) :
    s.binding.instanceId ∈ (withRetirements s (targetAdmissionFault s directives)).state.quarantined := by
  dsimp only [withRetirements,recordTargetHistories,targetAdmissionFault]
  apply List.mem_append_right
  rw [TargetPolicy.quarantineIds_append,TargetPolicy.quarantineIds_append,driver_fault_directives]
  apply List.mem_append_left
  apply List.mem_append_left
  simp [quarantineIds,Directive.targetClass]

theorem adopt_projected_target_fault_empty (s : State) (directives : List Directive) :
    let selected := withRetirements s.core (targetAdmissionFault s.core directives)
    (adoptCore s {selected with state := {selected.state with broker := LakeportSession.run s.core.broker selected.actions}}).retries = {} := by
  dsimp only
  apply adopt_barred_empty
  · change ((fault s.core).error.isSome && (fault s.core).error != some .appContractFault) = false
    rw [driver_fault_error]
    rfl
  · unfold barredInstance
    change ((withRetirements s.core (targetAdmissionFault s.core directives)).state.quarantined.contains
      (withRetirements s.core (targetAdmissionFault s.core directives)).state.binding.instanceId ||
      (withRetirements s.core (targetAdmissionFault s.core directives)).state.retiredInstances.contains
      (withRetirements s.core (targetAdmissionFault s.core directives)).state.binding.instanceId) = true
    rw [finalized_target_fault_binding]
    simp only [Bool.or_eq_true,List.contains_iff_mem]
    exact Or.inl (finalized_target_fault_quarantines s.core directives)

theorem publish_admission_fault_empty (s : State) (raw : Supervisor.Result) (nonce : Nat)
    (rawError : raw.error = none) (faulted : (publish s raw nonce).error.isSome = true) :
    (publish s raw nonce).state.retries = {} := by
  have ordinary : (raw.error.isSome && raw.error != some .appContractFault) = false := by rw [rawError]; rfl
  change (finishCore s.core raw nonce).error.isSome = true at faulted
  simp only [finishCore,ordinary,Bool.false_eq_true,ite_false] at faulted
  change (admitProposal s.core raw).error.isSome = true at faulted
  change (adoptCore s (finishCore s.core raw nonce)).retries = {}
  simp only [finishCore,ordinary,Bool.false_eq_true,ite_false]
  by_cases allowed : targetsAllowed (withRetirements s.core raw).state (withRetirements s.core raw).directives = true
  · have selected : admitProposal s.core raw = withRetirements s.core raw := by unfold admitProposal; exact ite_eq_left allowed
    rw [selected] at faulted
    change raw.error.isSome = true at faulted
    rw [rawError] at faulted
    cases faulted
  · have selected : admitProposal s.core raw = withRetirements s.core (targetAdmissionFault s.core (withRetirements s.core raw).directives) := by
      unfold admitProposal
      exact ite_eq_right allowed
    rw [selected]
    exact adopt_projected_target_fault_empty s _
end LakeportSession.Supervisor.Driver
