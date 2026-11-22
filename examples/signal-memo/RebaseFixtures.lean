import LakeportMemo.RebaseData
import LakeportSignals.GraphExamples
namespace Lakeport.Memo.RebaseFixtures
open Signals GraphExamples

def flag : TypedHandle .bool := ⟨⟨1,2,3,4,30,0,.bool⟩,rfl⟩
def x := natHandle 31
def y := natHandle 32
def p := natHandle 33
def q := natHandle 34
def u := natHandle 35
def bad := natHandle 36
def outer := natHandle 37
def paramNode (n : Nat) : NodeInstance [] := ⟨10,.nat,natValue n,4,0,2⟩
def reg : Registry [] :=
 [⟨10,.nat,.nat,fun _ => .read flag (fun v => if v.val = .bool true then identity x else identity y)⟩,
  ⟨11,.unit,.nat,fun _ => identity p⟩,
  ⟨12,.unit,.nat,fun _ => .pure (natValue 77)⟩,
  ⟨13,.unit,.nat,fun _ => .read q (fun _ => identity stale)⟩,
  ⟨14,.unit,.nat,fun _ => identity bad⟩]
def checkedR : CheckedRegistry [] 2 := ⟨rfl,reg,by simp [Registry.valid,reg],by decide⟩
def g : Graph [] :=
 { authority := {authority with issued := [flag.val,x.val,y.val,p.val,q.val,u.val,bad.val,outer.val],nextIndex:=38},
   cells := [(flag.val,.source (some (.bool true))),(x.val,.source (some (.nat 10))),
    (y.val,.source (some (.nat 20))),(p.val,.node (paramNode 0)),
    (q.val,.node (GraphExamples.node 11)),(u.val,.node (GraphExamples.node 12)),
    (bad.val,.node (GraphExamples.node 13)),(outer.val,.node (GraphExamples.node 14))] }
def setCell (g : Graph []) (h : RawHandle) (cell : Cell []) : Graph [] :=
 {g with cells := g.cells.map (fun (key,old) => (key,if key=h then cell else old))}
def unused := setCell g y.val (.source (some (.nat 99)))
def switched := setCell g flag.val (.source (some (.bool false)))
def changed := setCell g x.val (.source (some (.nat 11)))
def parameter := setCell g p.val (.node (paramNode 1))
def disposed := {g with authority := markDisposed g.authority x.val}
def epoch := {g with authority := {g.authority with graphEpoch:=9}}
def namespaceChanged := {g with authority := {g.authority with namespaceId:=9}}
def warm := targets g checkedR 10 [] [⟨.nat,q⟩,⟨.nat,u⟩] 30 []
def query (g' : Graph []) (C : Cache []) (h : TypedHandle c) (d:=10) (b:=30) :=
 value g' checkedR d [] h b (rawRebase g g' C)

inductive Result where
 | ok (t : Term) (D : List DirectObs) (F : List RawHandle) (rem : Nat)
 | fault (e : Fault) (D : List DirectObs) (F : List RawHandle) (rem : Nat)
 | fuel
 deriving DecidableEq, Repr

def snap (r : Res (Val ds c) b) : Result := match r with
 | .outOfFuel => .fuel
 | .done (.ok v) D F rem _ => .ok v.val D F rem
 | .done (.fault e) D F rem _ => .fault e D F rem

def identity_retains := decide (rawRebase g g warm.cache = warm.cache ∧
 (query g warm.cache q).hits=1 ∧ (query g warm.cache q).bodies=0 ∧
 snap (query g warm.cache q).result = .ok (.nat 10) [] [q.val,p.val,flag.val,x.val] 25)
def unused_retains := decide (rawRebase g unused warm.cache = warm.cache ∧
 (query unused warm.cache q).hits=1 ∧ snap (query unused warm.cache q).result =
 .ok (.nat 10) [] [q.val,p.val,flag.val,x.val] 25)
def switched_trace := decide ((rawRebase g switched warm.cache).length=1 ∧
 snap (query switched warm.cache q).result = .ok (.nat 20) [] [q.val,p.val,flag.val,y.val] 25 ∧
 (query switched warm.cache q).bodies=2 ∧ (query switched warm.cache q).hits=0 ∧
 (query switched warm.cache u).hits=1)
def changed_deep := decide ((rawRebase g changed warm.cache).length=1 ∧
 snap (query changed warm.cache q).result = .ok (.nat 11) [] [q.val,p.val,flag.val,x.val] 25 ∧
 (query changed warm.cache u).hits=1)
def parameter_invalidates := decide ((rawRebase g parameter warm.cache).length=1 ∧
 (query parameter warm.cache q).bodies=2 ∧ (query parameter warm.cache q).hits=0)
def disposed_equal_cell := decide (g.lookup x.val = disposed.lookup x.val ∧
 (rawRebase g disposed warm.cache).length=1 ∧ snap (query disposed warm.cache q).result =
 .fault (.resolution x.val .disposed) [] [q.val,p.val,flag.val,x.val] 25)
def epoch_namespace := decide (rawRebase g epoch warm.cache = [] ∧ rawRebase g namespaceChanged warm.cache=[] ∧
 snap (query epoch warm.cache q).result = .fault (.resolution q.val .graphEpoch) [] [q.val] 30 ∧
 snap (query namespaceChanged warm.cache q).result = .fault (.resolution q.val .namespaceId) [] [q.val] 30)
def xNew : TypedHandle .nat := ⟨{x.val with generation:=1},rfl⟩
def newAlongside : Graph [] := {g with authority := {g.authority with issued:=xNew.val::g.authority.issued},cells:=g.cells++[(xNew.val,.source (some (.nat 99)))]}
def newReplacing := {newAlongside with authority:=markDisposed newAlongside.authority x.val,cells:=newAlongside.cells.filter (fun e=>e.1 != x.val)}
def wrong : TypedHandle .bool := ⟨{x.val with outputCode:=.bool},rfl⟩
def wrongReplacing : Graph [] := {g with authority := {markDisposed g.authority x.val with issued:=wrong.val::g.authority.issued},cells:=(wrong.val,.source (some (.bool false)))::g.cells.filter (fun e=>e.1 != x.val)}
def generation_output := decide (rawRebase g newAlongside warm.cache=warm.cache ∧
 (rawRebase g newReplacing warm.cache).length=1 ∧ (rawRebase g wrongReplacing warm.cache).length=1 ∧
 (query newAlongside warm.cache q).hits=1 ∧ (query newReplacing warm.cache q).hits=0)
def extra := natHandle 99
def added : Graph [] := {g with cells:=g.cells++[(extra.val,.source (some (.nat 42)))]}
def removed : Graph [] := {g with cells:=g.cells.filter (fun e=>e.1 != y.val)}
def shadow : Graph [] := {g with cells:=(x.val,.source (some (.nat 11)))::g.cells}
def behind : Graph [] := {g with cells:=g.cells++[(x.val,.source (some (.nat 11)))]}
def unrelated_shadow := decide (rawRebase g added warm.cache=warm.cache ∧ rawRebase g removed warm.cache=warm.cache ∧
 (rawRebase g shadow warm.cache).length=1 ∧ rawRebase g behind warm.cache=warm.cache)
def uEntry := (lookup u warm.cache).getD ⟨u,natValue 77,[u.val],1,1⟩
def qEntry := (lookup q warm.cache).getD ⟨q,natValue 10,[q.val,p.val,flag.val,x.val],5,2⟩
def tagged : Cache [] := [⟨.nat,{uEntry with need:=9}⟩,⟨.nat,qEntry⟩,
  ⟨.nat,{uEntry with need:=7}⟩,⟨.nat,{uEntry with need:=2}⟩]
def duplicates_order := decide ((rawRebase g changed (warm.cache++warm.cache)).map (fun e=>e.2.handle.val)=[u.val,u.val] ∧
 (rawRebase g changed tagged).map (fun e=>e.2.need)=[9,7,2])
def failed := value g checkedR 10 [] outer 30 []
def failedTargets := targets g checkedR 10 [] [⟨.nat,q⟩,⟨.nat,stale⟩] 30 []
def failed_rebase := decide ((query unused failed.cache q).hits=1 ∧ (query unused failedTargets.cache q).hits=1 ∧
 (rawRebase g unused failed.cache).length=2 ∧ (rawRebase g unused failedTargets.cache).length=2 ∧
 snap failed.result = .fault (.resolution stale.val .unknownHandle) []
 [outer.val,bad.val,q.val,p.val,flag.val,x.val,stale.val] 20)
def roundtrip := decide (rawRebase unused g (rawRebase g unused warm.cache)=warm.cache)
def boundaries := decide (snap (query unused warm.cache q 2 5).result = .ok (.nat 10) [] [q.val,p.val,flag.val,x.val] 0 ∧
 (query unused warm.cache q 2 5).hits=1 ∧ snap (query unused warm.cache q 1 30).result = .fuel ∧
 (query unused warm.cache q 1 30).hits=0 ∧ snap (query unused warm.cache q 2 4).result = .fuel ∧
 (query unused warm.cache q 2 4).hits=0)

inductive TargetResult where
 | ok (ts : List Term) (F : List RawHandle) (rem : Nat)
 | fault (e : Fault) (F : List RawHandle) (rem : Nat)
 | fuel
 deriving DecidableEq

def targetSnap (r : Res (List Observation) b) : TargetResult := match r with
 | .outOfFuel => .fuel
 | .done (.ok vs) _ F rem _ => .ok (vs.map Observation.value) F rem
 | .done (.fault e) _ F rem _ => .fault e F rem

def orderedLate := targets g checkedR 10 [] [⟨.nat,u⟩,⟨.nat,u⟩,⟨.nat,stale⟩] 10 []
def orderedFirst := targets g checkedR 10 [] [⟨.nat,stale⟩,⟨.nat,u⟩] 10 []
def orderedFuel := targets g checkedR 10 [] [⟨.nat,u⟩,⟨.nat,u⟩] 1 []
def ordered_review := decide (targetSnap orderedLate.result = .fault (.resolution stale.val .unknownHandle) [u.val,u.val,stale.val] 8 ∧
 orderedLate.hits=1 ∧ orderedLate.bodies=1 ∧ targetSnap orderedFirst.result = .fault (.resolution stale.val .unknownHandle) [stale.val] 10 ∧
 targetSnap orderedFuel.result = .fuel ∧ orderedFuel.cache.length=1)
end Lakeport.Memo.RebaseFixtures

def main : IO Unit := do
  unless Lakeport.Memo.RebaseFixtures.identity_retains do throw (IO.userError "FAIL identity_retains")
  IO.println "PASS identity_retains"
  unless Lakeport.Memo.RebaseFixtures.unused_retains do throw (IO.userError "FAIL unused_retains")
  IO.println "PASS unused_retains"
  unless Lakeport.Memo.RebaseFixtures.switched_trace do throw (IO.userError "FAIL switched_trace")
  IO.println "PASS switched_trace"
  unless Lakeport.Memo.RebaseFixtures.changed_deep do throw (IO.userError "FAIL changed_deep")
  IO.println "PASS changed_deep"
  unless Lakeport.Memo.RebaseFixtures.parameter_invalidates do throw (IO.userError "FAIL parameter_invalidates")
  IO.println "PASS parameter_invalidates"
  unless Lakeport.Memo.RebaseFixtures.disposed_equal_cell do throw (IO.userError "FAIL disposed_equal_cell")
  IO.println "PASS disposed_equal_cell"
  unless Lakeport.Memo.RebaseFixtures.epoch_namespace do throw (IO.userError "FAIL epoch_namespace")
  IO.println "PASS epoch_namespace"
  unless Lakeport.Memo.RebaseFixtures.generation_output do throw (IO.userError "FAIL generation_output")
  IO.println "PASS generation_output"
  unless Lakeport.Memo.RebaseFixtures.unrelated_shadow do throw (IO.userError "FAIL unrelated_shadow")
  IO.println "PASS unrelated_shadow"
  unless Lakeport.Memo.RebaseFixtures.duplicates_order do throw (IO.userError "FAIL duplicates_order")
  IO.println "PASS duplicates_order"
  unless Lakeport.Memo.RebaseFixtures.failed_rebase do throw (IO.userError "FAIL failed_rebase")
  IO.println "PASS failed_rebase"
  unless Lakeport.Memo.RebaseFixtures.roundtrip do throw (IO.userError "FAIL roundtrip")
  IO.println "PASS roundtrip"
  unless Lakeport.Memo.RebaseFixtures.boundaries do throw (IO.userError "FAIL boundaries")
  IO.println "PASS boundaries"
  unless Lakeport.Memo.RebaseFixtures.ordered_review do throw (IO.userError "FAIL ordered_review")
  IO.println "PASS ordered_review"
