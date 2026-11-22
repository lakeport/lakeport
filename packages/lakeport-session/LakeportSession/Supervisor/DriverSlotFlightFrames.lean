import LakeportSession.Supervisor.DriverSlotFlight
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem filtered_slot_flight (s : State) (next : Supervisor.State) (profile : Profile)
    (leg : RemountLeg) (budget : Nat) (snapshot : Option ProfileSnapshot)
    (old : SlotFlight s) (pending : next.flight = s.core.flight) (copying : next.copying = s.core.copying) :
    SlotFlight {s with core := next,profile := profile,remountLeg := leg,drainsLeft := budget, profileSnapshot := snapshot,retries := {s.retries with ack := s.retries.ack.filter (fun r => next.awaiting == some r.publication), delivery := s.retries.delivery.filter (fun r => deliveryLive next r.origin), copy := s.retries.copy.filter (fun r => eligible next.broker r.origin)}} := by
  constructor
  · intro retry stored flying
    obtain ⟨flight,held,token,purpose⟩ := old.ack retry (Option.filter_eq_some_iff.mp stored).1 flying
    exact ⟨flight,pending.trans held,token,purpose⟩
  · intro retry stored flying
    obtain ⟨flight,held,token,purpose⟩ := old.drain retry stored flying
    exact ⟨flight,pending.trans held,token,purpose⟩
  · intro retry stored flying
    obtain ⟨flight,held,token,purpose,origin⟩ := old.delivery retry (Option.filter_eq_some_iff.mp stored).1 flying
    exact ⟨flight,pending.trans held,token,purpose,origin⟩
  · intro retry stored flying
    obtain ⟨copied,held,token,origin⟩ := old.copy retry (Option.filter_eq_some_iff.mp stored).1 flying
    exact ⟨copied,copying.trans held,token,origin⟩

theorem adopt_slot_flight_frame (s : State) (result : Supervisor.Result) (old : SlotFlight s)
    (pending : result.state.flight = s.core.flight) (copying : result.state.copying = s.core.copying) :
    SlotFlight (adoptCore s result) := by
  simp only [adoptCore]
  repeat' first
    | exact old
    | exact empty_slot_flight _ rfl
    | exact filtered_slot_flight s _ _ _ _ _ old pending copying
    | split
    | dsimp only
end LakeportSession.Supervisor.Driver
