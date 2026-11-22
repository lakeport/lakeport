import Domain.ChatSpec
import Domain.ForumLaws
/-!
# State laws (proof-only)

`WellFormedState` holds initially and is preserved by `step` for every `ChatAction` constructor
(`step_preserves_wellFormed`, no wildcard arm), hence by every finite run of actions from the
initial state (`run_wellFormed`). Supporting laws: tally frame laws, signature-preserving updates,
thread/message insertion, the focus transition, Discord's audio law, outbox key uniqueness and the
server-frame fold.
-/
namespace Harbor
open LakeportEffects ChatState

/-! ## Tallies -/

theorem tallyGet_tallyClear (t : Tally) (k k' : String) :
    tallyGet (tallyClear t k) k' = if k' = k then 0 else tallyGet t k' := by
  induction t with
  | nil => simp [tallyGet, tallyClear]
  | cons p t ih =>
    obtain ⟨a, n⟩ := p
    simp only [tallyClear, tallyGet]
    by_cases ha : a = k <;> by_cases hk : k' = k <;> by_cases hak : a = k' <;> simp_all [tallyGet]

theorem tallyGet_tallyClear_self (t : Tally) (k : String) : tallyGet (tallyClear t k) k = 0 := by
  simp [tallyGet_tallyClear]

theorem tallyGet_tallyClear_ne (t : Tally) (k k' : String) (h : k' ≠ k) :
    tallyGet (tallyClear t k) k' = tallyGet t k' := by
  simp [tallyGet_tallyClear, h]

theorem tallyGet_tallyBump (t : Tally) (k k' : String) (n : Nat) :
    tallyGet (tallyBump t k n) k' = if k = k' then tallyGet t k + n else tallyGet t k' := by
  simp only [tallyBump, tallyGet, tallyGet_tallyClear]
  by_cases h : k = k' <;> simp_all [eq_comm]

theorem tallyGet_tallyBump_ne (t : Tally) (k k' : String) (n : Nat) (h : k ≠ k') :
    tallyGet (tallyBump t k n) k' = tallyGet t k' := by
  simp [tallyGet_tallyBump, h]

theorem tallyGet_tallyClearAll (t : Tally) (ks : List String) (k : String) :
    tallyGet (tallyClearAll t ks) k = if ks.contains k = true then 0 else tallyGet t k := by
  induction t with
  | nil => simp [tallyGet, tallyClearAll]
  | cons p t ih =>
    obtain ⟨a, n⟩ := p
    simp only [tallyClearAll, tallyGet]
    by_cases ha : ks.contains a = true <;> by_cases hak : a = k <;> simp_all [tallyGet]

/-! ## Generic list facts -/

theorem nodup_map_append_single {α β : Type} (xs : List α) (x : α) (f : α → β)
    (h : (xs.map f).Nodup) (hx : ∀ y ∈ xs, f y ≠ f x) : ((xs ++ [x]).map f).Nodup := by
  rw [List.map_append, List.nodup_append]
  refine ⟨h, by simp, ?_⟩
  intro a ha b hb
  simp only [List.map_cons, List.map_nil, List.mem_singleton] at hb
  subst hb
  obtain ⟨y, hy, rfl⟩ := List.mem_map.mp ha
  exact hx y hy

theorem foldl_preserves {α β : Type} (P : α → Prop) (F : α → β → α) (hF : ∀ a b, P a → P (F a b)) :
    ∀ (l : List β) (a : α), P a → P (l.foldl F a) := by
  intro l
  induction l with
  | nil => intro a h; exact h
  | cons b l ih => intro a h; exact ih (F a b) (hF a b h)

theorem foldl_keys {β : Type} (l : List β) (F : List Pending → β → List Pending)
    (hF : ∀ box x, (F box x).map Outbox.keyOf = box.map Outbox.keyOf) (box : List Pending) :
    (l.foldl F box).map Outbox.keyOf = box.map Outbox.keyOf := by
  induction l generalizing box with
  | nil => rfl
  | cons x l ih => simp only [List.foldl_cons]; rw [ih, hF]

/-! ## Outbox key preservation -/

theorem wf_outbox_keys (s : ChatState) (box : List Pending) (hk : box.map Outbox.keyOf = s.outbox.map Outbox.keyOf)
    (h : WellFormedState s) : WellFormedState { s with outbox := box } := by
  obtain ⟨h1, h2, h3, h4, h5⟩ := h
  refine ⟨h1, h2, h3, ?_, h5⟩
  show (box.map Outbox.keyOf).Nodup
  rw [hk]; exact h4

theorem wf_enqueue (s : ChatState) (e : Pending) (h : WellFormedState s) :
    WellFormedState { s with outbox := Outbox.enqueue s.outbox e } := by
  obtain ⟨h1, h2, h3, h4, h5⟩ := h
  exact ⟨h1, h2, h3, Outbox.enqueue_preserves_nodup s.outbox e h4, h5⟩

theorem enqueueCommand_wf (s : ChatState) (ch cid : String) (f : Wire.Frame) (h : WellFormedState s) :
    WellFormedState (s.enqueueCommand ch cid f).1 :=
  wf_enqueue s _ h

theorem wf_ack (s : ChatState) (ch cid : String) (seq : Nat) (h : WellFormedState s) :
    WellFormedState { s with outbox := Outbox.ackDelivered s.outbox ch cid seq } :=
  wf_outbox_keys s _ (Outbox.ackDelivered_keys _ _ _ _) h

/-! ## Signature-preserving updates -/

theorem msg_fields_of_sig {m m' : Message} (h : m'.sig = m.sig) :
    m'.id = m.id ∧ m'.channel = m.channel ∧ m'.client = m.client ∧ m'.thread = m.thread := by
  simp only [Message.sig, Prod.mk.injEq] at h
  exact h

theorem thread_fields_of_sig {t t' : Thread} (h : t'.sig = t.sig) :
    t'.id = t.id ∧ t'.channel = t.channel ∧ t'.parent = t.parent := by
  simp only [Thread.sig, Prod.mk.injEq] at h
  exact h

/-- Updating message payloads (reactions, pins) never disturbs the invariant. -/
theorem wf_map_messages (s : ChatState) (f : Message → Message) (hf : ∀ m, (f m).sig = m.sig)
    (h : WellFormedState s) : WellFormedState { s with messages := s.messages.map f } := by
  have hfd := fun m => msg_fields_of_sig (hf m)
  have hkey : (s.messages.map f).map Message.key = s.messages.map Message.key := by
    rw [List.map_map]; congr 1; funext m
    simp only [Function.comp, Message.key, (hfd m).2.1, (hfd m).2.2.1]
  have hid : (s.messages.map f).map Message.idKey = s.messages.map Message.idKey := by
    rw [List.map_map]; congr 1; funext m
    simp only [Function.comp, Message.idKey, (hfd m).1, (hfd m).2.1]
  have hex : ∀ m ∈ s.messages, f m ∈ s.messages.map f := fun m hm => List.mem_map.mpr ⟨m, hm, rfl⟩
  obtain ⟨h1, h2, h3, h4, ⟨h5a, h5b⟩, ⟨h6a, h6b, h6c⟩, ⟨h7a, h7b⟩, h8, h9, h10, h11⟩ := h
  refine ⟨h1, h2, h3, h4, ⟨?_, ?_⟩, ⟨h6a, ?_, ?_⟩, ⟨h7a, ?_⟩, ?_, h9, h10, h11⟩
  · show ((s.messages.map f).map Message.key).Nodup
    rw [hkey]; exact h5a
  · show ((s.messages.map f).map Message.idKey).Nodup
    rw [hid]; exact h5b
  · intro t ht
    obtain ⟨m, hm, e1, e2, e3⟩ := h6b t ht
    exact ⟨f m, hex m hm, by rw [(hfd m).1, e1], by rw [(hfd m).2.1, e2], by rw [(hfd m).2.2.2, e3]⟩
  · intro m' hm' tid hth
    obtain ⟨m, hm, rfl⟩ := List.mem_map.mp hm'
    rw [(hfd m).2.2.2] at hth
    obtain ⟨t, ht, e1, e2⟩ := h6c m hm tid hth
    exact ⟨t, ht, e1, by rw [e2, (hfd m).2.1]⟩
  · intro mid hp
    obtain ⟨m, hm, e1, e2, e3⟩ := h7b mid hp
    exact ⟨f m, hex m hm, by rw [(hfd m).1, e1], by rw [(hfd m).2.1, e2], by rw [(hfd m).2.2.2, e3]⟩
  · intro mid hr
    obtain ⟨m, hm, e1, e2⟩ := h8 mid hr
    exact ⟨f m, hex m hm, by rw [(hfd m).1, e1], by rw [(hfd m).2.1, e2]⟩

/-- Updating thread metadata (activity, follow, solved, server refresh) never disturbs the invariant. -/
theorem wf_map_threads (s : ChatState) (f : Thread → Thread) (hf : ∀ t, (f t).sig = t.sig)
    (h : WellFormedState s) : WellFormedState { s with threads := s.threads.map f } := by
  have hfd := fun t => thread_fields_of_sig (hf t)
  have hids : (s.threads.map f).map Thread.id = s.threads.map Thread.id := by
    rw [List.map_map]; congr 1; funext t; simp only [Function.comp, (hfd t).1]
  have hex : ∀ t ∈ s.threads, f t ∈ s.threads.map f := fun t ht => List.mem_map.mpr ⟨t, ht, rfl⟩
  obtain ⟨h1, h2, h3, h4, h5, ⟨h6a, h6b, h6c⟩, ⟨h7a, h7b⟩, h8, h9, h10, h11⟩ := h
  refine ⟨h1, h2, h3, h4, h5, ⟨?_, ?_, ?_⟩, ⟨?_, h7b⟩, h8, ?_, h10, h11⟩
  · show ((s.threads.map f).map Thread.id).Nodup
    rw [hids]; exact h6a
  · intro t' ht'
    obtain ⟨t, ht, rfl⟩ := List.mem_map.mp ht'
    obtain ⟨m, hm, e1, e2, e3⟩ := h6b t ht
    exact ⟨m, hm, by rw [e1, (hfd t).2.2], by rw [e2, (hfd t).2.1], e3⟩
  · intro m hm tid hth
    obtain ⟨t, ht, e1, e2⟩ := h6c m hm tid hth
    exact ⟨f t, hex t ht, by rw [(hfd t).1, e1], by rw [(hfd t).2.1, e2]⟩
  · intro tid hp
    obtain ⟨t, ht, e1, e2⟩ := h7a tid hp
    exact ⟨f t, hex t ht, by rw [(hfd t).1, e1], by rw [(hfd t).2.1, e2]⟩
  · intro tid hp
    obtain ⟨t, ht, e1, e2⟩ := h9 tid hp
    exact ⟨f t, hex t ht, by rw [(hfd t).1, e1], by rw [(hfd t).2.1, e2]⟩

theorem setReactionsIn_sig (ch mid spec : String) (m : Message) :
    (if m.channel == ch && m.id == mid then { m with reactions := spec } else m).sig = m.sig := by
  split <;> rfl

theorem setPinnedIn_sig (ch mid : String) (b : Bool) (m : Message) :
    (if m.channel == ch && m.id == mid then { m with pinned := b } else m).sig = m.sig := by
  split <;> rfl

theorem togglePinIn_sig (ch mid : String) (m : Message) :
    (if m.channel == ch && m.id == mid then { m with pinned := !m.pinned } else m).sig = m.sig := by
  split <;> rfl

theorem touchThread_sig (tid : String) (stamp : Nat) (t : Thread) :
    (if t.id == tid then { t with activity := max t.activity stamp, lastActive := "just now" } else t).sig = t.sig := by
  split <;> rfl

theorem touchThreadOpt_sig (tid : Option String) (stamp : Nat) (t : Thread) :
    (if some t.id == tid then { t with activity := max t.activity stamp, lastActive := "just now" } else t).sig = t.sig := by
  split <;> rfl

theorem toggleFollowIn_sig (tid : String) (t : Thread) :
    (if t.id == tid then { t with following := !t.following } else t).sig = t.sig := by
  split <;> rfl

theorem togglePostSolved_sig (pid : String) (t : Thread) :
    (if t.id == pid then { t with solved := !t.solved } else t).sig = t.sig := by
  split <;> rfl

theorem setSolvedIn_sig (ch tid : String) (b : Bool) (t : Thread) :
    (if t.id == tid && t.channel == ch then { t with solved := b } else t).sig = t.sig := by
  split <;> rfl

theorem refreshThread_sig (n : Thread) (x : Thread) :
    (if x.id == n.id && x.channel == n.channel && x.parent == n.parent then { n with following := x.following }
      else x).sig = x.sig := by
  split
  · rename_i hc
    simp only [Bool.and_eq_true, beq_iff_eq] at hc
    obtain ⟨⟨e1, e2⟩, e3⟩ := hc
    simp [Thread.sig, e1, e2, e3]
  · rfl

/-! ## Insertions -/

/-- A fresh message whose thread exists can be appended. -/
theorem wf_add_message (s : ChatState) (m : Message) (hk : isKnown s.messages m = false)
    (hok : threadOk s.threads m = true) (h : WellFormedState s) :
    WellFormedState { s with messages := s.messages ++ [m] } := by
  have hnot : ∀ x ∈ s.messages, ¬ (x.channel = m.channel ∧ (x.client = m.client ∨ x.id = m.id)) := by
    intro x hx hc
    have := List.any_eq_false.mp hk x hx
    simp only [Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq] at this
    exact this hc
  have hex : ∀ x ∈ s.messages, x ∈ s.messages ++ [m] := fun x hx => List.mem_append_left _ hx
  obtain ⟨h1, h2, h3, h4, ⟨h5a, h5b⟩, ⟨h6a, h6b, h6c⟩, ⟨h7a, h7b⟩, h8, h9, h10, h11⟩ := h
  refine ⟨h1, h2, h3, h4, ⟨?_, ?_⟩, ⟨h6a, ?_, ?_⟩, ⟨h7a, ?_⟩, ?_, h9, h10, h11⟩
  · apply nodup_map_append_single _ _ _ h5a
    intro y hy heq
    simp only [Message.key, Prod.mk.injEq] at heq
    exact hnot y hy ⟨heq.1, Or.inl heq.2⟩
  · apply nodup_map_append_single _ _ _ h5b
    intro y hy heq
    simp only [Message.idKey, Prod.mk.injEq] at heq
    exact hnot y hy ⟨heq.1, Or.inr heq.2⟩
  · intro t ht
    obtain ⟨x, hx, e⟩ := h6b t ht
    exact ⟨x, hex x hx, e⟩
  · intro x hx tid hth
    rcases List.mem_append.mp hx with hx | hx
    · exact h6c x hx tid hth
    · simp only [List.mem_singleton] at hx
      subst hx
      simp only [threadOk, hth, List.any_eq_true, Bool.and_eq_true, beq_iff_eq] at hok
      exact hok
  · intro mid hp
    obtain ⟨x, hx, e⟩ := h7b mid hp
    exact ⟨x, hex x hx, e⟩
  · intro mid hr
    obtain ⟨x, hx, e⟩ := h8 mid hr
    exact ⟨x, hex x hx, e⟩

/-- A thread with a fresh id hanging off a root message of its channel can be appended. -/
theorem wf_add_thread (s : ChatState) (t : Thread) (hfresh : ∀ x ∈ s.threads, x.id ≠ t.id)
    (hparent : ∃ m ∈ s.messages, m.id = t.parent ∧ m.channel = t.channel ∧ m.thread = none)
    (h : WellFormedState s) : WellFormedState { s with threads := s.threads ++ [t] } := by
  have hex : ∀ x ∈ s.threads, x ∈ s.threads ++ [t] := fun x hx => List.mem_append_left _ hx
  obtain ⟨h1, h2, h3, h4, h5, ⟨h6a, h6b, h6c⟩, ⟨h7a, h7b⟩, h8, h9, h10, h11⟩ := h
  refine ⟨h1, h2, h3, h4, h5, ⟨?_, ?_, ?_⟩, ⟨?_, h7b⟩, h8, ?_, h10, h11⟩
  · exact nodup_map_append_single _ _ _ h6a hfresh
  · intro x hx
    rcases List.mem_append.mp hx with hx | hx
    · exact h6b x hx
    · simp only [List.mem_singleton] at hx; subst hx; exact hparent
  · intro m hm tid hth
    obtain ⟨x, hx, e⟩ := h6c m hm tid hth
    exact ⟨x, hex x hx, e⟩
  · intro tid hp
    obtain ⟨x, hx, e⟩ := h7a tid hp
    exact ⟨x, hex x hx, e⟩
  · intro tid hp
    obtain ⟨x, hx, e⟩ := h9 tid hp
    exact ⟨x, hex x hx, e⟩

/-! ## Surfaces -/

theorem paneValid_of_unbound (s : ChatState) (hp : s.pane.isChannelBound = false) : PaneValid s := by
  constructor
  · intro tid h; rw [h] at hp; simp [RightPane.isChannelBound] at hp
  · intro mid h; rw [h] at hp; simp [RightPane.isChannelBound] at hp

theorem wf_with_pane (s : ChatState) (p : RightPane) (hp : p.isChannelBound = false)
    (h : WellFormedState s) : WellFormedState { s with pane := p } := by
  obtain ⟨h1, h2, h3, h4, h5, h6, _, h8⟩ := h
  exact ⟨h1, h2, h3, h4, h5, h6, paneValid_of_unbound { s with pane := p } hp, h8⟩

theorem wf_with_thread_pane (s : ChatState) (tid : String)
    (ht : ∃ t ∈ s.threads, t.id = tid ∧ t.channel = s.channel) (h : WellFormedState s) :
    WellFormedState { s with pane := .thread tid } := by
  obtain ⟨h1, h2, h3, h4, h5, h6, _, h8⟩ := h
  refine ⟨h1, h2, h3, h4, h5, h6, ⟨?_, ?_⟩, h8⟩
  · intro tid' hp
    cases hp
    exact ht
  · intro mid hp
    cases hp

theorem wf_with_new_thread_pane (s : ChatState) (mid : String)
    (hm : ∃ m ∈ s.messages, m.id = mid ∧ m.channel = s.channel ∧ m.thread = none) (h : WellFormedState s) :
    WellFormedState { s with pane := .newThread mid } := by
  obtain ⟨h1, h2, h3, h4, h5, h6, _, h8⟩ := h
  refine ⟨h1, h2, h3, h4, h5, h6, ⟨?_, ?_⟩, h8⟩
  · intro tid hp
    cases hp
  · intro mid' hp
    cases hp
    exact hm

theorem wf_with_reply (s : ChatState) (mid : String) (hm : ∃ m ∈ s.messages, m.id = mid ∧ m.channel = s.channel)
    (h : WellFormedState s) : WellFormedState { s with replyingTo := some mid } := by
  obtain ⟨h1, h2, h3, h4, h5, h6, h7, _, h9⟩ := h
  refine ⟨h1, h2, h3, h4, h5, h6, h7, ?_, h9⟩
  intro mid' hr
  cases hr
  exact hm

theorem wf_without_reply (s : ChatState) (h : WellFormedState s) :
    WellFormedState { s with replyingTo := none } := by
  obtain ⟨h1, h2, h3, h4, h5, h6, h7, _, h9⟩ := h
  refine ⟨h1, h2, h3, h4, h5, h6, h7, ?_, h9⟩
  intro mid hr
  cases hr

theorem wf_with_post (s : ChatState) (tid : String) (ht : ∃ t ∈ s.threads, t.id = tid ∧ t.channel = s.channel)
    (h : WellFormedState s) : WellFormedState { s with openPost := some tid } := by
  obtain ⟨h1, h2, h3, h4, h5, h6, h7, h8, _, h10⟩ := h
  refine ⟨h1, h2, h3, h4, h5, h6, h7, h8, ?_, h10⟩
  intro tid' hp
  cases hp
  exact ht

theorem wf_without_post (s : ChatState) (h : WellFormedState s) :
    WellFormedState { s with openPost := none } := by
  obtain ⟨h1, h2, h3, h4, h5, h6, h7, h8, _, h10⟩ := h
  refine ⟨h1, h2, h3, h4, h5, h6, h7, h8, ?_, h10⟩
  intro tid hp
  cases hp

theorem wf_with_tags (s : ChatState) (pt ft : List ForumTag) (hp : pt.Nodup) (hf : ft.Nodup)
    (h : WellFormedState s) : WellFormedState { s with postTags := pt, forumTags := ft } := by
  obtain ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, _, h11⟩ := h
  exact ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, ⟨hp, hf⟩, h11⟩

/-! ## Focus -/

theorem focus_wf (s : ChatState) (c : Channel) (hc : c ∈ s.channels) (h : WellFormedState s) :
    WellFormedState (s.focus c) := by
  obtain ⟨h1, _, h3, h4, h5, h6, _, _, _, h10, _⟩ := h
  refine ⟨h1, ⟨c, hc, rfl, rfl⟩, h3, h4, h5, h6, ⟨?_, ?_⟩, ?_, ?_, h10, ?_, ?_⟩
  · intro tid hp
    simp only [ChatState.focus] at hp
    split at hp
    · cases hp
    · rename_i hb; rw [hp] at hb; simp [RightPane.isChannelBound] at hb
  · intro mid hp
    simp only [ChatState.focus] at hp
    split at hp
    · cases hp
    · rename_i hb; rw [hp] at hb; simp [RightPane.isChannelBound] at hb
  · intro mid hr; cases hr
  · intro tid hr; cases hr
  · exact tallyGet_tallyClear_self _ _
  · exact tallyGet_tallyClear_self _ _

theorem findChannel_mem (s : ChatState) (cid : String) (c : Channel) (h : s.findChannel cid = some c) :
    c ∈ s.channels :=
  List.mem_of_find?_eq_some h

theorem focusOn_wf (s : ChatState) (cid : String) (h : WellFormedState s) : WellFormedState (s.focusOn cid) := by
  unfold ChatState.focusOn
  split
  · exact h
  · split
    · rename_i c hc; exact focus_wf s c (findChannel_mem s cid c hc) h
    · exact h

theorem focusOn_threads (s : ChatState) (cid : String) : (s.focusOn cid).threads = s.threads := by
  unfold ChatState.focusOn
  split
  · rfl
  · split <;> rfl

theorem focusOn_messages (s : ChatState) (cid : String) : (s.focusOn cid).messages = s.messages := by
  unfold ChatState.focusOn
  split
  · rfl
  · split <;> rfl

/-! ## Voice and Discord's audio law -/

/-- Toggling the microphone preserves deafened-implies-muted. -/
theorem toggleMuteA_law (a : VoiceAudio) (h : a.deafened = true → a.micMuted = true) :
    (toggleMuteA a).deafened = true → (toggleMuteA a).micMuted = true := by
  unfold toggleMuteA; split <;> simp_all

/-- Toggling deafen preserves deafened-implies-muted. -/
theorem toggleDeafenA_law (a : VoiceAudio) (h : a.deafened = true → a.micMuted = true) :
    (toggleDeafenA a).deafened = true → (toggleDeafenA a).micMuted = true := by
  unfold toggleDeafenA; split <;> simp_all

/-- Deafening always forces the microphone off. -/
theorem toggleDeafenA_forces_mute (a : VoiceAudio) (h : a.deafened = false) :
    (toggleDeafenA a).deafened = true ∧ (toggleDeafenA a).micMuted = true := by
  simp [toggleDeafenA, h]

/-- Unmuting while deafened also undeafens. -/
theorem toggleMuteA_unmute_undeafens (a : VoiceAudio) (h : a.micMuted = true) :
    (toggleMuteA a).micMuted = false ∧ (toggleMuteA a).deafened = false := by
  simp [toggleMuteA, h]

theorem wf_audio (s : ChatState) (a : VoiceAudio) (ha : a.deafened = true → a.micMuted = true)
    (h : WellFormedState s) : WellFormedState { s with audio := a } := by
  obtain ⟨h1, h2, _, h4⟩ := h
  exact ⟨h1, h2, ha, h4⟩

theorem joinVoiceS_wf (s : ChatState) (rid : String) (h : WellFormedState s) :
    WellFormedState (s.joinVoiceS rid) := by
  unfold ChatState.joinVoiceS
  split
  · split
    · exact h
    · exact h
  · exact h

theorem leaveVoiceS_wf (s : ChatState) (h : WellFormedState s) : WellFormedState s.leaveVoiceS := h

/-! ## Navigation transitions -/

theorem selectChannelS_wf (s : ChatState) (cid : String) (h : WellFormedState s) :
    WellFormedState (s.selectChannelS cid) := by
  unfold ChatState.selectChannelS
  split
  · rename_i c hc
    have hw := focus_wf s c (findChannel_mem s cid c hc) h
    split
    · exact joinVoiceS_wf _ _ hw
    · exact hw
  · exact h

theorem rememberedChannel_mem (s : ChatState) (gid : String) (c : Channel) (h : s.rememberedChannel gid = some c) :
    c ∈ s.channels := by
  unfold ChatState.rememberedChannel at h
  obtain ⟨p, _, hp⟩ := Option.bind_eq_some_iff.mp h
  exact List.mem_of_find?_eq_some hp

theorem landingChannel_mem (s : ChatState) (gid : String) (c : Channel) (h : s.landingChannel gid = some c) :
    c ∈ s.channels := by
  unfold ChatState.landingChannel at h
  split at h
  · rename_i c' hc'
    cases h
    exact rememberedChannel_mem s gid _ hc'
  · exact List.mem_of_find?_eq_some h

theorem selectGuildS_wf (s : ChatState) (gid : String) (h : WellFormedState s) :
    WellFormedState (s.selectGuildS gid) := by
  unfold ChatState.selectGuildS
  split
  · rename_i c hc; exact focus_wf s c (landingChannel_mem s gid c hc) h
  · exact h

theorem togglePaneS_wf (s : ChatState) (p : RightPane) (h : WellFormedState s) :
    WellFormedState (s.togglePaneS p) := by
  unfold ChatState.togglePaneS
  split
  · exact h
  · rename_i hp
    obtain ⟨h1, h2, h3, h4, h5, h6, _, h8⟩ := h
    refine ⟨h1, h2, h3, h4, h5, h6, paneValid_of_unbound _ ?_, h8⟩
    show (if (s.pane == p) = true then RightPane.hidden else p).isChannelBound = false
    split
    · rfl
    · simpa using hp

theorem closePaneS_wf (s : ChatState) (h : WellFormedState s) : WellFormedState s.closePaneS := by
  obtain ⟨h1, h2, h3, h4, h5, h6, _, h8⟩ := h
  refine ⟨h1, h2, h3, h4, h5, h6, paneValid_of_unbound _ ?_, h8⟩
  show (match s.pane with
    | .thread _ => RightPane.members
    | .newThread _ => RightPane.members
    | _ => RightPane.hidden).isChannelBound = false
  generalize s.pane = q
  cases q <;> rfl

theorem threadOf_spec (ts : List Thread) (tid : String) (t : Thread) (h : threadOf ts tid = some t) :
    t ∈ ts ∧ t.id = tid := by
  refine ⟨List.mem_of_find?_eq_some h, ?_⟩
  have := List.find?_some h
  simpa using this

theorem openThreadS_wf (s : ChatState) (tid : String) (h : WellFormedState s) :
    WellFormedState (s.openThreadS tid) := by
  unfold ChatState.openThreadS
  split
  · rename_i t ht
    obtain ⟨hmem, hid⟩ := threadOf_spec s.threads tid t ht
    have hw := focusOn_wf s t.channel h
    have hthr := focusOn_threads s t.channel
    dsimp only
    split
    · rename_i hch
      have hex : ∃ t' ∈ (s.focusOn t.channel).threads, t'.id = tid ∧ t'.channel = (s.focusOn t.channel).channel :=
        ⟨t, hthr ▸ hmem, hid, by simpa using hch⟩
      split
      · exact wf_with_post _ tid hex hw
      · exact wf_with_thread_pane _ tid hex hw
    · exact hw
  · exact h

theorem openPostS_wf (s : ChatState) (tid : String) (h : WellFormedState s) :
    WellFormedState (s.openPostS tid) := by
  unfold ChatState.openPostS
  split
  · rename_i t ht
    obtain ⟨hmem, hid⟩ := threadOf_spec s.threads tid t ht
    have hw := focusOn_wf s t.channel h
    have hthr := focusOn_threads s t.channel
    dsimp only
    split
    · rename_i hch
      exact wf_with_post _ tid ⟨t, hthr ▸ hmem, hid, by simpa using hch⟩ hw
    · exact hw
  · exact h

theorem startThreadS_wf (s : ChatState) (mid : String) (h : WellFormedState s) :
    WellFormedState (s.startThreadS mid) := by
  unfold ChatState.startThreadS
  split
  · rename_i t ht
    have hmem := List.mem_of_find?_eq_some ht
    have hp := List.find?_some ht
    simp only [Bool.and_eq_true, beq_iff_eq] at hp
    exact wf_with_thread_pane s t.id ⟨t, hmem, rfl, hp.1⟩ h
  · split
    · rename_i m hm
      have hmem := List.mem_of_find?_eq_some hm
      have hp := List.find?_some hm
      simp only [Bool.and_eq_true, beq_iff_eq, Option.isNone_iff_eq_none] at hp
      exact wf_with_new_thread_pane s mid ⟨m, hmem, hp.1.1, hp.1.2, hp.2⟩ h
    · exact h

theorem setReplyS_wf (s : ChatState) (mid : String) (h : WellFormedState s) :
    WellFormedState (s.setReplyS mid) := by
  unfold ChatState.setReplyS
  split
  · rename_i m hm
    have hmem := List.mem_of_find?_eq_some hm
    have hp := List.find?_some hm
    simp only [Bool.and_eq_true, beq_iff_eq] at hp
    exact wf_with_reply s mid ⟨m, hmem, hp.1, hp.2⟩ h
  · exact h

/-! ## Sending -/

theorem sendMessageS_wf (s : ChatState) (h : WellFormedState s) : WellFormedState s.sendMessageS.1 := by
  unfold ChatState.sendMessageS
  dsimp only
  split
  · exact h
  · exact enqueueCommand_wf _ _ _ _ (wf_without_reply _ h)

theorem sendReplyTo_wf (s : ChatState) (tid body : String) (h : WellFormedState s) :
    WellFormedState (s.sendReplyTo tid body).1 :=
  enqueueCommand_wf _ _ _ _ (wf_map_threads s _ (touchThread_sig tid _) h)

theorem sendThreadReplyS_wf (s : ChatState) (h : WellFormedState s) : WellFormedState s.sendThreadReplyS.1 := by
  unfold ChatState.sendThreadReplyS
  split
  · dsimp only
    split
    · exact h
    · exact sendReplyTo_wf _ _ _ h
  · exact h

theorem sendPostReplyS_wf (s : ChatState) (h : WellFormedState s) : WellFormedState s.sendPostReplyS.1 := by
  unfold ChatState.sendPostReplyS
  split
  · dsimp only
    split
    · exact h
    · exact sendReplyTo_wf _ _ _ h
  · exact h

theorem addThreadPane_wf (s : ChatState) (t : Thread) (h : WellFormedState s)
    (hfresh : ∀ x ∈ s.threads, x.id ≠ t.id)
    (hpar : ∃ m ∈ s.messages, m.id = t.parent ∧ m.channel = t.channel ∧ m.thread = none)
    (hch : t.channel = s.channel) : WellFormedState (s.addThreadPane t) := by
  have h1 := wf_add_thread s t hfresh hpar h
  have h2 := wf_with_thread_pane { s with threads := s.threads ++ [t] } t.id
    ⟨t, List.mem_append_right _ (List.mem_singleton_self _), rfl, hch⟩ h1
  exact h2

theorem createThreadS_wf (s : ChatState) (h : WellFormedState s) : WellFormedState s.createThreadS.1 := by
  unfold ChatState.createThreadS
  split
  · rename_i mid hpane
    split
    · rename_i m hm
      have hmem := List.mem_of_find?_eq_some hm
      have hp := List.find?_some hm
      simp only [Bool.and_eq_true, beq_iff_eq, Option.isNone_iff_eq_none] at hp
      dsimp only
      split
      · exact h
      · rename_i hfresh
        have hfresh' : ∀ x ∈ s.threads, x.id ≠ "t-" ++ s.me ++ "-" ++ toString s.next := by
          intro x hx heq
          apply hfresh
          exact List.any_eq_true.mpr ⟨x, hx, by simp [heq]⟩
        split
        · exact enqueueCommand_wf _ _ _ _ (addThreadPane_wf s _ h hfresh' ⟨m, hmem, hp.1.1, hp.1.2, hp.2⟩ rfl)
        · exact sendReplyTo_wf _ _ _
            (enqueueCommand_wf _ _ _ _ (addThreadPane_wf s _ h hfresh' ⟨m, hmem, hp.1.1, hp.1.2, hp.2⟩ rfl))
    · exact h
  · exact h

theorem publishWith_wf (s : ChatState) (starter : Message) (t : Thread) (h : WellFormedState s)
    (hk : isKnown s.messages starter = false) (hthr : starter.thread = none)
    (hfresh : ∀ x ∈ s.threads, x.id ≠ t.id) (hpar : t.parent = starter.id) (hch : t.channel = starter.channel)
    (hsc : starter.channel = s.channel) : WellFormedState (s.publishWith starter t) := by
  have hok : threadOk s.threads starter = true := by simp [threadOk, hthr]
  have h1 := wf_add_message s starter hk hok h
  have h2 := wf_add_thread { s with messages := s.messages ++ [starter] } t hfresh
    ⟨starter, List.mem_append_right _ (List.mem_singleton_self _), hpar.symm, hch.symm, hthr⟩ h1
  have h3 := wf_with_post { s with messages := s.messages ++ [starter], threads := s.threads ++ [t] } t.id
    ⟨t, List.mem_append_right _ (List.mem_singleton_self _), rfl, hch.trans hsc⟩ h2
  have h4 := wf_with_tags
    { s with messages := s.messages ++ [starter], threads := s.threads ++ [t], openPost := some t.id }
    [] [] List.nodup_nil List.nodup_nil h3
  exact h4

theorem publishPostS_wf (s : ChatState) (h : WellFormedState s) : WellFormedState s.publishPostS.1 := by
  unfold ChatState.publishPostS
  dsimp only
  split
  · exact h
  · split
    · exact h
    · rename_i hcond
      simp only [Bool.or_eq_true, not_or, Bool.not_eq_true] at hcond
      obtain ⟨hk, hfresh⟩ := hcond
      have hfresh' : ∀ x ∈ s.threads, x.id ≠ "p-" ++ s.me ++ "-" ++ toString s.next := by
        intro x hx heq
        have := List.any_eq_false.mp hfresh x hx
        simp [heq] at this
      exact enqueueCommand_wf _ _ _ _ (publishWith_wf s _ _ h hk rfl hfresh' rfl rfl rfl)

/-! ## Optimistic toggles -/

theorem toggleReactionS_wf (s : ChatState) (mid emoji : String) (h : WellFormedState s) :
    WellFormedState (s.toggleReactionS mid emoji).1 := by
  unfold ChatState.toggleReactionS
  split
  · exact wf_map_messages s _ (setReactionsIn_sig _ _ _) h
  · exact h

theorem togglePinS_wf (s : ChatState) (mid : String) (h : WellFormedState s) :
    WellFormedState (s.togglePinS mid).1 := by
  unfold ChatState.togglePinS
  split
  · exact wf_map_messages s _ (togglePinIn_sig _ _) h
  · exact h

theorem toggleSolvedS_wf (s : ChatState) (tid : String) (h : WellFormedState s) :
    WellFormedState (s.toggleSolvedS tid).1 := by
  unfold ChatState.toggleSolvedS
  split
  · exact wf_map_threads s _ (togglePostSolved_sig tid) h
  · exact h

theorem markGuildReadS_wf (s : ChatState) (gid : String) (h : WellFormedState s) :
    WellFormedState (s.markGuildReadS gid) := by
  obtain ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, ⟨hu, hm⟩⟩ := h
  refine ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, ⟨?_, ?_⟩⟩
  · show tallyGet (tallyClearAll s.unread _) s.channel = 0
    rw [tallyGet_tallyClearAll]; split <;> simp_all
  · show tallyGet (tallyClearAll s.mentions _) s.channel = 0
    rw [tallyGet_tallyClearAll]; split <;> simp_all

/-! ## Transport -/

theorem connectS_wf (s : ChatState) (h : WellFormedState s) : WellFormedState s.connectS.1 := h

theorem bootS_wf (s : ChatState) (h : WellFormedState s) : WellFormedState s.bootS.1 := by
  unfold ChatState.bootS
  split
  · exact h
  · exact h

theorem rearm_fold_keys (s : ChatState) (l : List (Pending × Nat)) (k conn : Nat) :
    (l.foldl (fun box (x : Pending × Nat) => Outbox.rearmRetry box x.1.channelId x.1.clientMsgId (k + x.2) conn)
      s.outbox).map Outbox.keyOf = s.outbox.map Outbox.keyOf :=
  foldl_keys l _ (fun box _ => Outbox.rearmRetry_preserves_keys box _ _ _ _) s.outbox

theorem retryOutboxS_wf (s : ChatState) (h : WellFormedState s) : WellFormedState s.retryOutboxS.1 := by
  unfold ChatState.retryOutboxS
  exact wf_outbox_keys s _ (foldl_keys _ _ (fun box x => Outbox.rearmRetry_preserves_keys box _ _ _ _) _) h

theorem wsOpenedS_wf (s : ChatState) (conn : Nat) (h : WellFormedState s) : WellFormedState (s.wsOpenedS conn).1 := by
  unfold ChatState.wsOpenedS
  split
  · exact h
  · exact wf_outbox_keys s _ (foldl_keys _ _ (fun box x => Outbox.rearmRetry_preserves_keys box _ _ _ _) _) h

theorem simulateDropS_wf (s : ChatState) (h : WellFormedState s) : WellFormedState s.simulateDropS.1 :=
  wf_outbox_keys s _ (Outbox.markSocketUnknown_keys _ _ _) h

/-! ## Server frames -/

theorem wf_bump (s : ChatState) (ch : String) (b1 b2 : Bool) (hb1 : b1 = true → ch ≠ s.channel)
    (hb2 : b2 = true → ch ≠ s.channel) (h : WellFormedState s) :
    WellFormedState { s with unread := if b1 then tallyBump s.unread ch 1 else s.unread,
                             mentions := if b2 then tallyBump s.mentions ch 1 else s.mentions } := by
  obtain ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, ⟨hu, hm⟩⟩ := h
  refine ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, ⟨?_, ?_⟩⟩
  · show tallyGet (if b1 then tallyBump s.unread ch 1 else s.unread) s.channel = 0
    split
    · rename_i hb; rw [tallyGet_tallyBump_ne _ _ _ _ (hb1 hb)]; exact hu
    · exact hu
  · show tallyGet (if b2 then tallyBump s.mentions ch 1 else s.mentions) s.channel = 0
    split
    · rename_i hb; rw [tallyGet_tallyBump_ne _ _ _ _ (hb2 hb)]; exact hm
    · exact hm

theorem appendMessage_wf (s : ChatState) (m : Message) (h : WellFormedState s)
    (hk : isKnown s.messages m = false) (hok : threadOk s.threads m = true) :
    WellFormedState (s.appendMessage m) := by
  have h1 := wf_add_message s m hk hok h
  have h2 := wf_map_threads { s with messages := s.messages ++ [m] } _ (touchThreadOpt_sig m.thread m.stamp) h1
  exact h2

theorem ackMessage_wf (s : ChatState) (m : Message) (h : WellFormedState s) : WellFormedState (s.ackMessage m) :=
  wf_ack s m.channel m.client m.seq h

theorem countMessage_wf (s : ChatState) (m : Message) (h : WellFormedState s) :
    WellFormedState (s.countMessage m) := by
  unfold ChatState.countMessage
  split
  · rename_i hc
    simp only [Bool.and_eq_true, bne_iff_ne] at hc
    have hne : m.channel ≠ s.channel := hc.1.1
    obtain ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, ⟨hu, hm⟩⟩ := h
    refine ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, ⟨?_, ?_⟩⟩
    · show tallyGet (tallyBump s.unread m.channel 1) s.channel = 0
      rw [tallyGet_tallyBump_ne _ _ _ _ hne]; exact hu
    · show tallyGet (if mentionsUser s.me m.body = true then tallyBump s.mentions m.channel 1 else s.mentions) s.channel = 0
      split
      · rw [tallyGet_tallyBump_ne _ _ _ _ hne]; exact hm
      · exact hm
  · exact h

theorem receiveMessage_wf (s : ChatState) (m : Message) (h : WellFormedState s) :
    WellFormedState (s.receiveMessage m) := by
  unfold ChatState.receiveMessage
  split
  · exact h
  · rename_i hvalid
    simp only [Bool.or_eq_true, Bool.not_eq_true', not_or, Bool.not_eq_false] at hvalid
    split
    · exact ackMessage_wf s m h
    · rename_i hk
      simp only [Bool.not_eq_true] at hk
      exact countMessage_wf _ m (ackMessage_wf _ m (appendMessage_wf s m h hk hvalid.2))

theorem receiveThread_wf (s : ChatState) (t : Thread) (h : WellFormedState s) :
    WellFormedState (s.receiveThread t) := by
  unfold ChatState.receiveThread
  split
  · exact wf_map_threads s _ (refreshThread_sig t) h
  · rename_i hnone
    split
    · rename_i hpar
      have hfresh : ∀ x ∈ s.threads, x.id ≠ t.id := by
        intro x hx heq
        have := List.find?_eq_none.mp hnone x hx
        simp [heq] at this
      obtain ⟨m, hm, hp⟩ := List.any_eq_true.mp hpar
      simp only [Bool.and_eq_true, beq_iff_eq, Option.isNone_iff_eq_none] at hp
      exact wf_add_thread s t hfresh ⟨m, hm, hp.1.1, hp.1.2, hp.2⟩ h
    · exact h

theorem applyFrame_wf (s : ChatState) (f : Wire.Frame) (h : WellFormedState s) :
    WellFormedState (s.applyFrame f) := by
  cases f with
  | msg seq id ch cl th rt au st cr re pn bo => exact receiveMessage_wf s _ h
  | thread id ch parent title au tags sv pn act cr la => exact receiveThread_wf s _ h
  | react ch mid spec => exact wf_map_messages s _ (setReactionsIn_sig ch mid spec) h
  | pin ch mid b => exact wf_map_messages s _ (setPinnedIn_sig ch mid b) h
  | solved ch tid b => exact wf_map_threads s _ (setSolvedIn_sig ch tid b) h
  | ack ch cl seq _ => exact wf_ack s ch cl seq h
  | typing ch user name active =>
    simp only [ChatState.applyFrame]
    split
    · exact h
    · exact h
  | presence _ count _ => exact h
  | user id _ _ _ _ _ _ presence status => exact h
  | guild _ _ _ _ _ => exact h
  | chan _ _ _ _ _ _ => exact h
  | error _ => exact h
  | pong => exact h
  | send _ _ _ _ _ _ => exact h
  | threadNew _ _ _ _ _ => exact h
  | postNew _ _ _ _ _ _ _ => exact h
  | toggleReact _ _ _ _ => exact h
  | togglePin _ _ _ => exact h
  | toggleSolved _ _ _ => exact h
  | sub _ _ _ => exact h
  | ping => exact h

/-- Any batch of server frames, in any order and with any repetition, keeps the client well formed. -/
theorem receiveFrames_wf (s : ChatState) (fs : List Wire.Frame) (h : WellFormedState s) :
    WellFormedState (s.receiveFrames fs) :=
  foldl_preserves WellFormedState applyFrame (fun a f ha => applyFrame_wf a f ha) fs s h

theorem restoreStep_wf (s : ChatState) (f : Wire.Frame) (h : WellFormedState s) :
    WellFormedState (s.restoreStep f) := by
  unfold ChatState.restoreStep
  split
  · exact wf_enqueue s _ h
  · exact h

theorem restoreOutbox_wf (s : ChatState) (body : String) (h : WellFormedState s) :
    WellFormedState (s.restoreOutbox body) :=
  foldl_preserves WellFormedState restoreStep (fun a f ha => restoreStep_wf a f ha) _ s h

theorem kvValueS_wf (s : ChatState) (req : Nat) (found : Bool) (value : String) (h : WellFormedState s) :
    WellFormedState (s.kvValueS req found value).1 := by
  unfold ChatState.kvValueS
  split
  · exact h
  · split
    · exact h
    · split
      · exact restoreOutbox_wf s value h
      · split
        · exact h
        · exact h

theorem editS_wf (s : ChatState) (f : Field) (v : String) (h : WellFormedState s) :
    WellFormedState (s.editS f v).1 := by
  cases f <;> exact h

/-! ## The master theorem -/

/-- Every `ChatAction` constructor preserves `WellFormedState`. There is no wildcard arm: a new
    action cannot be added without extending this proof. -/
theorem step_preserves_wellFormed (s : ChatState) (a : ChatAction) (h : WellFormedState s) :
    WellFormedState (step s a).1 := by
  cases a with
  | boot => exact bootS_wf s h
  | selectGuild gid => exact selectGuildS_wf s gid h
  | selectChannel cid => exact selectChannelS_wf s cid h
  | toggleCategory key => exact h
  | togglePane p => exact togglePaneS_wf s p h
  | closePane => exact closePaneS_wf s h
  | openThread tid => exact openThreadS_wf s tid h
  | startThread mid => exact startThreadS_wf s mid h
  | createThread => exact createThreadS_wf s h
  | sendThreadReply => exact sendThreadReplyS_wf s h
  | toggleFollow tid => exact wf_map_threads s _ (toggleFollowIn_sig tid) h
  | setReply mid => exact setReplyS_wf s mid h
  | cancelReply => exact wf_without_reply s h
  | sendMessage => exact sendMessageS_wf s h
  | toggleReaction mid emoji => exact toggleReactionS_wf s mid emoji h
  | togglePicker mid => exact h
  | togglePin mid => exact togglePinS_wf s mid h
  | copyText text => exact h
  | openPost tid => exact openPostS_wf s tid h
  | closePost => exact wf_without_post s h
  | toggleNewPost => exact h
  | toggleDraftTag t => exact wf_with_tags s _ _ (toggleTag_nodup t _ h.2.2.2.2.2.2.2.2.2.1.1) h.2.2.2.2.2.2.2.2.2.1.2 h
  | publishPost => exact publishPostS_wf s h
  | sendPostReply => exact sendPostReplyS_wf s h
  | toggleForumTag t => exact wf_with_tags s _ _ h.2.2.2.2.2.2.2.2.2.1.1 (toggleTag_nodup t _ h.2.2.2.2.2.2.2.2.2.1.2) h
  | clearForumFilters => exact wf_with_tags s _ [] h.2.2.2.2.2.2.2.2.2.1.1 List.nodup_nil h
  | toggleSolvedFilter => exact h
  | setForumSort o => exact h
  | toggleSolved tid => exact toggleSolvedS_wf s tid h
  | joinVoice rid => exact joinVoiceS_wf s rid h
  | leaveVoice => exact leaveVoiceS_wf s h
  | toggleMute => exact wf_audio s _ (toggleMuteA_law s.audio h.2.2.1) h
  | toggleDeafen => exact wf_audio s _ (toggleDeafenA_law s.audio h.2.2.1) h
  | markRead => exact h
  | markGuildRead gid => exact markGuildReadS_wf s gid h
  | setOverlay o => exact h
  | toggleTheme => exact h
  | setMobile m => exact h
  | edit f v => exact editS_wf s f v h
  | connect => exact connectS_wf s h
  | applyEndpoint => exact h
  | simulateDrop => exact simulateDropS_wf s h
  | retryOutbox => exact retryOutboxS_wf s h
  | wsOpened conn => exact wsOpenedS_wf s conn h
  | wsMessage conn body =>
    simp only [step]
    split
    · exact receiveFrames_wf s _ h
    · exact h
  | wsClosed conn reason =>
    simp only [step]
    split
    · exact wf_outbox_keys s _ (Outbox.markSocketUnknown_keys _ _ _) h
    · exact h
  | httpResult req ok body =>
    simp only [step]
    split
    · exact h
    · split
      · exact receiveFrames_wf s _ h
      · exact wf_outbox_keys s _ (Outbox.markReqUnknown_keys _ _ _) h
  | kvValue req found value => exact kvValueS_wf s req found value h

/-- Every finite run of actions from a well-formed state stays well formed. -/
theorem run_preserves_wellFormed (s : ChatState) (acts : List ChatAction) (h : WellFormedState s) :
    WellFormedState (acts.foldl (fun st a => (step st a).1) s) :=
  foldl_preserves WellFormedState (fun st a => (step st a).1) (fun st a hs => step_preserves_wellFormed st a hs) acts s h

/-! ## Initial state and reachability -/

theorem threadOk_spec (ts : List Thread) (m : Message) (h : threadOk ts m = true) (tid : String)
    (hth : m.thread = some tid) : ∃ t ∈ ts, t.id = tid ∧ t.channel = m.channel := by
  simp only [threadOk, hth, List.any_eq_true, Bool.and_eq_true, beq_iff_eq] at h
  exact h

/-- The seeded initial state is well formed: catalog, focus, unique keys, thread integrity and read
    accounting are all kernel-checked facts about the seed. -/
theorem initialState_wellFormed : WellFormedState initialState := by
  refine ⟨?_, ?_, ?_, List.nodup_nil, ⟨?_, ?_⟩, ⟨?_, ?_, ?_⟩, paneValid_of_unbound _ rfl, ?_, ?_,
    ⟨List.nodup_nil, List.nodup_nil⟩, ⟨?_, ?_⟩⟩
  · show ∀ c ∈ Seed.channels, c.guild = dmGuild ∨ ∃ g ∈ Seed.guilds, g.id = c.guild
    decide +kernel
  · show ∃ c ∈ Seed.channels, c.id = "general" ∧ c.guild = "lakeport"
    decide +kernel
  · intro hd; cases hd
  · show (Seed.messages.map Message.key).Nodup
    decide +kernel
  · show (Seed.messages.map Message.idKey).Nodup
    decide +kernel
  · show (Seed.threads.map Thread.id).Nodup
    decide +kernel
  · show ∀ t ∈ Seed.threads, ∃ m ∈ Seed.messages, m.id = t.parent ∧ m.channel = t.channel ∧ m.thread = none
    decide +kernel
  · have hall : ∀ m ∈ Seed.messages, threadOk Seed.threads m = true := by decide +kernel
    intro m hm tid hth
    exact threadOk_spec _ _ (hall m hm) tid hth
  · intro mid hr; cases hr
  · intro tid hp; cases hp
  · show tallyGet Seed.unread "general" = 0
    decide +kernel
  · show tallyGet Seed.mentions "general" = 0
    decide +kernel

/-- Every state reachable from the initial state by any sequence of actions is well formed. -/
theorem reachable_wellFormed (acts : List ChatAction) :
    WellFormedState (acts.foldl (fun st a => (step st a).1) initialState) :=
  run_preserves_wellFormed initialState acts initialState_wellFormed

end Harbor
