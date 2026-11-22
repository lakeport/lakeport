import LakeportHost.Renderer.TextInvariant
namespace Lakeport.Host.Renderer

/-- Both representations use the exact mounted input authority. -/
theorem findMounted_projected_input (mounted : Mounted E F) (id actual : NodeId)
    (seg : Segment) (node : TargetNode E F) (metadata : InputMetadata)
    (committed : String) (field : F)
    (h : findMounted? mounted id = some (actual, seg, node))
    (hp : node.input? = some (metadata, committed, field)) :
    actual = id ∧ (id, committed) ∈ inputLabels mounted ∧
      mountedInputValue? mounted id = some committed := by
  obtain ⟨hm, hid⟩ := findMounted?_sound mounted id (actual, seg, node) h
  have hid' : actual = id := hid
  subst actual
  refine ⟨rfl, ?_, ?_⟩
  · apply List.mem_filterMap.mpr
    exact ⟨(id, seg, node), hm, by simp [inputLabel?, hp]⟩
  · simp [mountedInputValue?, h, hp]

theorem findMounted_generic_input (mounted : Mounted E F) (id actual : NodeId)
    (seg : Segment) (p : ViewApi.ElementProps E F) (committed : String)
    (field : F) (error : Option String)
    (h : findMounted? mounted id = some (actual, seg, .element p))
    (placeholder : String) (mode : ViewApi.InputMode)
    (hc : p.content = .input { value := committed, field := field, error := error, placeholder := placeholder, mode := mode }) :
    actual = id ∧ (id, committed) ∈ inputLabels mounted ∧
      mountedInputValue? mounted id = some committed :=
  findMounted_projected_input mounted id actual seg (.element p)
    ⟨p.label, p.enabled, error⟩ committed field h (by simp [TargetNode.input?, hc])

/-- Updating a generic input retains every semantic property and subscription. -/
theorem mapInputValue_generic (p : ViewApi.ElementProps E F)
    (value : String) (field : F) (error : Option String) (f : String → String)
    (placeholder : String) (mode : ViewApi.InputMode)
    (hc : p.content = .input { value := value, field := field, error := error, placeholder := placeholder, mode := mode }) :
    TargetNode.mapInputValue f (.element p) =
      .element {p with content := .input { value := f value, field := field, error := error, placeholder := placeholder, mode := mode }} := by
  simp [TargetNode.mapInputValue, hc]

end Lakeport.Host.Renderer
