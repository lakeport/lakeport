import LakeportSession.Supervisor.DriverAckBirthFields
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

structure AckBorn (before : State) (remount : Option Token) (pub : Publication) (retry : AckRetry) : Prop where
  noPrevious : before.retries.ack = none
  awaited : before.core.awaiting = some pub
  binding : pub.binding = before.core.binding
  unpaused : paused before.core = false
  checkedLeg : match remount with
    | none => before.core.remountBarrier = false
    | some token => firstLeg before token = true
  source : retry.source = match remount with
    | none => .hostAck pub retry.attempt
    | some token => .remounted token pub retry.attempt
  publication : retry.publication = pub
  issued : retry.attemptsIssued = 1
  flying : retry.status = .flying
  fresh : retry.attempt = controlToken before.core .presentationAck
  emitted : .call retry.attempt ∈ (startAck before pub remount).directives
  success : (startAck before pub remount).error = none
  retained : (startAck before pub remount).state.retries.ack = some retry

theorem start_ack_birth (s : State) (pub : Publication) (remount : Option Token) (retry : AckRetry)
    (noneBefore : s.retries.ack = none) (retained : (startAck s pub remount).state.retries.ack = some retry) :
    AckBorn s remount pub retry := by
  cases remount
  all_goals
    have absent := inherited_ack_none s (publish s (ackCore s.core pub)).state noneBefore
      (publish_ack_inherited s (ackCore s.core pub) 0)
    have original := retained
    simp only [startAck,noneBefore,Option.isSome_none,Bool.false_eq_true,ite_false] at retained
    split at retained
    · change s.retries.ack = some retry at retained
      rw [noneBefore] at retained
      cases retained
    · rename_i checked
      split at retained
      · rw [absent] at retained
        cases retained
      · rename_i positive
        cases flightStored : (publish s (ackCore s.core pub)).state.core.flight with
        | none =>
          simp only [flightStored] at retained
          rw [absent] at retained
          cases retained
        | some flight =>
          simp only [flightStored,Option.some.injEq] at retained
          subst retry
          have successful : (publish s (ackCore s.core pub)).error = none := by
            cases error : (publish s (ackCore s.core pub)).error with
            | none => rfl
            | some fault => rw [error] at positive; cases positive rfl
          obtain ⟨token,emitted,awaited,binding,phase⟩ := publish_ack_success_fields s pub flight successful flightStored
          refine ⟨noneBefore,awaited,binding,phase,?_,rfl,rfl,rfl,rfl,token,?_,?_,original⟩
          · simp_all
          · simpa only [startAck,noneBefore,Option.isSome_none,Bool.false_eq_true,ite_false,
              ite_eq_right checked,ite_eq_right positive,flightStored] using emitted
          · simpa only [startAck,noneBefore,Option.isSome_none,Bool.false_eq_true,ite_false,
              ite_eq_right checked,ite_eq_right positive,flightStored] using successful
end LakeportSession.Supervisor.Driver
