import App
import Domain.Analytics
import Components.AnalyticsStudio
/-!
# `Entry` — Root module & deferred-chunk activation bridge

`Entry.app` aliases `App.app`, so startup (`lakeport_create` + initial `Initialize` step on `/`)
executes purely inside `core.wasm` without touching `Domain.Analytics` or `Components.AnalyticsStudio`.

Strictly after `boot.mjs` fetches, SHA-256 verifies, and instantiates `chunk-deferred.wasm`, it
invokes `lp_activate_deferred`, arming `lakeport_activate_deferred` to upgrade the `Session2.Spec`
`prepare` transition while preserving `spec.producer.view` and `spec.commandImage` definitionally
(`rfl`, zero `sorry`, zero axioms).
-/
namespace Entry
open Lakeport Lakeport.Web LakeportStyle
open App Deferred.Surface

def app : StyledApp AppState Msg AppEvent AppField OutCmd :=
  App.app

abbrev BaseSpec :=
  Session2.Spec AppState Msg Meta Refusal CommandError InboundError AppEvent AppField OutCmd

def ensureDeferredSlot (s : AppState) : AppState :=
  match s.deferred with
  | some _ => s
  | none => { s with deferred := some (Components.AnalyticsStudio.initSlot ()) }

def deferredPrepare (base : BaseSpec) (s : AppState)
    (inp : ProducerNeutral.Input AppEvent AppField Msg) (fuel : Nat) :
    ProducerNeutral.Decision AppState OutCmd Meta Refusal :=
  let s0 := ensureDeferredSlot s
  match inp with
  | .event (.analytics act) ev =>
    let trigger := match ev with
      | ⟨.click, _⟩ => true
      | ⟨.keyDown, key⟩ => !key.«repeat» && key.key == "Enter"
      | _ => false
    if trigger then
      match s0.deferred with
      | some slot =>
        let slot' := Components.AnalyticsStudio.applyAnalyticsEvent slot act
        StyledApp.accepted ({ s0 with deferred := some slot' }, [OutCmd.saveRev slot'.revision])
      | none => base.producer.prepare s0 inp fuel
    else
      base.producer.prepare s0 inp fuel
  | .edit .analystNote text =>
    match s0.deferred with
    | some slot =>
      let slot' := Components.AnalyticsStudio.applyAnalyticsNote slot text
      StyledApp.accepted ({ s0 with deferred := some slot' }, [OutCmd.saveRev slot'.revision])
    | none => base.producer.prepare s0 inp fuel
  | _ =>
    base.producer.prepare s0 inp fuel

def upgradeSpec (base : BaseSpec) : BaseSpec :=
  { base with producer := { base.producer with prepare := deferredPrepare base } }

theorem upgradeSpec_view_eq (base : BaseSpec) :
    (upgradeSpec base).producer.view = base.producer.view := rfl

theorem upgradeSpec_commandImage_eq (base : BaseSpec) :
    (upgradeSpec base).commandImage = base.commandImage := rfl

def upgradeState (base : BaseSpec) : Session2.State base → Session2.State (upgradeSpec base)
  | .pending p =>
    .pending ⟨p.epoch, p.capacity, p.genesis⟩
  | .ready r =>
    .ready {
      machine := r.machine
      machineInvariant := r.machineInvariant
      viewCoherent := r.viewCoherent
      hostEpochCoherent := r.hostEpochCoherent
      writeGenerationBound := r.writeGenerationBound
      heldEncodable := r.heldEncodable
      genesisAppCommit := r.genesisAppCommit
    }

@[export lakeport_activate_deferred]
def activateDeferred (ctx : StyledApp.Context app) (_routeTag : UInt32) : StyledApp.Context app :=
  ⟨upgradeSpec ctx.1, upgradeState ctx.1 ctx.2⟩

end Entry
