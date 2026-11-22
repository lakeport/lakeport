import LakeportSession.Supervisor.DriverAckResumeDelta
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def AckReissued (s : State) (retry : AckRetry) : Prop :=
  ∃ previous, s.retries.ack = some previous ∧ previous.status = .ready ∧
    previous.attemptsIssued < s.profile.maxAckAttempts ∧ keyLive s previous.key = true ∧
    retry = {previous with attempt := controlToken s.core .presentationAck, attemptsIssued := previous.attemptsIssued + 1,status := .flying} ∧
    .call retry.attempt ∈ (retryAck s).directives ∧ (retryAck s).error = none

theorem reissued_ack_record_delta (s : State) (retry : AckRetry)
    (retained : (retryAck s).state.retries.ack = some retry) :
    s.retries.ack = some retry ∨ AckReissued s retry := by
  cases stored : s.retries.ack with
  | none => simp only [retryAck,stored,Driver.denied] at retained; cases retained
  | some previous =>
    simp only [retryAck,stored] at retained
    by_cases denied : (previous.status != .ready || previous.attemptsIssued ≥ s.profile.maxAckAttempts || !keyLive s previous.key) = true
    · rw [ite_eq_left denied] at retained
      exact Or.inl (by simpa only [Driver.denied,stored] using retained)
    · rw [ite_eq_right denied] at retained
      by_cases positive : (publish s (ackCore s.core previous.publication)).error.isSome = true
      · rw [ite_eq_left positive] at retained
        exact Or.inl (by simpa only [stored] using publish_ack_record s (ackCore s.core previous.publication) 0 retry retained)
      · rw [ite_eq_right positive] at retained
        cases flightStored : (publish s (ackCore s.core previous.publication)).state.core.flight with
        | none =>
          simp only [flightStored] at retained
          exact Or.inl (by simpa only [stored] using publish_ack_record s (ackCore s.core previous.publication) 0 retry retained)
        | some flight =>
          simp only [flightStored,Option.some.injEq] at retained
          subst retry
          have successful : (publish s (ackCore s.core previous.publication)).error = none := by
            cases error : (publish s (ackCore s.core previous.publication)).error with
            | none => rfl
            | some fault => rw [error] at positive; cases positive rfl
          obtain ⟨token,emitted,awaited,binding,phase⟩ := publish_ack_success_fields s previous.publication flight successful flightStored
          have image : retryAck s = {(publish s (ackCore s.core previous.publication)) with
              state := {(publish s (ackCore s.core previous.publication)).state with
                retries := {(publish s (ackCore s.core previous.publication)).state.retries with
                  ack := some {previous with attempt := flight.token,attemptsIssued := previous.attemptsIssued + 1,status := .flying}}}} := by
            simp only [retryAck,stored]
            rw [ite_eq_right denied,ite_eq_right positive,flightStored]
          apply Or.inr
          refine ⟨previous,stored,?_,?_,?_,?_,?_,?_⟩
          · simp_all
          · simp_all <;> omega
          · simp_all
          · rw [token]
          · rw [image]; exact emitted
          · rw [image]; exact successful
end LakeportSession.Supervisor.Driver
