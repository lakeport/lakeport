import LakeportHost.Renderer.LegacyDomain

namespace Lakeport.Host.Renderer.LegacyDomain

inductive View (E F : Type) where
  | text (value : String)
  | button (props : SourceButtonProps E)
  | input (props : InputProps F)
  | group (children : List (View E F))
  | rawKeyed (children : List (ViewApi.Identity × View E F))

def View.translate : View E F → ViewApi.View E F
  | .text s => .text s
  | .button p => .element (buttonElement ⟨p.label, p.enabled⟩ p.press) []
  | .input p => .element (inputElement ⟨p.label, true, p.error⟩ p.value p.field) []
  | .group cs => .element {} (cs.attach.zipIdx.map fun (c, i) => (.position i, c.val.translate))
  | .rawKeyed cs => .element {} (cs.map fun c => (.keyed c.1, c.2.translate))
termination_by v => sizeOf v
decreasing_by
  · have h := List.sizeOf_lt_of_mem c.property
    simp_all; omega
  · have h := List.sizeOf_lt_of_mem (by assumption : c ∈ cs)
    have hp : sizeOf c.2 < sizeOf c := by cases c; simp; omega
    simp_all; omega

def View.valid (v : View E F) : Bool := v.translate.valid
structure CheckedView (E F : Type) where
  tree : View E F
  valid : tree.valid = true

def CheckedView.translate (v : CheckedView E F) : ViewApi.CheckedView E F :=
  ⟨v.tree.translate, v.valid⟩

def OriginalTarget : Target E F → Prop
  | .nil => True
  | .node (_, n) k r => (∃ s : Node E F, n = s.embed) ∧ OriginalTarget k ∧ OriginalTarget r

theorem original_withSiblings (a b : Target E F)
    (ha : OriginalTarget a) (hb : OriginalTarget b) : OriginalTarget (withSiblings a b) := by
  cases a with
  | nil => exact hb
  | node l k r => exact ⟨ha.1, ha.2.1, hb⟩

theorem original_fromSingletons (ts : List (Target E F))
    (h : ∀ t ∈ ts, OriginalTarget t) : OriginalTarget (fromSingletons ts) := by
  induction ts with
  | nil => trivial
  | cons a rest ih =>
    exact original_withSiblings a _ (h a (by simp)) (ih (by intro t ht; exact h t (by simp [ht])))

theorem lower_original (v : View E F) (seg : Segment) : OriginalTarget (lower v.translate seg) := by
  cases v with
  | text s =>
    simp only [View.translate, lower, OriginalTarget]
    exact ⟨⟨.text s, rfl⟩, trivial, trivial⟩
  | button p =>
    simp only [View.translate, lower, OriginalTarget]
    exact ⟨⟨.button ⟨p.label, p.enabled⟩ p.press, rfl⟩, trivial, trivial⟩
  | input p =>
    simp only [View.translate, lower, OriginalTarget]
    exact ⟨⟨.input ⟨p.label, true, p.error⟩ p.value p.field, rfl⟩, trivial, trivial⟩
  | group cs =>
    simp only [View.translate, lower]
    refine ⟨⟨.group, rfl⟩, original_fromSingletons _ ?_, trivial⟩
    intro t ht
    obtain ⟨pair, _, rfl⟩ := List.mem_map.mp ht
    obtain ⟨⟨c, i⟩, hc, he⟩ := List.mem_map.mp pair.property
    simp only at he
    have hv := congrArg Prod.snd he
    simp only at hv
    rw [← hv]
    exact lower_original c.val _
  | rawKeyed cs =>
    simp only [View.translate, lower]
    refine ⟨⟨.group, rfl⟩, original_fromSingletons _ ?_, trivial⟩
    intro t ht
    obtain ⟨pair, _, rfl⟩ := List.mem_map.mp ht
    obtain ⟨c, hc, he⟩ := List.mem_map.mp pair.property
    have he2 := congrArg Prod.snd he
    simp only at he2
    rw [← he2]
    exact lower_original c.2 _
termination_by sizeOf v
decreasing_by
  · have h := List.sizeOf_lt_of_mem c.property; simp_all; omega
  · have h := List.sizeOf_lt_of_mem hc
    have hp : sizeOf c.2 < sizeOf c := by cases c; simp; omega
    simp_all; omega

/-- Target erasure recovers every original node and retains all IDs and segments. -/
theorem mounted_image (m : Mounted E F) (h : OriginalTarget (mountedTarget m)) :
    ∃ source, m = embed source := by
  induction m with
  | nil => exact ⟨.nil, rfl⟩
  | node l k r hk hr =>
    rcases l with ⟨id, seg, n⟩
    obtain ⟨⟨s, hs⟩, hkids, hrest⟩ := h
    change n = s.embed at hs
    subst n
    obtain ⟨sk, hsk⟩ := hk hkids
    obtain ⟨sr, hsr⟩ := hr hrest
    exact ⟨.node (id, seg, s) sk sr, by change Forest.node _ k r = Forest.node _ (embed sk) (embed sr); rw [hsk, hsr]⟩

theorem reconcile_original (a : Allocation) (old : Mounted E F) (v : View E F)
    (seg : Segment) (m : Mounted E F) (a' : Allocation)
    (h : reconcile a old (lower v.translate seg) = .ok (m, a')) :
    ∃ source, m = embed source := by
  apply mounted_image
  rw [reconcile_target_erasure a old _ m a' h]
  exact lower_original v seg

theorem prepare_original (old : ConsistentReplica E F) (next : CheckedView E F)
    (staged : List TextRecord)
    (exact : TextRecordsExact old.replica.mounted staged)
    (consistent : TextConsistent old.replica.mounted staged)
    (generation : Nat) (candidate : ConsistentReplica E F) (ops : List Host.Op)
    (prepared : prepareViewChecked old next.translate staged exact consistent generation = .ok (candidate, ops)) :
    ∃ source, candidate.replica.mounted = embed source := by
  have h := prepareViewChecked_source old next.translate staged exact consistent generation candidate ops prepared
  unfold prepareView at h
  split at h
  · simp at h
  · rename_i m a hr
    split at h
    · simp at h
    · simp only [Except.ok.injEq, Prod.mk.injEq] at h
      have hm := congrArg Replica.mounted h.1
      simp only at hm
      rw [← hm]
      exact reconcile_original old.replica.allocation old.replica.mounted next.tree (.position 0) m a hr

/-- Row 682 on the complete original checked syntax. No provenance or safety
premise: the actual prepare result earns its source image internally. -/
theorem prepareViewChecked_exact_candidate_host_original
    (old : ConsistentReplica E F) (next : CheckedView E F)
    (staged : List TextRecord)
    (exact : TextRecordsExact old.replica.mounted staged)
    (consistent : TextConsistent old.replica.mounted staged)
    (generation : Nat) (candidate : ConsistentReplica E F) (ops : List Host.Op)
    (prepared : prepareViewChecked old next.translate staged exact consistent generation = .ok (candidate, ops)) :
    runBatch (hostState old.replica.allocation (observedOld staged old.replica.mounted)) ops =
      .ok (hostState candidate.replica.allocation
        (committedNew candidate.replica.textRecords candidate.replica.mounted)) := by
  obtain ⟨source, hs⟩ := prepare_original old next staged exact consistent generation candidate ops prepared
  exact prepareViewChecked_exact_candidate_host old next.translate staged exact consistent generation candidate ops prepared

end Lakeport.Host.Renderer.LegacyDomain
