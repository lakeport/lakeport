import Domain.StateLaws
/-!
# Thread laws (proof-only)

Threads partition a channel's messages: the main timeline (`rootTimeline`) never shows a thread
reply, `threadReplies tid` shows only replies of `tid`, every message is in exactly one bucket, and
merging a reply touches only its own thread (frame law). Opening and closing the thread pane never
mutates message history.
-/
namespace Harbor
open ChatState

/-- The main timeline contains no thread replies, and only messages of its channel. -/
theorem rootTimeline_sound (ch : String) (xs : List Message) :
    ∀ m ∈ rootTimeline ch xs, m.thread = none ∧ m.channel = ch := by
  intro m hm
  simp only [rootTimeline, List.mem_filter, Bool.and_eq_true, beq_iff_eq, Option.isNone_iff_eq_none] at hm
  exact ⟨hm.2.2, hm.2.1⟩

/-- A thread's reply list contains only replies of that thread. -/
theorem threadReplies_sound (tid : String) (xs : List Message) :
    ∀ m ∈ threadReplies tid xs, m.thread = some tid := by
  intro m hm
  simp only [threadReplies, List.mem_filter, beq_iff_eq] at hm
  exact hm.2

/-- Partition completeness: every message of a channel is on its timeline or in some thread. -/
theorem partition_complete (ch : String) (xs : List Message) (m : Message) (hm : m ∈ xs) (hc : m.channel = ch) :
    m ∈ rootTimeline ch xs ∨ ∃ tid, m ∈ threadReplies tid xs := by
  cases hth : m.thread with
  | none =>
    left
    simp [rootTimeline, List.mem_filter, hm, hc, hth]
  | some tid =>
    right
    exact ⟨tid, by simp [threadReplies, List.mem_filter, hm, hth]⟩

/-- Partition uniqueness: a message belongs to at most one thread. -/
theorem threadReplies_unique (xs : List Message) (m : Message) (t1 t2 : String)
    (h1 : m ∈ threadReplies t1 xs) (h2 : m ∈ threadReplies t2 xs) : t1 = t2 := by
  have e1 := threadReplies_sound t1 xs m h1
  have e2 := threadReplies_sound t2 xs m h2
  rw [e1] at e2
  exact Option.some.inj e2

/-- Partition disjointness: a timeline message is in no thread. -/
theorem root_not_reply (ch tid : String) (xs : List Message) (m : Message) (h : m ∈ rootTimeline ch xs) :
    m ∉ threadReplies tid xs := by
  intro hr
  have e1 := (rootTimeline_sound ch xs m h).1
  have e2 := threadReplies_sound tid xs m hr
  rw [e1] at e2
  cases e2

theorem mergeMessage_cases (xs : List Message) (m : Message) :
    mergeMessage xs m = xs ∨ (mergeMessage xs m = xs ++ [m] ∧ isKnown xs m = false) := by
  unfold mergeMessage
  split
  · exact Or.inl rfl
  · rename_i h; exact Or.inr ⟨rfl, by simpa using h⟩

/-- Reply accounting: merging a reply into thread `tid` grows that thread by at most one message. -/
theorem threadReplies_merge_le (tid : String) (xs : List Message) (m : Message) :
    (threadReplies tid (mergeMessage xs m)).length ≤ (threadReplies tid xs).length + 1 := by
  rcases mergeMessage_cases xs m with h | ⟨h, _⟩
  · rw [h]; omega
  · rw [h]
    simp only [threadReplies, List.filter_append, List.length_append]
    have : (List.filter (fun x => x.thread == some tid) [m]).length ≤ 1 := by
      simp only [List.filter_cons, List.filter_nil]; split <;> simp
    omega

/-- A fresh reply grows its thread by exactly one message. -/
theorem threadReplies_merge_fresh (tid : String) (xs : List Message) (m : Message) (hth : m.thread = some tid)
    (hk : isKnown xs m = false) :
    (threadReplies tid (mergeMessage xs m)).length = (threadReplies tid xs).length + 1 := by
  simp [mergeMessage, hk, threadReplies, List.filter_append, hth]

/-- Frame law: a reply never changes the main timeline. -/
theorem rootTimeline_merge_reply (ch : String) (xs : List Message) (m : Message) (tid : String)
    (hth : m.thread = some tid) : rootTimeline ch (mergeMessage xs m) = rootTimeline ch xs := by
  rcases mergeMessage_cases xs m with h | ⟨h, _⟩
  · rw [h]
  · rw [h]; simp [rootTimeline, List.filter_append, hth]

/-- Frame law: a reply in thread `tid` leaves every other thread unchanged. -/
theorem threadReplies_merge_other (tid tid' : String) (xs : List Message) (m : Message) (hth : m.thread = some tid)
    (hne : tid' ≠ tid) : threadReplies tid' (mergeMessage xs m) = threadReplies tid' xs := by
  rcases mergeMessage_cases xs m with h | ⟨h, _⟩
  · rw [h]
  · rw [h]
    simp only [threadReplies, List.filter_append, List.filter_cons, List.filter_nil, hth]
    have : (some tid == some tid') = false := by simp [Ne.symm hne]
    simp [this]

/-- Server echoes never change the timeline when they carry a reply. -/
theorem receiveMessage_messages (s : ChatState) (m : Message) :
    (s.receiveMessage m).messages = s.messages ∨
      ((s.receiveMessage m).messages = s.messages ++ [m] ∧ isKnown s.messages m = false) := by
  unfold ChatState.receiveMessage
  split
  · exact Or.inl rfl
  · split
    · exact Or.inl rfl
    · rename_i hk
      simp only [Bool.not_eq_true] at hk
      right
      refine ⟨?_, hk⟩
      unfold ChatState.countMessage
      split <;> rfl

/-- A received reply grows its own thread by at most one and leaves the main timeline alone. -/
theorem receive_reply_frame (s : ChatState) (m : Message) (tid ch : String) (hth : m.thread = some tid) :
    rootTimeline ch (s.receiveMessage m).messages = rootTimeline ch s.messages ∧
      (threadReplies tid (s.receiveMessage m).messages).length ≤ (threadReplies tid s.messages).length + 1 := by
  rcases receiveMessage_messages s m with h | ⟨h, hk⟩
  · rw [h]; exact ⟨rfl, by omega⟩
  · rw [h]
    have hm : mergeMessage s.messages m = s.messages ++ [m] := by simp [mergeMessage, hk]
    rw [← hm]
    exact ⟨rootTimeline_merge_reply ch s.messages m tid hth, threadReplies_merge_le tid s.messages m⟩

/-- Opening a thread never mutates message history. -/
theorem openThread_preserves_history (s : ChatState) (tid : String) :
    (step s (.openThread tid)).1.messages = s.messages ∧ (step s (.openThread tid)).1.threads = s.threads := by
  show (s.openThreadS tid).messages = s.messages ∧ (s.openThreadS tid).threads = s.threads
  unfold ChatState.openThreadS
  split
  · rename_i t _
    dsimp only
    split
    · split
      · exact ⟨focusOn_messages s t.channel, focusOn_threads s t.channel⟩
      · exact ⟨focusOn_messages s t.channel, focusOn_threads s t.channel⟩
    · exact ⟨focusOn_messages s t.channel, focusOn_threads s t.channel⟩
  · exact ⟨rfl, rfl⟩

/-- Closing the pane after opening a thread leaves no thread-bound pane and the same history. -/
theorem open_close_thread_clean (s : ChatState) (tid : String) :
    let s' := (step (step s (.openThread tid)).1 .closePane).1
    s'.pane.isChannelBound = false ∧ s'.messages = s.messages ∧ s'.threads = s.threads := by
  intro s'
  obtain ⟨hm, ht⟩ := openThread_preserves_history s tid
  refine ⟨?_, hm, ht⟩
  show ((step s (.openThread tid)).1.closePaneS).pane.isChannelBound = false
  unfold ChatState.closePaneS
  generalize (step s (.openThread tid)).1.pane = q
  cases q <;> rfl

end Harbor
