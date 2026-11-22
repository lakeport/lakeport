import LakeportSession.Supervisor.DriverAckBirth
import LakeportSession.Supervisor.DriverTraces
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def AckInheritedRetry (before : State) (retry : AckRetry) : Prop :=
  ∃ previous, before.retries.ack = some previous ∧ retry.source = previous.source ∧ retry.publication = previous.publication

/-- An actual admitted external leg and exact first-attempt transition, rather
than only a stored source constructor or an uncorrelated Boolean claim. -/
def AckBirthEvent (before : State) (event : Event) (retry : AckRetry) : Prop :=
  ∃ remount pub,
    ((event = .external (.hostAck pub) ∧ remount = none) ∨
      ∃ token, event = .external (.remounted token) ∧ remount = some token) ∧
    eventStep before event = startAck before pub remount ∧ AckBorn before remount pub retry

theorem start_ack_origin (s : State) (pub : Publication) (remount : Option Token) (retry : AckRetry)
    (retained : (startAck s pub remount).state.retries.ack = some retry) :
    AckInheritedRetry s retry ∨ AckBorn s remount pub retry := by
  cases stored : s.retries.ack with
  | none => exact Or.inr (start_ack_birth s pub remount retry stored retained)
  | some previous =>
    have unchanged : startAck s pub remount = denied s := by simp only [startAck,stored,Option.isSome_some,ite_true]
    rw [unchanged] at retained
    exact Or.inl ⟨retry,retained,rfl,rfl⟩

theorem receive_host_ack_origin (s : State) (pub : Publication) (retry : AckRetry)
    (retained : (receive s (.hostAck pub)).state.retries.ack = some retry) :
    AckInheritedRetry s retry ∨ AckBirthEvent s (.external (.hostAck pub)) retry := by
  rcases start_ack_origin s pub none retry retained with inherited | born
  · exact Or.inl inherited
  · exact Or.inr ⟨none,pub,Or.inl ⟨rfl,rfl⟩,rfl,born⟩

theorem receive_remounted_ack_origin (s : State) (token : Token) (retry : AckRetry)
    (retained : (receive s (.remounted token)).state.retries.ack = some retry) :
    AckInheritedRetry s retry ∨ AckBirthEvent s (.external (.remounted token)) retry := by
  by_cases deniedLeg : (!firstLeg s token) = true
  · simp only [receive,ite_eq_left deniedLeg] at retained
    exact Or.inl ⟨retry,retained,rfl,rfl⟩
  · cases awaited : s.core.awaiting with
    | none =>
      simp only [receive,ite_eq_right deniedLeg,awaited] at retained
      exact Or.inl ⟨retry,retained,rfl,rfl⟩
    | some pub =>
      have same : eventStep s (.external (.remounted token)) = startAck s pub (some token) := by
        simp only [eventStep,receive,ite_eq_right deniedLeg,awaited]
      change (eventStep s (.external (.remounted token))).state.retries.ack = some retry at retained
      rw [same] at retained
      rcases start_ack_origin s pub (some token) retry retained with inherited | born
      · exact Or.inl inherited
      · exact Or.inr ⟨some token,pub,Or.inr ⟨token,rfl,rfl⟩,same,born⟩
end LakeportSession.Supervisor.Driver
