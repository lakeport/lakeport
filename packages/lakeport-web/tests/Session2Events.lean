import LakeportWeb.Session2.Step
namespace Lakeport.Web.Session2.EventRegression
open Host Host.Protocol Host.Renderer Signals DataCodec ViewApi

def event : ElementEvent := ⟨.keyDown, ⟨"λ", "KeyL", true, ⟨true,false,false,false⟩⟩⟩
def props (enabled : Bool) : ElementProps Term Term :=
  { enabled, bindings := .ofList [⟨.keyDown, .nat 37⟩] }
def tree (enabled : Bool) : CheckedView Term Term :=
  ⟨.element (props enabled) [], by simp [View.valid, ElementProps.valid]⟩
def spec (enabled refuse : Bool) : Spec Nat Unit Unit Unit Unit Unit Term Term Term where
  producer := {
    view := fun _ => tree enabled
    readiness := fun _ => .acceptExternal
    prepare := fun _ input _ => match input with
      | .event handler payload =>
        if refuse then .notConsumed ()
        else if handler == .nat 37 && payload == event then .accepted 1 [] () true
        else .notConsumed ()
      | _ => .notConsumed ()
    drain := fun _ _ => .notConsumed () }
  unready := fun _ => ()
  emptyDrain := ()
  consumedCause := fun _ => .denied
  commandImage := fun _ _ => .ok []
  decodeNamed := fun _ _ => .error ()
  fuel := 100
  profile := ⟨⟨100,10000⟩,⟨100,10000⟩⟩
  mode := .publicOnly
  appCommit := fun n => ⟨n⟩
  descriptor := []

def run (enabled refuse stale : Bool) : Bool :=
  let configured := spec enabled refuse
  let pending : Pending configured := ⟨⟨1,2,3⟩, 32, 0⟩
  match h : prepareInitial configured pending with
  | .error _ => false
  | .ok (replica, ops) =>
    let old := acknowledgedEmptyReady configured
      (mountReady configured pending replica ops (prepareInitial_source configured pending replica ops h))
    let request : Request := ⟨pending.epoch, old.machine.nextTransportSeq,
      .elementCapture 0 (if stale then 0 else old.machine.generation) event⟩
    match step configured (.ready old) request .ok with
    | .installed candidate => enabled && !refuse && !stale && candidate.inputConsumed && candidate.next.machine.domain == 1
    | .rejected _ (.transport (.legacy .disabled)) => !enabled && !stale
    | .rejected _ (.transport (.legacy .oldValueGeneration)) => stale
    | .rejected _ (.refused _) => enabled && refuse && !stale
    | _ => false

def main : IO Unit := do
  for (name, result) in [("typed payload delivery",run true false false),
    ("stale generation",run true false true),("disabled target",run false false false),
    ("producer refusal",run true true false)] do
    unless result do throw (IO.userError name)
    IO.println s!"PASS {name}"
end Lakeport.Web.Session2.EventRegression

def main := Lakeport.Web.Session2.EventRegression.main
