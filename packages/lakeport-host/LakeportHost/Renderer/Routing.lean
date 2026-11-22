import LakeportHost.Renderer.Target
import LakeportHost.Protocol

namespace Lakeport.Host.Renderer

/-- The route is read from the current committed mounted forest. -/
inductive Routed (E F : Type) where
  | press (event : E)
  | edit (field : F) (value : String)
  deriving DecidableEq

def findMounted? (m : Mounted E F) (id : NodeId) :
    Option (NodeId × Segment × TargetNode E F) :=
  m.labels.find? (fun a => a.1 == id)

def routeNode (node : TargetNode E F) (kind : Protocol.EventKind)
    (payload : String) : Except Protocol.TransportReason (Routed E F) :=
  match node, kind with
  | .element p, .click =>
      if !p.enabled then .error .disabled
      else match p.bindings.find? (fun b => b.kind == .click) with
        | some b => .ok (.press b.handler)
        | none => .error .wrongKind
  | .element p, kind =>
      match p.content, kind with
        | .input i, .input
        | .input i, .compositionStart
        | .input i, .compositionUpdate
        | .input i, .compositionEnd => if p.enabled then .ok (.edit i.field payload) else .error .disabled
        | _, _ => .error .wrongKind
  | _, _ => .error .wrongKind

def route (m : Mounted E F) (id : NodeId) (kind : Protocol.EventKind)
    (payload : String) : Except Protocol.TransportReason (Routed E F) :=
  match findMounted? m id with
  | none => .error .deadTarget
  | some a => routeNode a.2.2 kind payload

/-- A coarse generation is only a stale queue guard, not the text duplicate stamp. -/
def routeEnvelope (m : Mounted E F) (epoch : Lakeport.Epoch)
    (lastValueWriteGen : Protocol.Generation) (e : Protocol.Envelope) :
    Except Protocol.TransportReason (Routed E F) :=
  if e.epoch != epoch then .error .epoch
  else if (e.kind == .input || e.kind == .compositionStart || e.kind == .compositionUpdate ||
      e.kind == .compositionEnd) && e.capturedGen < lastValueWriteGen then
    .error .oldValueGeneration
  else route m e.nodeId e.kind e.payload

theorem findMounted?_sound (m : Mounted E F) (id : NodeId)
    (a : NodeId × Segment × TargetNode E F)
    (h : findMounted? m id = some a) :
    a ∈ m.labels ∧ a.1 = id := by
  unfold findMounted? at h
  have hm := List.find?_some h
  exact ⟨List.mem_of_find?_eq_some h, of_decide_eq_true (by simpa using hm)⟩

theorem route_source (m : Mounted E F) (id : NodeId)
    (kind : Protocol.EventKind) (payload : String) (result : Routed E F)
    (h : route m id kind payload = .ok result) :
    ∃ seg node, (id, seg, node) ∈ m.labels ∧ routeNode node kind payload = .ok result := by
  cases hf : findMounted? m id with
  | none => simp [route, hf] at h
  | some a =>
    obtain ⟨actual, seg, node⟩ := a
    obtain ⟨hm, hid⟩ := findMounted?_sound m id (actual, seg, node) hf
    exact ⟨seg, node, hid ▸ hm, by simpa [route, hf] using h⟩

theorem route_press_source (m : Mounted E F) (id : NodeId)
    (e : E) (payload : String) (h : route m id .click payload = .ok (.press e)) :
    ∃ seg node, (id, seg, node) ∈ m.labels ∧ routeNode node .click payload = .ok (.press e) :=
  route_source m id .click payload (.press e) h

theorem route_edit_source (m : Mounted E F) (id : NodeId)
    (kind : Protocol.EventKind) (f : F) (value : String)
    (h : route m id kind value = .ok (.edit f value)) :
    ∃ seg node, (id, seg, node) ∈ m.labels ∧ routeNode node kind value = .ok (.edit f value) :=
  route_source m id kind value (.edit f value) h

theorem route_dead (m : Mounted E F) (id : NodeId) (k : Protocol.EventKind)
    (v : String) (h : findMounted? m id = none) :
    route m id k v = .error .deadTarget := by simp [route, h]

theorem route_live_click (m : Mounted E F) (id : NodeId) (seg : Segment)
    (p : ViewApi.ElementProps E F) (binding : ViewApi.ElementBinding E) (v : String)
    (h : findMounted? m id = some (id, seg, .element p)) (he : p.enabled = true)
    (hb : p.bindings.find? (fun b => b.kind == .click) = some binding) :
    route m id .click v = .ok (.press binding.handler) := by simp [route, h, routeNode, he, hb]

theorem route_disabled_click (m : Mounted E F) (id : NodeId) (seg : Segment)
    (p : ViewApi.ElementProps E F) (v : String)
    (h : findMounted? m id = some (id, seg, .element p)) (he : p.enabled = false) :
    route m id .click v = .error .disabled := by simp [route, h, routeNode, he]

theorem route_wrong_kind_button (m : Mounted E F) (id : NodeId) (seg : Segment)
    (p : ViewApi.ElementProps E F) (v : String)
    (h : findMounted? m id = some (id, seg, .element p))
    (hc : p.content = .button) :
    route m id .input v = .error .wrongKind := by simp [route, h, routeNode, hc]

theorem route_rejection_state_free (s : S) (m : Mounted E F) (id : NodeId)
    (k : Protocol.EventKind) (v : String) (reason : Protocol.TransportReason)
    (h : route m id k v = .error reason) :
    (s, route m id k v) = (s, .error reason) := by simp [h]

theorem route_source_in_committed_target (m : Mounted E F) (id : NodeId)
    (a : NodeId × Segment × TargetNode E F)
    (h : findMounted? m id = some a) : (a.2.1, a.2.2) ∈ (mountedTarget m).labels := by
  have hs := (findMounted?_sound m id a h).1
  simpa [mountedTarget, Forest.labels_map] using
    (List.mem_map.mpr ⟨a, hs, rfl⟩ : (a.2.1, a.2.2) ∈
      m.labels.map (fun b => (b.2.1, b.2.2)))

theorem mounted_label_in_target (m : Mounted E F)
    (a : NodeId × Segment × TargetNode E F) (h : a ∈ m.labels) :
    (a.2.1, a.2.2) ∈ (mountedTarget m).labels := by
  simpa [mountedTarget, Forest.labels_map] using
    (List.mem_map.mpr ⟨a, h, rfl⟩ : (a.2.1, a.2.2) ∈
      m.labels.map (fun b => (b.2.1, b.2.2)))

theorem route_press_lower_source (m : Mounted E F)
    (view : ViewApi.CheckedView E F) (id : NodeId) (e : E) (payload : String)
    (hprojection : mountedTarget m = lowerChecked view)
    (h : route m id .click payload = .ok (.press e)) :
    ∃ seg node, (seg, node) ∈ (lowerChecked view).labels ∧
      routeNode node .click payload = .ok (.press e) := by
  obtain ⟨seg, node, hm, hp⟩ := route_press_source m id e payload h
  exact ⟨seg, node, hprojection ▸ mounted_label_in_target m _ hm, hp⟩

theorem route_edit_lower_source (m : Mounted E F)
    (view : ViewApi.CheckedView E F) (id : NodeId)
    (kind : Protocol.EventKind) (f : F) (value : String)
    (hprojection : mountedTarget m = lowerChecked view)
    (h : route m id kind value = .ok (.edit f value)) :
    ∃ seg node, (seg, node) ∈ (lowerChecked view).labels ∧
      routeNode node kind value = .ok (.edit f value) := by
  obtain ⟨seg, node, hm, hp⟩ := route_edit_source m id kind f value h
  exact ⟨seg, node, hprojection ▸ mounted_label_in_target m _ hm, hp⟩

end Lakeport.Host.Renderer
