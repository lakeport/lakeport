import LakeportWeb.Session2.StepPreparation
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

def PreparedFields (spec : Spec D Msg Meta Ref CE IE E F C) (origin : AppCommit) (requestSeq : Nat) (epoch : Lakeport.Epoch) (candidate : Prepared spec) : Prop :=
  candidate.readiness = spec.producer.readiness candidate.next.machine.domain ∧ candidate.next.genesisAppCommit = origin ∧
    candidate.requestSeq = requestSeq ∧ candidate.next.machine.epoch = epoch

theorem prepareNoCommit_fields (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request)
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (cause : NoCommitCause)
    (metadata : Option Meta) (consumed : Bool) :
    AllPrepared (PreparedFields spec old.genesisAppCommit request.transportSeq old.machine.epoch)
      (prepareNoCommit spec old records recordsExact consistent idle request.transportSeq cause metadata consumed) := by
  dsimp only [prepareNoCommit]
  split
  · exact rendererFailure_allPrepared _ _
  · rename_i replica ops done
    cases ops <;> exact ⟨rfl,rfl,rfl,rfl⟩

theorem prepareDecision_fields (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request)
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (kind : CallClass)
    (decision : ProducerNeutral.Decision D C Meta Ref) :
    AllPrepared (PreparedFields spec old.genesisAppCommit request.transportSeq old.machine.epoch)
      (prepareDecision spec old records recordsExact consistent idle request.transportSeq kind decision) := by
  cases decision with
  | notConsumed reason => trivial
  | consumedNoCommit metadata =>
      exact prepareNoCommit_fields spec old request gate records recordsExact consistent idle
        (spec.consumedCause metadata).toNoCommit (some metadata) true
  | accepted domain commands metadata consumed =>
      dsimp only [prepareDecision]
      split
      · exact rendererFailure_allPrepared _ _
      · rename_i replica ops done
        split
        · trivial
        · rename_i images encoded
          exact ⟨rfl,rfl,rfl,rfl⟩

theorem prepareInput_fields (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request)
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (input : ProducerNeutral.Input E F Msg) :
    AllPrepared (PreparedFields spec old.genesisAppCommit request.transportSeq old.machine.epoch)
      (prepareInput spec old records recordsExact consistent idle request.transportSeq input) := by
  cases readiness : spec.producer.readiness old.machine.domain with
  | acceptExternal =>
      simpa only [prepareInput,readiness] using
        prepareDecision_fields spec old request gate records recordsExact consistent idle .input
          (spec.producer.prepare old.machine.domain input spec.fuel)
  | drainObserver => simp [prepareInput,readiness,AllPrepared]
  | halted => simp [prepareInput,readiness,AllPrepared]

theorem prepareNamed_fields (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request) (idle : old.machine.phase = .idle)
    (id : Nat) (bytes : Bytes) :
    AllPrepared (PreparedFields spec old.genesisAppCommit request.transportSeq old.machine.epoch)
      (prepareNamed spec old idle request.transportSeq id bytes) := by
  cases readiness : spec.producer.readiness old.machine.domain with
  | acceptExternal =>
      cases decoded : spec.decodeNamed id bytes with
      | error error => simp [prepareNamed,readiness,decoded,AllPrepared]
      | ok message =>
          simpa only [prepareNamed,readiness,decoded] using
            prepareInput_fields spec old request gate old.machine.replica.replica.textRecords
              old.machine.replica.replica.textExact old.machine.replica.consistent idle (.message message)
  | drainObserver => simp [prepareNamed,readiness,AllPrepared]
  | halted => simp [prepareNamed,readiness,AllPrepared]

theorem prepareDrain_fields (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request) (idle : old.machine.phase = .idle) :
    AllPrepared (PreparedFields spec old.genesisAppCommit request.transportSeq old.machine.epoch) (prepareDrain spec old idle request.transportSeq) := by
  cases readiness : spec.producer.readiness old.machine.domain with
  | acceptExternal => simp [prepareDrain,readiness,AllPrepared]
  | halted => simp [prepareDrain,readiness,AllPrepared]
  | drainObserver =>
      simpa only [prepareDrain,readiness] using
        prepareDecision_fields spec old request gate old.machine.replica.replica.textRecords
          old.machine.replica.replica.textExact old.machine.replica.consistent idle .drain
          (spec.producer.drain old.machine.domain spec.fuel)

theorem prepareElementCapture_fields (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request)
    (serial capturedGen : Nat) (event : ViewApi.ElementEvent)
    (idle : old.machine.phase = .idle) :
    AllPrepared (PreparedFields spec old.genesisAppCommit request.transportSeq old.machine.epoch)
      (prepareElementCapture spec old request serial capturedGen event idle) := by
  unfold prepareElementCapture
  split
  · trivial
  · split
    · trivial
    · exact prepareInput_fields spec old request gate old.machine.replica.replica.textRecords
        old.machine.replica.replica.textExact old.machine.replica.consistent idle _

theorem prepareCapture_fields (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request)
    (serial capturedGen : Nat) (kind : EventKind) (compSeq : Nat) (text : String) (origin : Origin)
    (idle : old.machine.phase = .idle) :
    AllPrepared (PreparedFields spec old.genesisAppCommit request.transportSeq old.machine.epoch)
      (prepareCapture spec old request serial capturedGen kind compSeq text origin idle) := by
  unfold prepareCapture
  split
  · split
    · split
      · trivial
      · split
        · trivial
        · split
          · trivial
          · exact prepareNoCommit_fields spec old request gate old.machine.replica.replica.textRecords
              old.machine.replica.replica.textExact old.machine.replica.consistent idle .observationOnly none false
    · trivial
  · rename_i nodeId resolved
    try dsimp only
    split
    · trivial
    · rename_i admitted done
      let envelope : Protocol.Envelope :=
        ⟨request.epoch.toCore,request.transportSeq,capturedGen,nodeId,kind,compSeq,text,origin⟩
      let preserved := admitCapture_preserves_text old.machine.replica.replica.mounted
        old.machine.epoch old.machine.phase old.machine.replica.replica.lastValueWriteGen
        old.machine.generation old.machine.replica.replica.textRecords envelope admitted
        old.machine.replica.replica.textExact old.machine.replica.consistent done
      try dsimp only
      split
      · exact prepareNoCommit_fields spec old request gate admitted.records preserved.1 preserved.2 idle
          .observationOnly none false
      · exact prepareInput_fields spec old request gate admitted.records preserved.1 preserved.2 idle _

theorem heldAck_fields (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (held : Held C) (heldExact : old.machine.held = some held)
    (commit : held.commitId = old.machine.commitId) (seq : Nat) :
    AllPrepared (PreparedFields spec old.genesisAppCommit seq old.machine.epoch) (prepareHeldAck spec old held commit seq) := by
  unfold prepareHeldAck
  split
  · trivial
  · exact ⟨rfl,rfl,rfl,rfl⟩

theorem emptyAck_fields (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (heldEmpty : old.machine.held = none) (seq : Nat) :
    PreparedFields spec old.genesisAppCommit seq old.machine.epoch
      (prepared spec (acknowledgedEmptyReady spec old) (.presented old.machine.commitId) [] [] none false seq []) := ⟨rfl,rfl,rfl,rfl⟩

theorem prepareAck_fields (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request) (generation commit : Nat)
    (requestAck : request.payload = .ack generation commit) :
    AllPrepared (PreparedFields spec old.genesisAppCommit request.transportSeq old.machine.epoch)
      (prepareAck spec old request.transportSeq generation commit) := by
  cases phase : old.machine.phase with
  | idle => simp [prepareAck,phase,AllPrepared]
  | retired => simp [prepareAck,phase,AllPrepared]
  | awaitAck expected =>
      simp only [prepareAck,phase]
      split
      · trivial
      · rename_i validGeneration
        split
        · trivial
        · rename_i validCommit
          split
          · trivial
          · rename_i held heldExact
            split
            · trivial
            · rename_i validHeld
              exact heldAck_fields spec old held heldExact
                (old.machineInvariant.2.1 held heldExact).1 request.transportSeq
  | awaitRemountAck expected =>
      simp only [prepareAck,phase]
      split
      · trivial
      · rename_i validGeneration
        split
        · trivial
        · rename_i validCommit
          split
          · rename_i heldExact
            exact emptyAck_fields spec old heldExact request.transportSeq
          · rename_i held heldExact
            split
            · trivial
            · rename_i validHeld
              exact heldAck_fields spec old held heldExact
                (old.machineInvariant.2.1 held heldExact).1 request.transportSeq
theorem preparePending_fields (spec : Spec D Msg Meta Ref CE IE E F C) (pending : Pending spec)
    (request : Request) :
    AllPrepared (PreparedFields spec (spec.appCommit pending.genesis) request.transportSeq pending.epoch.toCore) (preparePending spec pending request) := by
  unfold preparePending
  split
  · trivial
  · rename_i epoch
    split
    · trivial
    · rename_i sequence
      split
      · trivial
      · cases payload : request.payload <;> simp only [payload]
        case «initialize» =>
          split
          · exact rendererFailure_allPrepared _ _
          · rename_i replica ops done
            exact ⟨rfl,rfl,rfl,rfl⟩
        all_goals trivial
theorem prepareRetire_fields (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec) (seq : Nat) :
    AllPrepared (PreparedFields spec old.genesisAppCommit seq old.machine.epoch) (prepareRetire spec old seq) := by
  exact ⟨rfl,rfl,rfl,rfl⟩

theorem prepareRemount_fields (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec) (seq : Nat) :
    AllPrepared (PreparedFields spec old.genesisAppCommit seq old.machine.epoch) (prepareRemount spec old seq) := by
  unfold prepareRemount
  split
  · exact rendererFailure_allPrepared _ _
  · exact ⟨rfl,rfl,rfl,rfl⟩

theorem prepareRecovery_fields (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec) (seq generation : Nat) :
    AllPrepared (PreparedFields spec old.genesisAppCommit seq old.machine.epoch) (prepareRecovery spec old seq generation) := by
  unfold prepareRecovery
  split
  · trivial
  · split
    · trivial
    · exact prepareRemount_fields spec old seq

theorem preparePresentationFailed_fields (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec) (seq generation : Nat) :
    AllPrepared (PreparedFields spec old.genesisAppCommit seq old.machine.epoch) (preparePresentationFailed spec old seq generation) := by
  cases phase : old.machine.phase with
  | idle => simp [preparePresentationFailed,phase,AllPrepared]
  | retired => simp [preparePresentationFailed,phase,AllPrepared]
  | awaitAck expected =>
      simp only [preparePresentationFailed,phase]
      split
      · trivial
      · exact prepareRemount_fields spec old seq
  | awaitRemountAck expected =>
      simp only [preparePresentationFailed,phase]
      split
      · trivial
      · exact prepareRetire_fields spec old seq
theorem prepareReady_fields (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec) (request : Request) :
    AllPrepared (PreparedFields spec old.genesisAppCommit request.transportSeq old.machine.epoch) (prepare spec (.ready old) request) := by
  dsimp only [prepare]
  split
  · trivial
  · rename_i live
    split
    · trivial
    · rename_i epoch
      split
      · trivial
      · rename_i sequence
        split
        · trivial
        · let gate : EnvelopeGate old.machine request :=
            ⟨by simpa using live,by simpa using epoch,by simpa using sequence⟩
          cases payload : request.payload with
          | «initialize» => simp [payload,AllPrepared]
          | ack generation commit =>
              simpa only [payload] using prepareAck_fields spec old request gate generation commit payload
          | retire =>
              simp only [payload]
              exact prepareRetire_fields spec old request.transportSeq
          | recoverHostInvariant generation =>
              simpa only [payload] using prepareRecovery_fields spec old request.transportSeq generation
          | presentationFailed generation =>
              simpa only [payload] using preparePresentationFailed_fields spec old request.transportSeq generation
          | elementCapture serial capturedGen event =>
              simp only [payload]
              split
              · rename_i idle
                exact prepareElementCapture_fields spec old request gate serial capturedGen event idle
              · trivial
          | capture serial capturedGen kind compSeq text origin =>
              simp only [payload]
              split
              · rename_i idle
                exact prepareCapture_fields spec old request gate serial capturedGen kind compSeq text origin idle
              · trivial
          | named id bytes =>
              simp only [payload]
              split
              · rename_i idle
                exact prepareNamed_fields spec old request gate idle id bytes
              · trivial
          | drain =>
              simp only [payload]
              split
              · rename_i idle
                exact prepareDrain_fields spec old request gate idle
              · trivial


def stateEpoch : State spec → Lakeport.Epoch
  | .pending pending => pending.epoch.toCore
  | .ready old => old.machine.epoch

def stateOrigin (spec : Spec D Msg Meta Ref CE IE E F C) : State spec → AppCommit
  | .pending pending => spec.appCommit pending.genesis
  | .ready old => old.genesisAppCommit

theorem prepare_fields (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec) (request : Request) :
    AllPrepared (PreparedFields spec (stateOrigin spec prior) request.transportSeq (stateEpoch prior)) (prepare spec prior request) := by
  cases prior with
  | pending pending => exact preparePending_fields spec pending request
  | ready old => exact prepareReady_fields spec old request

theorem prepare_readiness (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec) (request : Request)
    (candidate : Prepared spec) (done : prepare spec prior request = .prepared candidate) :
    candidate.readiness = spec.producer.readiness candidate.next.machine.domain := by
  have fields := prepare_fields spec prior request
  simp only [done,AllPrepared] at fields
  exact fields.1

theorem step_readiness (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec) (request : Request)
    (verdict : EncodeVerdict) (candidate : Prepared spec)
    (installed : step spec prior request verdict = .installed candidate) :
    candidate.readiness = spec.producer.readiness candidate.next.machine.domain :=
  prepare_readiness spec prior request candidate (step_installed_preparation spec prior request verdict candidate installed)

theorem prepare_ready_genesis (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec) (request : Request)
    (candidate : Prepared spec) (done : prepare spec (.ready old) request = .prepared candidate) :
    candidate.next.genesisAppCommit = old.genesisAppCommit := by
  have fields := prepare_fields spec (.ready old) request
  simp only [done,AllPrepared] at fields
  exact fields.2.1

theorem step_ready_genesis (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec) (request : Request)
    (verdict : EncodeVerdict) (candidate : Prepared spec)
    (installed : step spec (.ready old) request verdict = .installed candidate) :
    candidate.next.genesisAppCommit = old.genesisAppCommit :=
  prepare_ready_genesis spec old request candidate (step_installed_preparation spec (.ready old) request verdict candidate installed)

theorem prepare_requestSeq (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec) (request : Request)
    (candidate : Prepared spec) (done : prepare spec prior request = .prepared candidate) :
    candidate.requestSeq = request.transportSeq := by
  have fields := prepare_fields spec prior request
  simp only [done,AllPrepared] at fields
  exact fields.2.2.1

theorem step_requestSeq (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec) (request : Request)
    (verdict : EncodeVerdict) (candidate : Prepared spec)
    (installed : step spec prior request verdict = .installed candidate) : candidate.requestSeq = request.transportSeq :=
  prepare_requestSeq spec prior request candidate (step_installed_preparation spec prior request verdict candidate installed)

theorem prepare_epoch_gate (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec) (request : Request)
    (candidate : Prepared spec) (done : prepare spec prior request = .prepared candidate) :
    request.epoch.toCore = stateEpoch prior := by
  cases prior with
  | pending pending =>
      dsimp only [prepare,preparePending] at done
      split at done
      · contradiction
      · rename_i epoch
        simpa [stateEpoch] using epoch
  | ready old =>
      dsimp only [prepare] at done
      split at done
      · contradiction
      · split at done
        · contradiction
        · rename_i epoch
          simpa [stateEpoch] using epoch

theorem step_epoch (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec) (request : Request)
    (verdict : EncodeVerdict) (candidate : Prepared spec)
    (installed : step spec prior request verdict = .installed candidate) :
    candidate.next.machine.epoch = request.epoch.toCore := by
  have done := step_installed_preparation spec prior request verdict candidate installed
  have fields := prepare_fields spec prior request
  simp only [done,AllPrepared] at fields
  exact fields.2.2.2.trans (prepare_epoch_gate spec prior request candidate done).symm

/-- Binding to the ORIGINAL public call, beyond self-consistent candidate metadata. -/
theorem step_committed_snapshot_original (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (request : Request) (verdict : EncodeVerdict) (candidate : Prepared spec) (commit : Nat)
    (mode : spec.mode = .coordinator)
    (installed : step spec prior request verdict = .installed candidate)
    (committed : candidate.outcome = .committed commit) :
    ∃ snapshot held,
      candidate.snapshot = some snapshot ∧ candidate.next.machine.held = some held ∧ held.commitId = commit ∧
      commonImages spec.assignedImage (assignedTerms held.commitId held.commands) = .ok snapshot.images ∧
      snapshot.binding = ⟨request.epoch,request.transportSeq,candidate.next.machine.generation,commit,
        spec.appCommit candidate.next.machine.domain,held.commands.length,Producer.CommandBytes.byteTotal snapshot.images⟩ := by
  obtain ⟨snapshot,held,someSnapshot,heldExact,commitExact,encoded,binding⟩ :=
    step_committed_snapshot spec prior request verdict candidate commit mode installed committed
  refine ⟨snapshot,held,someSnapshot,heldExact,commitExact,encoded,?_⟩
  rw [step_requestSeq spec prior request verdict candidate installed,step_epoch spec prior request verdict candidate installed] at binding
  simpa only [Wire.Request.HostEpoch.ofCore,Wire.Request.HostEpoch.toCore] using binding
end Lakeport.Web.Session2
