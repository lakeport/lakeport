import Consumers
-- Independent semantic reference: no executable Session or protocol codec import.
namespace LegacyReference
open Lakeport Lakeport.Web

def consumer := Consumers.app
structure ReferenceState where
  domain : AppSlice.State
  generation : Nat
  commitId : Nat
  nextSeq : Nat
  phase : Nat

/-- Reference initialization/presentation clocks, independent of mounted IDs. -/
def initial : ReferenceState := ⟨consumer.initial,0,0,0,0⟩
def boot : ReferenceState := {initial with generation := 1,nextSeq := 1,phase := 2}
def idle : ReferenceState := {boot with nextSeq := 2,phase := 0}
structure Observation where
  cause : Nat
  state : ReferenceState
  commands : Nat

def decide (state : ReferenceState)
    (decision : Reference.Decision AppSlice.State AppSlice.Event AppSlice.Field AppSlice.Command
      consumer.view consumer.domainInv) : Observation :=
  match decision with
  | .denied => ⟨0,{state with nextSeq := state.nextSeq+1},0⟩
  | .noHandler => ⟨1,{state with nextSeq := state.nextSeq+1},0⟩
  | .accepted accepted =>
      let next := {state with domain := accepted.nextDomain,generation := state.generation+1,commitId := state.commitId+1,nextSeq := state.nextSeq+1,phase := 1}
      ⟨999,next,accepted.commands.length⟩

def denied := decide idle (consumer.onExternal idle.domain True.intro (.baseReply ⟨999,0,0⟩ 1 7))
def noHandler := decide idle (consumer.onExternal idle.domain True.intro (.rowReply ⟨7,0,0⟩ 1 1 7))

/-- The reference reads semantic input values directly, without emitted ops,
    mounted serial allocation, browser caches, or either production codec. -/
def firstInput : ViewApi.View E F → Option (F × String)
  | .text _ => none
  | .element props children =>
      match props.content with
      | .input input => some (input.field,input.value)
      | _ => (children.attach.filterMap fun child => firstInput child.val.2).head?
termination_by view => sizeOf view
decreasing_by
  have memberSize := List.sizeOf_lt_of_mem child.property
  have component : sizeOf child.val.2 < sizeOf child.val := by cases child.val; simp; omega
  simp_all
  omega

def observation : Option Observation :=
  (firstInput (consumer.view idle.domain)).map fun (_,committed) =>
    let captured := committed
    if captured == committed then ⟨2,{idle with nextSeq := idle.nextSeq+1},0⟩
    else ⟨999,idle,0⟩

def observe (result : Observation) : List Nat :=
  if result.cause == 999 then [999] else
    [result.cause,0,result.commands,result.state.phase,result.state.generation,
      result.state.commitId,result.state.nextSeq,result.state.domain.counter.count,
      result.state.domain.form.draft.length]

#guard observe denied == [0,0,0,0,1,0,3,0,0]
#guard observe noHandler == [1,0,0,0,1,0,3,0,0]
#guard observation.map observe == some [2,0,0,0,1,0,3,0,0]
#eval observe denied
#eval observe noHandler
#eval observation.map observe
end LegacyReference
