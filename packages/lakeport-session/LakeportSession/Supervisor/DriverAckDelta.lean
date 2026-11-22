import LakeportSession.Supervisor.DriverAckReissueDelta
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def AckDelta (s : State) (event : Event) (retry : AckRetry) : Prop :=
  s.retries.ack = some retry ∨ AckBirthEvent s event retry ∨
    (∃ token, event = .external (.rejected token) ∧ AckRejected s token retry) ∨
    (∃ key, event = .external (.resume key) ∧ AckResumed s key retry) ∨
    (event = .internal .ack ∧ AckReissued s retry)

theorem start_ack_record_origin (s : State) (pub : Publication) (remount : Option Token) (retry : AckRetry)
    (retained : (startAck s pub remount).state.retries.ack = some retry) :
    s.retries.ack = some retry ∨ AckBorn s remount pub retry := by
  cases stored : s.retries.ack with
  | none => exact Or.inr (start_ack_birth s pub remount retry stored retained)
  | some previous =>
    have unchanged : startAck s pub remount = denied s := by simp only [startAck,stored,Option.isSome_some,ite_true]
    rw [unchanged] at retained
    exact Or.inl (by simpa only [Driver.denied,stored] using retained)

theorem host_ack_delta (s : State) (pub : Publication) (retry : AckRetry)
    (retained : (receive s (.hostAck pub)).state.retries.ack = some retry) :
    AckDelta s (.external (.hostAck pub)) retry := by
  rcases start_ack_record_origin s pub none retry retained with unchanged | born
  · exact Or.inl unchanged
  · exact Or.inr (Or.inl ⟨none,pub,Or.inl ⟨rfl,rfl⟩,rfl,born⟩)

theorem remounted_ack_delta (s : State) (token : Token) (retry : AckRetry)
    (retained : (receive s (.remounted token)).state.retries.ack = some retry) :
    AckDelta s (.external (.remounted token)) retry := by
  by_cases deniedLeg : (!firstLeg s token) = true
  · simp only [receive,ite_eq_left deniedLeg] at retained
    exact Or.inl retained
  · cases awaited : s.core.awaiting with
    | none => simp only [receive,ite_eq_right deniedLeg,awaited] at retained; exact Or.inl retained
    | some pub =>
      have same : eventStep s (.external (.remounted token)) = startAck s pub (some token) := by
        simp only [eventStep,receive,ite_eq_right deniedLeg,awaited]
      change (eventStep s (.external (.remounted token))).state.retries.ack = some retry at retained
      rw [same] at retained
      rcases start_ack_record_origin s pub (some token) retry retained with unchanged | born
      · exact Or.inl unchanged
      · exact Or.inr (Or.inl ⟨some token,pub,Or.inr ⟨token,rfl,rfl⟩,same,born⟩)

theorem receive_ack_delta (s : State) (message : External) (retry : AckRetry)
    (retained : (receive s message).state.retries.ack = some retry) : AckDelta s (.external message) retry := by
  cases message
  case hostAck pub => exact host_ack_delta s pub retry retained
  case remounted token => exact remounted_ack_delta s token retry retained
  case rejected token =>
    rcases rejected_ack_record_delta s token retry retained with unchanged | rejected
    · exact Or.inl unchanged
    · exact Or.inr (Or.inr (Or.inl ⟨token,rfl,rejected⟩))
  case resume key =>
    rcases resumed_ack_record_delta s key retry retained with unchanged | resumed
    · exact Or.inl unchanged
    · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨key,rfl,resumed⟩)))
  all_goals
    apply Or.inl
    refine receive_ack_record_other s _ ?_ ?_ ?_ ?_ retry retained
    all_goals intros; simp

theorem event_ack_delta (s : State) (event : Event) (retry : AckRetry)
    (retained : (eventStep s event).state.retries.ack = some retry) : AckDelta s event retry := by
  cases event with
  | external message => exact receive_ack_delta s message retry retained
  | internal intent =>
    cases intent
    case ack =>
      rcases reissued_ack_record_delta s retry retained with unchanged | reissued
      · exact Or.inl unchanged
      · exact Or.inr (Or.inr (Or.inr (Or.inr ⟨rfl,reissued⟩)))
    all_goals
      apply Or.inl
      refine internal_ack_record_other s _ ?_ retry retained
      simp
end LakeportSession.Supervisor.Driver
