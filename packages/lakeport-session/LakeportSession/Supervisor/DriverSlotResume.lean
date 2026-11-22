import LakeportSession.Supervisor.DriverSlotCopyMint
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem resume_slot_flight (s : State) (key : RetryKey) (old : SlotFlight s) : SlotFlight (resume s key).state := by
  simp only [resume]
  split
  · exact old
  · cases key <;> constructor
    all_goals intro retry stored flying
    all_goals first
      | exact old.ack retry stored flying
      | exact old.drain retry stored flying
      | exact old.delivery retry stored flying
      | exact old.copy retry stored flying
      | (solve |
          obtain ⟨previous,found,equal⟩ := Option.map_eq_some_iff.mp stored
          subst retry
          cases flying)

theorem after_rejection_not_flying (attempts maximum : Nat) : afterRejection attempts maximum ≠ .flying := by
  unfold afterRejection
  split <;> intro equal <;> cases equal

theorem rejection_map_ack_not_flying (s : State) (token : Token) (flight : Flight)
    (old : SlotFlight s) (pending : s.core.flight = some flight) (same : flight.token = token)
    (retry : AckRetry)
    (stored : s.retries.ack.map (fun r => if r.status == .flying && r.attempt == token then
      {r with status := afterRejection r.attemptsIssued s.profile.maxAckAttempts} else r) = some retry) :
    retry.status ≠ .flying := by
  obtain ⟨previous,found,equal⟩ := Option.map_eq_some_iff.mp stored
  subst retry
  split
  · exact after_rejection_not_flying _ _
  · rename_i unmatched
    intro flying
    obtain ⟨actual,held,attempt,purpose⟩ := old.ack previous found flying
    rw [pending] at held
    cases held
    have identity : previous.attempt = token := attempt.symm.trans same
    simp only [flying,identity,beq_self_eq_true,Bool.true_and] at unmatched
    exact unmatched True.intro

theorem rejection_map_drain_not_flying (s : State) (token : Token) (flight : Flight)
    (old : SlotFlight s) (pending : s.core.flight = some flight) (same : flight.token = token)
    (retry : DrainRetry)
    (stored : s.retries.drain.map (fun r => if r.status == .flying && r.attempt == token then
      {r with status := afterRejection r.attemptsIssued s.profile.maxDrainAttempts} else r) = some retry) :
    retry.status ≠ .flying := by
  obtain ⟨previous,found,equal⟩ := Option.map_eq_some_iff.mp stored
  subst retry
  split
  · exact after_rejection_not_flying _ _
  · rename_i unmatched
    intro flying
    obtain ⟨actual,held,attempt,purpose⟩ := old.drain previous found flying
    rw [pending] at held
    cases held
    have identity : previous.attempt = token := attempt.symm.trans same
    simp only [flying,identity,beq_self_eq_true,Bool.true_and] at unmatched
    exact unmatched True.intro

theorem rejection_map_delivery_not_flying (s : State) (token : Token) (flight : Flight)
    (old : SlotFlight s) (pending : s.core.flight = some flight) (same : flight.token = token)
    (retry : OriginRetry)
    (stored : s.retries.delivery.map (fun r => if r.status == .flying && r.attempt == token then
      {r with status := afterRejection r.attemptsIssued s.profile.maxDeliveryAttempts} else r) = some retry) :
    retry.status ≠ .flying := by
  obtain ⟨previous,found,equal⟩ := Option.map_eq_some_iff.mp stored
  subst retry
  split
  · exact after_rejection_not_flying _ _
  · rename_i unmatched
    intro flying
    obtain ⟨actual,held,attempt,purpose,origin⟩ := old.delivery previous found flying
    rw [pending] at held
    cases held
    have identity : previous.attempt = token := attempt.symm.trans same
    simp only [flying,identity,beq_self_eq_true,Bool.true_and] at unmatched
    exact unmatched True.intro
end LakeportSession.Supervisor.Driver
