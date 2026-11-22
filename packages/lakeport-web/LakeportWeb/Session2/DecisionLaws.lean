import LakeportWeb.Session2.CauseLaws
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals

theorem accepted_outcome (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (kind : CallClass)
    (next : D) (commands : List C) (metadata : Meta) (consumed : Bool) (candidate : Prepared spec)
    (done : prepareDecision spec old records recordsExact consistent idle seq kind
      (.accepted next commands metadata consumed) = .prepared candidate) :
    candidate.outcome = .committed (old.machine.commitId+1) := by
  dsimp only [prepareDecision] at done
  split at done
  · unfold rendererFailure at done
    split at done <;> contradiction
  · split at done
    · contradiction
    · cases done
      rfl

theorem decision_not_observationOnly (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (kind : CallClass)
    (decision : ProducerNeutral.Decision D C Meta Ref) (candidate : Prepared spec)
    (done : prepareDecision spec old records recordsExact consistent idle seq kind decision = .prepared candidate) :
    candidate.outcome ≠ .noCommit .observationOnly := by
  cases decision with
  | notConsumed reason => contradiction
  | consumedNoCommit metadata => exact consumed_not_observation spec old records recordsExact consistent idle seq kind metadata candidate done
  | accepted next commands metadata consumed =>
      rw [accepted_outcome spec old records recordsExact consistent idle seq kind next commands metadata consumed candidate done]
      intro impossible
      cases impossible
end Lakeport.Web.Session2
