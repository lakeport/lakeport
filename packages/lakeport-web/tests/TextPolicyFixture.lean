/-
TEST-ONLY deterministic text policy consumer. It uses the actual Session and
Entry transition/presentation pipeline. It is not the production app/candidate.
All transformation and denial decisions live in Lean.
-/
import LakeportWeb.Entry

namespace Lakeport.Web.TextPolicyFixture

open Lakeport.Web.Reference
open Lakeport.Web.Session2
open Lakeport.Web.Wire

inductive Mode where
  | echo | transform | deny
  deriving Repr, DecidableEq

structure Domain where
  primary : String
  other : String
  mode : Mode
  submitted : Option String
  submitCount : Nat
  acceptedPrimaryEdits : Nat
  deriving Repr

inductive Field where
  | primary | other
  deriving Repr

inductive Event where
  | editPrimary (fullText : String)
  | editOther (fullText : String)
  | choose (mode : Mode)
  | correctPrimary
  | writeOther
  | submit
  deriving Repr

def initial : Domain := ⟨"", "", .echo, none, 0, 0⟩

def modeName : Mode → String
  | .echo => "Echo" | .transform => "Transform" | .deny => "Deny"

def view (state : Domain) : ViewApi.View Event Field :=
  .group [
    .element { content := .input { value := state.primary, field := .primary }, label := "Primary" } [],
    .element { content := .input { value := state.other, field := .other }, label := "Other" } [],
    .element { content := .button, label := "Echo", bindings := .ofList [⟨.click, .choose .echo⟩] } [(.position 0, .text "Echo")],
    .element { content := .button, label := "Transform", bindings := .ofList [⟨.click, .choose .transform⟩] } [(.position 0, .text "Transform")],
    .element { content := .button, label := "Deny", bindings := .ofList [⟨.click, .choose .deny⟩] } [(.position 0, .text "Deny")],
    .element { content := .button, label := "Correct primary", bindings := .ofList [⟨.click, .correctPrimary⟩] } [(.position 0, .text "Correct primary")],
    .element { content := .button, label := "Write other", bindings := .ofList [⟨.click, .writeOther⟩] } [(.position 0, .text "Write other")],
    .element { content := .button, label := "Submit", bindings := .ofList [⟨.click, .submit⟩] } [(.position 0, .text "Submit")],
    .text ("Mode: " ++ modeName state.mode),
    .text ("Submitted: " ++ state.submitted.getD "" ++
      " (" ++ toString state.submitCount ++ ")")]

theorem view_valid (state : Domain) : (view state).valid = true := by
  simp [view, ViewApi.View.valid, ViewApi.View.group, ViewApi.ElementProps.valid, ViewApi.ElementContent.allowsChildren]

def routeField : Field → String → Event
  | .primary, value => .editPrimary value
  | .other, value => .editOther value

def accept (next : Domain) :
    Decision Domain Event Field Empty view (fun _ => True) :=
  .accepted ⟨next, trivial, view_valid next, []⟩

def onEvent (state : Domain) (_ : True) : Event →
    Decision Domain Event Field Empty view (fun _ => True)
  | .editPrimary value =>
      match state.mode with
      | .deny => .denied
      | .echo => accept { state with primary := value, acceptedPrimaryEdits := state.acceptedPrimaryEdits + 1 }
      | .transform => accept { state with primary := "new", acceptedPrimaryEdits := state.acceptedPrimaryEdits + 1 }
  | .editOther value => accept { state with other := value }
  | .choose mode => accept { state with mode := mode }
  | .correctPrimary => accept { state with primary := "new" }
  | .writeOther => accept { state with other := "other-written" }
  | .submit => accept { state with submitted := some state.primary, submitCount := state.submitCount + 1 }

def consumer : Consumer Domain Event Field Empty External :=
  ⟨initial, fun _ => True, trivial, view, view_valid initial,
   routeField, onEvent, (fun _ _ _ => .noHandler)⟩

def spec := Lakeport.Web.ConsumerCodec.specification consumer (fun _ command => Empty.elim command)
  Lakeport.Web.Entry.profile 128 .publicOnly
abbrev State := Lakeport.Web.Session2.State spec

def initState (_ : Unit) : State :=
  .pending ⟨Request.HostEpoch.ofCore Lakeport.Web.Entry.hostEpoch,512,Lakeport.Web.Entry.initialDomain consumer⟩

def step (prior : State) (request : ByteArray) (caps : Lakeport.Web.Entry2.Caps) :
    State × (ByteArray × ByteArray) :=
  Lakeport.Web.Entry2.ByteArrayBridge.enter Lakeport.Web.ConsumerCodec.adapter spec prior request caps

#guard (view initial).valid
#guard (match onEvent initial trivial (.editPrimary "raw") with
  | .accepted value => value.nextDomain.primary == "raw" &&
      value.nextDomain.acceptedPrimaryEdits == 1
  | _ => false)
#guard (match onEvent { initial with mode := .transform } trivial
    (.editPrimary "raw") with
  | .accepted value => value.nextDomain.primary == "new" &&
      value.nextDomain.acceptedPrimaryEdits == 1
  | _ => false)
#guard (match onEvent { initial with mode := .deny } trivial
    (.editPrimary "raw") with
  | .denied => true | _ => false)
#guard (match onEvent initial trivial .writeOther with
  | .accepted value => value.nextDomain.primary == initial.primary &&
      value.nextDomain.other == "other-written"
  | _ => false)

end Lakeport.Web.TextPolicyFixture
