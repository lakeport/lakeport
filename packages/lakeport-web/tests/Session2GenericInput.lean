import LakeportWeb.Session2.Step
namespace Lakeport.Web.Session2.GenericInputRegression
open Host Host.Protocol Host.Renderer Signals DataCodec ViewApi

def text : String := "λ日本🙂"
def props (enabled : Bool) : ElementProps Term Term :=
  { enabled, content := .input {value := "old", field := .nat 37} }
def tree (enabled : Bool) : CheckedView Term Term :=
  ⟨.element (props enabled) [], by simp [View.valid, ElementProps.valid]⟩
def spec (enabled refuse : Bool) : Spec Nat Unit Unit Unit Unit Unit Term Term Term where
  producer := {
    view := fun _ => tree enabled
    readiness := fun _ => .acceptExternal
    prepare := fun _ input _ => match input with
      | .edit handler payload =>
        if refuse then .notConsumed ()
        else if handler == .nat 37 && payload == text then .accepted 1 [] () true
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
      .capture 0 (if stale then old.machine.generation + 1 else old.machine.generation) .input 0 text .captured⟩
    match step configured (.ready old) request .ok with
    | .installed candidate => enabled && !refuse && !stale && candidate.inputConsumed && candidate.next.machine.domain == 1
    | .rejected _ (.transport (.legacy .disabled)) => !enabled && !stale
    | .rejected _ (.transport (.legacy .desync)) => stale
    | .rejected _ (.refused _) => enabled && refuse && !stale
    | _ => false

def refusalRetains (verdict : EncodeVerdict) : Bool :=
  let configured := spec true false
  let pending : Pending configured := ⟨⟨1,2,3⟩, 32, 0⟩
  match h : prepareInitial configured pending with
  | .error _ => false
  | .ok (replica, ops) =>
    let old := acknowledgedEmptyReady configured
      (mountReady configured pending replica ops (prepareInitial_source configured pending replica ops h))
    let request : Request := ⟨pending.epoch, old.machine.nextTransportSeq,
      .capture 0 old.machine.generation .compositionStart 1 text .captured⟩
    let delivered := step configured (.ready old) request verdict
    match delivered.state with
    | .pending _ => false
    | .ready retained =>
      !delivered.inputConsumed &&
      retained.machine.domain == old.machine.domain &&
      retained.machine.nextTransportSeq == old.machine.nextTransportSeq &&
      retained.machine.generation == old.machine.generation &&
      retained.machine.replica.replica.textRecords == old.machine.replica.replica.textRecords

def main : IO Unit := do
  for (name, result) in [("generic capture edits actual domain",run true false false),
    ("future generation",run true false true),("disabled target",run false false false),
    ("producer refusal",run true true false),
    ("fit refusal retains prior context",refusalRetains (.capacity 999 999)),
    ("allocation refusal retains prior context",refusalRetains (.resource .allocationExhausted))] do
    unless result do throw (IO.userError name)
    IO.println s!"PASS {name}"
end Lakeport.Web.Session2.GenericInputRegression

def main := Lakeport.Web.Session2.GenericInputRegression.main
