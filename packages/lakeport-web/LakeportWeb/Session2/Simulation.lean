import LakeportWeb.Session2.Step
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

abbrev ModelState (D E F C : Type) := Machine.State D C (ConsistentReplica E F)
abbrev ModelInput (D E F C : Type) := Machine.Input D C (ConsistentReplica E F)

def erasedMachine {spec : Spec D Msg Meta Ref CE IE E F C} : State spec → Option (ModelState D E F C)
  | .pending _ => none
  | .ready old => some old.machine

/-- Only installed candidates are projected. Refusals remain explicit stutters;
    no fake transport error or producer replay supplies a Machine input. -/
def projectedInput (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (request : Request) (candidate : Prepared spec) : Option (ModelState D E F C × ModelInput D E F C) :=
  let envelope : Machine.Envelope := ⟨request.epoch.toCore,request.transportSeq,true⟩
  match prior with
  | .pending pending =>
      match request.payload with
      | .initialize =>
          some (bootSeed spec pending candidate.next.machine.replica,
            ⟨envelope,.preparedRecovery .hostInvariant 0 (.ok (candidate.next.machine.replica,candidate.ops))⟩)
      | _ => none
  | .ready old =>
      let payload : Option (Machine.Payload D C (ConsistentReplica E F)) :=
        match candidate.outcome with
        | .committed _ => candidate.next.machine.held.map fun held =>
            .preparedCommit (.ok (candidate.next.machine.domain,candidate.next.machine.replica,candidate.ops,held.commands))
        | .noCommit cause => some (.preparedNoCommit cause candidate.next.machine.replica candidate.ops)
        | .presented _ => match request.payload with
            | .ack generation commit => some (.ack generation commit)
            | _ => none
        | .remounting _ => match request.payload with
            | .recoverHostInvariant generation => some (.preparedRecovery .hostInvariant generation
                (.ok (candidate.next.machine.replica,candidate.ops)))
            | .presentationFailed generation => some (.presentationFailed generation
                (.ok (candidate.next.machine.replica,candidate.ops)))
            | _ => none
        | .retired => match request.payload with
            | .retire => some .retire
            | .presentationFailed generation => some (.presentationFailed generation
                (.ok (candidate.next.machine.replica,candidate.ops)))
            | _ => none
        | _ => none
      payload.map fun p => (old.machine,⟨envelope,p⟩)

/-- Concrete successful Machine execution, including issued-ID correspondence.
    Bytes are separately pinned by Images/commonImages laws. -/
def Mirrors (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec) (request : Request)
    (candidate : Prepared spec) : Prop :=
  ∃ before input, projectedInput spec prior request candidate = some (before,input) ∧
    (Machine.step before input).state = candidate.next.machine ∧
    (Machine.step before input).outcome = candidate.outcome ∧
    (Machine.step before input).ops = candidate.ops ∧
    (Machine.step before input).issued.map (·.id) = candidate.presented.map (·.id)

def AllPrepared (property : Prepared spec → Prop) : Preparation spec → Prop
  | .prepared candidate => property candidate
  | .rejected _ | .internalFault _ => True

structure EnvelopeGate (old : ModelState D E F C) (request : Request) : Prop where
  live : (old.phase == .retired) = false
  epoch : (request.epoch.toCore != old.epoch) = false
  sequence : (request.transportSeq != old.nextTransportSeq) = false

theorem machine_commit (old : ModelState D E F C) (request : Request) (gate : EnvelopeGate old request)
    (idle : old.phase = .idle) (next : D) (replica : ConsistentReplica E F)
    (ops : List Host.Op) (commands : List C) :
    Machine.step old ⟨⟨request.epoch.toCore,request.transportSeq,true⟩,
      .preparedCommit (.ok (next,replica,ops,commands))⟩ = Machine.stageCommit old next replica ops commands := by
  simp [Machine.step,Machine.prepare,Machine.preparePayload,Machine.deliver,
    gate.live,gate.epoch,gate.sequence,idle]

theorem machine_noCommit (old : ModelState D E F C) (request : Request) (gate : EnvelopeGate old request)
    (idle : old.phase = .idle) (cause : NoCommitCause) (replica : ConsistentReplica E F)
    (ops : List Host.Op) :
    Machine.step old ⟨⟨request.epoch.toCore,request.transportSeq,true⟩,
      .preparedNoCommit cause replica ops⟩ = Machine.stageNoCommit old cause replica ops := by
  simp [Machine.step,Machine.prepare,Machine.preparePayload,Machine.deliver,
    gate.live,gate.epoch,gate.sequence,idle]

theorem stamped_ids (commit : CommitId) (terms : List C) (images : List Bytes)
    (sameLength : images.length = terms.length) :
    (stampedImages commit images).map (·.id) = (Machine.stamp commit terms).map (·.id) := by
  have left : (stampedImages commit images).map (·.id) =
      (List.range' 0 images.length).map (fun index => (⟨commit,index⟩ : CommandId)) := by
    calc
      _ = (images.zipIdx.map Prod.snd).map (fun index => (⟨commit,index⟩ : CommandId)) := by
        simp only [stampedImages,List.map_map,Function.comp_def]
      _ = _ := by rw [List.zipIdx_map_snd]
  have right : (Machine.stamp commit terms).map (·.id) =
      (List.range' 0 terms.length).map (fun index => (⟨commit,index⟩ : CommandId)) := by
    calc
      _ = (terms.zipIdx.map Prod.snd).map (fun index => (⟨commit,index⟩ : CommandId)) := by
        simp only [Machine.stamp,List.map_map,Function.comp_def]
      _ = _ := by rw [List.zipIdx_map_snd]
  rw [left,right,sameLength]

theorem committed_mirror (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request) (idle : old.machine.phase = .idle)
    (next : D) (commands : List C) (replica : ConsistentReplica E F) (ops : List Host.Op)
    (view : replica.replica.committed.tree = (spec.producer.view next).tree)
    (epoch : replica.replica.allocation.epoch = old.machine.epoch)
    (write : replica.replica.lastValueWriteGen ≤ old.machine.generation+1)
    (encodable : ∀ term ∈ assignedTerms (old.machine.commitId+1) commands, ∃ bytes, spec.assignedImage term = .ok bytes)
    (metadata : Meta) (consumed : Bool) (images : List Bytes) :
    Mirrors spec (.ready old) request
      (prepared spec (committedReady spec old next commands replica ops view epoch write encodable)
        (.committed (old.machine.commitId+1)) ops [] (some metadata) consumed request.transportSeq images) := by
  refine ⟨old.machine,⟨⟨request.epoch.toCore,request.transportSeq,true⟩,
    .preparedCommit (.ok (next,replica,ops,commands))⟩,rfl,?_⟩
  rw [machine_commit old.machine request gate idle next replica ops commands]
  exact ⟨rfl,rfl,rfl,rfl⟩

theorem noCommit_mirror (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request) (idle : old.machine.phase = .idle)
    (cause : NoCommitCause) (replica : ConsistentReplica E F) (ops : List Host.Op)
    (view : replica.replica.committed.tree = (spec.producer.view old.machine.domain).tree)
    (epoch : replica.replica.allocation.epoch = old.machine.epoch)
    (write : replica.replica.lastValueWriteGen ≤ (if ops.isEmpty then old.machine.generation else old.machine.generation+1))
    (metadata : Option Meta) (consumed : Bool) :
    Mirrors spec (.ready old) request
      (prepared spec (noCommitReady spec old cause replica ops view epoch write idle)
        (.noCommit cause) ops [] metadata consumed request.transportSeq []) := by
  cases ops with
  | nil =>
      refine ⟨old.machine,⟨⟨request.epoch.toCore,request.transportSeq,true⟩,.preparedNoCommit cause replica []⟩,rfl,?_⟩
      rw [machine_noCommit old.machine request gate idle cause replica []]
      exact ⟨rfl,rfl,rfl,rfl⟩
  | cons op rest =>
      refine ⟨old.machine,⟨⟨request.epoch.toCore,request.transportSeq,true⟩,.preparedNoCommit cause replica (op::rest)⟩,rfl,?_⟩
      rw [machine_noCommit old.machine request gate idle cause replica (op::rest)]
      exact ⟨rfl,rfl,rfl,rfl⟩
theorem machine_prepared (old : ModelState D E F C) (request : Request) (gate : EnvelopeGate old request)
    (payload : Machine.Payload D C (ConsistentReplica E F))
    (result : Machine.Result D C (ConsistentReplica E F))
    (done : Machine.preparePayload old payload = .ok result) :
    Machine.step old ⟨⟨request.epoch.toCore,request.transportSeq,true⟩,payload⟩ = result := by
  simp [Machine.step,Machine.prepare,gate.live,gate.epoch,gate.sequence,done,Machine.deliver]
end Lakeport.Web.Session2
