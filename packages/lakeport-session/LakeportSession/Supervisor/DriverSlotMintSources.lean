import LakeportSession.Supervisor.DriverSlotDormant
import LakeportSession.Supervisor.DriverPublication
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem finish_success_raw_error (s : Supervisor.State) (raw : Supervisor.Result) (nonce : Nat)
    (success : (finishCore s raw nonce).error = none) : raw.error = none := by
  unfold finishCore at success
  dsimp only at success
  split at success
  · exact success
  · rcases TargetPolicy.admitted_fields s raw with good | bad
    · exact good.2.2.2.2.2.symm.trans success
    · rw [bad.2.2.2.2.2] at success
      cases success

theorem begin_success_idle (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant)
    (success : (beginCall s purpose bytes grant).error = none) : s.flight = none ∧ s.copying = none := by
  unfold beginCall at success
  split at success
  · cases success
  · rename_i available
    have flightEmpty : s.flight.isSome = false := by cases h : s.flight.isSome <;> simp_all
    have copyEmpty : s.copying.isSome = false := by cases h : s.copying.isSome <;> simp_all
    constructor
    · cases held : s.flight <;> simp_all
    · cases held : s.copying <;> simp_all

theorem ack_success_idle (s : State) (pub : Publication)
    (success : (publish s (ackCore s.core pub)).error = none) : s.core.flight = none ∧ s.core.copying = none := by
  have raw := finish_success_raw_error s.core (ackCore s.core pub) 0 success
  simp only [ackCore] at raw
  split at raw
  · cases raw
  · exact begin_success_idle s.core _ _ _ raw

theorem control_pending_dormant (s : State) (old : SlotFlight s) (exclusive : Calls.Exclusive s.core)
    (flight : Flight) (pending : s.core.flight = some flight)
    (notAck : flight.token.purpose ≠ .presentationAck)
    (notDrain : flight.token.purpose ≠ .drainObserver)
    (notDelivery : flight.token.purpose ≠ .delivery) : SlotsDormant s := by
  have copyEmpty : s.core.copying = none := by
    rcases exclusive with empty | empty
    · rw [pending] at empty; cases empty
    · exact empty
  constructor
  · intro retry stored flying
    obtain ⟨actual,held,token,purpose⟩ := old.ack retry stored flying
    rw [pending] at held
    cases held
    exact notAck purpose
  · intro retry stored flying
    obtain ⟨actual,held,token,purpose⟩ := old.drain retry stored flying
    rw [pending] at held
    cases held
    exact notDrain purpose
  · intro retry stored flying
    obtain ⟨actual,held,token,purpose,origin⟩ := old.delivery retry stored flying
    rw [pending] at held
    cases held
    exact notDelivery purpose
  · intro retry stored flying
    obtain ⟨copied,held,rest⟩ := old.copy retry stored flying
    rw [copyEmpty] at held
    cases held
end LakeportSession.Supervisor.Driver
