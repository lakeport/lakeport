import LakeportSession.Supervisor.DriverSlotCopyFailure
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem driver_fault_directives (s : Supervisor.State) : (fault s).directives = [.quarantine s.binding.instanceId] := by
  unfold fault
  dsimp only
  split <;> rfl

theorem driver_fault_error (s : Supervisor.State) : (fault s).error = some .appContractFault := by
  unfold fault
  dsimp only
  split <;> rfl

theorem admit_fault_exact (s : Supervisor.State) : admitProposal s (fault s) = withRetirements s (fault s) := by
  unfold admitProposal
  exact ite_eq_left (TargetPolicy.finalized_allowed s (fault s) (TargetPolicy.fault_allowed s))

theorem finish_fault_binding (s : Supervisor.State) : (finishCore s (fault s)).state.binding = s.binding := by
  simp only [finishCore,driver_fault_error,Option.isSome_some,bne_self_eq_false,Bool.and_false,Bool.false_eq_true,ite_false,admit_fault_exact]
  exact TargetPolicy.fault_binding s

theorem finish_fault_quarantines_current (s : Supervisor.State) :
    s.binding.instanceId ∈ (finishCore s (fault s)).state.quarantined := by
  simp only [finishCore,driver_fault_error,Option.isSome_some,bne_self_eq_false,Bool.and_false,Bool.false_eq_true,ite_false,admit_fault_exact]
  change s.binding.instanceId ∈ s.quarantined ++ quarantineIds ((fault s).directives ++ candidateRetirement s (fault s).state)
  rw [driver_fault_directives,TargetPolicy.quarantineIds_append]
  simp [quarantineIds,Directive.targetClass]

theorem finish_fault_barred (s : Supervisor.State) :
    barredInstance (finishCore s (fault s)).state (finishCore s (fault s)).state.binding.instanceId = true := by
  rw [finish_fault_binding]
  unfold barredInstance
  simp only [Bool.or_eq_true,List.contains_iff_mem]
  exact Or.inl (finish_fault_quarantines_current s)

theorem publish_fault_retries_empty (s : State) : (publish s (fault s.core)).state.retries = {} := by
  apply adopt_barred_empty
  · simp only [finishCore,driver_fault_error,Option.isSome_some,bne_self_eq_false,Bool.and_false,Bool.false_eq_true,ite_false,admit_fault_exact]
    change ((fault s.core).error.isSome && (fault s.core).error != some .appContractFault) = false
    rw [driver_fault_error]
    rfl
  · exact finish_fault_barred s.core

theorem publish_fault_slot_flight (s : State) : SlotFlight (publish s (fault s.core)).state :=
  empty_slot_flight _ (publish_fault_retries_empty s)
end LakeportSession.Supervisor.Driver
