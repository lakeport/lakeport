import LakeportWeb.Session2.Simulation
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

theorem rendererFailure_allPrepared (property : Prepared (spec : Spec D Msg Meta Ref CE IE E F C) → Prop)
    (error : HostErr) : AllPrepared property (rendererFailure error) := by
  unfold rendererFailure
  split <;> trivial

theorem prepareNoCommit_mirror (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request)
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (cause : NoCommitCause)
    (metadata : Option Meta) (consumed : Bool) :
    AllPrepared (Mirrors spec (.ready old) request)
      (prepareNoCommit spec old records recordsExact consistent idle request.transportSeq cause metadata consumed) := by
  dsimp only [prepareNoCommit]
  split
  · exact rendererFailure_allPrepared _ _
  · rename_i replica ops done
    let coherent := prepareViewChecked_coherent old.machine.replica old.machine.replica.replica.committed
      records recordsExact consistent (old.machine.generation+1) replica ops
      (Nat.le_trans old.writeGenerationBound (Nat.le_succ _)) done
    let write := prepareViewChecked_noCommitBound spec old records recordsExact consistent replica ops done
    exact noCommit_mirror spec old request gate idle cause replica ops
      (coherent.1.trans old.viewCoherent) (coherent.2.1.trans old.hostEpochCoherent) write metadata consumed

theorem prepareDecision_mirror (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request)
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (kind : CallClass)
    (decision : ProducerNeutral.Decision D C Meta Ref) :
    AllPrepared (Mirrors spec (.ready old) request)
      (prepareDecision spec old records recordsExact consistent idle request.transportSeq kind decision) := by
  cases decision with
  | notConsumed reason => trivial
  | consumedNoCommit metadata =>
      exact prepareNoCommit_mirror spec old request gate records recordsExact consistent idle (spec.consumedCause metadata).toNoCommit (some metadata) true
  | accepted domain commands metadata consumed =>
      dsimp only [prepareDecision]
      split
      · exact rendererFailure_allPrepared _ _
      · rename_i replica ops done
        split
        · trivial
        · rename_i images encoded
          let coherent := prepareViewChecked_coherent old.machine.replica (spec.producer.view domain)
            records recordsExact consistent (old.machine.generation+1) replica ops
            (Nat.le_trans old.writeGenerationBound (Nat.le_succ _)) done
          let relation := batch_images spec.assignedImage (spec.profile.bounds kind) (assignedTerms (old.machine.commitId+1) commands) images encoded
          let encodable := images_encodable spec.assignedImage (assignedTerms (old.machine.commitId+1) commands) images relation
          exact committed_mirror spec old request gate idle domain commands replica ops coherent.1
            (coherent.2.1.trans old.hostEpochCoherent) coherent.2.2 encodable metadata consumed images

theorem prepareInput_mirror (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request)
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (input : ProducerNeutral.Input E F Msg) :
    AllPrepared (Mirrors spec (.ready old) request)
      (prepareInput spec old records recordsExact consistent idle request.transportSeq input) := by
  cases readiness : spec.producer.readiness old.machine.domain with
  | acceptExternal =>
      simpa only [prepareInput,readiness] using
        prepareDecision_mirror spec old request gate records recordsExact consistent idle .input
          (spec.producer.prepare old.machine.domain input spec.fuel)
  | drainObserver => simp [prepareInput,readiness,AllPrepared]
  | halted => simp [prepareInput,readiness,AllPrepared]

theorem prepareNamed_mirror (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request) (idle : old.machine.phase = .idle)
    (id : Nat) (bytes : Bytes) :
    AllPrepared (Mirrors spec (.ready old) request)
      (prepareNamed spec old idle request.transportSeq id bytes) := by
  cases readiness : spec.producer.readiness old.machine.domain with
  | acceptExternal =>
      cases decoded : spec.decodeNamed id bytes with
      | error error => simp [prepareNamed,readiness,decoded,AllPrepared]
      | ok message =>
          simpa only [prepareNamed,readiness,decoded] using
            prepareInput_mirror spec old request gate old.machine.replica.replica.textRecords
              old.machine.replica.replica.textExact old.machine.replica.consistent idle (.message message)
  | drainObserver => simp [prepareNamed,readiness,AllPrepared]
  | halted => simp [prepareNamed,readiness,AllPrepared]

theorem prepareDrain_mirror (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request) (idle : old.machine.phase = .idle) :
    AllPrepared (Mirrors spec (.ready old) request) (prepareDrain spec old idle request.transportSeq) := by
  cases readiness : spec.producer.readiness old.machine.domain with
  | acceptExternal => simp [prepareDrain,readiness,AllPrepared]
  | halted => simp [prepareDrain,readiness,AllPrepared]
  | drainObserver =>
      simpa only [prepareDrain,readiness] using
        prepareDecision_mirror spec old request gate old.machine.replica.replica.textRecords
          old.machine.replica.replica.textExact old.machine.replica.consistent idle .drain
          (spec.producer.drain old.machine.domain spec.fuel)

end Lakeport.Web.Session2
