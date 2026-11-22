import LakeportWeb.Entry2.Root
import LakeportWeb.Session2.App
import AppRender
import Lakeport.App.Reaction
import Lakeport.Producer
/-! LP2 Stage 1 (report128) thin bring-up production root for the FirstPath configuration.

It restates the FirstPath / AppEvidence configuration WITHOUT importing `FirstPath`,
`AppEvidenceFixtures` (which imports `Lean`) or `ConsumerWitnesses`; the external proof-only module
`Entry2BringupRootLaws` proves the restatement definitionally equal. This module declares no
top-level test or witness constants and no theorems. It exports exactly two C entry points:
`lakeport_lp2_create` and `lakeport_lp2_step`. Later swapped for the ComponentViewProducer root. -/
namespace Entry2BringupRoot
open Lakeport Lakeport.App Lakeport.Signals
open Lakeport.DataCodec (Limits)
open Lakeport.Web Lakeport.Web.Entry2

/-- Restated `ReactiveApp.Fixtures.appReactions`. -/
def reactions : ReactionRegistry ReactiveApp.schema where
  body := fun _ _ _ _ _ _ => .dispatch (.event ⟨AppSlice.initial.epoch, .request⟩) (.pure ())

/-- Restated `AppEvidence.plan 0`: its kind-0 view and lowering branches, reduced. -/
def plan : RuntimePlan ReactiveApp.schema :=
  ⟨ReactiveApp.viewPlan, ⟨fun _ => .ok []⟩, reactions, 64, 4⟩

/-- Restated `AppEvidence.send`. -/
def send (action : AppSlice.Action) : TxnM ReactiveApp.schema Unit :=
  .dispatch (.event ⟨AppSlice.initial.epoch, action⟩) (.pure ())

/-- Restated `FirstPath.limits`. -/
def limits : Limits := ⟨512, 32, 16, by decide⟩

/-- Restated `FirstPath.companion`. -/
def companion : Producer.Companion ReactiveApp.schema plan where
  field := fun field text => Producer.eventProgram ⟨field.epoch, .form (.edit text)⟩
  registry := ⟨[
    ⟨7, .unit, fun _ => send (.counter .increment)⟩,
    ⟨8, .unit, fun _ => send .request⟩,
    ⟨10, .unit, fun _ => do
      send .request
      send .request⟩], by decide, by decide⟩

/-- Restated `FirstPath.profile`. -/
def profile : Session2.Profile := ⟨⟨2, 104⟩, ⟨2, 52⟩⟩

/-- Restated `FirstPath.host`. -/
def host : Wire.Request.HostEpoch Nat := ⟨91, 2, 3⟩

abbrev ProgramSpec := Session2.App.AppSpec ReactiveApp.schema plan
abbrev Ctx := Σ spec : ProgramSpec, Session2.State spec
abbrev Genesis := Aggregate plan

/-- Actual mount, parameterized only by its command/descriptor limits. -/
def mountWith (commandLimits descriptorLimits : Limits) : Except Session2.App.MountError ProgramSpec :=
  Session2.App.mount ReactiveApp.schema plan companion commandLimits descriptorLimits profile 128
    .coordinator

/-- Actual genesis, parameterized only by its initial domain term. -/
def genesisWith (term : Term) : Except ExternalAbort Genesis :=
  initializeApp plan term ReactiveApp.table {} 128

/-- Restated `AppEvidence.initial 0`, as a Unit function so no module initializer computes it. -/
def initial (_ : Unit) : Except ExternalAbort Genesis :=
  genesisWith (ReactiveApp.encode AppSlice.initial)

/-- Mount-first context construction on actual mount / genesis inputs. -/
def contextWith (commandLimits descriptorLimits : Limits) (term : Term) : Except InitStage Ctx :=
  Root.contextWith (mountWith commandLimits descriptorLimits) (fun _ => genesisWith term)
    (fun spec genesis => ⟨spec, .pending ⟨host, 256, genesis⟩⟩)

/-- Fixed C entry: initial context for the FirstPath configuration. -/
@[export lakeport_lp2_create]
def create (_ : Unit) : Except InitStage Ctx :=
  contextWith limits limits (ReactiveApp.encode AppSlice.initial)

/-- Fixed C entry: one classified Entry2 step, flattened to `Stepped`. -/
@[export lakeport_lp2_step]
def step (ctx : Ctx) (req : ByteArray) (publicCap heldCap : UInt32) : Stepped Ctx :=
  Root.stepWith Entry2.appAdapter ctx req publicCap heldCap

end Entry2BringupRoot
