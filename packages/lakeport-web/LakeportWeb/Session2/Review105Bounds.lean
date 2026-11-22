import LakeportWeb.Session2.AppPublic
import LakeportWeb.Session2.AppCapture
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

theorem batch_success_bounds (image : C → Except ε Bytes)
    (bounds : Producer.CommandBytes.BatchBounds) (terms : List C) (bytes : List Bytes)
    (done : encodeBatch image bounds terms = .ok bytes) :
    terms.length ≤ bounds.maxCount ∧ Producer.CommandBytes.byteTotal bytes ≤ bounds.maxTotalBytes := by
  unfold encodeBatch at done
  split at done
  · contradiction
  · rename_i count
    exact ⟨by omega, by
      have law := (items_sound image bounds.maxTotalBytes terms 0 0 bytes (Nat.zero_le _) done).2
      simpa using law⟩

/-- Actual accepted decision, installed held commands, and their exact ordered
    common image; independent of snapshot mode. -/
def OriginBound (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec) (candidate : Prepared spec)
    (decision : ProducerNeutral.Decision D C Meta Ref) (bounds : Producer.CommandBytes.BatchBounds) : Prop :=
  ∃ domain commands metadata consumed images,
    decision = .accepted domain commands metadata consumed ∧
    candidate.next.machine.held = some ⟨old.machine.commitId+1,commands⟩ ∧
    commonImages spec.assignedImage (assignedTerms (old.machine.commitId+1) commands) = .ok images ∧
    commands.length ≤ bounds.maxCount ∧ Producer.CommandBytes.byteTotal images ≤ bounds.maxTotalBytes

theorem decision_origin_bound (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (records : List TextRecord) (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (kind : CallClass)
    (decision : ProducerNeutral.Decision D C Meta Ref) (candidate : Prepared spec) (cid : Nat)
    (committed : candidate.outcome = .committed cid)
    (done : prepareDecision spec old records recordsExact consistent idle seq kind decision = .prepared candidate) :
    OriginBound spec old candidate decision (spec.profile.bounds kind) := by
  cases decision with
  | notConsumed reason => contradiction
  | consumedNoCommit metadata =>
      have cause := consumed_cause_image spec old records recordsExact consistent idle seq kind metadata candidate done
      rw [committed] at cause
      contradiction
  | accepted domain commands metadata consumed =>
      dsimp only [prepareDecision] at done
      split at done
      · unfold rendererFailure at done
        split at done <;> contradiction
      · split at done
        · contradiction
        · rename_i images encoded
          have bounds := batch_success_bounds spec.assignedImage (spec.profile.bounds kind) (assignedTerms (old.machine.commitId+1) commands) images encoded
          have common := commonImages_images spec.assignedImage (assignedTerms (old.machine.commitId+1) commands) images
            (batch_images spec.assignedImage (spec.profile.bounds kind) (assignedTerms (old.machine.commitId+1) commands) images encoded)
          cases done
          exact ⟨domain,commands,metadata,consumed,images,rfl,rfl,common,by simpa using bounds⟩

theorem input_origin_bound (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (records : List TextRecord) (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (input : ProducerNeutral.Input E F Msg)
    (candidate : Prepared spec) (cid : Nat) (committed : candidate.outcome = .committed cid)
    (done : prepareInput spec old records recordsExact consistent idle seq input = .prepared candidate) :
    OriginBound spec old candidate (spec.producer.prepare old.machine.domain input spec.fuel) spec.profile.input := by
  unfold prepareInput at done
  split at done
  · exact decision_origin_bound spec old records recordsExact consistent idle seq .input _ candidate cid committed done
  · contradiction

theorem named_step_origin_bound (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (verdict : EncodeVerdict) (id : Nat) (bytes : Bytes)
    (named : request.payload = .named id bytes) (candidate : Prepared spec) (cid : Nat)
    (installed : step spec (.ready old) request verdict = .installed candidate)
    (committed : candidate.outcome = .committed cid) :
    ∃ message, spec.decodeNamed id bytes = .ok message ∧
      OriginBound spec old candidate (spec.producer.prepare old.machine.domain (.message message) spec.fuel)
        spec.profile.input := by
  obtain ⟨_,message,decoded,idle,done⟩ := named_step_admitted spec old request verdict id bytes named candidate installed
  exact ⟨message,decoded,input_origin_bound spec old _ _ _ idle request.transportSeq _ candidate cid committed done⟩

theorem drain_step_origin_bound (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (verdict : EncodeVerdict) (drain : request.payload = .drain)
    (candidate : Prepared spec) (cid : Nat)
    (installed : step spec (.ready old) request verdict = .installed candidate)
    (committed : candidate.outcome = .committed cid) :
    OriginBound spec old candidate (spec.producer.drain old.machine.domain spec.fuel) spec.profile.drain := by
  obtain ⟨_,idle,done⟩ := drain_step_admitted spec old request verdict drain candidate installed
  exact decision_origin_bound spec old _ _ _ idle request.transportSeq .drain _ candidate cid committed done

theorem capture_prepared_origin_bound (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (serial capturedGen : Nat) (kind : EventKind) (compSeq : Nat)
    (text : String) (origin : Origin) (idle : old.machine.phase = .idle)
    (candidate : Prepared spec) (cid : Nat) (committed : candidate.outcome = .committed cid)
    (done : prepareCapture spec old request serial capturedGen kind compSeq text origin idle = .prepared candidate) :
    ∃ routed, CaptureOrigin spec old request serial capturedGen kind compSeq text origin routed ∧
      OriginBound spec old candidate (spec.producer.prepare old.machine.domain (routedInput routed) spec.fuel)
        spec.profile.input := by
  unfold prepareCapture at done
  split at done
  · split at done
    · split at done
      · contradiction
      · split at done
        · contradiction
        · split at done
          · contradiction
          · have outcome := noCommit_outcome spec old _ _ _ idle request.transportSeq .observationOnly none false candidate done
            rw [committed] at outcome
            contradiction
    · contradiction
  · rename_i nodeId resolved
    try dsimp only at done
    split at done
    · contradiction
    · rename_i admitted admittedDone
      let envelope : Protocol.Envelope :=
        ⟨request.epoch.toCore,request.transportSeq,capturedGen,nodeId,kind,compSeq,text,origin⟩
      let preserved := admitCapture_preserves_text old.machine.replica.replica.mounted
        old.machine.epoch old.machine.phase old.machine.replica.replica.lastValueWriteGen
        old.machine.generation old.machine.replica.replica.textRecords envelope admitted
        old.machine.replica.replica.textExact old.machine.replica.consistent admittedDone
      try dsimp only at done
      split at done
      · have outcome := noCommit_outcome spec old admitted.records preserved.1 preserved.2 idle request.transportSeq
          .observationOnly none false candidate done
        rw [committed] at outcome
        contradiction
      · rename_i routed routeExact
        exact ⟨routed,⟨nodeId,admitted,resolved,admittedDone,routeExact⟩,
          input_origin_bound spec old admitted.records preserved.1 preserved.2 idle request.transportSeq
            (routedInput routed) candidate cid committed done⟩

theorem capture_step_origin_bound (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (verdict : EncodeVerdict) (serial capturedGen : Nat) (kind : EventKind)
    (compSeq : Nat) (text : String) (origin : Origin)
    (capture : request.payload = .capture serial capturedGen kind compSeq text origin)
    (candidate : Prepared spec) (cid : Nat)
    (installed : step spec (.ready old) request verdict = .installed candidate)
    (committed : candidate.outcome = .committed cid) :
    ∃ routed, CaptureOrigin spec old request serial capturedGen kind compSeq text origin routed ∧
      OriginBound spec old candidate (spec.producer.prepare old.machine.domain (routedInput routed) spec.fuel)
        spec.profile.input := by
  have done := step_installed_preparation spec (.ready old) request verdict candidate installed
  dsimp only [prepare] at done
  split at done
  · contradiction
  · split at done
    · contradiction
    · split at done
      · contradiction
      · split at done
        · contradiction
        · simp only [capture] at done
          split at done
          · rename_i idle
            exact capture_prepared_origin_bound spec old request serial capturedGen kind compSeq text origin idle
              candidate cid committed done
          · contradiction
end Lakeport.Web.Session2
