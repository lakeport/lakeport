import LakeportWeb.Session2.FailurePrecedence
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

theorem accepted_command_failure (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (records : List TextRecord) (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (kind : CallClass)
    (domain : D) (commands : List C) (metadata : Meta) (consumed : Bool)
    (replica : ConsistentReplica E F) (ops : List Host.Op) (error : BatchFailure CE)
    (rendered : prepareViewChecked old.machine.replica (spec.producer.view domain) records recordsExact consistent
      (old.machine.generation+1) = .ok (replica,ops))
    (failed : spec.batch kind (old.machine.commitId+1) commands = .error error) :
    prepareDecision spec old records recordsExact consistent idle seq kind (.accepted domain commands metadata consumed) =
      .rejected (.command error) := by
  dsimp only [prepareDecision]
  split
  · rename_i e actual
    rw [rendered] at actual
    contradiction
  · rename_i r o actual
    split
    · rename_i e encoded
      have same := Except.error.inj (encoded.symm.trans failed)
      cases same
      rfl
    · rename_i images encoded
      rw [failed] at encoded
      contradiction

/-- Earlier actual public gates, readiness, decoding and renderer success are
    explicit; the command classification is earned, never assumed. -/
theorem named_command_failure (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (id : Nat) (bytes : Bytes) (message : Msg)
    (named : request.payload = .named id bytes)
    (epoch : request.epoch.toCore = old.machine.epoch)
    (sequence : request.transportSeq = old.machine.nextTransportSeq)
    (idle : old.machine.phase = .idle)
    (ready : spec.producer.readiness old.machine.domain = .acceptExternal)
    (decoded : spec.decodeNamed id bytes = .ok message)
    (domain : D) (commands : List C) (metadata : Meta) (consumed : Bool)
    (accepted : spec.producer.prepare old.machine.domain (.message message) spec.fuel =
      .accepted domain commands metadata consumed)
    (replica : ConsistentReplica E F) (ops : List Host.Op) (error : BatchFailure CE)
    (rendered : prepareViewChecked old.machine.replica (spec.producer.view domain)
      old.machine.replica.replica.textRecords old.machine.replica.replica.textExact old.machine.replica.consistent
      (old.machine.generation+1) = .ok (replica,ops))
    (failed : spec.batch .input (old.machine.commitId+1) commands = .error error)
    (verdict : EncodeVerdict) (notPreflight : verdict ≠ .preflight) :
    step spec (.ready old) request verdict = .rejected (.ready old) (.command error) := by
  apply step_command_failure_independent spec (.ready old) request error _ verdict notPreflight
  have image := accepted_command_failure spec old _ _ _ idle request.transportSeq .input
    domain commands metadata consumed replica ops error rendered failed
  simpa [prepare,named,epoch,sequence,idle,Payload.valid,prepareNamed,prepareInput,ready,decoded,accepted] using image

theorem drain_command_failure (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (drain : request.payload = .drain)
    (epoch : request.epoch.toCore = old.machine.epoch)
    (sequence : request.transportSeq = old.machine.nextTransportSeq)
    (idle : old.machine.phase = .idle)
    (ready : spec.producer.readiness old.machine.domain = .drainObserver)
    (domain : D) (commands : List C) (metadata : Meta) (consumed : Bool)
    (accepted : spec.producer.drain old.machine.domain spec.fuel = .accepted domain commands metadata consumed)
    (replica : ConsistentReplica E F) (ops : List Host.Op) (error : BatchFailure CE)
    (rendered : prepareViewChecked old.machine.replica (spec.producer.view domain)
      old.machine.replica.replica.textRecords old.machine.replica.replica.textExact old.machine.replica.consistent
      (old.machine.generation+1) = .ok (replica,ops))
    (failed : spec.batch .drain (old.machine.commitId+1) commands = .error error)
    (verdict : EncodeVerdict) (notPreflight : verdict ≠ .preflight) :
    step spec (.ready old) request verdict = .rejected (.ready old) (.command error) := by
  apply step_command_failure_independent spec (.ready old) request error _ verdict notPreflight
  have image := accepted_command_failure spec old _ _ _ idle request.transportSeq .drain
    domain commands metadata consumed replica ops error rendered failed
  simpa [prepare,drain,epoch,sequence,idle,Payload.valid,prepareDrain,ready,accepted] using image

/-- Actual mounted capture admission supplies the records used by the renderer. -/
theorem capture_command_failure (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (serial capturedGen : Nat) (kind : EventKind) (compSeq : Nat)
    (text : String) (origin : Origin)
    (capture : request.payload = .capture serial capturedGen kind compSeq text origin)
    (epoch : request.epoch.toCore = old.machine.epoch)
    (sequence : request.transportSeq = old.machine.nextTransportSeq)
    (valid : request.payload.valid = true) (idle : old.machine.phase = .idle)
    (nodeId : NodeId) (resolved : resolveSerial old.machine.replica.replica.mounted serial = some nodeId)
    (admitted : Admitted E F)
    (admission : admitCapture old.machine.replica.replica.mounted old.machine.epoch old.machine.phase
      old.machine.replica.replica.lastValueWriteGen old.machine.generation old.machine.replica.replica.textRecords
      ⟨request.epoch.toCore,request.transportSeq,capturedGen,nodeId,kind,compSeq,text,origin⟩ = .ok admitted)
    (routed : Routed E F) (route : admitted.route = some routed)
    (ready : spec.producer.readiness old.machine.domain = .acceptExternal)
    (domain : D) (commands : List C) (metadata : Meta) (consumed : Bool)
    (accepted : spec.producer.prepare old.machine.domain (routedInput routed) spec.fuel =
      .accepted domain commands metadata consumed)
    (replica : ConsistentReplica E F) (ops : List Host.Op) (error : BatchFailure CE)
    (rendered : ∀ (exact : TextRecordsExact old.machine.replica.replica.mounted admitted.records)
      (consistent : TextConsistent old.machine.replica.replica.mounted admitted.records),
      prepareViewChecked old.machine.replica (spec.producer.view domain) admitted.records exact consistent
        (old.machine.generation+1) = .ok (replica,ops))
    (failed : spec.batch .input (old.machine.commitId+1) commands = .error error)
    (verdict : EncodeVerdict) (notPreflight : verdict ≠ .preflight) :
    step spec (.ready old) request verdict = .rejected (.ready old) (.command error) := by
  apply step_command_failure_independent spec (.ready old) request error _ verdict notPreflight
  have preserved := admitCapture_preserves_text old.machine.replica.replica.mounted old.machine.epoch
    old.machine.phase old.machine.replica.replica.lastValueWriteGen old.machine.generation
    old.machine.replica.replica.textRecords _ admitted old.machine.replica.replica.textExact
    old.machine.replica.consistent admission
  have image := accepted_command_failure spec old admitted.records preserved.1 preserved.2 idle
    request.transportSeq .input domain commands metadata consumed replica ops error (rendered _ _) failed
  have retired : (old.machine.phase == .retired) = false := by simp [idle]
  have epochGate : (request.epoch.toCore != old.machine.epoch) = false := by simp [epoch]
  have seqGate : (request.transportSeq != old.machine.nextTransportSeq) = false := by simp [sequence]
  have captureValid : (Payload.capture serial capturedGen kind compSeq text origin).valid = true := by simpa [capture] using valid
  simp only [prepare,retired,epochGate,seqGate,valid,Bool.not_true,Bool.false_eq_true,ite_false,
    capture,captureValid,dite_eq_left idle,prepareCapture,resolved]
  try dsimp only
  split
  · rename_i error actual
    rw [admission] at actual
    contradiction
  · rename_i actualAdmitted actual
    have same := Except.ok.inj (actual.symm.trans admission)
    subst actualAdmitted
    simpa only [route,prepareInput,ready,accepted] using image
end Lakeport.Web.Session2
