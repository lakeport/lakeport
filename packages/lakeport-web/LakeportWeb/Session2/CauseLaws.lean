import LakeportWeb.Session2.AppLaws
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

theorem noCommit_outcome (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (cause : NoCommitCause)
    (metadata : Option Meta) (consumed : Bool) (candidate : Prepared spec)
    (done : prepareNoCommit spec old records recordsExact consistent idle seq cause metadata consumed = .prepared candidate) :
    candidate.outcome = .noCommit cause := by
  dsimp only [prepareNoCommit] at done
  split at done
  · unfold rendererFailure at done
    split at done <;> contradiction
  · cases done
    rfl

theorem consumed_cause_image (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (kind : CallClass)
    (metadata : Meta) (candidate : Prepared spec)
    (done : prepareDecision spec old records recordsExact consistent idle seq kind
      (.consumedNoCommit metadata) = .prepared candidate) :
    candidate.outcome = .noCommit (spec.consumedCause metadata).toNoCommit :=
  noCommit_outcome spec old records recordsExact consistent idle seq
    (spec.consumedCause metadata).toNoCommit (some metadata) true candidate done

theorem consumed_not_observation (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (kind : CallClass)
    (metadata : Meta) (candidate : Prepared spec)
    (done : prepareDecision spec old records recordsExact consistent idle seq kind
      (.consumedNoCommit metadata) = .prepared candidate) :
    candidate.outcome ≠ .noCommit .observationOnly := by
  intro bad
  rw [consumed_cause_image spec old records recordsExact consistent idle seq kind metadata candidate done] at bad
  exact Spec.ConsumedCause.not_observation _ (Machine.Outcome.noCommit.inj bad)
end Lakeport.Web.Session2

namespace Lakeport.Web.Session2.App
open Lakeport.App Producer Signals DataCodec Host.Protocol

theorem specification_denied (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (metadata : AppAdapter.Metadata) :
    ((specification s plan companion mounted descriptor profile fuel mode).consumedCause metadata).toNoCommit = .denied := rfl

theorem mounted_denied (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (commandLimits descriptorLimits : Limits) (profile : Profile) (fuel : Nat) (mode : Mode)
    (spec : AppSpec s plan)
    (done : mount s plan companion commandLimits descriptorLimits profile fuel mode = .ok spec)
    (metadata : AppAdapter.Metadata) :
    (spec.consumedCause metadata).toNoCommit = .denied := by
  obtain ⟨mounted,descriptor,_,_,same⟩ := mount_success s plan companion commandLimits descriptorLimits profile fuel mode spec done
  rw [same]
  rfl
end Lakeport.Web.Session2.App
