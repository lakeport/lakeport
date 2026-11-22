import LakeportWeb.Session2.Step
import LakeportWeb.Consumer
namespace Lakeport.Web.Session2.Legacy
open Host Host.Protocol Host.Renderer Signals DataCodec

inductive Metadata where
  | accepted | denied | noHandler
  deriving Repr, DecidableEq
inductive Refusal where
  | emptyDrain | unready
  deriving Repr, DecidableEq

/-- Proofs are earned by the transport-independent reference Consumer and actual checkView calls.
    transactions is an adapter-owned acceptance count, not an old App clock. -/
structure Domain (consumer : Reference.Consumer D E F C X) where
  value : D
  invariant : consumer.domainInv value
  mapped : ViewApi.CheckedView E F
  mappedExact : mapped.tree = consumer.view value
  transactions : Nat

def initial (consumer : Reference.Consumer D E F C X) :
    Except Refusal (Domain consumer) :=
  .ok ⟨consumer.initial, consumer.initialInvariant,
    ⟨consumer.view consumer.initial,
      consumer.initialViewValid⟩, rfl, 0⟩

def decision (consumer : Reference.Consumer D E F C X)
    (old : Domain consumer) :
    Reference.Decision D E F C consumer.view consumer.domainInv →
      ProducerNeutral.Decision (Domain consumer) C Metadata Refusal
  | .denied => .consumedNoCommit .denied
  | .noHandler => .consumedNoCommit .noHandler
  | .accepted accepted =>
      .accepted
        ⟨accepted.nextDomain, accepted.nextInvariant,
          ⟨consumer.view accepted.nextDomain,
            accepted.nextViewValid⟩,
          rfl, old.transactions + 1⟩
        accepted.commands .accepted true

def interface (consumer : Reference.Consumer D E F C X) :
    ProducerNeutral.Interface (Domain consumer) E F C X Metadata Refusal where
  view := fun old => old.mapped
  readiness := fun _ => .acceptExternal
  prepare := fun old input _ =>
    match input with
    | .event event _ => decision consumer old (consumer.onEvent old.value old.invariant event)
    | .edit field text => decision consumer old
            (consumer.onEvent old.value old.invariant (consumer.routeField field text))
    | .message message => decision consumer old (consumer.onExternal old.value old.invariant message)
  drain := fun _ _ => .notConsumed .emptyDrain

def consumedCause : Metadata → Spec.ConsumedCause
  | .noHandler => .noHandler
  | .accepted | .denied => .denied

/-- This wrapper adds no Schema, App.Aggregate or App-specific law requirement to
    Consumer. Command encoding belongs to this actual Spec via commandImage. Concrete codecs/images need their own actual evidence. -/
def specification (consumer : Reference.Consumer D E F C X)
    (image : Host.Protocol.CommandId → C → Except CE Bytes) (decodeNamed : Nat → Bytes → Except IE X)
    (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode) :
    Spec (Domain consumer) X Metadata Refusal CE IE E F C where
  producer := interface consumer
  unready := fun _ => .unready
  emptyDrain := .emptyDrain
  consumedCause := consumedCause
  commandImage := image
  decodeNamed := decodeNamed
  fuel := fuel
  profile := profile
  mode := mode
  appCommit := fun old => ⟨old.transactions⟩
  descriptor := descriptor
end Lakeport.Web.Session2.Legacy

namespace Lakeport.Web.Session2.Legacy
/-- Every installed reference domain retains the consumer's actual invariant. -/
theorem domain_invariant (consumer : Reference.Consumer D E F C X)
    (domain : Domain consumer) :
    consumer.domainInv domain.value := domain.invariant

/-- The reference view is the checked mapped consumer view, not a transport oracle. -/
theorem domain_view_exact (consumer : Reference.Consumer D E F C X)
    (domain : Domain consumer) :
    domain.mapped.tree = consumer.view domain.value :=
  domain.mappedExact
end Lakeport.Web.Session2.Legacy
