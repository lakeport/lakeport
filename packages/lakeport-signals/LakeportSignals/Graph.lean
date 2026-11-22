import LakeportSignals.Read

namespace Lakeport.Signals

/-- Retained graph cells contain only source data or a named, parameterized node. -/
inductive Cell (ds : DataDecls) where
  | source (value : Option Term)
  | node (data : NodeInstance ds)

/-- The graph is keyed by full handles, including every epoch and generation field. -/
structure Graph (ds : DataDecls) where
  authority : Authority
  cells : List (RawHandle × Cell ds)

namespace Graph

/-- First matching full handle. A matching index alone never authorizes a read. -/
def lookup (g : Graph ds) (h : RawHandle) : Option (Cell ds) :=
  (g.cells.find? (fun entry => entry.1 == h)).map Prod.snd

def keys (g : Graph ds) : List RawHandle := g.cells.map Prod.fst

/-- Finite measure for evaluation with visited handles `S`. -/
def remaining (g : Graph ds) (S : List RawHandle) : Nat :=
  (g.keys.filter (fun h => h ∉ S)).length

/-- Structural validity of retained data. Disposal only affects admission, so a
    disposed issued cell may remain in the graph. Registry compatibility belongs
    to activation, outside this predicate. -/
def WF (g : Graph ds) : Prop :=
  g.keys.Nodup ∧
  g.authority.Valid ∧
  ∀ h cell, (h, cell) ∈ g.cells →
    h ∈ g.authority.issued ∧
    h.graphEpoch = g.authority.graphEpoch ∧
    h.moduleEpoch = g.authority.moduleEpoch ∧
    h.namespaceId = g.authority.namespaceId ∧
    match cell with
    | .source none => True
    | .source (some value) => WT ds h.outputCode value
    | .node _ => True

theorem lookup_some_key (g : Graph ds) (h : RawHandle) (cell : Cell ds)
    (found : g.lookup h = some cell) : h ∈ g.keys := by
  unfold lookup at found
  cases hf : g.cells.find? (fun entry => entry.1 == h) with
  | none => simp [hf] at found
  | some entry =>
    have he : entry ∈ g.cells := List.mem_of_find?_eq_some hf
    have hk : entry.1 = h := by
      have hp := List.find?_some hf
      simpa using hp
    simpa [keys, ← hk] using List.mem_map_of_mem (f := Prod.fst) he

private theorem filter_fresh_lt (xs : List RawHandle) (h : RawHandle)
    (S : List RawHandle) (member : h ∈ xs) (fresh : h ∉ S) :
    (xs.filter (fun x => x ∉ h :: S)).length <
      (xs.filter (fun x => x ∉ S)).length := by
  have heq : xs.filter (fun x => x ∉ h :: S) =
      (xs.filter (fun x => x ∉ S)).filter (fun x => x ≠ h) := by
    rw [List.filter_filter]
    congr 1
    funext x
    simp [List.mem_cons]
  rw [heq]
  apply List.length_filter_lt_length_iff_exists.mpr
  exact ⟨h, by simp [member, fresh], by simp⟩

theorem remaining_lt (g : Graph ds) (h : RawHandle) (cell : Cell ds)
    (found : g.lookup h = some cell) (fresh : h ∉ S) :
    g.remaining (h :: S) < g.remaining S := by
  exact filter_fresh_lt g.keys h S (lookup_some_key g h cell found) fresh

theorem remaining_pos (g : Graph ds) (h : RawHandle) (cell : Cell ds)
    (found : g.lookup h = some cell) (fresh : h ∉ S) :
    0 < g.remaining S :=
  Nat.lt_of_le_of_lt (Nat.zero_le _) (remaining_lt g h cell found fresh)

end Graph
end Lakeport.Signals
