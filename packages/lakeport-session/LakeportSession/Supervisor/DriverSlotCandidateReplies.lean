import LakeportSession.Supervisor.DriverSlotReloadCalls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem profile_unpaused_candidate_fresh (s : State) (reload : Reload) (healthy : ProfileHealthy s)
    (retained : s.core.reload = some reload) (unpaused : paused s.core = false) :
    reload.candidate.instanceId ≠ s.core.binding.instanceId := by
  cases snapshotStored : s.profileSnapshot with
  | none =>
    have presence := healthy.presence
    rw [retained,snapshotStored] at presence
    cases presence
  | some snapshot =>
    obtain ⟨actual,found,candidate,binding,cut,oldProfile,newProfile,cutFields,fresh,relation⟩ := healthy.snapshot snapshot snapshotStored
    have same : actual = reload := Option.some.inj (found.symm.trans retained)
    subst actual
    rcases relation with before | after
    · rw [candidate,before.2.1]
      exact fresh
    · rw [unpaused] at after
      cases after.1

theorem candidate_pending_slots_dormant (s : State) (reload : Reload) (token : Token)
    (old : SlotFlight s) (exclusive : Calls.Exclusive s.core) (foreign : ForeignPurpose s.core)
    (healthy : ProfileHealthy s) (retained : s.core.reload = some reload) (unpaused : paused s.core = false)
    (target : token.binding.instanceId = reload.candidate.instanceId)
    (present : s.core.flight.any (fun flight => flight.token == token) = true) : SlotsDormant s := by
  have fresh := profile_unpaused_candidate_fresh s reload healthy retained unpaused
  have different : token.binding ≠ s.core.binding := by
    intro same
    have instanceEq := congrArg Binding.instanceId same
    rw [target] at instanceEq
    exact fresh instanceEq
  have unmatched : matching s.core token ≠ true := by
    intro checked
    simp only [matching,Bool.and_eq_true,beq_iff_eq] at checked
    exact different checked.2
  obtain ⟨flight,pending,same⟩ := slot_any_pending s.core token present
  exact unmatched_pending_dormant s token flight old exclusive foreign pending same unmatched

theorem loaded_publish_slot_flight (s : State) (token : Token) (effects : List Command)
    (old : SlotFlight s) (exclusive : Calls.Exclusive s.core) (foreign : ForeignPurpose s.core)
    (healthy : ProfileHealthy s) : SlotFlight (publish s (reloadStep s.core (.loaded token effects))).state := by
  cases retained : s.core.reload with
  | none => simp only [reloadStep,retained]; exact old
  | some reload =>
    simp only [reloadStep,retained]
    split
    · exact old
    · rename_i checked
      have phase : s.core.phase = .offered := by cases phaseEq : s.core.phase <;> simp_all
      have unpaused : paused s.core = false := by simp only [paused,phase]; rfl
      have present : s.core.flight.any (fun flight => flight.token == token) = true := by
        cases available : s.core.flight.any (fun flight => flight.token == token) <;> simp_all
      have target : token.binding.instanceId = reload.candidate.instanceId := by
        by_cases equal : token.binding.instanceId = reload.candidate.instanceId
        · exact equal
        · have wrong : (token.binding.instanceId != reload.candidate.instanceId) = true := bne_iff_ne.mpr equal
          simp [wrong] at checked
      have dormant := candidate_pending_slots_dormant s reload token old exclusive foreign healthy retained unpaused target present
      exact dormant_slot_flight _ (adopt_slots_dormant s _ dormant)

theorem validate_publish_slot_flight (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition)
    (commands : List Command) (buffer : Nat) (claim : RebuildClaim)
    (old : SlotFlight s) (exclusive : Calls.Exclusive s.core) (foreign : ForeignPurpose s.core)
    (healthy : ProfileHealthy s) :
    SlotFlight (publish s (reloadStep s.core (.validate token receipts dispositions commands buffer claim))).state := by
  cases retained : s.core.reload with
  | none => simp only [reloadStep,retained]; exact old
  | some reload =>
    simp only [reloadStep,retained]
    split
    · exact old
    · rename_i checked
      have phase : s.core.phase = .checkpointed := by cases phaseEq : s.core.phase <;> simp_all
      have unpaused : paused s.core = false := by simp only [paused,phase]; rfl
      have present : s.core.flight.any (fun flight => flight.token == token) = true := by
        cases available : s.core.flight.any (fun flight => flight.token == token) <;> simp_all
      have target : token.binding.instanceId = reload.candidate.instanceId := by
        by_cases equal : token.binding.instanceId = reload.candidate.instanceId
        · exact equal
        · have wrong : (token.binding.instanceId != reload.candidate.instanceId) = true := bne_iff_ne.mpr equal
          simp [wrong] at checked
      have dormant := candidate_pending_slots_dormant s reload token old exclusive foreign healthy retained unpaused target present
      exact dormant_slot_flight _ (adopt_slots_dormant s _ dormant)

theorem receive_validate_slot_flight (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition)
    (commands : List Command) (buffer : Nat) (claim : RebuildClaim)
    (old : SlotFlight s) (exclusive : Calls.Exclusive s.core) (foreign : ForeignPurpose s.core)
    (healthy : ProfileHealthy s) : SlotFlight (receive s (.validate token receipts dispositions commands buffer claim)).state := by
  have base := validate_publish_slot_flight s token receipts dispositions commands buffer claim old exclusive foreign healthy
  simp only [receive]
  repeat' first | exact old | exact base | split | dsimp only
end LakeportSession.Supervisor.Driver
