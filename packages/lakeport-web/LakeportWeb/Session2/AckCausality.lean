import LakeportWeb.Session2.ByteTrace
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

theorem projected_presented_ack (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (candidate : Prepared spec) (commit : Nat) (outcome : candidate.outcome = .presented commit)
    (before : ModelState D E F C) (input : ModelInput D E F C)
    (found : projectedInput spec (.ready old) request candidate = some (before,input)) :
    ∃ generation cid, request.payload = .ack generation cid ∧ input.payload = .ack generation cid := by
  unfold projectedInput at found
  simp only [outcome] at found
  cases payload : request.payload <;> simp [payload] at found
  case ack generation cid =>
    rcases found with ⟨beforeEq,inputEq⟩
    subst input
    exact ⟨generation,cid,rfl,rfl⟩

/-- Actual nonempty issuance is caused by the original matching ACK, with the
    old held batch released. Session2-only refusals cannot synthesize this cause. -/
theorem step_commands_only_matching_ack (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (request : Request) (verdict : EncodeVerdict) (candidate : Prepared spec)
    (installed : step spec prior request verdict = .installed candidate) (nonempty : candidate.presented ≠ []) :
    ∃ old : Ready spec, prior = .ready old ∧ ∃ generation cid held,
      request.payload = .ack generation cid ∧ old.machine.held = some held ∧ held.commitId = cid ∧ cid = old.machine.commitId ∧
      candidate.outcome = .presented cid ∧ candidate.next.machine.held = none ∧ candidate.next.machine.phase = .idle ∧
      candidate.next.machine.releasedThrough = max old.machine.releasedThrough cid := by
  obtain ⟨_,before,input,found,stateEq,outcomeEq,opsEq,idsEq⟩ := step_installed_mirror spec prior request verdict candidate installed
  have machineNonempty : (Machine.step before input).issued ≠ [] := by
    intro empty
    rw [empty] at idsEq
    have emptyPresented : candidate.presented = [] := by simpa using idsEq.symm
    exact nonempty emptyPresented
  obtain ⟨generation,cid,held,ack,heldExact,commitExact,current,outcome,issuedStamp,released,idle,watermark⟩ :=
    Machine.step_issued_only_matching_ack before input machineNonempty
  have presented : candidate.outcome = .presented cid := outcomeEq.symm.trans outcome
  obtain ⟨old,priorExact,images,encoded,stamped⟩ := step_presented_images spec prior request verdict candidate cid installed presented
  subst prior
  have beforeExact := projected_ready_before spec old request candidate before input found
  subst before
  obtain ⟨requestGeneration,requestCommit,requestAck,inputAck⟩ :=
    projected_presented_ack spec old request candidate cid presented old.machine input found
  have matching := Machine.Payload.ack.inj (inputAck.symm.trans ack)
  rcases matching with ⟨generationExact,commitIdExact⟩
  have originalAck : request.payload = .ack generation cid := by simpa [generationExact,commitIdExact] using requestAck
  refine ⟨old,rfl,generation,cid,held,originalAck,heldExact,commitExact,current,presented,?_,?_,?_⟩
  · simpa [stateEq] using released
  · simpa [stateEq] using idle
  · simpa [stateEq] using watermark

def AckGates (old : ModelState D E F C) (request : Request) (generation commit : Nat) : Prop :=
  request.epoch.toCore = old.epoch ∧ request.transportSeq = old.nextTransportSeq ∧
    generation = old.generation ∧ commit = old.commitId ∧
    (old.phase = .awaitAck generation ∨ old.phase = .awaitRemountAck generation)

theorem step_ack_gates (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (verdict : EncodeVerdict) (generation commit : Nat)
    (payload : request.payload = .ack generation commit) (candidate : Prepared spec)
    (installed : step spec (.ready old) request verdict = .installed candidate) :
    AckGates old.machine request generation commit := by
  have done : prepare spec (.ready old) request = .prepared candidate := by
    have ok := (step_installed_bytes spec (.ready old) request verdict candidate installed).1
    subst verdict
    cases prepared : prepare spec (.ready old) request <;> simp [step,deliver,prepared] at installed
    case prepared next => cases installed; rfl
  dsimp only [prepare] at done
  split at done
  · contradiction
  · split at done
    · contradiction
    · rename_i epoch
      have epochExact : request.epoch.toCore = old.machine.epoch := by simpa using epoch
      split at done
      · contradiction
      · rename_i sequence
        have seqExact : request.transportSeq = old.machine.nextTransportSeq := by simpa using sequence
        split at done
        · contradiction
        · simp only [payload] at done
          cases phase : old.machine.phase with
          | idle => simp [prepareAck,phase] at done
          | retired => simp [prepareAck,phase] at done
          | awaitAck expected =>
              simp only [prepareAck,phase] at done
              split at done
              · contradiction
              · rename_i generationValid
                split at done
                · contradiction
                · rename_i commitValid
                  have gen : generation = expected ∧ generation = old.machine.generation := by simpa using generationValid
                  have cid : commit = old.machine.commitId := by simpa using commitValid
                  exact ⟨epochExact,seqExact,gen.2,cid,Or.inl (by simp [phase,gen.1])⟩
          | awaitRemountAck expected =>
              simp only [prepareAck,phase] at done
              split at done
              · contradiction
              · rename_i generationValid
                split at done
                · contradiction
                · rename_i commitValid
                  have gen : generation = expected ∧ generation = old.machine.generation := by simpa using generationValid
                  have cid : commit = old.machine.commitId := by simpa using commitValid
                  exact ⟨epochExact,seqExact,gen.2,cid,Or.inr (by simp [phase,gen.1])⟩

theorem step_commands_matching_ack_full (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (request : Request) (verdict : EncodeVerdict) (candidate : Prepared spec)
    (installed : step spec prior request verdict = .installed candidate) (nonempty : candidate.presented ≠ []) :
    ∃ old : Ready spec, prior = .ready old ∧ ∃ generation cid held,
      request.payload = .ack generation cid ∧ AckGates old.machine request generation cid ∧
      old.machine.held = some held ∧ held.commitId = cid ∧ cid = old.machine.commitId ∧
      candidate.outcome = .presented cid ∧ candidate.next.machine.held = none ∧ candidate.next.machine.phase = .idle ∧
      candidate.next.machine.releasedThrough = max old.machine.releasedThrough cid := by
  obtain ⟨old,priorExact,generation,cid,held,payload,heldExact,commitExact,current,presented,released,idle,watermark⟩ :=
    step_commands_only_matching_ack spec prior request verdict candidate installed nonempty
  have actualReady : step spec (.ready old) request verdict = .installed candidate := by simpa [priorExact] using installed
  exact ⟨old,priorExact,generation,cid,held,payload,
    step_ack_gates spec old request verdict generation cid payload candidate actualReady,
    heldExact,commitExact,current,presented,released,idle,watermark⟩
end Lakeport.Web.Session2
