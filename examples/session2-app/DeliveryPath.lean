import CountPath
namespace DeliveryPath
open Lakeport Lakeport.App Lakeport.Producer Lakeport.Signals Lakeport.Host Lakeport.Host.Protocol Lakeport.Host.Renderer
open Lakeport.Web.Session2
set_option maxRecDepth 20000
set_option maxHeartbeats 8000000

def acceptedCapacity : Bool := FirstPath.withSession .publicOnly fun spec initial =>
  match ObserverPath.idleSeed spec initial with
  | .pending _ => false
  | .ready old =>
      let delivery := step spec (.ready old) (FirstPath.request 2 (.named 7 FirstPath.unitBytes)) (.capacity 100 0)
      match delivery with
      | .rejected (.ready next) (.capacity 100 0) => !delivery.inputConsumed && delivery.commands.isEmpty &&
          CountPath.sameRetained spec old next && next.machine.nextTransportSeq == 2
      | _ => false

def rejectedCapacity : Bool := (AppEvidence.initial 0).toOption.any fun genesis =>
  (Web.Session2.App.mount _ _ ObserverPath.submitCompanion FirstPath.limits FirstPath.limits
    FirstPath.profile 128 .publicOnly).toOption.any fun spec =>
      match ObserverPath.idleSeed spec (.pending ⟨FirstPath.host,256,genesis⟩) with
      | .pending _ => false
      | .ready old =>
          let delivery := step spec (.ready old) (FirstPath.request 2 (.named 9 FirstPath.unitBytes)) (.capacity 100 0)
          match delivery with
          | .rejected (.ready next) (.capacity 100 0) => !delivery.inputConsumed && delivery.commands.isEmpty &&
              CountPath.sameRetained spec old next && next.machine.nextTransportSeq == 2
          | _ => false

def dirtyReadiness : Bool := ObserverPath.withSmoke 3 0 512 fun spec initial =>
  match step spec (ObserverPath.idleSeed spec initial) (FirstPath.request 2 (.named 20 FirstPath.unitBytes)) .ok with
  | .installed candidate => candidate.readiness == .drainObserver &&
      spec.producer.readiness candidate.next.machine.domain == .drainObserver
  | _ => false

def drainReadiness : Bool := ObserverPath.withSmoke 3 0 512 fun spec initial =>
  match step spec (ObserverPath.dirty spec initial) (FirstPath.request 4 .drain) .ok with
  | .installed candidate => candidate.readiness == .acceptExternal &&
      spec.producer.readiness candidate.next.machine.domain == .acceptExternal
  | _ => false

#eval (do
  let passed : Bool := acceptedCapacity
  IO.println s!"DeliveryPath: acceptedCapacity {passed}"
  unless passed do throw (IO.userError "DeliveryPath: acceptedCapacity failed") : IO Unit)
#eval (do
  let passed : Bool := rejectedCapacity
  IO.println s!"DeliveryPath: rejectedCapacity {passed}"
  unless passed do throw (IO.userError "DeliveryPath: rejectedCapacity failed") : IO Unit)
#eval (do
  let passed : Bool := dirtyReadiness
  IO.println s!"DeliveryPath: dirtyReadiness {passed}"
  unless passed do throw (IO.userError "DeliveryPath: dirtyReadiness failed") : IO Unit)
#eval (do
  let passed : Bool := drainReadiness
  IO.println s!"DeliveryPath: drainReadiness {passed}"
  unless passed do throw (IO.userError "DeliveryPath: drainReadiness failed") : IO Unit)
end DeliveryPath
