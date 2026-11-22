import LakeportSession.Supervisor.DriverAckEmission
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def AckCallLink (result : Result) (token : Token) (pub : Publication) : Prop :=
  ∃ retry flight, result.state.retries.ack = some retry ∧ result.state.core.flight = some flight ∧
    retry.attempt = token ∧ retry.publication = pub ∧ retry.status = .flying ∧ flight.token = token

theorem start_ack_call_link (s : State) (pub : Publication) (remount : Option Token) (token : Token)
    (emitted : .call token ∈ (startAck s pub remount).directives) :
    AckCallLink (startAck s pub remount) token pub := by
  unfold AckCallLink
  simp only [startAck] at emitted ⊢
  repeat' first
    | (solve | cases emitted)
    | split at emitted
    | dsimp only at emitted
  all_goals obtain ⟨success,flight,pending,same⟩ := publish_ack_emission s pub token emitted
  all_goals simp_all
  all_goals
    refine ⟨_,_,rfl,pending,?_,rfl,rfl,?_⟩
    all_goals first | rfl | assumption
theorem retry_ack_call_link (s : State) (token : Token)
    (emitted : .call token ∈ (retryAck s).directives) :
    ∃ pub, AckCallLink (retryAck s) token pub := by
  cases stored : s.retries.ack with
  | none => simp only [retryAck,stored] at emitted; cases emitted
  | some previous =>
    refine ⟨previous.publication,?_⟩
    unfold AckCallLink
    simp only [retryAck,stored] at emitted ⊢
    repeat' first
      | (solve | cases emitted)
      | split at emitted
      | dsimp only at emitted
    all_goals obtain ⟨success,flight,pending,same⟩ := publish_ack_emission s previous.publication token emitted
    all_goals simp_all
    all_goals have within : ¬s.profile.maxAckAttempts ≤ previous.attemptsIssued := by omega
    all_goals simp only [ite_eq_right within]
    all_goals
      refine ⟨_,rfl,_,pending,?_,rfl,rfl,?_⟩
      all_goals first | rfl | assumption

theorem host_ack_call_link (s : State) (pub : Publication) (token : Token)
    (emitted : .call token ∈ (receive s (.hostAck pub)).directives) :
    AckCallLink (receive s (.hostAck pub)) token pub := start_ack_call_link s pub none token emitted

theorem remounted_ack_call_link (s : State) (remount token : Token)
    (emitted : .call token ∈ (receive s (.remounted remount)).directives) :
    ∃ pub, AckCallLink (receive s (.remounted remount)) token pub := by
  by_cases denied : (!firstLeg s remount) = true
  · simp only [receive,ite_eq_left denied] at emitted
    cases emitted
  · cases stored : s.core.awaiting with
    | none => simp only [receive,ite_eq_right denied,stored] at emitted; cases emitted
    | some pub =>
      simp only [receive,ite_eq_right denied,stored] at emitted ⊢
      exact ⟨pub,start_ack_call_link s pub (some remount) token emitted⟩
end LakeportSession.Supervisor.Driver
