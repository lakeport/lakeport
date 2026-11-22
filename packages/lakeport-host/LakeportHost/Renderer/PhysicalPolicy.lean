import LakeportHost.Reference

namespace Lakeport.Host.Renderer

/-- Full semantic props and physical projections have independent authorities.
The caller supplies observations from text reconciliation, never substituted props. -/
def elementUpdate (id : NodeId) (before after : ViewApi.ElementProps Unit Unit)
    (observed effective : Option String) (semanticChanged : Bool := false) : List Op :=
  let policy := match after.input? with
    | some input => if observed == effective then .preserve else .write input.value
    | none => .preserve
  if before == after && observed == effective && !semanticChanged then []
  else [.setElement id after policy]

theorem elementUpdate_policy_valid (id : NodeId)
    (before after : ViewApi.ElementProps Unit Unit) (observed effective : Option String) (semanticChanged : Bool := false)
    (props : ViewApi.ElementProps Unit Unit) (policy : ViewApi.ValueWrite)
    (h : Op.setElement id props policy ∈ elementUpdate id before after observed effective semanticChanged) :
    props = after ∧ validValueWrite props policy = true := by
  by_cases he : before = after <;> by_cases hv : observed = effective <;>
    cases hi : after.input? <;> simp_all [elementUpdate, validValueWrite]

/-- Ordered, exact update footprint. Full props equality cannot suppress repair. -/
theorem elementUpdate_writes (id : NodeId)
    (before after : ViewApi.ElementProps Unit Unit) (observed effective : Option String) (semanticChanged : Bool := false) :
    (elementUpdate id before after observed effective semanticChanged).flatMap physicalWrites =
      match after.input? with
      | none => []
      | some input => if observed == effective then [] else [(id, input.value)] := by
  unfold elementUpdate
  cases hi : after.input? <;> simp only [hi]
  · split <;> rfl
  · by_cases hv : observed = effective
    · simp [hv, physicalWrites]
    · simp [hv, physicalWrites]

theorem elementUpdate_preserve (id : NodeId)
    (before after : ViewApi.ElementProps Unit Unit) (physical : Option String) :
    (elementUpdate id before after physical physical).flatMap physicalWrites = [] := by
  rw [elementUpdate_writes]
  cases after.input? <;> simp

/-- Physical input projection; platform adapters must conform to this trace. -/
abbrev PhysicalInputs := NodeId → Option String

def applyPhysicalWrites (physical : PhysicalInputs) (writes : List (NodeId × String)) :
    PhysicalInputs :=
  writes.foldl (fun current write => fun id =>
    if id = write.1 then some write.2 else current id) physical

theorem applyPhysicalWrites_nil (physical : PhysicalInputs) :
    applyPhysicalWrites physical [] = physical := rfl

theorem applyPhysicalWrites_at_unwritten (physical : PhysicalInputs)
    (writes : List (NodeId × String)) (id : NodeId)
    (hNo : ∀ value, (id, value) ∉ writes) :
    applyPhysicalWrites physical writes id = physical id := by
  induction writes generalizing physical with
  | nil => rfl
  | cons write rest ih =>
    have hkey : id ≠ write.1 := by
      intro heq
      apply hNo write.2
      simp [heq]
    change applyPhysicalWrites (fun key => if key = write.1 then some write.2 else physical key) rest id = physical id
    rw [ih _ (by intro value hm; exact hNo value (List.mem_cons_of_mem _ hm))]
    simp [hkey]

/-- Metadata/presentation preservation has no hidden value effect. -/
theorem preserve_physical (physical : PhysicalInputs) (id : NodeId)
    (props : ViewApi.ElementProps Unit Unit) :
    applyPhysicalWrites physical (physicalWrites (.setElement id props .preserve)) = physical := rfl

/-- All physical lifecycle mutations are classified by one ordered trace. -/
def physicalTrace (ops : List Op) : List (NodeId × String) :=
  ops.flatMap physicalMutations

end Lakeport.Host.Renderer
