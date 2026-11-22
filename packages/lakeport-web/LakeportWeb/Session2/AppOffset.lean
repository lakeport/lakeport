import LakeportWeb.Session2.AppPaths
namespace Lakeport.Web.Session2.App
open Lakeport.App Producer Signals DataCodec Host Host.Protocol Host.Renderer
variable {s : Schema} {plan : RuntimePlan s}

theorem decision_offset (spec : AppSpec s plan) (old : Ready spec) (offset : Offset spec old)
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (kind : CallClass)
    (outcome : Producer.Outcome s plan old.machine.domain) (candidate : Prepared spec)
    (done : prepareDecision spec old records recordsExact consistent idle seq kind
      (AppAdapter.adapt old.machine.domain outcome) = .prepared candidate) : Offset spec candidate.next := by
  cases outcome with
  | notConsumed reason => contradiction
  | accepted proposal =>
      dsimp only [AppAdapter.adapt,prepareDecision] at done
      split at done
      · unfold rendererFailure at done
        split at done <;> contradiction
      · split at done
        · contradiction
        · cases done
          change proposal.prepared.state.commitId.value = old.genesisAppCommit.value + (old.machine.commitId+1)
          have step := proposal.commitStep
          unfold Offset at offset
          omega
  | consumedReject diagnostic =>
      dsimp only [AppAdapter.adapt,prepareDecision,prepareNoCommit] at done
      split at done
      · unfold rendererFailure at done
        split at done <;> contradiction
      · rename_i replica ops encoded
        cases done
        cases ops <;> exact offset

theorem named_step_offset (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification s plan companion mounted descriptor profile fuel mode))
    (offset : Offset _ old) (request : Request) (verdict : EncodeVerdict) (id : Nat) (bytes : Bytes) (message : AppAdapter.Message)
    (payload : request.payload = .named id bytes)
    (ready : (specification s plan companion mounted descriptor profile fuel mode).producer.readiness old.machine.domain = .acceptExternal)
    (decoded : (specification s plan companion mounted descriptor profile fuel mode).decodeNamed id bytes = .ok message)
    (candidate : Prepared (specification s plan companion mounted descriptor profile fuel mode))
    (installed : step (specification s plan companion mounted descriptor profile fuel mode) (.ready old) request verdict = .installed candidate) :
    Offset _ candidate.next := by
  obtain ⟨idle,attempt⟩ := named_step_attempt _ old request verdict id bytes message payload ready decoded candidate installed
  exact decision_offset _ old offset old.machine.replica.replica.textRecords old.machine.replica.replica.textExact
    old.machine.replica.consistent idle request.transportSeq .input _ candidate attempt

theorem drain_step_offset (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification s plan companion mounted descriptor profile fuel mode))
    (offset : Offset _ old) (request : Request) (verdict : EncodeVerdict)
    (payload : request.payload = .drain)
    (ready : (specification s plan companion mounted descriptor profile fuel mode).producer.readiness old.machine.domain = .drainObserver)
    (candidate : Prepared (specification s plan companion mounted descriptor profile fuel mode))
    (installed : step (specification s plan companion mounted descriptor profile fuel mode) (.ready old) request verdict = .installed candidate) :
    Offset _ candidate.next := by
  obtain ⟨idle,attempt⟩ := drain_step_attempt _ old request verdict payload ready candidate installed
  exact decision_offset _ old offset old.machine.replica.replica.textRecords old.machine.replica.replica.textExact
    old.machine.replica.consistent idle request.transportSeq .drain _ candidate attempt
end Lakeport.Web.Session2.App
