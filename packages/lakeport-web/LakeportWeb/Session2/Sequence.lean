import LakeportWeb.Session2.SimulationPublic
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals

theorem machine_payload_sequence (old : ModelState D E F C)
    (payload : Machine.Payload D C (ConsistentReplica E F))
    (candidate : Machine.Result D C (ConsistentReplica E F))
    (done : Machine.preparePayload old payload = .ok candidate) :
    candidate.state.nextTransportSeq = old.nextTransportSeq+1 := by
  cases payload <;> dsimp only [Machine.preparePayload] at done
  all_goals repeat' first | split at done | contradiction
  all_goals cases done
  all_goals simp only [Machine.stageCommit,Machine.stageNoCommit,Machine.stageAck,Machine.stageAckEmpty,
    Machine.stageRemount,Machine.stageRetire]
  all_goals split <;> rfl

theorem machine_prepare_sequence (old : ModelState D E F C) (input : ModelInput D E F C)
    (candidate : Machine.Result D C (ConsistentReplica E F))
    (done : Machine.prepare old input = .ok candidate) :
    candidate.state.nextTransportSeq = input.envelope.transportSeq+1 := by
  unfold Machine.prepare at done
  split at done
  · contradiction
  · split at done
    · contradiction
    · split at done
      · contradiction
      · rename_i sequence
        have same : input.envelope.transportSeq = old.nextTransportSeq := by simpa using sequence
        rw [same]
        exact machine_payload_sequence old input.payload candidate done

theorem machine_payload_error_rejected (old : ModelState D E F C)
    (payload : Machine.Payload D C (ConsistentReplica E F)) (outcome : Machine.Outcome)
    (failed : Machine.preparePayload old payload = .error outcome) : outcome.rejected = true := by
  cases payload <;> dsimp only [Machine.preparePayload] at failed
  all_goals repeat' first | split at failed | contradiction
  all_goals cases failed
  all_goals rfl

theorem machine_prepare_error_rejected (old : ModelState D E F C) (input : ModelInput D E F C) (outcome : Machine.Outcome)
    (failed : Machine.prepare old input = .error outcome) : outcome.rejected = true := by
  unfold Machine.prepare at failed
  split at failed
  · cases failed; rfl
  · split at failed
    · cases failed; rfl
    · split at failed
      · cases failed; rfl
      · exact machine_payload_error_rejected old input.payload outcome failed

theorem machine_step_sequence (old : ModelState D E F C) (input : ModelInput D E F C)
    (accepted : (Machine.step old input).outcome.rejected = false) :
    (Machine.step old input).state.nextTransportSeq = input.envelope.transportSeq+1 := by
  unfold Machine.step at *
  split at *
  · rename_i outcome failed
    have rejected := machine_prepare_error_rejected old input outcome failed
    simp [Machine.reject,rejected] at accepted
  · rename_i candidate done
    cases fits : input.envelope.fits with
    | false => simp [Machine.deliver,fits,Machine.reject,Machine.Outcome.rejected] at accepted
    | true => simpa [Machine.deliver,fits] using machine_prepare_sequence old input candidate done

theorem projected_ready_accepted (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (candidate : Prepared spec) (before : ModelState D E F C) (input : ModelInput D E F C)
    (found : projectedInput spec (.ready old) request candidate = some (before,input)) :
    candidate.outcome.rejected = false := by
  cases outcome : candidate.outcome <;> simp_all [projectedInput,Machine.Outcome.rejected]

theorem option_pair_envelope (value : Option (Machine.Payload D C (ConsistentReplica E F)))
    (before : ModelState D E F C) (envelope : Machine.Envelope) (after : ModelState D E F C) (input : ModelInput D E F C)
    (found : value.map (fun payload => (before,(⟨envelope,payload⟩ : ModelInput D E F C))) = some (after,input)) :
    input.envelope = envelope := by
  cases value with
  | none => contradiction
  | some payload => cases found; rfl

theorem step_ready_sequence (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (verdict : EncodeVerdict) (candidate : Prepared spec)
    (installed : step spec (.ready old) request verdict = .installed candidate) :
    candidate.next.machine.nextTransportSeq = request.transportSeq+1 := by
  obtain ⟨_,before,input,found,stateEq,outcomeEq,_,_⟩ := step_installed_mirror spec (.ready old) request verdict candidate installed
  have accepted := projected_ready_accepted spec old request candidate before input found
  have envelope := option_pair_envelope _ old.machine
    ⟨request.epoch.toCore,request.transportSeq,true⟩ before input found
  rw [← stateEq]
  have success := machine_step_sequence before input (by simpa [outcomeEq] using accepted)
  simpa [envelope] using success
end Lakeport.Web.Session2
