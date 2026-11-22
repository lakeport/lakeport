import ConsumerWitnesses
namespace ReactiveApp.SignalConsumers
open Lakeport Lakeport.App Lakeport.Signals ViewApi
set_option maxRecDepth 10000
set_option maxHeartbeats 4000000

def nodeHandle (index : Nat) : TypedHandle .nat := ⟨handle index .nat,rfl⟩
def plusSpec (id offset : Nat) : CodeSpec [] :=
  ⟨id,.unit,.nat,fun _ => .read countHandle (fun value => .pure ⟨.nat (natValue value + offset),.nat⟩)⟩
def diamondSpec : CodeSpec [] :=
  ⟨3,.unit,.nat,fun _ => .read (nodeHandle 20) (fun a =>
    .read (nodeHandle 21) (fun b => .pure ⟨.nat (natValue a + natValue b),.nat⟩))⟩
def cycleSpec : CodeSpec [] :=
  ⟨4,.unit,.nat,fun _ => .read (nodeHandle 23) .pure⟩
def branchSpec : CodeSpec [] :=
  ⟨5,.unit,.nat,fun _ => .read countHandle (fun value =>
    if natValue value = 0 then .pure ⟨.nat 0,.nat⟩ else .read (nodeHandle 23) .pure)⟩
def staleSpec : CodeSpec [] :=
  ⟨6,.unit,.nat,fun _ => .read countHandle (fun value =>
    if natValue value = 0 then .pure ⟨.nat 0,.nat⟩ else .read (nodeHandle 999) .pure)⟩
def registry : CheckedRegistry [] 0 :=
  ⟨by decide,[countTextSpec,plusSpec 1 1,plusSpec 2 2,diamondSpec,cycleSpec,branchSpec,staleSpec],
    by simp [Registry.valid,countTextSpec,plusSpec,diamondSpec,cycleSpec,branchSpec,staleSpec],by decide⟩
def node (id : Nat) : NodeInstance [] := ⟨id,.unit,⟨.unit,.unit⟩,7,0,0⟩
def extraBindings : List (Binding []) :=
  [⟨(nodeHandle 20).val,.node (node 1)⟩,⟨(nodeHandle 21).val,.node (node 2)⟩,
   ⟨(nodeHandle 22).val,.node (node 3)⟩,⟨(nodeHandle 23).val,.node (node 4)⟩,
   ⟨(nodeHandle 24).val,.node (node 5)⟩,⟨(nodeHandle 25).val,.node (node 6)⟩]
def table : IdentityTable [] :=
  {ReactiveApp.table with
    authority := {ReactiveApp.table.authority with
      nextIndex := 26
      issued := ReactiveApp.table.authority.issued ++ extraBindings.map Binding.handle}
    bindings := ReactiveApp.table.bindings ++ extraBindings}
abbrev schema : Schema := {ReactiveApp.schema with registry := registry}
def canonical (s : AppSlice.State) : Canonical schema := encoded schema s table
def initial : Staged schema := ⟨canonical AppSlice.initial,{}⟩
def scratch (fuel : Nat) : Scratch schema := ⟨initial,[],fuel,0⟩
def readNat (index : Nat) : ReadM [] Nat := .read (nodeHandle index) (fun v => .pure (natValue v))
def incrementThenRead (index : Nat) : TxnM schema Nat :=
  .dispatch (.event ⟨AppSlice.initial.epoch,.counter .increment⟩) (.read (readNat index) .pure)
def repeatedDiamond : ReadM [] (Nat × Nat) :=
  .read (nodeHandle 22) (fun a => .read (nodeHandle 22) (fun b => .pure (natValue a,natValue b)))

theorem table_wf : TableWF table := by decide
theorem graph_wf (s : AppSlice.State) : (graphOf schema (canonical s)).WF := graphOf_wf _ _ table_wf
theorem graph_activated (s : AppSlice.State) : ActivatedGraph (graphOf schema (canonical s)) registry := by
  apply activationCheck_sound
  rfl

def untaken_cycle : Bool := (run schema 8 (.read (readNat 24) .pure) (scratch 8)).toOption.map Prod.fst == some 0
def untaken_stale : Bool := (run schema 8 (.read (readNat 25) .pure) (scratch 8)).toOption.map Prod.fst == some 0
def demanded_cycle : Bool :=
  match run schema 8 (incrementThenRead 24) (scratch 12) with
  | .error error => error.category == .semantic && error.subject == some (nodeHandle 23).val
  | .ok _ => false
def demanded_stale : Bool :=
  match run schema 8 (incrementThenRead 25) (scratch 12) with
  | .error error => error.category == .semantic && error.subject == some (nodeHandle 999).val
  | .ok _ => false
def staged_diamond : Bool := (run schema 8 (incrementThenRead 22) (scratch 8)).toOption.map Prod.fst == some 5
def shared_budget_fails : Bool := (run schema 8 (.read repeatedDiamond .pure) (scratch 15)).toOption.isNone
def shared_budget_exact : Option ((Nat × Nat) × Nat) :=
  (run schema 8 (.read repeatedDiamond .pure) (scratch 16)).toOption.map (fun result => (result.1,result.2.remaining))

def traceSummary : Option (List DirectObs × List RawHandle) :=
  match runBody (fun stack h budget => valAt (graphOf schema initial.canonical) registry 8 stack h budget)
      [] (readNat 22) 8 with
  | .done (.ok _) direct foot _ _ => some (direct,foot)
  | _ => none

def direct_vs_footprint : Bool :=
  traceSummary == some ([.saw (observe (ds := []) (nodeHandle 22) ⟨.nat 3,.nat⟩)],
    [(nodeHandle 22).val,(nodeHandle 20).val,countHandle.val,(nodeHandle 21).val,countHandle.val])
def root_trace_empty : Bool :=
  match valAt (graphOf schema initial.canonical) registry 8 [] (nodeHandle 22) 7 with
  | .done (.ok v) direct foot _ _ => v.val == .nat 3 && direct == [] && foot.length == 5
  | _ => false

def node_direct : Bool :=
  match runNode registry
      (fun stack h budget => valAt (graphOf schema initial.canonical) registry 8 stack h budget)
      [] (nodeHandle 22) (node 3) 7 with
  | .done (.ok value) direct _ _ _ => value.val == .nat 3 && direct ==
      [.saw (observe (ds := []) (nodeHandle 20) ⟨.nat 1,.nat⟩), .saw (observe (ds := []) (nodeHandle 21) ⟨.nat 2,.nat⟩)]
  | _ => false
end ReactiveApp.SignalConsumers
