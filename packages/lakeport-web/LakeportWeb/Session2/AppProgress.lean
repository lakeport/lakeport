import LakeportWeb.Session2.AppConsumption
import LakeportWeb.Session2.ActualFields
namespace Lakeport.Web.Session2.App
open Lakeport.App Producer Signals DataCodec Host Host.Protocol Host.Renderer
section
variable {s : Schema} {plan : RuntimePlan s} {companion : Companion s plan}
  {mounted : CommandBytes.Mounted s} {descriptor : Bytes} {profile : Profile} {fuel : Nat} {mode : Mode}
local notation "configured" => specification s plan companion mounted descriptor profile fuel mode

theorem installed_report_readiness (prior : State configured) (request : Request) (verdict : EncodeVerdict)
    (candidate : Prepared configured) (installed : step configured prior request verdict = .installed candidate)
    (report : Report plan) (image : installedReport configured candidate = some report) :
    candidate.readiness = AppAdapter.readiness report.state := by
  unfold installedReport at image
  cases metadata : candidate.app with
  | none => simp [metadata] at image
  | some value =>
      simp only [metadata,Option.map_some,Option.some.injEq] at image
      subst report
      exact step_readiness configured prior request verdict candidate installed

/-- Only successful installed drains decrease rank. A rejected unencodable head
    receives no fairness or eventual-progress claim. -/
theorem drain_step_progress (old : Ready configured) (request : Request) (verdict : EncodeVerdict)
    (payload : request.payload = .drain)
    (ready : (configured).producer.readiness old.machine.domain = .drainObserver)
    (candidate : Prepared configured)
    (installed : step configured (.ready old) request verdict = .installed candidate) :
    queueRank s candidate.next.machine.domain < queueRank s old.machine.domain := by
  obtain ⟨idle,attempt⟩ := drain_step_attempt configured old request verdict payload ready candidate installed
  change prepareDecision configured old old.machine.replica.replica.textRecords old.machine.replica.replica.textExact
    old.machine.replica.consistent idle request.transportSeq .drain
    (AppAdapter.adapt old.machine.domain (Producer.prepare s plan companion old.machine.domain .drain fuel)) = .prepared candidate at attempt
  cases domainReady : old.machine.domain.ready with
  | acceptExternal => simp [specification,AppAdapter.interface,AppAdapter.readiness,domainReady] at ready
  | halted => simp [specification,AppAdapter.interface,AppAdapter.readiness,domainReady] at ready
  | drainObserver =>
      obtain ⟨proposal,prepared⟩ := prepareQueued_ready s plan old.machine.domain fuel domainReady
      have kind := prepareQueued_kind s plan old.machine.domain fuel proposal prepared
      simp only [Producer.prepare,domainReady,prepared,Producer.classify] at attempt
      have image := accepted_image configured old old.machine.replica.replica.textRecords
        old.machine.replica.replica.textExact old.machine.replica.consistent idle request.transportSeq .drain
        proposal.prepared.state proposal.prepared.commands
        ⟨acceptedDisposition proposal.kind,proposal.diagnostic⟩ (proposal.kind == .external) candidate attempt
      rw [image.1]
      exact proposal.queueProgress kind

theorem drain_step_administrative (old : Ready configured) (request : Request) (verdict : EncodeVerdict)
    (payload : request.payload = .drain)
    (ready : (configured).producer.readiness old.machine.domain = .drainObserver)
    (candidate : Prepared configured)
    (installed : step configured (.ready old) request verdict = .installed candidate)
    (proposal : Proposal s plan old.machine.domain)
    (actual : Producer.prepare s plan companion old.machine.domain .drain fuel = .accepted proposal)
    (admin : proposal.kind = .adminConsumed ∨ proposal.kind = .skipped) :
    candidate.outcome = .committed (old.machine.commitId+1) ∧
      candidate.next.machine.domain.commitId.value = old.machine.domain.commitId.value+1 ∧
      candidate.next.machine.held = some ⟨old.machine.commitId+1,[]⟩ ∧ candidate.inputConsumed = false := by
  obtain ⟨idle,attempt⟩ := drain_step_attempt configured old request verdict payload ready candidate installed
  change prepareDecision configured old old.machine.replica.replica.textRecords old.machine.replica.replica.textExact
    old.machine.replica.consistent idle request.transportSeq .drain
    (AppAdapter.adapt old.machine.domain (Producer.prepare s plan companion old.machine.domain .drain fuel)) = .prepared candidate at attempt
  rw [actual] at attempt
  have image := accepted_image configured old old.machine.replica.replica.textRecords
    old.machine.replica.replica.textExact old.machine.replica.consistent idle request.transportSeq .drain
    proposal.prepared.state proposal.prepared.commands
    ⟨acceptedDisposition proposal.kind,proposal.diagnostic⟩ (proposal.kind == .external) candidate attempt
  have outcome := accepted_outcome configured old old.machine.replica.replica.textRecords
    old.machine.replica.replica.textExact old.machine.replica.consistent idle request.transportSeq .drain
    proposal.prepared.state proposal.prepared.commands
    ⟨acceptedDisposition proposal.kind,proposal.diagnostic⟩ (proposal.kind == .external) candidate attempt
  obtain ⟨head,tail,queue,state,commands⟩ := proposal.administrative admin
  refine ⟨outcome,?_,?_,?_⟩
  · rw [image.1]; exact proposal.commitStep
  · simpa [commands] using image.2.2.2
  · have consumption := image.2.2.1
    rcases admin with kind | kind <;> rw [kind] at consumption <;> exact consumption
end
end Lakeport.Web.Session2.App
