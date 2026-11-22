import LakeportSession.Supervisor.DriverState
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Minimal retained-intent eligibility. Counts, status/flight correlation and
historical source acknowledgment are separate obligations. -/
structure SlotLive (s : State) : Prop where
  ack : ∀ r, s.retries.ack = some r → s.core.awaiting = some r.publication
  delivery : ∀ r, s.retries.delivery = some r → deliveryLive s.core r.origin = true
  copy : ∀ r, s.retries.copy = some r → eligible s.core.broker r.origin = true

theorem empty_slots_live (s : State) (empty : s.retries = {}) : SlotLive s := by
  constructor <;> intro r present <;> rw [empty] at present <;> cases present

theorem filtered_slots_live (s : State) (next : Supervisor.State) (profile : Profile)
    (leg : RemountLeg) (budget : Nat) (snapshot : Option ProfileSnapshot) :
    SlotLive {s with core := next,profile := profile,remountLeg := leg,drainsLeft := budget, profileSnapshot := snapshot,retries := {s.retries with ack := s.retries.ack.filter (fun r => next.awaiting == some r.publication), delivery := s.retries.delivery.filter (fun r => deliveryLive next r.origin), copy := s.retries.copy.filter (fun r => eligible next.broker r.origin)}} := by
  constructor
  · intro r present
    have checked := (Option.filter_eq_some_iff.mp present).2
    exact beq_iff_eq.mp checked
  · intro r present
    exact (Option.filter_eq_some_iff.mp present).2
  · intro r present
    exact (Option.filter_eq_some_iff.mp present).2

theorem adopt_slots_live (s : State) (result : Supervisor.Result) (old : SlotLive s) :
    SlotLive (adoptCore s result) := by
  simp only [adoptCore]
  repeat' first
    | exact old
    | exact empty_slots_live _ rfl
    | exact filtered_slots_live s _ _ _ _ _
    | split
    | dsimp only

theorem publish_slots_live (s : State) (proposal : Supervisor.Result) (nonce : Nat)
    (old : SlotLive s) : SlotLive (publish s proposal nonce).state :=
  adopt_slots_live s _ old

end LakeportSession.Supervisor.Driver
