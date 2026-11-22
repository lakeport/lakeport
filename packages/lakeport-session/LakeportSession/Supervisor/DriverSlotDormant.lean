import LakeportSession.Supervisor.DriverSlotFlightFrames
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- No retained attempt is currently flying; waiting, ready and exhausted remain
independent retained restrictions. This does not erase or resume any slot. -/
structure SlotsDormant (s : State) : Prop where
  ack : ∀ retry, s.retries.ack = some retry → retry.status ≠ .flying
  drain : ∀ retry, s.retries.drain = some retry → retry.status ≠ .flying
  delivery : ∀ retry, s.retries.delivery = some retry → retry.status ≠ .flying
  copy : ∀ retry, s.retries.copy = some retry → retry.status ≠ .flying

theorem dormant_slot_flight (s : State) (dormant : SlotsDormant s) : SlotFlight s := by
  constructor
  · intro retry stored flying; exact False.elim (dormant.ack retry stored flying)
  · intro retry stored flying; exact False.elim (dormant.drain retry stored flying)
  · intro retry stored flying; exact False.elim (dormant.delivery retry stored flying)
  · intro retry stored flying; exact False.elim (dormant.copy retry stored flying)

theorem idle_slots_dormant (s : State) (old : SlotFlight s)
    (pending : s.core.flight = none) (copying : s.core.copying = none) : SlotsDormant s := by
  constructor
  · intro retry stored flying
    obtain ⟨flight,held,rest⟩ := old.ack retry stored flying
    rw [pending] at held
    cases held
  · intro retry stored flying
    obtain ⟨flight,held,rest⟩ := old.drain retry stored flying
    rw [pending] at held
    cases held
  · intro retry stored flying
    obtain ⟨flight,held,rest⟩ := old.delivery retry stored flying
    rw [pending] at held
    cases held
  · intro retry stored flying
    obtain ⟨copy,held,rest⟩ := old.copy retry stored flying
    rw [copying] at held
    cases held

theorem empty_slots_dormant (s : State) (empty : s.retries = {}) : SlotsDormant s := by
  constructor <;> intro retry stored <;> rw [empty] at stored <;> cases stored

theorem filtered_slots_dormant (s : State) (next : Supervisor.State) (profile : Profile)
    (leg : RemountLeg) (budget : Nat) (snapshot : Option ProfileSnapshot) (old : SlotsDormant s) :
    SlotsDormant {s with core := next,profile := profile,remountLeg := leg,drainsLeft := budget, profileSnapshot := snapshot,retries := {s.retries with ack := s.retries.ack.filter (fun r => next.awaiting == some r.publication), delivery := s.retries.delivery.filter (fun r => deliveryLive next r.origin), copy := s.retries.copy.filter (fun r => eligible next.broker r.origin)}} := by
  constructor
  · intro retry stored; exact old.ack retry (Option.filter_eq_some_iff.mp stored).1
  · exact old.drain
  · intro retry stored; exact old.delivery retry (Option.filter_eq_some_iff.mp stored).1
  · intro retry stored; exact old.copy retry (Option.filter_eq_some_iff.mp stored).1

theorem adopt_slots_dormant (s : State) (result : Supervisor.Result) (old : SlotsDormant s) :
    SlotsDormant (adoptCore s result) := by
  simp only [adoptCore]
  repeat' first
    | exact old
    | exact empty_slots_dormant _ rfl
    | exact filtered_slots_dormant s _ _ _ _ _ old
    | split
    | dsimp only
end LakeportSession.Supervisor.Driver
