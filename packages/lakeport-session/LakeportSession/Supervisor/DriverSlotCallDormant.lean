import LakeportSession.Supervisor.DriverSlotRejected
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

structure CallSlotsDormant (s : State) : Prop where
  ack : ∀ retry, s.retries.ack = some retry → retry.status ≠ .flying
  drain : ∀ retry, s.retries.drain = some retry → retry.status ≠ .flying
  delivery : ∀ retry, s.retries.delivery = some retry → retry.status ≠ .flying

theorem no_pending_call_slots_dormant (s : State) (old : SlotFlight s) (empty : s.core.flight = none) :
    CallSlotsDormant s := by
  constructor
  · intro retry stored flying
    obtain ⟨flight,pending,rest⟩ := old.ack retry stored flying
    rw [empty] at pending; cases pending
  · intro retry stored flying
    obtain ⟨flight,pending,rest⟩ := old.drain retry stored flying
    rw [empty] at pending; cases pending
  · intro retry stored flying
    obtain ⟨flight,pending,rest⟩ := old.delivery retry stored flying
    rw [empty] at pending; cases pending

theorem filtered_call_slots_dormant (s : State) (next : Supervisor.State) (profile : Profile)
    (leg : RemountLeg) (budget : Nat) (snapshot : Option ProfileSnapshot) (old : CallSlotsDormant s) :
    CallSlotsDormant {s with core := next,profile := profile,remountLeg := leg,drainsLeft := budget, profileSnapshot := snapshot,retries := {s.retries with ack := s.retries.ack.filter (fun r => next.awaiting == some r.publication), delivery := s.retries.delivery.filter (fun r => deliveryLive next r.origin), copy := s.retries.copy.filter (fun r => eligible next.broker r.origin)}} := by
  constructor
  · intro retry stored; exact old.ack retry (Option.filter_eq_some_iff.mp stored).1
  · exact old.drain
  · intro retry stored; exact old.delivery retry (Option.filter_eq_some_iff.mp stored).1

theorem adopt_call_slots_dormant (s : State) (result : Supervisor.Result) (old : CallSlotsDormant s) :
    CallSlotsDormant (adoptCore s result) := by
  simp only [adoptCore]
  repeat' first
    | exact old
    | (solve | constructor <;> intro retry stored <;> cases stored)
    | exact filtered_call_slots_dormant s _ _ _ _ _ old
    | split
    | dsimp only

theorem slot_flight_from_dormant_calls (s : State) (calls : CallSlotsDormant s) (copy : SlotCopyFlight s) :
    SlotFlight s := by
  constructor
  · intro retry stored flying; exact False.elim (calls.ack retry stored flying)
  · intro retry stored flying; exact False.elim (calls.drain retry stored flying)
  · intro retry stored flying; exact False.elim (calls.delivery retry stored flying)
  · exact copy

theorem copy_pending_call_slots_dormant (s : State) (old : SlotFlight s) (exclusive : Calls.Exclusive s.core)
    (copied : Copy) (stored : s.core.copying = some copied) : CallSlotsDormant s := by
  apply no_pending_call_slots_dormant s old
  rcases exclusive with empty | empty
  · exact empty
  · rw [stored] at empty; cases empty
end LakeportSession.Supervisor.Driver
