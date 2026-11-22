import LakeportSession.Supervisor.DriverSlotCandidateReplies
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem adopt_proposed_slot_flight (s : State) (result : Supervisor.Result) (old : SlotFlight s)
    (proposed : SlotFlight {s with core := result.state}) : SlotFlight (adoptCore s result) := by
  simp only [adoptCore]
  repeat' first
    | exact old
    | exact empty_slot_flight _ rfl
    | exact filtered_slot_flight {s with core := result.state} _ _ _ _ _ proposed rfl rfl
    | split
    | dsimp only

theorem finish_empty_slot_fields (s : Supervisor.State) (raw : Supervisor.Result) (nonce : Nat)
    (success : raw.error = none) (empty : raw.directives = []) :
    (finishCore s raw nonce).state.flight = raw.state.flight ∧
      (finishCore s raw nonce).state.copying = raw.state.copying := by
  have admitted := admit_empty_directives s raw empty
  simp only [finishCore,success,Option.isSome_none,Bool.false_and,Bool.false_eq_true,ite_false,admitted]
  exact ⟨rfl,rfl⟩

theorem publish_empty_proposed_slot_flight (s : State) (raw : Supervisor.Result) (nonce : Nat)
    (old : SlotFlight s) (proposed : SlotFlight {s with core := raw.state})
    (success : raw.error = none) (empty : raw.directives = []) : SlotFlight (publish s raw nonce).state := by
  have fields := finish_empty_slot_fields s.core raw nonce success empty
  apply adopt_proposed_slot_flight s _ old
  exact slot_flight_frame {s with core := raw.state} _ proposed rfl fields.1 fields.2

theorem foreign_own_binding (s : Supervisor.State) (foreign : ForeignPurpose s) (flight : Flight)
    (pending : s.flight = some flight) (notLoad : flight.token.purpose ≠ .load)
    (notRebuild : flight.token.purpose ≠ .rebuild) : flight.token.binding = s.binding := by
  rcases foreign flight pending with own | control
  · exact own
  · rcases control with load | rebuild
    · exact False.elim (notLoad load)
    · exact False.elim (notRebuild rebuild)

theorem candidate_filter_domain (s : Supervisor.State) (candidate : Candidate) (foreign : ForeignPurpose s)
    (fresh : candidate.instanceId ≠ s.binding.instanceId) (flight : Flight) (pending : s.flight = some flight)
    (notLoad : flight.token.purpose ≠ .load) (notRebuild : flight.token.purpose ≠ .rebuild) :
    s.flight.filter (fun f => f.token.binding.instanceId != candidate.instanceId) = some flight := by
  have own := foreign_own_binding s foreign flight pending notLoad notRebuild
  apply Option.filter_eq_some_iff.mpr
  refine ⟨pending,?_⟩
  rw [own]
  exact bne_iff_ne.mpr (Ne.symm fresh)
end LakeportSession.Supervisor.Driver
