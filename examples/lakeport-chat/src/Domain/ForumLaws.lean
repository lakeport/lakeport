import Domain.ChatStore
/-!
# Forum laws (proof-only)

Forum channels list posts (threads) through `filterForumPosts`, `sortPosts` and `pinnedFirst`, with
tag pills toggled by `toggleTag` and the solved bit flipped by `togglePostSolved`. These laws pin the
behaviour down: the filter is exactly the conjunction of its three criteria, an empty filter is the
identity, adding a tag only narrows, toggles are involutions, and sorting never drops a post.
-/
namespace Harbor

/-- Filter soundness and completeness: a post is listed exactly when it is a post of the channel,
    carries every active tag, passes the solved filter and matches the search query. -/
theorem mem_filterForumPosts (posts : List Thread) (tags : List ForumTag) (solvedOnly : Bool) (q : String)
    (p : Thread) :
    p ∈ filterForumPosts posts tags solvedOnly q ↔
      p ∈ posts ∧ (∀ t ∈ tags, p.tags.contains t = true) ∧ (solvedOnly = true → p.solved = true) ∧
        matchesSearch p q = true := by
  unfold filterForumPosts hasTags
  simp only [List.mem_filter, Bool.and_eq_true, List.all_eq_true, Bool.or_eq_true, Bool.not_eq_true']
  constructor
  · rintro ⟨hp, ⟨⟨ht, hs⟩, hq⟩⟩
    refine ⟨hp, ht, ?_, hq⟩
    intro hso
    rcases hs with hs | hs
    · rw [hso] at hs; cases hs
    · exact hs
  · rintro ⟨hp, ht, hs, hq⟩
    refine ⟨hp, ⟨⟨ht, ?_⟩, hq⟩⟩
    cases solvedOnly
    · exact Or.inl rfl
    · exact Or.inr (hs rfl)

/-- The empty query matches every post. -/
theorem matchesSearch_empty (p : Thread) : matchesSearch p "" = true := by
  simp [matchesSearch, containsCI]

/-- Identity law: no tags, no solved filter and no query list every post, in order. -/
theorem filterForumPosts_identity (posts : List Thread) : filterForumPosts posts [] false "" = posts := by
  unfold filterForumPosts
  rw [List.filter_eq_self]
  intro p _
  simp [hasTags, matchesSearch_empty]

/-- Narrowing law: adding a tag can only remove posts. -/
theorem filterForumPosts_narrow (posts : List Thread) (t : ForumTag) (tags : List ForumTag) (so : Bool)
    (q : String) (p : Thread) (h : p ∈ filterForumPosts posts (t :: tags) so q) :
    p ∈ filterForumPosts posts tags so q := by
  rw [mem_filterForumPosts] at h ⊢
  obtain ⟨hp, ht, hs, hq⟩ := h
  exact ⟨hp, fun u hu => ht u (List.mem_cons_of_mem _ hu), hs, hq⟩

/-- The solved filter only narrows. -/
theorem filterForumPosts_solved_narrow (posts : List Thread) (tags : List ForumTag) (q : String) (p : Thread)
    (h : p ∈ filterForumPosts posts tags true q) : p ∈ filterForumPosts posts tags false q := by
  rw [mem_filterForumPosts] at h ⊢
  obtain ⟨hp, ht, _, hq⟩ := h
  exact ⟨hp, ht, (fun hf => nomatch hf), hq⟩

/-- Filtering twice with the same criteria is filtering once. -/
theorem filterForumPosts_idempotent (posts : List Thread) (tags : List ForumTag) (so : Bool) (q : String) :
    filterForumPosts (filterForumPosts posts tags so q) tags so q = filterForumPosts posts tags so q := by
  unfold filterForumPosts
  rw [List.filter_filter]
  congr 1
  funext p
  simp

/-- Every listed post carries every active tag (soundness, list form). -/
theorem filterForumPosts_sound (posts : List Thread) (tags : List ForumTag) (so : Bool) (q : String) :
    ∀ p ∈ filterForumPosts posts tags so q, ∀ t ∈ tags, t ∈ p.tags := by
  intro p hp t ht
  have := ((mem_filterForumPosts posts tags so q p).mp hp).2.1 t ht
  simpa using this

/-! ## Tag toggles -/

/-- Toggling never introduces a duplicate tag. -/
theorem toggleTag_nodup (t : ForumTag) (xs : List ForumTag) (h : xs.Nodup) : (toggleTag t xs).Nodup := by
  unfold toggleTag
  split
  · exact h.erase t
  · rename_i hc
    rw [List.nodup_append]
    refine ⟨h, by simp, ?_⟩
    intro a ha b hb
    simp only [List.mem_singleton] at hb
    subst hb
    intro heq
    subst heq
    simp_all

/-- Toggling a tag that is off turns it on, keeping every other tag. -/
theorem toggleTag_on (t : ForumTag) (xs : List ForumTag) (h : t ∉ xs) : toggleTag t xs = xs ++ [t] := by
  simp [toggleTag, h]

/-- Toggling twice from "off" restores the exact list. -/
theorem toggleTag_toggleTag_off (t : ForumTag) (xs : List ForumTag) (h : t ∉ xs) :
    toggleTag t (toggleTag t xs) = xs := by
  rw [toggleTag_on t xs h]
  unfold toggleTag
  rw [ite_eq_left_iff.mpr (by simp)]
  rw [List.erase_append_right _ h]
  simp

/-- Tag toggle involution: toggling twice restores membership of every tag (for duplicate-free lists,
    which `toggleTag_nodup` guarantees). -/
theorem toggleTag_involutive (t k : ForumTag) (xs : List ForumTag) (h : xs.Nodup) :
    (toggleTag t (toggleTag t xs)).contains k = xs.contains k := by
  by_cases ht : t ∈ xs
  · have hne : t ∉ xs.erase t := List.Nodup.not_mem_erase h
    have h1 : toggleTag t xs = xs.erase t := by simp [toggleTag, ht]
    rw [h1, toggleTag_on t _ hne]
    by_cases hk : k = t
    · subst hk; simp [ht]
    · simp only [List.contains_eq_mem]
      simp [List.mem_erase_of_ne hk, hk]
  · rw [toggleTag_toggleTag_off t xs ht]

/-! ## Solved lifecycle -/

/-- Solved toggle involution: toggling a post's solved bit twice restores the exact post list. -/
theorem togglePostSolved_involutive (pid : String) (posts : List Thread) :
    togglePostSolved pid (togglePostSolved pid posts) = posts := by
  unfold togglePostSolved
  rw [List.map_map]
  conv => rhs; rw [← List.map_id posts]
  congr 1
  funext p
  cases p
  rename_i id _ _ _ _ _ _ _ _ _ _ _
  by_cases h : id = pid <;> simp [h]

/-- The solved toggle preserves the number of posts. -/
theorem togglePostSolved_length (pid : String) (posts : List Thread) :
    (togglePostSolved pid posts).length = posts.length := by
  simp [togglePostSolved]

/-- The solved toggle preserves every post id, in order. -/
theorem togglePostSolved_ids (pid : String) (posts : List Thread) :
    (togglePostSolved pid posts).map Thread.id = posts.map Thread.id := by
  unfold togglePostSolved
  rw [List.map_map]
  congr 1
  funext p
  simp only [Function.comp]
  split <;> rfl

/-- Frame law: every other post is untouched. -/
theorem togglePostSolved_frame (pid : String) (posts : List Thread) (p : Thread) (hp : p ∈ posts)
    (hne : p.id ≠ pid) : p ∈ togglePostSolved pid posts := by
  unfold togglePostSolved
  exact List.mem_map.mpr ⟨p, hp, by simp [hne]⟩

/-- The toggled post's solved bit flips. -/
theorem togglePostSolved_flips (pid : String) (posts : List Thread) (p : Thread) (hp : p ∈ posts)
    (hid : p.id = pid) : { p with solved := !p.solved } ∈ togglePostSolved pid posts := by
  unfold togglePostSolved
  exact List.mem_map.mpr ⟨p, hp, by simp [hid]⟩

/-! ## Sorting and pinning -/

/-- Sorting is a permutation: no post is ever dropped or duplicated. -/
theorem sortPosts_perm (s : ForumSort) (score : Thread → Nat) (posts : List Thread) :
    (sortPosts s score posts).Perm posts :=
  List.mergeSort_perm _ _

theorem mem_sortPosts (s : ForumSort) (score : Thread → Nat) (posts : List Thread) (p : Thread) :
    p ∈ sortPosts s score posts ↔ p ∈ posts :=
  (sortPosts_perm s score posts).mem_iff

/-- Pinned-first ordering is a permutation as well. -/
theorem pinnedFirst_perm (posts : List Thread) : (pinnedFirst posts).Perm posts := by
  unfold pinnedFirst
  exact List.filter_append_perm _ _

/-- Filtering and sorting commute on membership, so the listed set never depends on the sort. -/
theorem filter_sort_comm (s : ForumSort) (score : Thread → Nat) (posts : List Thread) (tags : List ForumTag)
    (so : Bool) (q : String) (p : Thread) :
    p ∈ filterForumPosts (sortPosts s score posts) tags so q ↔ p ∈ sortPosts s score (filterForumPosts posts tags so q) := by
  rw [mem_sortPosts, mem_filterForumPosts, mem_filterForumPosts, mem_sortPosts]

end Harbor
