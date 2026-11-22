import LakeportHost.Renderer.Target
import LakeportHost.Protocol

namespace Lakeport.Host.Element
open ViewApi Renderer

/-- Typed element admission uses the production renderer target. -/
abbrev Target := Renderer.Target
abbrev Mounted := Renderer.Mounted
abbrev lower := @Renderer.lower

/-- Handler identity and event payload remain different typed values. -/
structure Delivery (E : Type) where
  handler : E
  event : ElementEvent

abbrev Envelope := Protocol.ElementEnvelope

/-- Exact committed generation also rejects captures queued across binding changes. -/
def admit (mounted : Mounted E F) (epoch : Lakeport.Epoch) (generation : Nat)
    (phase : Protocol.Phase) (envelope : Envelope) :
    Except Protocol.TransportReason (Delivery E) :=
  if phase != .idle then .error .busy
  else if envelope.epoch != epoch then .error .epoch
  else if envelope.generation != generation then .error .oldValueGeneration
  else match mounted.labels.find? (fun a => a.1 == envelope.node) with
    | none => .error .deadTarget
    | some (_, _, .element props) =>
      if !props.enabled then .error .disabled
      else match props.bindings.find? (fun b => b.kind == envelope.event.kind) with
        | none => .error .wrongKind
        | some binding => .ok ⟨binding.handler, envelope.event⟩
    | some _ => .error .wrongKind

theorem admit_busy (m : Mounted E F) (epoch : Lakeport.Epoch) (generation : Nat)
    (phase : Protocol.Phase) (e : Envelope) (h : phase ≠ .idle) :
    admit m epoch generation phase e = .error .busy := by simp [admit, h]

theorem admit_epoch (m : Mounted E F) (epoch : Lakeport.Epoch) (generation : Nat)
    (e : Envelope) (h : e.epoch ≠ epoch) :
    admit m epoch generation .idle e = .error .epoch := by simp [admit, h]

theorem admit_generation (m : Mounted E F) (epoch : Lakeport.Epoch) (generation : Nat)
    (e : Envelope) (he : e.epoch = epoch) (hg : e.generation ≠ generation) :
    admit m epoch generation .idle e = .error .oldValueGeneration := by simp [admit, he, hg]

theorem admit_disabled (m : Mounted E F) (epoch : Lakeport.Epoch) (generation : Nat)
    (e : Envelope) (p : ElementProps E F) (id : NodeId) (seg : Segment)
    (he : e.epoch = epoch) (hg : e.generation = generation) (hp : p.enabled = false)
    (hf : m.labels.find? (fun a => a.1 == e.node) = some (id, seg, .element p)) :
    admit m epoch generation .idle e = .error .disabled := by
  simp [admit, he, hg, hf, hp]

theorem lower_element (p : ElementProps E F) (cs : List (ChildAddress × View E F)) (seg : Segment) :
    lower (.element p cs) seg = .node (seg, .element p)
      (Renderer.fromSingletons (cs.attach.map fun c => lower c.val.2 c.val.1)) .nil := by
  simp only [lower, Renderer.lower]

end Lakeport.Host.Element
