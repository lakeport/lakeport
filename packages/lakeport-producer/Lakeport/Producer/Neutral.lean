import Lakeport.Core.View
namespace Lakeport.ProducerNeutral

inductive Readiness where
  | acceptExternal | drainObserver | halted
  deriving Repr, DecidableEq

/-- Closed only when the selected parameter types are closed data. -/
inductive Input (Event Field Message : Type) where
  | event (handler : Event) (payload : ViewApi.ElementEvent)
  | edit (field : Field) (text : String)
  | message (message : Message)

/-- A click uses the same event delivery path as every other element event. -/
def Input.press (handler : Event) : Input Event Field Message :=
  .event handler ⟨.click, ()⟩

inductive Decision (State Command Metadata Refusal : Type) where
  | accepted (next : State) (commands : List Command) (metadata : Metadata) (inputConsumed : Bool)
  | consumedNoCommit (metadata : Metadata)
  | notConsumed (reason : Refusal)

/-- Static operations, not a value retained in the producer's State. No correctness
    laws are assumed here; concrete adapters must prove their actual images. -/
structure Interface (State Event Field Command Message Metadata Refusal : Type) where
  view : State → ViewApi.CheckedView Event Field
  readiness : State → Readiness
  prepare : State → Input Event Field Message → Nat → Decision State Command Metadata Refusal
  drain : State → Nat → Decision State Command Metadata Refusal

structure Installed (State Command Metadata : Type) where
  state : State
  commands : List Command
  metadata : Metadata
  inputConsumed : Bool

inductive Publication (State Command Metadata Refusal : Type) where
  | installed (result : Installed State Command Metadata)
  | refused (old : State) (reason : Refusal)
  | notDelivered (old : State)

/-- Refusal preserves its reason even if delivery capacity is false. It cannot
    become an installed NoCommit. Capacity/copy rejection is a separate result. -/
def publish (old : D) (deliver : Bool) : Decision D C M R → Publication D C M R
  | .notConsumed reason => .refused old reason
  | .accepted next commands metadata consumed =>
    if deliver then .installed ⟨next,commands,metadata,consumed⟩ else .notDelivered old
  | .consumedNoCommit metadata =>
    if deliver then .installed ⟨old,[],metadata,true⟩ else .notDelivered old

def Publication.state : Publication D C M R → D
  | .installed r => r.state | .refused old _ => old | .notDelivered old => old
def Publication.commands : Publication D C M R → List C
  | .installed r => r.commands | .refused _ _ => [] | .notDelivered _ => []
def Publication.inputConsumed : Publication D C M R → Bool
  | .installed r => r.inputConsumed | .refused _ _ => false | .notDelivered _ => false

theorem refusal_image (old : D) (deliver : Bool) (reason : R) :
    publish old deliver (.notConsumed reason : Decision D C M R) = .refused old reason := rfl
theorem refusal_conservation (old : D) (deliver : Bool) (reason : R) :
    let result := publish old deliver (.notConsumed reason : Decision D C M R)
    result.state = old ∧ result.commands = [] ∧ result.inputConsumed = false := ⟨rfl,rfl,rfl⟩
theorem unpublished_conservation (old : D) (decision : Decision D C M R) :
    (publish old false decision).state = old ∧ (publish old false decision).commands = [] ∧
    (publish old false decision).inputConsumed = false := by
  cases decision <;> exact ⟨rfl,rfl,rfl⟩
theorem consumed_image (old : D) (metadata : M) :
    publish old true (.consumedNoCommit metadata : Decision D C M R) =
      .installed ⟨old,[],metadata,true⟩ := rfl
end Lakeport.ProducerNeutral
