import ObserverPath
namespace CountPath
open Lakeport Lakeport.App Lakeport.Producer Lakeport.Signals Lakeport.Host Lakeport.Host.Protocol Lakeport.Host.Renderer
open Lakeport.DataCodec (Bytes)
open Lakeport.Web.Session2
set_option maxRecDepth 20000
set_option maxHeartbeats 8000000

def sameRetained (spec : Web.Session2.App.AppSpec s plan) (old next : Ready spec) : Bool :=
  AppEvidence.sameAggregate old.machine.domain next.machine.domain &&
  reprStr old.machine.replica.replica.mounted == reprStr next.machine.replica.replica.mounted &&
  reprStr old.machine.replica.replica.allocation == reprStr next.machine.replica.replica.allocation &&
  reprStr old.machine.replica.replica.textRecords == reprStr next.machine.replica.replica.textRecords &&
  old.machine.epoch == next.machine.epoch && old.machine.commitId == next.machine.commitId &&
  old.machine.generation == next.machine.generation && decide (old.machine.phase = next.machine.phase) &&
  reprStr old.machine.held == reprStr next.machine.held && old.machine.nextTransportSeq == next.machine.nextTransportSeq &&
  old.machine.releasedThrough == next.machine.releasedThrough && old.machine.remountAttempted == next.machine.remountAttempted &&
  reprStr old.machine.undispatched == reprStr next.machine.undispatched && old.genesisAppCommit.value == next.genesisAppCommit.value

def inputCount (count : Nat) (accept : Bool) : Bool := (AppEvidence.initial 0).toOption.any fun genesis =>
  (Web.Session2.App.mount _ _ FirstPath.companion FirstPath.limits FirstPath.limits
    ⟨⟨count,512⟩,⟨0,512⟩⟩ 128 .coordinator).toOption.any fun spec =>
      let initial : State spec := .pending ⟨FirstPath.host,256,genesis⟩
      match ObserverPath.idleSeed spec initial with
      | .pending _ => false
      | .ready old =>
          let delivery := step spec (.ready old) (FirstPath.request 2 (.named 10 FirstPath.unitBytes)) .ok
          match delivery with
          | .installed candidate => accept && candidate.inputConsumed && candidate.next.machine.nextTransportSeq == 3 &&
              (match candidate.snapshot with | some snapshot => decide (snapshot.images = [FirstPath.image0,FirstPath.image1]) &&
                snapshot.binding.count == 2 && snapshot.binding.imageBytes == 104 | none => false)
          | .rejected (.ready next) (.command .tooMany) => !accept && sameRetained spec old next &&
              !delivery.inputConsumed && delivery.commands.isEmpty && spec.producer.readiness next.machine.domain == .acceptExternal
          | _ => false

def drainCount (count : Nat) (accept : Bool) : Bool := (RuntimeSmoke.initial 3 0 0).toOption.any fun genesis =>
  (Web.Session2.App.mount _ _ (ObserverPath.smokeCompanion 3) FirstPath.limits FirstPath.limits
    ⟨⟨4,512⟩,⟨count,512⟩⟩ 20 .coordinator).toOption.any fun spec =>
      let initial : State spec := .pending ⟨FirstPath.host,256,genesis⟩
      match ObserverPath.dirty spec initial with
      | .pending _ => false
      | .ready old =>
          let delivery := step spec (.ready old) (FirstPath.request 4 .drain) .ok
          match delivery with
          | .installed candidate => accept && !candidate.inputConsumed && candidate.next.machine.nextTransportSeq == 5 &&
              candidate.next.machine.domain.observers.dirty.isEmpty && candidate.next.machine.domain.jobsLeft == 2 &&
              (match candidate.snapshot with | some snapshot => decide (snapshot.images = [ObserverPath.observerImage]) &&
                snapshot.binding.count == 1 && snapshot.binding.imageBytes == 20 | none => false)
          | .rejected (.ready next) (.command .tooMany) => !accept && sameRetained spec old next &&
              !delivery.inputConsumed && delivery.commands.isEmpty && spec.producer.readiness next.machine.domain == .drainObserver &&
              next.machine.domain.jobsLeft == 3 && !next.machine.domain.observers.dirty.isEmpty
          | _ => false

#eval (do
  let passed : Bool := inputCount 2 true
  IO.println s!"CountPath: inputCount 2 true {passed}"
  unless passed do throw (IO.userError "CountPath: inputCount 2 true failed") : IO Unit)
#eval (do
  let passed : Bool := inputCount 1 false
  IO.println s!"CountPath: inputCount 1 false {passed}"
  unless passed do throw (IO.userError "CountPath: inputCount 1 false failed") : IO Unit)
#eval (do
  let passed : Bool := drainCount 1 true
  IO.println s!"CountPath: drainCount 1 true {passed}"
  unless passed do throw (IO.userError "CountPath: drainCount 1 true failed") : IO Unit)
#eval (do
  let passed : Bool := drainCount 0 false
  IO.println s!"CountPath: drainCount 0 false {passed}"
  unless passed do throw (IO.userError "CountPath: drainCount 0 false failed") : IO Unit)
end CountPath
