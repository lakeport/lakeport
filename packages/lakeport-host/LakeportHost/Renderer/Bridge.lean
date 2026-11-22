import LakeportHost.Renderer.Reconcile
import LakeportHost.Renderer.Operations

namespace Lakeport.Host.Renderer

/-- The recursive host replica is a projection of the committed annotations.
    Domain routes are erased, never copied into a separate routing table. -/
def hostState (a : Allocation) (m : Mounted E F) : HState :=
  ⟨a.epoch, a.nextId, a.capacity, eraseMounted m⟩

theorem forest_map_eq_nil_iff (f : α → β) (t : Forest α) :
    t.map f = .nil ↔ t = .nil := by
  cases t <;> simp [Forest.map]

theorem hostState_ids (a : Allocation) (m : Mounted E F) :
    (hostState a m).forest.ids = m.labels.map (fun label => label.1) := by
  simp [hostState, HostForest.ids, eraseMounted, Forest.labels_map,
    List.map_map, Function.comp_def]

theorem eraseMounted_legal (m : Mounted E F) :
    HostForest.childrenLegal (eraseMounted m) ↔ legalMountedChildren m := by
  induction m with
  | nil => simp [eraseMounted, Forest.map, HostForest.childrenLegal, legalMountedChildren]
  | node label kids rest hk hr =>
    obtain ⟨id, seg, node⟩ := label
    cases node <;>
      simp_all [eraseMounted, Forest.map, HostForest.childrenLegal,
        legalMountedChildren, TargetNode.props, TargetNode.kind,
        forest_map_eq_nil_iff]

/-- Reconciliation's complete validity proof discharges the recursive host
    interpreter's input invariant. This is not the historical flat-tree bridge. -/
theorem hostState_valid (a : Allocation) (m : Mounted E F)
    (h : ValidMounted a m) : HostForest.valid (hostState a m) := by
  obtain ⟨hcap, hids, hbound, hlegal, _⟩ := h
  refine ⟨hcap, ?_, ?_, ?_⟩
  · simpa [hostState_ids] using hids
  · intro id hm
    rw [hostState_ids] at hm
    obtain ⟨label, hl, rfl⟩ := List.mem_map.mp hm
    exact hbound label hl
  · exact (eraseMounted_legal m).2 hlegal

end Lakeport.Host.Renderer
