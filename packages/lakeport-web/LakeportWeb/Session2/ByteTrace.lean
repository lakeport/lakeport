import LakeportWeb.Session2.BytePublic
import LakeportWeb.Session2.TracePositions
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

/-- Actual public ACK bytes, derived without a supplied Images relation. -/
theorem step_presented_images (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (request : Request) (verdict : EncodeVerdict) (candidate : Prepared spec) (commit : Nat)
    (installed : step spec prior request verdict = .installed candidate)
    (presented : candidate.outcome = .presented commit) :
    ∃ old : Ready spec, prior = .ready old ∧ ∃ images,
      commonImages spec.assignedImage (assignedTerms old.machine.commitId (heldTerms old.machine)) = .ok images ∧
      candidate.presented = stampedImages commit images := by
  have safe := (step_installed_bytes spec prior request verdict candidate installed).2.1
  simpa [PublicImages,presented] using safe

/-- Actual coordinator committed snapshots bind the installed held batch,
    including empty commands, to request/host/app coordinates. -/
theorem step_committed_snapshot (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (request : Request) (verdict : EncodeVerdict) (candidate : Prepared spec) (commit : Nat)
    (mode : spec.mode = .coordinator)
    (installed : step spec prior request verdict = .installed candidate)
    (committed : candidate.outcome = .committed commit) :
    ∃ snapshot held,
      candidate.snapshot = some snapshot ∧ candidate.next.machine.held = some held ∧ held.commitId = commit ∧
      commonImages spec.assignedImage (assignedTerms held.commitId held.commands) = .ok snapshot.images ∧
      snapshot.binding = ⟨Wire.Request.HostEpoch.ofCore candidate.next.machine.epoch,
        candidate.requestSeq,candidate.next.machine.generation,commit,spec.appCommit candidate.next.machine.domain,
        held.commands.length,Producer.CommandBytes.byteTotal snapshot.images⟩ := by
  have safe := (step_installed_bytes spec prior request verdict candidate installed).2.2
  simpa [SnapshotImages,mode,committed] using safe

theorem step_public_snapshot_absent (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (request : Request) (verdict : EncodeVerdict) (candidate : Prepared spec)
    (mode : spec.mode = .publicOnly)
    (installed : step spec prior request verdict = .installed candidate) : candidate.snapshot = none := by
  have safe := (step_installed_bytes spec prior request verdict candidate installed).2.2
  simpa [SnapshotImages,mode] using safe

/-- Byte correspondence holds at every actual installed occurrence, preserving
    its original prior and invocation rather than assuming a filtered trace. -/
theorem runCalls_byteSafe (spec : Spec D Msg Meta Ref CE IE E F C) (initial : State spec)
    (position : Nat) (calls : List Invocation) (occurrence : Occurrence spec)
    (member : occurrence ∈ (runCalls spec initial position calls).2)
    (candidate : Prepared spec) (installed : occurrence.delivery = .installed candidate) :
    ByteSafe spec occurrence.prior candidate := by
  induction calls generalizing initial position with
  | nil => simp [runCalls] at member
  | cons call rest ih =>
      simp only [runCalls,List.mem_cons] at member
      cases member with
      | inl head =>
          subst occurrence
          exact (step_installed_bytes spec initial call.request call.verdict candidate installed).2
      | inr tail => exact ih (step spec initial call.request call.verdict).state (position+1) tail
end Lakeport.Web.Session2
