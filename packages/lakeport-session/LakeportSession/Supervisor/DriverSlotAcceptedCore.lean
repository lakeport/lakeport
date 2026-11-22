import LakeportSession.Supervisor.DriverSlotAdmissionFault
import LakeportSession.Supervisor.DriverCandidateAccepted
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem adopt_ack_subset (s : State) (result : Supervisor.Result) (retry : AckRetry)
    (stored : (adoptCore s result).retries.ack = some retry) : s.retries.ack = some retry := by
  simp only [adoptCore] at stored
  repeat' first
    | exact stored
    | (solve | cases stored)
    | (solve | exact (Option.filter_eq_some_iff.mp stored).1)
    | split at stored
    | dsimp only at stored

theorem adopt_drain_subset (s : State) (result : Supervisor.Result) (retry : DrainRetry)
    (stored : (adoptCore s result).retries.drain = some retry) : s.retries.drain = some retry := by
  simp only [adoptCore] at stored
  repeat' first | exact stored | (solve | cases stored) | split at stored | dsimp only at stored

theorem adopt_delivery_subset (s : State) (result : Supervisor.Result) (retry : OriginRetry)
    (stored : (adoptCore s result).retries.delivery = some retry) : s.retries.delivery = some retry := by
  simp only [adoptCore] at stored
  repeat' first
    | exact stored
    | (solve | cases stored)
    | (solve | exact (Option.filter_eq_some_iff.mp stored).1)
    | split at stored
    | dsimp only at stored

theorem accept_reply_cases (s : Supervisor.State) (reply : Accepted) :
    acceptReply s reply = reject s .stale ∨ acceptReply s reply = fault s ∨ (acceptReply s reply).error = none := by
  unfold acceptReply
  repeat' first
    | exact Or.inl rfl
    | exact Or.inr (Or.inl rfl)
    | exact Or.inr (Or.inr rfl)
    | split
    | dsimp only

theorem accept_reply_success_pending (s : Supervisor.State) (reply : Accepted)
    (success : (acceptReply s reply).error = none) :
    ∃ flight, s.flight = some flight ∧ flight.token = reply.token ∧
      (flight.token.purpose = .input ∨ flight.token.purpose = .delivery ∨ flight.token.purpose = .drainObserver) := by
  have accepted := success
  simp only [acceptReply] at accepted
  split at accepted
  · cases accepted
  · rename_i matched
    have matchTrue : matching s reply.token = true := by cases value : matching s reply.token <;> simp_all
    obtain ⟨flight,pending,same⟩ := slot_any_pending s reply.token (by simp only [matching,Bool.and_eq_true] at matchTrue; exact matchTrue.1)
    simp only [pending] at accepted
    split at accepted
    · rw [driver_fault_error] at accepted
      cases accepted
    · rename_i domain
      refine ⟨flight,pending,same,?_⟩
      cases kind : flight.token.purpose <;> simp_all

theorem filtered_accept_slot_flight (s : State) (reply : Accepted) (old : SlotFlight s) :
    SlotFlight {s with retries := {s.retries with drain := s.retries.drain.filter (fun r => r.attempt != reply.token), delivery := s.retries.delivery.filter (fun r => r.attempt != reply.token)}} := by
  constructor
  · exact old.ack
  · intro retry stored flying
    exact old.drain retry (Option.filter_eq_some_iff.mp stored).1 flying
  · intro retry stored flying
    exact old.delivery retry (Option.filter_eq_some_iff.mp stored).1 flying
  · exact old.copy

theorem accepted_wrapper_base (s : State) (reply : Accepted)
    (base : SlotFlight (publish s (acceptCore s.core reply)).state) : SlotFlight (acceptCall s reply).state := by
  simp only [acceptCall]
  split
  · exact base
  · exact filtered_accept_slot_flight _ reply base

theorem accept_call_dormant_base (s : State) (reply : Accepted) (old : SlotsDormant s) :
    SlotFlight (acceptCall s reply).state := by
  apply accepted_wrapper_base
  exact dormant_slot_flight _ (adopt_slots_dormant s _ old)
end LakeportSession.Supervisor.Driver
