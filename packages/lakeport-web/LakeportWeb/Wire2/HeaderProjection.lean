import LakeportWeb.Wire2.SnapshotProjection
namespace Lakeport.Web.Wire2.Model
open Lakeport Host Host.Protocol Host.Renderer

structure SummaryView where
  commitId : Nat
  count : Nat
  deriving Repr, DecidableEq
structure HeaderView where
  outcome : Machine.Outcome
  epoch : Wire.Request.HostEpoch Nat
  generation : Nat
  hostDeliveryCommit : Nat
  nextTransportSeq : Nat
  phase : Host.Protocol.Phase
  releasedThrough : Nat
  held : Option SummaryView
  undispatched : Option SummaryView
  inputConsumed : Bool
  readiness : ProducerNeutral.Readiness
  deriving Repr, DecidableEq

def wideNoCommit : Reply2.Structural.NoCommit → NoCommitCause
  | .denied => .denied | .noHandler => .noHandler | .observationOnly => .observationOnly

def wideOutcome (value : Reply2.Structural.Outcome) (commit generation : Nat) : Machine.Outcome :=
  match value with
  | .noCommit cause => .noCommit (wideNoCommit cause)
  | .committed => .committed commit | .presented => .presented commit
  | .remounting => .remounting generation | .retired => .retired

def widePhase (value : Reply2.Structural.Phase) (generation : Nat) : Host.Protocol.Phase :=
  match value with
  | .idle => .idle | .awaitAck => .awaitAck generation
  | .awaitRemountAck => .awaitRemountAck generation | .retired => .retired

def wideReadiness : Reply2.Structural.Readiness → ProducerNeutral.Readiness
  | .acceptExternal => .acceptExternal | .drainObserver => .drainObserver | .halted => .halted

def wideSummary (value : Reply2.Structural.Summary) : SummaryView := ⟨value.commitId.toNat,value.count.toNat⟩

def wideHeader (header : Reply2.Structural.Header) : HeaderView :=
  ⟨wideOutcome header.outcome header.hostDeliveryCommit.toNat header.generation.toNat,
    header.epoch.map UInt32.toNat,header.generation.toNat,header.hostDeliveryCommit.toNat,
    header.nextTransportSeq.toNat,widePhase header.phase header.generation.toNat,header.releasedThrough.toNat,
    header.held.map wideSummary,header.undispatched.map wideSummary,header.inputConsumed,wideReadiness header.readiness⟩

def headerView (candidate : Session2.Prepared spec) : HeaderView :=
  let s := candidate.next.machine
  ⟨candidate.outcome,Wire.Request.HostEpoch.ofCore s.epoch,s.generation,s.commitId,s.nextTransportSeq,
    s.phase,s.releasedThrough,s.held.map (fun held => ⟨held.commitId,held.commands.length⟩),
    s.undispatched.map (fun held => ⟨held.commitId,held.count⟩),candidate.inputConsumed,candidate.readiness⟩

theorem wide_noCommit (value : NoCommitCause) : wideNoCommit (noCommit value) = value := by cases value <;> rfl
theorem wide_readiness (value : ProducerNeutral.Readiness) : wideReadiness (readiness value) = value := by cases value <;> rfl

theorem outcome_exact (value : Machine.Outcome) (commit generation : Nat) (phase : Host.Protocol.Phase)
    (image : Reply2.Structural.Outcome) (done : outcome value commit generation phase = .ok image) :
    wideOutcome image commit generation = value := by
  cases value with
  | noCommit cause => cases done; simp [wideOutcome,wide_noCommit]
  | committed cid | presented cid | remounting cid =>
      simp only [outcome] at done
      split at done
      · cases done; simp_all [wideOutcome]
      · contradiction
  | retired =>
      simp only [outcome] at done
      split at done
      · cases done; rfl
      · contradiction
  | transportRejected reason | rendererResourceRejected reason | replyTooLarge => contradiction

theorem ready_phase_exact (ready : Session2.Ready spec) :
    widePhase (phase ready.machine.phase) ready.machine.generation = ready.machine.phase := by
  have invariant := ready.machineInvariant.2.2.1
  cases value : ready.machine.phase with
  | idle => simp [value,phase,widePhase]
  | retired => simp [value,phase,widePhase]
  | awaitAck generation =>
      simp only [value] at invariant
      simp [value,phase,widePhase,invariant.1]
  | awaitRemountAck generation =>
      simp only [value] at invariant
      simp [value,phase,widePhase,invariant]

def heldSummary : Option (Held C) → Except Error (Option Reply2.Structural.Summary)
  | none => pure none
  | some held => do pure (some (← summary held.commitId held.commands.length))
def undispatchedSummary : Option UndispatchedSummary → Except Error (Option Reply2.Structural.Summary)
  | none => pure none
  | some held => do pure (some (← summary held.commitId held.count))

theorem summary_exact (commit count : Nat) (image : Reply2.Structural.Summary)
    (done : summary commit count = .ok image) : wideSummary image = ⟨commit,count⟩ := by
  unfold summary at done
  obtain ⟨cid,cidDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
  obtain ⟨length,lengthDone,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  change Except.ok (Reply2.Structural.Summary.mk cid length) = .ok image at finished
  cases finished
  simp [wideSummary,narrow_exact _ _ cidDone,narrow_exact _ _ lengthDone]

theorem heldSummary_exact (source : Option (Held C)) (image : Option Reply2.Structural.Summary)
    (done : heldSummary source = .ok image) :
    image.map wideSummary = source.map (fun held => ⟨held.commitId,held.commands.length⟩) := by
  cases source with
  | none => cases done; rfl
  | some value =>
      obtain ⟨summaryImage,projected,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp done
      change Except.ok (some summaryImage) = .ok image at finished
      cases finished
      simp [summary_exact value.commitId value.commands.length summaryImage projected]

theorem undispatchedSummary_exact (source : Option UndispatchedSummary) (image : Option Reply2.Structural.Summary)
    (done : undispatchedSummary source = .ok image) :
    image.map wideSummary = source.map (fun held => ⟨held.commitId,held.count⟩) := by
  cases source with
  | none => cases done; rfl
  | some value =>
      obtain ⟨summaryImage,projected,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp done
      change Except.ok (some summaryImage) = .ok image at finished
      cases finished
      simp [summary_exact value.commitId value.count summaryImage projected]

theorem header_factored (candidate : Session2.Prepared spec) : header candidate = (do
    let s := candidate.next.machine
    let outcome ← outcome candidate.outcome s.commitId s.generation s.phase
    let epoch ← epoch (Wire.Request.HostEpoch.ofCore s.epoch)
    let generation ← narrow s.generation
    let cid ← narrow s.commitId
    let seq ← narrow s.nextTransportSeq
    let released ← narrow s.releasedThrough
    let held ← heldSummary s.held
    let undispatched ← undispatchedSummary s.undispatched
    pure ⟨outcome,epoch,generation,cid,seq,phase s.phase,released,held,undispatched,
      candidate.inputConsumed,readiness candidate.readiness⟩) := by
  cases heldEq : candidate.next.machine.held <;> cases undispatchedEq : candidate.next.machine.undispatched <;>
    simp [header,heldSummary,undispatchedSummary,heldEq,undispatchedEq,bind_assoc]

theorem header_exact (candidate : Session2.Prepared spec) (image : Reply2.Structural.Header)
    (done : header candidate = .ok image) : wideHeader image = headerView candidate := by
  rw [header_factored candidate] at done
  dsimp only at done
  obtain ⟨outcomeImage,outcomeDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
  obtain ⟨epochImage,epochDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  obtain ⟨generation,generationDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  obtain ⟨cid,cidDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  obtain ⟨seq,seqDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  obtain ⟨released,releasedDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  obtain ⟨held,heldDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  obtain ⟨undispatched,undispatchedDone,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  change Except.ok (Reply2.Structural.Header.mk outcomeImage epochImage generation cid seq (phase candidate.next.machine.phase)
    released held undispatched candidate.inputConsumed (readiness candidate.readiness)) = .ok image at finished
  cases finished
  simp only [wideHeader,headerView]
  rw [narrow_exact _ _ generationDone,narrow_exact _ _ cidDone,narrow_exact _ _ seqDone,
    narrow_exact _ _ releasedDone,epoch_exact _ _ epochDone,heldSummary_exact _ _ heldDone,
    undispatchedSummary_exact _ _ undispatchedDone,outcome_exact _ _ _ _ _ outcomeDone,
    ready_phase_exact candidate.next,wide_readiness]
end Lakeport.Web.Wire2.Model
