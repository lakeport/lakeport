import LakeportSession.Supervisor.DriverAckPendingCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def AckPendingCall (before : State) (result : Result) : Prop :=
  ∀ flight, result.state.core.flight = some flight → flight.token.purpose = .presentationAck →
    (∃ previous, before.core.flight = some previous ∧ flight.token = previous.token) ∨
      .call flight.token ∈ result.directives

theorem start_ack_pending_call (s : State) (pub : Publication) (remount : Option Token) :
    AckPendingCall s (startAck s pub remount) := by
  intro flight pending purpose
  have published := publish_ack_pending_result s pub flight
  simp only [startAck] at pending ⊢
  repeat' first
    | (solve | exact Or.inl ⟨flight,pending,rfl⟩)
    | (solve | exact published pending purpose)
    | split at pending
    | dsimp only at pending
  all_goals simp_all
  all_goals first | exact published | exact published pending purpose

theorem retry_ack_pending_call (s : State) : AckPendingCall s (retryAck s) := by
  intro flight pending purpose
  cases stored : s.retries.ack with
  | none => simp only [retryAck,stored] at pending ⊢; exact Or.inl ⟨flight,pending,rfl⟩
  | some previous =>
    have published := publish_ack_pending_result s previous.publication flight
    simp only [retryAck,stored] at pending ⊢
    repeat' first
      | (solve | exact Or.inl ⟨flight,pending,rfl⟩)
      | (solve | exact published pending purpose)
      | split at pending
      | dsimp only at pending
    all_goals simp_all
    all_goals have within : ¬s.profile.maxAckAttempts ≤ previous.attemptsIssued := by omega
    all_goals simp only [ite_eq_right within]
    all_goals exact published
end LakeportSession.Supervisor.Driver
