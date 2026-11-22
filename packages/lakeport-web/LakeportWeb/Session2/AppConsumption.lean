import LakeportWeb.Session2.ExternalKind
namespace Lakeport.Web.Session2.App
open Lakeport.App Producer Signals DataCodec Host Host.Protocol Host.Renderer
section
variable {s : Schema} {plan : RuntimePlan s} {companion : Companion s plan}
  {mounted : CommandBytes.Mounted s} {descriptor : Bytes} {profile : Profile} {fuel : Nat} {mode : Mode}
local notation "configured" => specification s plan companion mounted descriptor profile fuel mode

theorem input_prepared_consumed (old : Ready configured)
    (records : List TextRecord) (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (input : ProducerNeutral.Input Term Term AppAdapter.Message)
    (candidate : Prepared configured)
    (done : prepareInput configured old records recordsExact consistent idle seq input = .prepared candidate) :
    candidate.inputConsumed = true := by
  cases readiness : (configured).producer.readiness old.machine.domain with
  | drainObserver => simp [prepareInput,readiness] at done
  | halted => simp [prepareInput,readiness] at done
  | acceptExternal =>
      have domainReady : old.machine.domain.ready = .acceptExternal := by
        cases ready : old.machine.domain.ready <;>
          simp [specification,AppAdapter.interface,AppAdapter.readiness,ready] at readiness ⊢
      simp only [prepareInput,readiness] at done
      change prepareDecision configured old records recordsExact consistent idle seq .input
        (AppAdapter.adapt old.machine.domain (Producer.prepare s plan companion old.machine.domain (AppAdapter.inputRequest input) fuel)) = .prepared candidate at done
      cases outcome : Producer.prepare s plan companion old.machine.domain (AppAdapter.inputRequest input) fuel with
      | notConsumed reason => simp [outcome,AppAdapter.adapt,prepareDecision] at done
      | accepted proposal =>
          rw [outcome] at done
          have kind := input_accepted_kind companion old.machine.domain domainReady input fuel proposal outcome
          have image := accepted_image configured old records recordsExact consistent idle seq .input
            proposal.prepared.state proposal.prepared.commands
            ⟨acceptedDisposition proposal.kind,proposal.diagnostic⟩ (proposal.kind == .external) candidate done
          simpa [kind] using image.2.2.1
      | consumedReject diagnostic =>
          rw [outcome] at done
          exact (noCommit_image configured old records recordsExact consistent idle seq .denied
            (some (⟨.rejected,some diagnostic⟩ : AppAdapter.Metadata)) true candidate done).2.2.1

theorem named_step_consumed (old : Ready configured) (request : Request) (verdict : EncodeVerdict)
    (id : Nat) (bytes : Bytes) (message : AppAdapter.Message) (payload : request.payload = .named id bytes)
    (ready : (configured).producer.readiness old.machine.domain = .acceptExternal)
    (decoded : (configured).decodeNamed id bytes = .ok message) (candidate : Prepared configured)
    (installed : step configured (.ready old) request verdict = .installed candidate) : candidate.inputConsumed = true := by
  obtain ⟨idle,attempt⟩ := named_step_attempt configured old request verdict id bytes message payload ready decoded candidate installed
  apply input_prepared_consumed old old.machine.replica.replica.textRecords old.machine.replica.replica.textExact
    old.machine.replica.consistent idle request.transportSeq (.message message) candidate
  simpa only [prepareInput,ready] using attempt

theorem drain_step_unconsumed (old : Ready configured) (request : Request) (verdict : EncodeVerdict)
    (payload : request.payload = .drain)
    (ready : (configured).producer.readiness old.machine.domain = .drainObserver)
    (candidate : Prepared configured)
    (installed : step configured (.ready old) request verdict = .installed candidate) : candidate.inputConsumed = false := by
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
      have unconsumed : (proposal.kind == .external) = false := by
        cases branch : proposal.kind with
        | external => exact False.elim (kind branch)
        | observer => rfl
        | adminConsumed => rfl
        | skipped => rfl
      simpa only [unconsumed] using image.2.2.1
end
end Lakeport.Web.Session2.App
