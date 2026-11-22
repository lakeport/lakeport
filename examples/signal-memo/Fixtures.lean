import LakeportMemo.Evaluator
import LakeportSignals.GraphExamples

namespace Lakeport.Memo.Fixtures
open Signals
open GraphExamples

inductive TermOutcome where
  | ok (term : Term)
  | error (fault : Fault)
  deriving Repr, DecidableEq

inductive Snapshot where
  | done (out : TermOutcome) (direct : List DirectObs) (foot : List RawHandle) (rem : Nat)
  | outOfFuel
  deriving Repr, DecidableEq

def snapshot (r : Res (Val ds c) b) : Snapshot :=
  match r with
  | .outOfFuel => .outOfFuel
  | .done (.ok v) D F rem _ => .done (.ok v.val) D F rem
  | .done (.fault err) D F rem _ => .done (.error err) D F rem

def a := natHandle 20
def b := natHandle 21
def c := natHandle 22
def auth : Authority := { authority with issued := [a.val,b.val,c.val], nextIndex := 23 }
def reg : Registry [] :=
  [⟨20,.unit,.nat,fun _ => identity b⟩,
   ⟨21,.unit,.nat,fun _ => identity c⟩,
   ⟨22,.unit,.nat,fun _ => .pure (natValue 7)⟩]
def checkedChain : CheckedRegistry [] 2 :=
  ⟨rfl,reg,by simp [Registry.valid,reg],by decide⟩
def chain : Graph [] :=
  { authority := auth, cells := [(a.val,.node (GraphExamples.node 20)),(b.val,.node (GraphExamples.node 21)),(c.val,.node (GraphExamples.node 22))] }
def warm := value chain checkedChain 3 [] a 20 []

def chain_warm : Bool := decide (snapshot warm.result =
    .done (.ok (.nat 7)) [] [a.val,b.val,c.val] 15)

def seeded_c_cycle : Bool := decide (snapshot (value chain checkedChain 3 [c.val] a 20 warm.cache).result =
    .done (.error (.cycle c.val)) [] [a.val,b.val,c.val] 16)

def seeded_b_cycle : Bool := decide (snapshot (value chain checkedChain 3 [b.val] a 20 warm.cache).result =
    .done (.error (.cycle b.val)) [] [a.val,b.val] 18)

def depth_guard : Bool := decide (snapshot (value chain checkedChain 1 [] b 20 warm.cache).result =
    .outOfFuel ∧ (value chain checkedChain 1 [] b 20 warm.cache).hits = 0)

def twoReads : ReadM [] (Val [] .nat) := .read c (fun _ => identity c)
def runTwo (budget : Nat) := body (fun S h b C => value chain checkedChain 3 S h b C) [] twoReads budget []
def exact_four : Bool := decide (snapshot (runTwo 4).result =
    .done (.ok (.nat 7)) [.saw (observe c (natValue 7)),.saw (observe c (natValue 7))]
      [c.val,c.val] 0 ∧ (runTwo 4).bodies = 1 ∧ (runTwo 4).hits = 1)
def exact_three : Bool := decide (snapshot (runTwo 3).result = .outOfFuel ∧
    (runTwo 3).cache.length = 1)

def reuseReg : Registry [] :=
  [⟨20,.unit,.nat,fun _ => .read b (fun _ => identity c)⟩,
   ⟨21,.unit,.nat,fun _ => .pure (natValue 7)⟩,
   ⟨22,.unit,.nat,fun _ => identity b⟩]
def checkedReuse : CheckedRegistry [] 2 :=
  ⟨rfl,reuseReg,by simp [Registry.valid,reuseReg],by decide⟩
def reuse := value chain checkedReuse 10 [] a 20 []
def compositional_reuse : Bool := decide (snapshot reuse.result =
    .done (.ok (.nat 7)) [] [a.val,b.val,c.val,b.val] 13 ∧
    reuse.hits = 1 ∧ reuse.bodies = 3 ∧
    (lookup a reuse.cache).map Entry.need = some 3)

def late : ReadM [] (Val [] .nat) := .read c (fun _ => identity stale)
def lateRun := body (fun S h b C => value chain checkedChain 3 S h b C) [] late 10 []
def late_fault_retains : Bool := decide (snapshot lateRun.result =
    .done (.error (.resolution stale.val .unknownHandle))
      [.saw (observe c (natValue 7)),.failed stale.val (.resolution stale.val .unknownHandle)]
      [c.val,stale.val] 7 ∧ lateRun.cache.length = 1 ∧
      (value chain checkedChain 3 [] c 5 lateRun.cache).hits = 1)

def late_exhaust_retains_hit : Bool := decide ((value chain checkedChain 3 [] c 5 (runTwo 3).cache).hits = 1)

def source_never_cached : Bool := decide ((value graph checked 5 [] h0 20 []).cache = [])
def seeded_source_never_cached : Bool := decide ((value graph checked 5 [h0.val] h0 20 []).cache = [])

def real_diamond : Bool := decide (snapshot (value graph checked 10 [] h3 40 []).result =
    .done (.ok (.nat 24)) [] [h3.val,h1.val,h0.val,h2.val,h1.val,h0.val] 31 ∧
    (value graph checked 10 [] h3 40 []).hits = 1)

def real_conditional : Bool := decide (snapshot (value graph checked 10 [] h4 40 []).result =
    .done (.ok (.nat 12)) [] [h4.val,h0.val] 38)

def real_handle_list : Bool := decide (snapshot (value graph checked 10 [] hl 40 []).result =
    .done (.ok (.nat 24)) [] [hl.val,h0.val,h1.val,h0.val] 35)

def staleC : TypedHandle .nat := ⟨{c.val with generation := 9}, rfl⟩
def wrongC : TypedHandle .bool := ⟨{c.val with outputCode := .bool}, rfl⟩
def stale_beside_live : Bool := decide (
  snapshot (value chain checkedChain 3 [] staleC 10 warm.cache).result =
    .done (.error (.resolution staleC.val .unknownHandle)) [] [staleC.val] 10 ∧
  (value chain checkedChain 3 [] staleC 10 warm.cache).hits = 0)
def wrong_output_beside_live : Bool := decide (
  snapshot (value chain checkedChain 3 [] wrongC 10 warm.cache).result =
    .done (.error (.resolution wrongC.val .unknownHandle)) [] [wrongC.val] 10 ∧
  (value chain checkedChain 3 [] wrongC 10 warm.cache).hits = 0)
def removal_work_only : Bool := decide (
  snapshot (value chain checkedChain 3 [] a 20 warm.cache).result = snapshot warm.result ∧
  (value chain checkedChain 3 [] a 20 warm.cache).bodies = 0 ∧ warm.bodies = 3)

def nestedReg : Registry [] :=
  [⟨20,.unit,.nat,fun _ => identity b⟩,
   ⟨21,.unit,.nat,fun _ => .read c (fun _ => identity stale)⟩,
   ⟨22,.unit,.nat,fun _ => .pure (natValue 7)⟩]
def checkedNested : CheckedRegistry [] 2 :=
  ⟨rfl,nestedReg,by simp [Registry.valid,nestedReg],by decide⟩
def nested := value chain checkedNested 3 [] a 20 []
def nested_fault_retains : Bool := decide (
  snapshot nested.result = .done (.error (.resolution stale.val .unknownHandle))
    [] [a.val,b.val,c.val,stale.val] 14 ∧ nested.bodies = 3 ∧ nested.cache.length = 1 ∧
  (value chain checkedNested 3 [] c 5 nested.cache).hits = 1 ∧
  (value chain checkedNested 3 [] c 5 nested.cache).bodies = 0 ∧
  snapshot (value chain checkedNested 3 [] c 5 nested.cache).result =
    .done (.ok (.nat 7)) [] [c.val] 4)
def nestedFuelReg : Registry [] :=
  [⟨20,.unit,.nat,fun _ => identity b⟩,
   ⟨21,.unit,.nat,fun _ => twoReads⟩,
   ⟨22,.unit,.nat,fun _ => .pure (natValue 7)⟩]
def checkedNestedFuel : CheckedRegistry [] 2 :=
  ⟨rfl,nestedFuelReg,by simp [Registry.valid,nestedFuelReg],by decide⟩
def nestedFuel := value chain checkedNestedFuel 3 [] a 6 []
def nested_exhaust_retains : Bool := decide (
  snapshot nestedFuel.result = .outOfFuel ∧ nestedFuel.bodies = 3 ∧ nestedFuel.cache.length = 1 ∧
  (value chain checkedNestedFuel 3 [] c 5 nestedFuel.cache).hits = 1)

end Lakeport.Memo.Fixtures

def main : IO Unit := do
  unless Lakeport.Memo.Fixtures.chain_warm do throw (IO.userError "FAIL chain_warm")
  IO.println "PASS chain_warm"
  unless Lakeport.Memo.Fixtures.seeded_c_cycle do throw (IO.userError "FAIL seeded_c_cycle")
  IO.println "PASS seeded_c_cycle"
  unless Lakeport.Memo.Fixtures.seeded_b_cycle do throw (IO.userError "FAIL seeded_b_cycle")
  IO.println "PASS seeded_b_cycle"
  unless Lakeport.Memo.Fixtures.depth_guard do throw (IO.userError "FAIL depth_guard")
  IO.println "PASS depth_guard"
  unless Lakeport.Memo.Fixtures.exact_four do throw (IO.userError "FAIL exact_four")
  IO.println "PASS exact_four"
  unless Lakeport.Memo.Fixtures.exact_three do throw (IO.userError "FAIL exact_three")
  IO.println "PASS exact_three"
  unless Lakeport.Memo.Fixtures.compositional_reuse do throw (IO.userError "FAIL compositional_reuse")
  IO.println "PASS compositional_reuse"
  unless Lakeport.Memo.Fixtures.late_fault_retains do throw (IO.userError "FAIL late_fault_retains")
  IO.println "PASS late_fault_retains"
  unless Lakeport.Memo.Fixtures.late_exhaust_retains_hit do throw (IO.userError "FAIL late_exhaust_retains_hit")
  IO.println "PASS late_exhaust_retains_hit"
  unless Lakeport.Memo.Fixtures.source_never_cached do throw (IO.userError "FAIL source_never_cached")
  IO.println "PASS source_never_cached"
  unless Lakeport.Memo.Fixtures.seeded_source_never_cached do throw (IO.userError "FAIL seeded_source_never_cached")
  IO.println "PASS seeded_source_never_cached"
  unless Lakeport.Memo.Fixtures.real_diamond do throw (IO.userError "FAIL real_diamond")
  IO.println "PASS real_diamond"
  unless Lakeport.Memo.Fixtures.real_conditional do throw (IO.userError "FAIL real_conditional")
  IO.println "PASS real_conditional"
  unless Lakeport.Memo.Fixtures.real_handle_list do throw (IO.userError "FAIL real_handle_list")
  IO.println "PASS real_handle_list"
  unless Lakeport.Memo.Fixtures.stale_beside_live do throw (IO.userError "FAIL stale_beside_live")
  IO.println "PASS stale_beside_live"
  unless Lakeport.Memo.Fixtures.wrong_output_beside_live do throw (IO.userError "FAIL wrong_output_beside_live")
  IO.println "PASS wrong_output_beside_live"
  unless Lakeport.Memo.Fixtures.removal_work_only do throw (IO.userError "FAIL removal_work_only")
  IO.println "PASS removal_work_only"
  unless Lakeport.Memo.Fixtures.nested_fault_retains do throw (IO.userError "FAIL nested_fault_retains")
  IO.println "PASS nested_fault_retains"
  unless Lakeport.Memo.Fixtures.nested_exhaust_retains do throw (IO.userError "FAIL nested_exhaust_retains")
  IO.println "PASS nested_exhaust_retains"
