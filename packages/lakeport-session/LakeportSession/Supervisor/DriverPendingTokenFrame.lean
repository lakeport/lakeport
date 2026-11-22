import LakeportSession.Supervisor.DriverAwaitContinuity
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- A token older than the suffix frontier cannot be reminted by that suffix.
If it is pending at the end, it was pending at the start and its exact awaited
Publication is unchanged. No runtime replay or host truth is assumed. -/
theorem trace_old_pending_token_frame (s : State) (events : List Event) (token : Token) (flight : Flight)
    (pending : (trace s events).core.flight = some flight) (same : flight.token = token)
    (older : token.nonce < s.core.nextNonce) :
    ∃ previous, s.core.flight = some previous ∧ previous.token = token ∧
      (trace s events).core.awaiting = s.core.awaiting := by
  induction events generalizing s with
  | nil => exact ⟨flight,pending,same,rfl⟩
  | cons event rest ih =>
    have bound : token.nonce < (eventStep s event).state.core.nextNonce :=
      Nat.lt_of_lt_of_le older (event_frontier s event)
    obtain ⟨middle,stored,identity,publication⟩ := ih (eventStep s event).state pending bound
    rcases event_pending s event middle stored with inherited | fresh
    · obtain ⟨previous,before,retained⟩ := inherited
      exact ⟨previous,before,retained.symm.trans identity,
        publication.trans (pending_await_continuity s event middle stored)⟩
    · rw [identity] at fresh
      have nonce := fresh.1
      omega
end LakeportSession.Supervisor.Driver
