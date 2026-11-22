import LakeportSession.Supervisor.DriverAckRecordEvents
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def AckRejected (s : State) (token : Token) (retry : AckRetry) : Prop :=
  ∃ previous, s.retries.ack = some previous ∧ previous.status = .flying ∧ previous.attempt = token ∧
    retry = {previous with status := afterRejection previous.attemptsIssued s.profile.maxAckAttempts} ∧
    ((publish s (Supervisor.prepare s.core (.rejected token))).error.isSome ||
      (publish s (Supervisor.prepare s.core (.rejected token))).state.core.binding != s.core.binding ||
      barredInstance (publish s (Supervisor.prepare s.core (.rejected token))).state.core
        (publish s (Supervisor.prepare s.core (.rejected token))).state.core.binding.instanceId) = false

theorem rejected_ack_record_delta (s : State) (token : Token) (retry : AckRetry)
    (retained : (rejectCall s token).state.retries.ack = some retry) :
    s.retries.ack = some retry ∨ AckRejected s token retry := by
  simp only [rejectCall] at retained
  split at retained
  · exact Or.inl (publish_ack_record s (Supervisor.prepare s.core (.rejected token)) 0 retry retained)
  · rename_i admitted
    cases stored : s.retries.ack with
    | none => simp only [stored,Option.map_none] at retained; cases retained
    | some previous =>
      simp only [stored,Option.map_some] at retained
      split at retained
      · rename_i matched
        have same := Option.some.inj retained
        subst retry
        apply Or.inr
        refine ⟨previous,stored,?_,?_,rfl,?_⟩
        · simp_all
        · simp_all
        · cases guard : ((publish s (Supervisor.prepare s.core (.rejected token))).error.isSome ||
            (publish s (Supervisor.prepare s.core (.rejected token))).state.core.binding != s.core.binding ||
            barredInstance (publish s (Supervisor.prepare s.core (.rejected token))).state.core
              (publish s (Supervisor.prepare s.core (.rejected token))).state.core.binding.instanceId) <;> simp_all
      · have same := Option.some.inj retained
        subst retry
        exact Or.inl rfl
end LakeportSession.Supervisor.Driver
