import LakeportSession.Supervisor.DriverSlotProposed
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem candidate_filter_slot_proposal (s : State) (reload : Reload) (old : SlotFlight s)
    (foreign : ForeignPurpose s.core) (fresh : reload.candidate.instanceId ≠ s.core.binding.instanceId) :
    SlotFlight {s with core := {s.core with reload := none, flight := s.core.flight.filter (fun f => f.token.binding.instanceId != reload.candidate.instanceId),phase := .serving}} := by
  constructor
  · intro retry stored flying
    obtain ⟨flight,pending,token,purpose⟩ := old.ack retry stored flying
    refine ⟨flight,?_,token,purpose⟩
    apply candidate_filter_domain s.core reload.candidate foreign fresh flight pending
    all_goals rw [purpose]
    all_goals intro wrong; cases wrong
  · intro retry stored flying
    obtain ⟨flight,pending,token,purpose⟩ := old.drain retry stored flying
    refine ⟨flight,?_,token,purpose⟩
    apply candidate_filter_domain s.core reload.candidate foreign fresh flight pending
    all_goals rw [purpose]
    all_goals intro wrong; cases wrong
  · intro retry stored flying
    obtain ⟨flight,pending,token,purpose,origin⟩ := old.delivery retry stored flying
    refine ⟨flight,?_,token,purpose,origin⟩
    apply candidate_filter_domain s.core reload.candidate foreign fresh flight pending
    all_goals rw [purpose]
    all_goals intro wrong; cases wrong
  · exact old.copy

theorem abort_publish_slot_flight (s : State) (id : Nat) (old : SlotFlight s)
    (foreign : ForeignPurpose s.core) (healthy : ProfileHealthy s) :
    SlotFlight (publish s (reloadStep s.core (.abortCandidate id))).state := by
  cases retained : s.core.reload with
  | none => simp only [reloadStep,retained]; exact old
  | some reload =>
    simp only [reloadStep,retained]
    split
    · exact old
    · have unpaused : paused s.core = false := by cases phase : paused s.core <;> simp_all
      have fresh := profile_unpaused_candidate_fresh s reload healthy retained unpaused
      have proposed := candidate_filter_slot_proposal s reload old foreign fresh
      exact publish_empty_proposed_slot_flight s _ 0 old proposed rfl rfl

theorem internal_abandon_slot_flight (s : State) (id : Nat) (old : SlotFlight s)
    (foreign : ForeignPurpose s.core) (healthy : ProfileHealthy s) :
    SlotFlight (executeInternal s (.abandonCut id)).state := by
  have base := abort_publish_slot_flight s id old foreign healthy
  simp only [executeInternal]
  repeat' first | exact old | exact base | split | dsimp only
end LakeportSession.Supervisor.Driver
