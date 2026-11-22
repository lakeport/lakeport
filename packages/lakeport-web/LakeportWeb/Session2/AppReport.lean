import LakeportWeb.Session2.StepPreparation
import LakeportWeb.Session2.DecisionLaws
namespace Lakeport.Web.Session2.App
open Lakeport.App Producer Signals DataCodec Host Host.Protocol Host.Renderer
variable {s : Schema} {plan : RuntimePlan s}

/-- Commands are projected from actual installed held state only for a commit.
    Corrective NoCommit held state is protocol data, not an App command batch. -/
def installedReport (spec : AppSpec s plan) (candidate : Prepared spec) : Option (Report plan) :=
  candidate.app.map fun metadata =>
    ⟨candidate.next.machine.domain,
      match candidate.outcome with | .committed _ => heldTerms candidate.next.machine | _ => [],
      metadata.disposition,metadata.diagnostic,candidate.inputConsumed⟩

/-- Lossless absence for refusal, with actual applyHost on installed decisions. -/
def outcomeReport (old : Aggregate plan) : Producer.Outcome s plan old → Option (Report plan)
  | .accepted proposal => some (applyHost old true (.prepared proposal))
  | .consumedReject diagnostic => some (applyHost old true (.rejected diagnostic))
  | .notConsumed _ => none

theorem decision_full_report (spec : AppSpec s plan) (old : Ready spec)
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (kind : CallClass)
    (outcome : Producer.Outcome s plan old.machine.domain) (candidate : Prepared spec)
    (done : prepareDecision spec old records recordsExact consistent idle seq kind
      (AppAdapter.adapt old.machine.domain outcome) = .prepared candidate) :
    installedReport spec candidate = outcomeReport old.machine.domain outcome := by
  cases outcome with
  | notConsumed reason => contradiction
  | accepted proposal =>
      have image := accepted_image spec old records recordsExact consistent idle seq kind
        proposal.prepared.state proposal.prepared.commands
        ⟨acceptedDisposition proposal.kind,proposal.diagnostic⟩ (proposal.kind == .external) candidate done
      have disposition := accepted_outcome spec old records recordsExact consistent idle seq kind
        proposal.prepared.state proposal.prepared.commands
        ⟨acceptedDisposition proposal.kind,proposal.diagnostic⟩ (proposal.kind == .external) candidate done
      simp [installedReport,outcomeReport,image.1,image.2.1,image.2.2.1,disposition,heldTerms,image.2.2.2,applyHost]
  | consumedReject diagnostic =>
      have image := noCommit_image spec old records recordsExact consistent idle seq
        (spec.consumedCause (⟨.rejected,some diagnostic⟩ : AppAdapter.Metadata)).toNoCommit
        (some (⟨.rejected,some diagnostic⟩ : AppAdapter.Metadata)) true candidate done
      have disposition := consumed_cause_image spec old records recordsExact consistent idle seq kind
        (⟨.rejected,some diagnostic⟩ : AppAdapter.Metadata) candidate done
      simp [installedReport,outcomeReport,image.1,image.2.1,image.2.2.1,disposition,applyHost]

theorem input_full_report (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification s plan companion mounted descriptor profile fuel mode))
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat)
    (input : ProducerNeutral.Input Term Term AppAdapter.Message)
    (ready : (specification s plan companion mounted descriptor profile fuel mode).producer.readiness old.machine.domain = .acceptExternal)
    (candidate : Prepared (specification s plan companion mounted descriptor profile fuel mode))
    (done : prepareInput (specification s plan companion mounted descriptor profile fuel mode)
      old records recordsExact consistent idle seq input = .prepared candidate) :
    installedReport _ candidate = outcomeReport old.machine.domain
      (Producer.prepare s plan companion old.machine.domain (AppAdapter.inputRequest input) fuel) := by
  rw [prepareInput,ready] at done
  exact decision_full_report _ old records recordsExact consistent idle seq .input _ candidate done

/-- Actual named public step; envelope and Idle gates are discharged internally.
    Decoder success and readiness specify which actual producer call is compared. -/
theorem named_step_full_report (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification s plan companion mounted descriptor profile fuel mode))
    (request : Request) (verdict : EncodeVerdict) (id : Nat) (bytes : Bytes) (message : AppAdapter.Message)
    (payload : request.payload = .named id bytes)
    (ready : (specification s plan companion mounted descriptor profile fuel mode).producer.readiness old.machine.domain = .acceptExternal)
    (decoded : (specification s plan companion mounted descriptor profile fuel mode).decodeNamed id bytes = .ok message)
    (candidate : Prepared (specification s plan companion mounted descriptor profile fuel mode))
    (installed : step (specification s plan companion mounted descriptor profile fuel mode)
      (.ready old) request verdict = .installed candidate) :
    installedReport _ candidate = outcomeReport old.machine.domain
      (Producer.prepare s plan companion old.machine.domain (AppAdapter.inputRequest (.message message)) fuel) := by
  have done := step_installed_preparation _ (.ready old) request verdict candidate installed
  dsimp only [prepare] at done
  split at done
  · contradiction
  · split at done
    · contradiction
    · split at done
      · contradiction
      · split at done
        · contradiction
        · simp only [payload] at done
          split at done
          · rename_i idle
            simp only [prepareNamed,ready,decoded] at done
            exact input_full_report s plan companion mounted descriptor profile fuel mode old
              old.machine.replica.replica.textRecords old.machine.replica.replica.textExact
              old.machine.replica.consistent idle request.transportSeq (.message message) ready candidate done
          · contradiction

theorem drain_step_full_report (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification s plan companion mounted descriptor profile fuel mode))
    (request : Request) (verdict : EncodeVerdict)
    (payload : request.payload = .drain)
    (ready : (specification s plan companion mounted descriptor profile fuel mode).producer.readiness old.machine.domain = .drainObserver)
    (candidate : Prepared (specification s plan companion mounted descriptor profile fuel mode))
    (installed : step (specification s plan companion mounted descriptor profile fuel mode)
      (.ready old) request verdict = .installed candidate) :
    installedReport _ candidate = outcomeReport old.machine.domain
      (Producer.prepare s plan companion old.machine.domain .drain fuel) := by
  have done := step_installed_preparation _ (.ready old) request verdict candidate installed
  dsimp only [prepare] at done
  split at done
  · contradiction
  · split at done
    · contradiction
    · split at done
      · contradiction
      · split at done
        · contradiction
        · simp only [payload] at done
          split at done
          · rename_i idle
            simp only [prepareDrain,ready] at done
            exact decision_full_report _ old old.machine.replica.replica.textRecords
              old.machine.replica.replica.textExact old.machine.replica.consistent idle
              request.transportSeq .drain _ candidate done
          · contradiction
end Lakeport.Web.Session2.App
