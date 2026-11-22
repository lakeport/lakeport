import LakeportSession.Supervisor.DriverSlotPresented
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem offer_publish_slot_flight (s : State) (candidate : Candidate) (old : SlotFlight s) :
    SlotFlight (publish s (offerCore s.core candidate)).state := by
  simp only [offerCore]
  split
  · exact old
  · split
    · exact old
    · split
      · exact old
      · have empty : s.core.flight = none ∧ s.core.copying = none := by
          constructor
          · cases held : s.core.flight <;> simp_all [idle]
          · cases held : s.core.copying <;> simp_all [idle]
        exact dormant_slot_flight _ (adopt_slots_dormant s _ (idle_slots_dormant s old empty.1 empty.2))

theorem cut_publish_slot_flight (s : State) (old : SlotFlight s) : SlotFlight (publish s (cutCore s.core)).state := by
  cases retained : s.core.reload with
  | none => simp only [cutCore,retained]; exact old
  | some reload =>
    simp only [cutCore,retained]
    split
    · exact old
    · have empty : s.core.flight = none ∧ s.core.copying = none := by
        constructor
        · cases held : s.core.flight <;> simp_all [idle]
        · cases held : s.core.copying <;> simp_all [idle]
      exact dormant_slot_flight _ (adopt_slots_dormant s _ (idle_slots_dormant s old empty.1 empty.2))

theorem checkpoint_publish_slot_flight (s : State) (token : Token) (checkpoint : Checkpoint)
    (old : SlotFlight s) (exclusive : Calls.Exclusive s.core) :
    SlotFlight (publish s (checkpointCore s.core token checkpoint)).state := by
  simp only [checkpointCore]
  split
  · exact old
  · rename_i checked
    have matchTrue : matching s.core token = true := by cases value : matching s.core token <;> simp_all
    have purpose : token.purpose = .checkpoint := by cases kind : token.purpose <;> simp_all
    obtain ⟨flight,pending,same⟩ := slot_any_pending s.core token (by simp only [matching,Bool.and_eq_true] at matchTrue; exact matchTrue.1)
    have flightPurpose : flight.token.purpose = .checkpoint := by rw [same]; exact purpose
    have dormant : SlotsDormant s := by
      apply control_pending_dormant s old exclusive flight pending
      all_goals rw [flightPurpose]
      all_goals intro wrong; cases wrong
    exact dormant_slot_flight _ (adopt_slots_dormant s _ dormant)

theorem receive_offer_slot_flight (s : State) (candidate : Candidate) (profile : Profile) (old : SlotFlight s) :
    SlotFlight (receive s (.offer candidate profile)).state := by
  have base := offer_publish_slot_flight s candidate old
  simp only [receive]
  repeat' first
    | exact old
    | exact base
    | (solve | exact slot_flight_frame _ _ base rfl rfl rfl)
    | split
    | dsimp only

theorem internal_cut_slot_flight (s : State) (id : Nat) (old : SlotFlight s) :
    SlotFlight (executeInternal s (.cut id)).state := by
  have base := cut_publish_slot_flight s old
  simp only [executeInternal]
  repeat' first | exact old | exact base | split | dsimp only
end LakeportSession.Supervisor.Driver
