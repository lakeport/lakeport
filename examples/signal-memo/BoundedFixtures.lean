import LakeportMemo.BoundedTargetData
import LakeportSignals.GraphExamples

namespace Lakeport.Memo.BoundedFixtures
open Signals
open GraphExamples
open Bounded
def ample : Limits := ⟨100,1000000,1000000,1000000⟩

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
def warm := bvalue ample chain checkedChain 3 [] a 20 []

def chain_warm : Bool := decide (snapshot warm.result =
    .done (.ok (.nat 7)) [] [a.val,b.val,c.val] 15)

def seeded_c_cycle : Bool := decide (snapshot (bvalue ample chain checkedChain 3 [c.val] a 20 warm.cache).result =
    .done (.error (.cycle c.val)) [] [a.val,b.val,c.val] 16)

def seeded_b_cycle : Bool := decide (snapshot (bvalue ample chain checkedChain 3 [b.val] a 20 warm.cache).result =
    .done (.error (.cycle b.val)) [] [a.val,b.val] 18)

def depth_guard : Bool := decide (snapshot (bvalue ample chain checkedChain 1 [] b 20 warm.cache).result =
    .outOfFuel ∧ (bvalue ample chain checkedChain 1 [] b 20 warm.cache).hits = 0)

def twoReads : ReadM [] (Val [] .nat) := .read c (fun _ => identity c)
def runTwo (budget : Nat) := body (fun S h b C => bvalue ample chain checkedChain 3 S h b C) [] twoReads budget []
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
def reuse := bvalue ample chain checkedReuse 10 [] a 20 []
def compositional_reuse : Bool := decide (snapshot reuse.result =
    .done (.ok (.nat 7)) [] [a.val,b.val,c.val,b.val] 13 ∧
    reuse.hits = 1 ∧ reuse.bodies = 3 ∧
    (lookup a reuse.cache).map Entry.need = some 3)

def late : ReadM [] (Val [] .nat) := .read c (fun _ => identity stale)
def lateRun := body (fun S h b C => bvalue ample chain checkedChain 3 S h b C) [] late 10 []
def late_fault_retains : Bool := decide (snapshot lateRun.result =
    .done (.error (.resolution stale.val .unknownHandle))
      [.saw (observe c (natValue 7)),.failed stale.val (.resolution stale.val .unknownHandle)]
      [c.val,stale.val] 7 ∧ lateRun.cache.length = 1 ∧
      (bvalue ample chain checkedChain 3 [] c 5 lateRun.cache).hits = 1)

def late_exhaust_retains_hit : Bool := decide ((bvalue ample chain checkedChain 3 [] c 5 (runTwo 3).cache).hits = 1)

def source_never_cached : Bool := decide ((bvalue ample graph checked 5 [] h0 20 []).cache = [])
def seeded_source_never_cached : Bool := decide ((bvalue ample graph checked 5 [h0.val] h0 20 []).cache = [])

def real_diamond : Bool := decide (snapshot (bvalue ample graph checked 10 [] h3 40 []).result =
    .done (.ok (.nat 24)) [] [h3.val,h1.val,h0.val,h2.val,h1.val,h0.val] 31 ∧
    (bvalue ample graph checked 10 [] h3 40 []).hits = 1)

def real_conditional : Bool := decide (snapshot (bvalue ample graph checked 10 [] h4 40 []).result =
    .done (.ok (.nat 12)) [] [h4.val,h0.val] 38)

def real_handle_list : Bool := decide (snapshot (bvalue ample graph checked 10 [] hl 40 []).result =
    .done (.ok (.nat 24)) [] [hl.val,h0.val,h1.val,h0.val] 35)

def staleC : TypedHandle .nat := ⟨{c.val with generation := 9}, rfl⟩
def wrongC : TypedHandle .bool := ⟨{c.val with outputCode := .bool}, rfl⟩
def stale_beside_live : Bool := decide (
  snapshot (bvalue ample chain checkedChain 3 [] staleC 10 warm.cache).result =
    .done (.error (.resolution staleC.val .unknownHandle)) [] [staleC.val] 10 ∧
  (bvalue ample chain checkedChain 3 [] staleC 10 warm.cache).hits = 0)
def wrong_output_beside_live : Bool := decide (
  snapshot (bvalue ample chain checkedChain 3 [] wrongC 10 warm.cache).result =
    .done (.error (.resolution wrongC.val .unknownHandle)) [] [wrongC.val] 10 ∧
  (bvalue ample chain checkedChain 3 [] wrongC 10 warm.cache).hits = 0)
def removal_work_only : Bool := decide (
  snapshot (bvalue ample chain checkedChain 3 [] a 20 warm.cache).result = snapshot warm.result ∧
  (bvalue ample chain checkedChain 3 [] a 20 warm.cache).bodies = 0 ∧ warm.bodies = 3)

def nestedReg : Registry [] :=
  [⟨20,.unit,.nat,fun _ => identity b⟩,
   ⟨21,.unit,.nat,fun _ => .read c (fun _ => identity stale)⟩,
   ⟨22,.unit,.nat,fun _ => .pure (natValue 7)⟩]
def checkedNested : CheckedRegistry [] 2 :=
  ⟨rfl,nestedReg,by simp [Registry.valid,nestedReg],by decide⟩
def nested := bvalue ample chain checkedNested 3 [] a 20 []
def nested_fault_retains : Bool := decide (
  snapshot nested.result = .done (.error (.resolution stale.val .unknownHandle))
    [] [a.val,b.val,c.val,stale.val] 14 ∧ nested.bodies = 3 ∧ nested.cache.length = 1 ∧
  (bvalue ample chain checkedNested 3 [] c 5 nested.cache).hits = 1 ∧
  (bvalue ample chain checkedNested 3 [] c 5 nested.cache).bodies = 0 ∧
  snapshot (bvalue ample chain checkedNested 3 [] c 5 nested.cache).result =
    .done (.ok (.nat 7)) [] [c.val] 4)
def nestedFuelReg : Registry [] :=
  [⟨20,.unit,.nat,fun _ => identity b⟩,
   ⟨21,.unit,.nat,fun _ => twoReads⟩,
   ⟨22,.unit,.nat,fun _ => .pure (natValue 7)⟩]
def checkedNestedFuel : CheckedRegistry [] 2 :=
  ⟨rfl,nestedFuelReg,by simp [Registry.valid,nestedFuelReg],by decide⟩
def nestedFuel := bvalue ample chain checkedNestedFuel 3 [] a 6 []
def nested_exhaust_retains : Bool := decide (
  snapshot nestedFuel.result = .outOfFuel ∧ nestedFuel.bodies = 3 ∧ nestedFuel.cache.length = 1 ∧
  (bvalue ample chain checkedNestedFuel 3 [] c 5 nestedFuel.cache).hits = 1)

def retentionReg : Registry [] :=
 [⟨20,.unit,.nat,fun _=>.pure (natValue 7)⟩,
  ⟨21,.unit,.nat,fun _=>identity c⟩,
  ⟨22,.unit,.nat,fun _=>.pure (natValue 7)⟩,
  ⟨24,.unit,.unit,fun _=>.pure ⟨.unit,.unit⟩⟩]
def retentionR : CheckedRegistry [] 2 := ⟨rfl,retentionReg,by simp [Registry.valid,retentionReg],by decide⟩
def capacity1 : Limits := {ample with maxEntries:=1}
def xyx (L : Limits) := btargets L chain retentionR 10 [] [⟨.nat,a⟩,⟨.nat,b⟩,⟨.nat,a⟩] 20 []
def targetExact (r : Res (List Observation) budget) (terms : List Term) (F : List RawHandle) (rem : Nat) : Bool :=
 match r with
 | .done (.ok vs) D foot left _ => decide (vs.map Observation.value=terms ∧ D=[] ∧ foot=F ∧ left=rem)
 | _ => false
def during_recursion := targetExact (xyx capacity1).result [.nat 7,.nat 7,.nat 7] [a.val,b.val,c.val,a.val] 15 &&
 decide ((xyx capacity1).bodies=4 ∧ (xyx capacity1).hits=0 ∧
 (xyx capacity1).cache.map (fun e=>e.2.handle.val)=[a.val] ∧ (xyx ample).bodies=3 ∧ (xyx ample).hits=1)

def small : Entry [] .nat := ⟨a,natValue 7,[a.val],1,1⟩
def heavyH : TypedHandle .string := ⟨{(natHandle 23).val with outputCode:=.string},rfl⟩
def lightH : TypedHandle .unit := ⟨{(natHandle 24).val with outputCode:=.unit},rfl⟩
def heavy : Entry [] .string := ⟨heavyH,⟨.string "12345678901234567890",.string⟩,[heavyH.val],1,1⟩
def light : Entry [] .unit := ⟨lightH,⟨.unit,.unit⟩,[lightH.val],1,1⟩
def keys (C : Cache []) := C.map (fun e=>e.2.handle.val)
def mixed : Cache [] := [⟨.string,heavy⟩,⟨.unit,light⟩]
def weight98 : Limits := {ample with maxWeight:=98}
def prefix_stop := decide (entryWeight small=42 ∧ entryWeight heavy=59 ∧ entryWeight light=39 ∧
 cacheWeight mixed=98 ∧ keys (admit weight98 ⟨.nat,small⟩ mixed)=[a.val])
def exact : Limits := ⟨1,1,4,42⟩
def limit_boundaries := fits exact small && decide ((admit exact ⟨.nat,small⟩ []).length=1 ∧
 admit {exact with maxEntries:=0} ⟨.nat,small⟩ []=[] ∧
 admit {exact with maxFootprint:=0} ⟨.nat,small⟩ []=[] ∧
 admit {exact with maxPayload:=3} ⟨.nat,small⟩ []=[] ∧
 admit {exact with maxWeight:=41} ⟨.nat,small⟩ []=[] ∧
 (admit ⟨2,2,5,43⟩ ⟨.nat,small⟩ []).length=1 ∧
 keys (admit {ample with maxWeight:=81} ⟨.nat,small⟩ [⟨.unit,light⟩])=[a.val,lightH.val] ∧
 keys (admit {ample with maxWeight:=80} ⟨.nat,small⟩ [⟨.unit,light⟩])=[a.val])
def inflated := {small with need:=2^100}
def oldSame : Cache [] := [⟨.unit,light⟩,⟨.nat,small⟩]
def oversized_preserves := decide (admit {ample with maxWeight:=100} ⟨.nat,inflated⟩ oldSame=oldSame)
def mediumInflated := {small with need:=20}
def retentionGraph : Graph [] := {chain with authority := { chain.authority with issued := lightH.val :: chain.authority.issued }, cells:=chain.cells++[(lightH.val,.node (GraphExamples.node 24))]}
def replaceStart : Cache [] := [⟨.unit,light⟩,⟨.nat,mediumInflated⟩]
def replacement := bvalue ample retentionGraph retentionR 1 [] a 20 replaceStart
def replacement_front := decide (keys replacement.cache=[a.val,lightH.val] ∧ replacement.bodies=1 ∧ replacement.hits=0 ∧
 (lookup a replacement.cache).map Entry.need=some 1 ∧
 (bvalue ample retentionGraph retentionR 1 [] a 20 oldSame).cache=oldSame)
def sameGeneration : TypedHandle .nat := ⟨{a.val with generation:=1},rfl⟩
def sameOutput : TypedHandle .bool := ⟨{a.val with outputCode:=.bool},rfl⟩
def relatedGen : Entry [] .nat := ⟨sameGeneration,natValue 7,[sameGeneration.val],1,1⟩
def relatedOut : Entry [] .bool := ⟨sameOutput,boolValue true,[sameOutput.val],1,1⟩
def fullkey_erase := decide (keys (admit ample ⟨.nat,small⟩ [⟨.nat,relatedGen⟩,⟨.bool,relatedOut⟩,⟨.nat,small⟩,⟨.nat,small⟩])=
 [a.val,sameGeneration.val,sameOutput.val])
def zeroLimits : List Limits := [{ample with maxEntries:=0},{ample with maxFootprint:=0},
 {ample with maxPayload:=0},{ample with maxWeight:=0}]
def zero_limits := zeroLimits.all (fun L=> targetExact (xyx L).result [.nat 7,.nat 7,.nat 7] [a.val,b.val,c.val,a.val] 15 &&
 decide ((xyx L).cache=[] ∧ (xyx L).bodies=4 ∧ (xyx L).hits=0))
def capacity_nested := decide ((bvalue capacity1 chain checkedNested 3 [] a 20 []).cache.length=1 ∧
 (bvalue capacity1 chain checkedNested 3 [] c 5 (bvalue capacity1 chain checkedNested 3 [] a 20 []).cache).hits=1 ∧
 (bvalue capacity1 chain checkedNestedFuel 3 [] a 6 []).cache.length=1 ∧
 (bvalue capacity1 chain checkedNestedFuel 3 [] c 5 (bvalue capacity1 chain checkedNestedFuel 3 [] a 6 []).cache).hits=1)
def clamp_input : Cache [] := [⟨.nat,small⟩,⟨.nat,small⟩,⟨.nat,inflated⟩,⟨.unit,light⟩]
def clamp_oracle := decide (keys (clamp {ample with maxWeight:=100} clamp_input)=[a.val,lightH.val] ∧
 clamp ample oldSame=oldSame ∧ (clamp capacity1 clamp_input).length=1)
def richCode : DataCode := .prod (.named 1024) (.list (.handle .nat))
def richTerm : Term := .ctor 1024 8 (.pair (.int (-1024)) (.string "é"))
def metric_oracle := decide (natWeight 1024=11 ∧ termWeight (.int (-1024))=12 ∧ termWeight (.string "é")=3 ∧
 termWeight (.bytes [1,2,3])=4 ∧ codeWeight richCode=16 ∧ termWeight richTerm=32 ∧
 footprintWeight [a.val,a.val]=35 ∧ handleWeight a.val=16 ∧
 handleWeight {a.val with graphEpoch:=1024}=26 ∧ handleWeight {a.val with moduleEpoch:=1024}=25 ∧
 handleWeight {a.val with namespaceId:=1024}=25 ∧ handleWeight {a.val with owner:=1024}=24 ∧
 handleWeight {a.val with index:=1024}=22 ∧ handleWeight {a.val with generation:=1024}=26 ∧
 handleWeight {a.val with outputCode:=richCode}=31 ∧ entryWeight {small with cost:=1024}=52 ∧
 entryWeight {small with need:=1024}=52 ∧ checkTerm richTerm 31=none ∧ checkTerm richTerm 32=some 0 ∧
 checkCode richCode 15=none ∧ checkCode richCode 16=some 0 ∧ checkHandle a.val 15=none ∧ checkHandle a.val 16=some 0)
def evicted := (xyx capacity1).cache
def unchangedGraph : Graph [] := {chain with cells:=chain.cells++[((natHandle 99).val,.source (some (.nat 9)))]}
def refilled := bvalue capacity1 unchangedGraph retentionR 10 [] b 20 (rawRebase chain unchangedGraph evicted)
def evict_rebase_refill := decide (keys refilled.cache=[b.val] ∧ refilled.bodies=2 ∧ refilled.hits=0 ∧
 snapshot refilled.result=.done (.ok (.nat 7)) [] [b.val,c.val] 17)
def orderedLate (L : Limits) := btargets L chain retentionR 10 [] [⟨.nat,a⟩,⟨.nat,a⟩,⟨.nat,stale⟩] 10 []
def orderedFirst := btargets ample chain retentionR 10 [] [⟨.nat,stale⟩,⟨.nat,a⟩] 10 []
def orderedFuel := btargets ample chain retentionR 10 [] [⟨.nat,a⟩,⟨.nat,a⟩] 1 []
def faultTarget (r : Res (List Observation) budget) (F : List RawHandle) (rem : Nat) := match r with
 | .done (.fault e) D foot left _ => decide (e=Fault.resolution stale.val .unknownHandle ∧ D=[] ∧ foot=F ∧ left=rem)
 | _ => false
def ordered_review := faultTarget (orderedLate ample).result [a.val,a.val,stale.val] 8 &&
 faultTarget orderedFirst.result [stale.val] 10 &&
 faultTarget (orderedLate {ample with maxEntries:=0}).result [a.val,a.val,stale.val] 8 &&
 decide ((orderedLate ample).hits=1 ∧ (orderedLate ample).bodies=1 ∧
 (orderedLate {ample with maxEntries:=0}).hits=0 ∧ (orderedLate {ample with maxEntries:=0}).bodies=2 ∧
 (orderedLate {ample with maxEntries:=0}).cache=[] ∧ orderedFuel.cache.length=1 ∧
 (match orderedFuel.result with | .outOfFuel=>true |_=>false)=true)

end Lakeport.Memo.BoundedFixtures

def main : IO Unit := do
  unless Lakeport.Memo.BoundedFixtures.chain_warm do throw (IO.userError "FAIL chain_warm")
  IO.println "PASS chain_warm"
  unless Lakeport.Memo.BoundedFixtures.seeded_c_cycle do throw (IO.userError "FAIL seeded_c_cycle")
  IO.println "PASS seeded_c_cycle"
  unless Lakeport.Memo.BoundedFixtures.seeded_b_cycle do throw (IO.userError "FAIL seeded_b_cycle")
  IO.println "PASS seeded_b_cycle"
  unless Lakeport.Memo.BoundedFixtures.depth_guard do throw (IO.userError "FAIL depth_guard")
  IO.println "PASS depth_guard"
  unless Lakeport.Memo.BoundedFixtures.exact_four do throw (IO.userError "FAIL exact_four")
  IO.println "PASS exact_four"
  unless Lakeport.Memo.BoundedFixtures.exact_three do throw (IO.userError "FAIL exact_three")
  IO.println "PASS exact_three"
  unless Lakeport.Memo.BoundedFixtures.compositional_reuse do throw (IO.userError "FAIL compositional_reuse")
  IO.println "PASS compositional_reuse"
  unless Lakeport.Memo.BoundedFixtures.late_fault_retains do throw (IO.userError "FAIL late_fault_retains")
  IO.println "PASS late_fault_retains"
  unless Lakeport.Memo.BoundedFixtures.late_exhaust_retains_hit do throw (IO.userError "FAIL late_exhaust_retains_hit")
  IO.println "PASS late_exhaust_retains_hit"
  unless Lakeport.Memo.BoundedFixtures.source_never_cached do throw (IO.userError "FAIL source_never_cached")
  IO.println "PASS source_never_cached"
  unless Lakeport.Memo.BoundedFixtures.seeded_source_never_cached do throw (IO.userError "FAIL seeded_source_never_cached")
  IO.println "PASS seeded_source_never_cached"
  unless Lakeport.Memo.BoundedFixtures.real_diamond do throw (IO.userError "FAIL real_diamond")
  IO.println "PASS real_diamond"
  unless Lakeport.Memo.BoundedFixtures.real_conditional do throw (IO.userError "FAIL real_conditional")
  IO.println "PASS real_conditional"
  unless Lakeport.Memo.BoundedFixtures.real_handle_list do throw (IO.userError "FAIL real_handle_list")
  IO.println "PASS real_handle_list"
  unless Lakeport.Memo.BoundedFixtures.stale_beside_live do throw (IO.userError "FAIL stale_beside_live")
  IO.println "PASS stale_beside_live"
  unless Lakeport.Memo.BoundedFixtures.wrong_output_beside_live do throw (IO.userError "FAIL wrong_output_beside_live")
  IO.println "PASS wrong_output_beside_live"
  unless Lakeport.Memo.BoundedFixtures.removal_work_only do throw (IO.userError "FAIL removal_work_only")
  IO.println "PASS removal_work_only"
  unless Lakeport.Memo.BoundedFixtures.nested_fault_retains do throw (IO.userError "FAIL nested_fault_retains")
  IO.println "PASS nested_fault_retains"
  unless Lakeport.Memo.BoundedFixtures.nested_exhaust_retains do throw (IO.userError "FAIL nested_exhaust_retains")
  IO.println "PASS nested_exhaust_retains"
  unless Lakeport.Memo.BoundedFixtures.during_recursion do throw (IO.userError "FAIL during_recursion")
  IO.println "PASS during_recursion"
  unless Lakeport.Memo.BoundedFixtures.prefix_stop do throw (IO.userError "FAIL prefix_stop")
  IO.println "PASS prefix_stop"
  unless Lakeport.Memo.BoundedFixtures.limit_boundaries do throw (IO.userError "FAIL limit_boundaries")
  IO.println "PASS limit_boundaries"
  unless Lakeport.Memo.BoundedFixtures.oversized_preserves do throw (IO.userError "FAIL oversized_preserves")
  IO.println "PASS oversized_preserves"
  unless Lakeport.Memo.BoundedFixtures.replacement_front do throw (IO.userError "FAIL replacement_front")
  IO.println "PASS replacement_front"
  unless Lakeport.Memo.BoundedFixtures.fullkey_erase do throw (IO.userError "FAIL fullkey_erase")
  IO.println "PASS fullkey_erase"
  unless Lakeport.Memo.BoundedFixtures.zero_limits do throw (IO.userError "FAIL zero_limits")
  IO.println "PASS zero_limits"
  unless Lakeport.Memo.BoundedFixtures.capacity_nested do throw (IO.userError "FAIL capacity_nested")
  IO.println "PASS capacity_nested"
  unless Lakeport.Memo.BoundedFixtures.clamp_oracle do throw (IO.userError "FAIL clamp_oracle")
  IO.println "PASS clamp_oracle"
  unless Lakeport.Memo.BoundedFixtures.metric_oracle do throw (IO.userError "FAIL metric_oracle")
  IO.println "PASS metric_oracle"
  unless Lakeport.Memo.BoundedFixtures.evict_rebase_refill do throw (IO.userError "FAIL evict_rebase_refill")
  IO.println "PASS evict_rebase_refill"
  unless Lakeport.Memo.BoundedFixtures.ordered_review do throw (IO.userError "FAIL ordered_review")
  IO.println "PASS ordered_review"
