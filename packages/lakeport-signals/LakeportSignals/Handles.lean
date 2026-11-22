import LakeportSignals.Data
namespace Lakeport.Signals
abbrev TypedHandle (c : DataCode) := {h : RawHandle // h.outputCode = c}
inductive HandleErr where
  | graphEpoch | moduleEpoch | namespaceId | unknownHandle | disposed | outputCode
  deriving Repr, DecidableEq
structure Authority where
  graphEpoch : Nat
  moduleEpoch : Nat
  namespaceId : Nat
  nextIndex : Nat := 0
  issued : List RawHandle := []
  disposed : List RawHandle := []
  deriving Repr, DecidableEq

def resolve (a : Authority) (h : RawHandle) (c : DataCode) : Except HandleErr Unit :=
  if h.graphEpoch ≠ a.graphEpoch then .error .graphEpoch
  else if h.moduleEpoch ≠ a.moduleEpoch then .error .moduleEpoch
  else if h.namespaceId ≠ a.namespaceId then .error .namespaceId
  else if h ∉ a.issued then
    if h.index < a.nextIndex ∧ !(a.issued.any (fun x => x.index == h.index)) then
      .error .disposed
    else
      .error .unknownHandle
  else if h ∈ a.disposed then .error .disposed
  else if h.outputCode ≠ c then .error .outputCode
  else .ok ()

def fresh (a : Authority) (owner generation : Nat) (c : DataCode) : TypedHandle c :=
  ⟨⟨a.graphEpoch, a.moduleEpoch, a.namespaceId, owner, a.nextIndex, generation, c⟩, rfl⟩
def issue (a : Authority) (owner generation : Nat) (c : DataCode) : Authority × TypedHandle c :=
  let h := fresh a owner generation c
  ({a with nextIndex := a.nextIndex + 1, issued := a.issued ++ [h.val]}, h)

def markDisposed (a : Authority) (h : RawHandle) : Authority :=
  {a with disposed := h :: a.disposed}
def dispose (a : Authority) (h : RawHandle) : Except HandleErr Authority :=
  match resolve a h h.outputCode with
  | .error e => .error e
  | .ok _ => .ok (markDisposed a h)

/-- Constructor-public model: clients must establish this invariant, not assume sealing. -/
def Authority.Valid (a : Authority) : Prop :=
  (∀ h ∈ a.issued, h.index < a.nextIndex) ∧ (∀ h ∈ a.disposed, h ∈ a.issued)

/-- Reclaim disposed handle records from `issued` and `disposed` after commit.
    Because `nextIndex` stays monotonic, compacted-disposed indices remain permanently
    rejected as `.error .disposed` by `resolve` without retaining `O(historical)` lists. -/
def Authority.compact (a : Authority) : Authority :=
  { a with
    issued := a.issued.filter (fun h => !a.disposed.contains h)
    disposed := [] }

theorem resolve_ok_iff (a : Authority) (h : RawHandle) (c : DataCode) :
    resolve a h c = .ok () ↔
      h.graphEpoch = a.graphEpoch ∧ h.moduleEpoch = a.moduleEpoch ∧
      h.namespaceId = a.namespaceId ∧ h ∈ a.issued ∧ h ∉ a.disposed ∧ h.outputCode = c := by
  unfold resolve
  repeat' split <;> simp_all

theorem stale_graph_denied (a : Authority) (h : RawHandle) (c : DataCode)
    (he : h.graphEpoch ≠ a.graphEpoch) : resolve a h c = .error .graphEpoch := by
  simp [resolve, he]

theorem stale_module_denied (a : Authority) (h : RawHandle) (c : DataCode)
    (he : h.moduleEpoch ≠ a.moduleEpoch) : resolve a h c ≠ .ok () := by
  intro hs
  exact he ((resolve_ok_iff a h c).mp hs).2.1

theorem wrong_output_denied (a : Authority) (h : RawHandle) (c : DataCode)
    (he : h.outputCode ≠ c) : resolve a h c ≠ .ok () := by
  intro hs
  exact he ((resolve_ok_iff a h c).mp hs).2.2.2.2.2

theorem disposed_denied (a : Authority) (h : RawHandle) (c : DataCode) :
    resolve (markDisposed a h) h c ≠ .ok () := by
  intro hs
  have hn := ((resolve_ok_iff _ _ _).mp hs).2.2.2.2.1
  exact hn (by simp [markDisposed])

theorem dispose_success_denied (a next : Authority) (h : RawHandle)
    (hs : dispose a h = .ok next) : resolve next h c ≠ .ok () := by
  unfold dispose at hs
  cases hr : resolve a h h.outputCode <;> simp [hr] at hs
  subst next
  exact disposed_denied a h c

theorem fresh_not_issued (a : Authority) (ha : a.Valid) (owner gen : Nat) (c : DataCode) :
    (fresh a owner gen c).val ∉ a.issued := by
  intro hm
  have hi := ha.1 _ hm
  simp [fresh] at hi

theorem issue_valid (a : Authority) (ha : a.Valid) (owner gen : Nat) (c : DataCode) :
    (issue a owner gen c).1.Valid := by
  constructor
  · intro h hm
    simp only [issue, List.mem_append, List.mem_singleton] at hm
    rcases hm with hm | rfl
    · exact Nat.lt_succ_of_lt (ha.1 h hm)
    · simp [fresh, issue]
  · intro h hm
    have hi := ha.2 h hm
    simp [issue, hi]

theorem issue_resolves (a : Authority) (ha : a.Valid) (owner gen : Nat) (c : DataCode) :
    resolve (issue a owner gen c).1 (issue a owner gen c).2.val c = .ok () := by
  apply (resolve_ok_iff _ _ _).mpr
  refine ⟨rfl, rfl, rfl, ?_, ?_, rfl⟩
  · simp [issue]
  · intro hd
    exact fresh_not_issued a ha owner gen c (ha.2 _ hd)

theorem issue_index_monotone (a : Authority) (owner gen : Nat) (c : DataCode) :
    (issue a owner gen c).1.nextIndex = a.nextIndex + 1 := rfl

theorem consecutive_allocations_distinct (a : Authority) (o g o' g' : Nat) (c c' : DataCode) :
    (issue a o g c).2.val ≠ (issue (issue a o g c).1 o' g' c').2.val := by
  intro he
  have hi := congrArg RawHandle.index he
  simp [issue, fresh] at hi

theorem Authority.mem_compact_issued_iff (a : Authority) (h : RawHandle) :
    h ∈ a.compact.issued ↔ h ∈ a.issued ∧ h ∉ a.disposed := by
  simp [Authority.compact]

theorem Authority.compact_valid (a : Authority) (ha : a.Valid) : a.compact.Valid := by
  refine ⟨?_, ?_⟩
  · intro h hm
    exact ha.1 h ((Authority.mem_compact_issued_iff a h).mp hm).1
  · intro h hm
    simp [Authority.compact] at hm

theorem Authority.compact_resolve_ok_iff (a : Authority) (h : RawHandle) (c : DataCode) :
    resolve a.compact h c = .ok () ↔ resolve a h c = .ok () := by
  rw [resolve_ok_iff, resolve_ok_iff]
  simp [Authority.compact, and_assoc]

theorem Authority.compact_disposed_denied (a : Authority) (h : RawHandle) (c : DataCode)
    (hd : h ∈ a.disposed) : resolve a.compact h c ≠ .ok () := by
  intro hs
  have hok := (Authority.compact_resolve_ok_iff a h c).mp hs
  exact ((resolve_ok_iff a h c).mp hok).2.2.2.2.1 hd

theorem Authority.compact_disposed_empty (a : Authority) : a.compact.disposed = [] := rfl

theorem Authority.compact_nextIndex (a : Authority) : a.compact.nextIndex = a.nextIndex := rfl

theorem Authority.compact_idempotent (a : Authority) : a.compact.compact = a.compact := by
  cases a with
  | mk ge me ns ni iss disp =>
    simp only [Authority.compact]
    congr 1
    induction (iss.filter (fun h => !disp.contains h)) with
    | nil => rfl
    | cons x xs _ => simp

theorem Authority.compact_length_le (a : Authority) : a.compact.issued.length ≤ a.issued.length :=
  List.length_filter_le _ _

end Lakeport.Signals
