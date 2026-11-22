import LakeportWeb.Session2.Legacy

namespace Lakeport.Web.Session2.Legacy
open Host Signals DataCodec

/-- The original generic domain: no serialization or inverse assumptions. -/
structure Source (consumer : Reference.Consumer D E F C X) where
  value : D
  invariant : consumer.domainInv value
  valid : (consumer.view value).valid = true

def sourceInitial (consumer : Reference.Consumer D E F C X) : Source consumer :=
  ⟨consumer.initial, consumer.initialInvariant, consumer.initialViewValid⟩

def sourceDecision (consumer : Reference.Consumer D E F C X) :
    Reference.Decision D E F C consumer.view consumer.domainInv →
      ProducerNeutral.Decision (Source consumer) C Metadata Refusal
  | .denied => .consumedNoCommit .denied
  | .noHandler => .consumedNoCommit .noHandler
  | .accepted a => .accepted ⟨a.nextDomain,a.nextInvariant,a.nextViewValid⟩ a.commands .accepted true

/-- A total actual generic producer interface for every original Consumer. -/
def sourceInterface (consumer : Reference.Consumer D E F C X) :
    ProducerNeutral.Interface (Source consumer) E F C X Metadata Refusal where
  view := fun s => ⟨consumer.view s.value,s.valid⟩
  readiness := fun _ => .acceptExternal
  prepare := fun s input _ => sourceDecision consumer (match input with
    | .event event _ => consumer.onEvent s.value s.invariant event
    | .edit field text => consumer.onEvent s.value s.invariant (consumer.routeField field text)
    | .message message => consumer.onExternal s.value s.invariant message)
  drain := fun _ _ => .notConsumed .emptyDrain

def embed (consumer : Reference.Consumer D E F C X)
    (s : Source consumer) (transactions : Nat) : Domain consumer :=
  ⟨s.value,s.invariant,⟨consumer.view s.value,
    s.valid⟩,rfl,transactions⟩

theorem initial_total (consumer : Reference.Consumer D E F C X) :
    initial consumer = .ok (embed consumer (sourceInitial consumer) 0) := rfl

/-- Command order, multiplicity and metadata are preserved by the actual conversion. -/
theorem decision_publish (consumer : Reference.Consumer D E F C X)
    (old : Domain consumer) (d : Reference.Decision D E F C consumer.view consumer.domainInv)
    (deliver : Bool) :
    (ProducerNeutral.publish old deliver (decision consumer old d)).commands =
      (ProducerNeutral.publish (sourceInitial consumer) deliver (sourceDecision consumer d)).commands := by
  cases d <;> cases deliver <;> rfl

theorem decision_never_refuses (consumer : Reference.Consumer D E F C X)
    (old : Domain consumer) (d : Reference.Decision D E F C consumer.view consumer.domainInv)
    (reason : Refusal) : decision consumer old d ≠ .notConsumed reason := by
  cases d <;> intro h <;> cases h

theorem encoded_press (consumer : Reference.Consumer D E F C X)
    (old : Domain consumer) (e : E) (fuel : Nat) :
    (interface consumer).prepare old (.press e) fuel =
      decision consumer old (consumer.onEvent old.value old.invariant e) := rfl

theorem encoded_edit (consumer : Reference.Consumer D E F C X)
    (old : Domain consumer) (f : F) (text : String) (fuel : Nat) :
    (interface consumer).prepare old (.edit f text) fuel =
      decision consumer old (consumer.onEvent old.value old.invariant (consumer.routeField f text)) := rfl

/-- Every source value embeds with a valid view even for wholly noninjective routes. -/
theorem embed_valid (consumer : Reference.Consumer D E F C X)
    (s : Source consumer) (n : Nat) :
    ((embed consumer s n).mapped.tree).valid = true := (embed consumer s n).mapped.valid
theorem decision_publish_value (consumer : Reference.Consumer D E F C X)
    (s : Source consumer) (n : Nat)
    (d : Reference.Decision D E F C consumer.view consumer.domainInv) (deliver : Bool) :
    (ProducerNeutral.publish (embed consumer s n) deliver
      (decision consumer (embed consumer s n) d)).state.value =
    (ProducerNeutral.publish s deliver (sourceDecision consumer d)).state.value := by
  cases d <;> cases deliver <;> rfl

/-- Trace of actual generic producer publications, including capacity refusal.
    Inputs are original E/F/X values, so no physical representability is assumed. -/
def sourceTrace (consumer : Reference.Consumer D E F C X) (old : Source consumer) :
    List (ProducerNeutral.Input E F X × Bool) → Source consumer × List C
  | [] => (old, [])
  | (input, deliver) :: rest =>
    let p := ProducerNeutral.publish old deliver ((sourceInterface consumer).prepare old input 0)
    let tail := sourceTrace consumer p.state rest
    (tail.1, p.commands ++ tail.2)

/-- Commands of an actual generic trace are exactly the ordered concatenation
    of installed source commands; a failed publication contributes none. -/
theorem sourceTrace_cons (consumer : Reference.Consumer D E F C X) (old : Source consumer)
    (input : ProducerNeutral.Input E F X) (deliver : Bool)
    (rest : List (ProducerNeutral.Input E F X × Bool)) :
    sourceTrace consumer old ((input,deliver)::rest) =
      let p := ProducerNeutral.publish old deliver ((sourceInterface consumer).prepare old input 0)
      let tail := sourceTrace consumer p.state rest
      (tail.1,p.commands ++ tail.2) := rfl

/-- Every state in the generic execution trace retains the original invariant
    and original view validity, for every source input and capacity sequence. -/
theorem sourceTrace_valid (consumer : Reference.Consumer D E F C X) (old : Source consumer)
    (inputs : List (ProducerNeutral.Input E F X × Bool)) :
    consumer.domainInv (sourceTrace consumer old inputs).1.value ∧
      (consumer.view (sourceTrace consumer old inputs).1.value).valid = true :=
  ⟨(sourceTrace consumer old inputs).1.invariant,(sourceTrace consumer old inputs).1.valid⟩
end Lakeport.Web.Session2.Legacy
