import LakeportHost.Renderer.Forest

namespace Lakeport.Host.Renderer

inductive TargetNode (E F : Type) where
  | text (value : String)
  | element (props : ViewApi.ElementProps E F)
  deriving Repr

/-- Exact semantic input authority on either public representation. -/
def TargetNode.input? : TargetNode E F → Option (Host.InputMetadata × String × F)
  | .element p => match p.content with
    | .input i => some (⟨p.label, p.enabled, i.error⟩, i.value, i.field)
    | _ => none
  | _ => none

/-- Change only the input value, retaining the complete semantic element. -/
def TargetNode.mapInputValue (f : String → String) : TargetNode E F → TargetNode E F
  | .element p => .element {p with content := match p.content with
      | .input i => .input {i with value := f i.value}
      | other => other}
  | other => other

def TargetNode.props : TargetNode E F → Host.Props
  | .text s => .text s
  | .element p => .element (p.map (fun _ => ()) (fun _ => ()))

def TargetNode.kind : TargetNode E F → Host.Kind
  | .text _ => .text
  | .element p => .element (Host.elementCategory p.content)

@[simp] theorem TargetNode.props_kind (n : TargetNode E F) : n.props.kind = n.kind := by
  cases n <;> try rfl
  rename_i p
  cases hc : p.content <;> simp [TargetNode.props, TargetNode.kind, Host.Props.kind,
    ViewApi.ElementProps.map, ViewApi.ElementContent.map, hc, Host.elementCategory, ViewApi.ElementContent.mountKey]

theorem TargetNode.same_kind_allowsChildren (a b : TargetNode E F)
    (h : a.kind = b.kind) : a.props.allowsChildren = b.props.allowsChildren :=
  Host.Props.same_kind_allowsChildren a.props b.props (by simpa using h)

abbrev Target (E F : Type) := Forest (Segment × TargetNode E F)
abbrev Mounted (E F : Type) := Forest (NodeId × Segment × TargetNode E F)
abbrev HostForest := Forest (NodeId × Host.Props)

def eraseTarget (t : Target E F) : Forest (Segment × Host.Props) :=
  t.map (fun a => (a.1, a.2.props))

def eraseMounted (m : Mounted E F) : HostForest :=
  m.map (fun a => (a.1, a.2.2.props))

def mountedTarget (m : Mounted E F) : Target E F :=
  m.map (fun a => (a.2.1, a.2.2))

def mountedTargetProps (m : Mounted E F) : Forest (Segment × Host.Props) :=
  m.map (fun a => (a.2.1, a.2.2.props))

@[simp] theorem mountedTargetProps_eq (m : Mounted E F) :
    eraseTarget (mountedTarget m) = mountedTargetProps m := by
  simp [eraseTarget, mountedTarget, mountedTargetProps, Forest.map_comp, Function.comp_def]

def withSiblings : Target E F → Target E F → Target E F
  | .nil, rest => rest
  | .node a kids _, rest => .node a kids rest

def fromSingletons (ts : List (Target E F)) : Target E F :=
  ts.foldr withSiblings .nil

def lower : ViewApi.View E F → Segment → Target E F
  | .text s, seg => .node (seg, .text s) .nil .nil
  | .element p cs, seg =>
      .node (seg, .element p)
        (fromSingletons (cs.attach.map fun pair =>
          lower pair.val.2 pair.val.1)) .nil
termination_by v => sizeOf v
decreasing_by
  · have h := List.sizeOf_lt_of_mem pair.property
    have hp : sizeOf pair.val.2 < sizeOf pair.val := by cases pair.val; simp; omega
    simp_all
    omega

def lowerChecked (view : ViewApi.CheckedView E F) : Target E F :=
  lower view.tree (.position 0)

theorem lower_singleton (view : ViewApi.View E F) (seg : Segment) :
    ∃ node kids, lower view seg = .node (seg, node) kids .nil := by
  cases view with
  | text s => exact ⟨.text s, .nil, by simp [lower]⟩
  | element p cs => exact ⟨.element p, fromSingletons (cs.attach.map fun pair =>
      lower pair.val.2 pair.val.1), by simp [lower]⟩

def rootSegment : Target E F → Segment
  | .nil => .position 0
  | .node (seg, _) _ _ => seg

@[simp] theorem rootSegment_lower (view : ViewApi.View E F) (seg : Segment) :
    rootSegment (lower view seg) = seg := by
  obtain ⟨node, kids, h⟩ := lower_singleton view seg
  simp [h, rootSegment]

end Lakeport.Host.Renderer
