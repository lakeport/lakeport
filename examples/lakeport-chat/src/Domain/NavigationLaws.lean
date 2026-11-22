import Domain.StateLaws
import Routes
/-!
# Navigation laws (proof-only)

* URL routes are a bijection at the string level: `parseAppUrl (formatRoute r) = some r`, hence
  `formatRoute` is injective, for channels, threads, forum posts and DMs.
* Navigation clears every channel-bound surface: a thread pane, a pending thread, a reply target and
  an open forum post can never survive a channel switch (no cross-channel leaks).
* Unread and mention accounting obey frame laws: focusing zeroes exactly the focused channel,
  `markGuildRead` zeroes exactly the community's channels, and a message arriving in the focused
  channel keeps its counters at zero.
-/
namespace Harbor
open ChatState LakeportRouter Routes

/-! ## Route bijection -/

theorem splitSlashAux_cons_ne (c : Char) (cs cur : List Char) (hc : c ≠ '/') :
    splitSlashAux (c :: cs) cur = splitSlashAux cs (c :: cur) :=
  splitSlashAux.eq_5 cur c cs hc (fun _ h => hc h)

theorem splitSlashAux_append (x rest cur : List Char) (hx : '/' ∉ x) :
    splitSlashAux (x ++ rest) cur = splitSlashAux rest (x.reverse ++ cur) := by
  induction x generalizing cur with
  | nil => rfl
  | cons c x ih =>
    simp only [List.mem_cons, not_or] at hx
    have hc : c ≠ '/' := fun h => hx.1 h.symm
    rw [List.cons_append, splitSlashAux_cons_ne c _ cur hc, ih (c :: cur) hx.2]
    simp

theorem splitSlashAux_joinSep (xs : List (List Char)) (hfree : ∀ x ∈ xs, x ≠ [] ∧ '/' ∉ x) :
    splitSlashAux (Wire.joinSep '/' xs) [] = xs := by
  induction xs with
  | nil => rfl
  | cons x rest ih =>
    obtain ⟨hne, hx⟩ := hfree x (by simp)
    have hrev : x.reverse ≠ [] := by simpa using hne
    cases rest with
    | nil =>
      simp only [Wire.joinSep]
      have h1 := splitSlashAux_append x [] [] hx
      rw [List.append_nil, List.append_nil] at h1
      rw [h1, splitSlashAux.eq_2 _ hrev, List.reverse_reverse]
    | cons y ys =>
      simp only [Wire.joinSep]
      rw [splitSlashAux_append x _ [] hx, List.append_nil, splitSlashAux.eq_4 _ _ hrev, List.reverse_reverse]
      rw [ih (fun z hz => hfree z (List.mem_cons_of_mem _ hz))]

theorem takeWhile_all {α : Type} (p : α → Bool) (l : List α) (h : ∀ x ∈ l, p x = true) :
    l.takeWhile p = l := by
  induction l with
  | nil => rfl
  | cons x l ih =>
    simp only [List.takeWhile_cons, h x (by simp), ite_true]
    rw [ih (fun y hy => h y (List.mem_cons_of_mem _ hy))]

theorem mem_joinSep (sep c : Char) (xs : List (List Char)) (h : c ∈ Wire.joinSep sep xs) :
    c = sep ∨ ∃ x ∈ xs, c ∈ x := by
  induction xs with
  | nil => simp [Wire.joinSep] at h
  | cons x rest ih =>
    cases rest with
    | nil => exact Or.inr ⟨x, by simp, by simpa [Wire.joinSep] using h⟩
    | cons y ys =>
      simp only [Wire.joinSep, List.mem_append, List.mem_cons] at h
      rcases h with h | h | h
      · exact Or.inr ⟨x, by simp, h⟩
      · exact Or.inl h
      · rcases ih (by simpa [Wire.joinSep] using h) with h' | ⟨z, hz, hcz⟩
        · exact Or.inl h'
        · exact Or.inr ⟨z, List.mem_cons_of_mem _ hz, hcz⟩

theorem slug_segOk (s : Slug) : SegOk s.val := by
  have h := s.property
  simp only [safeSlug, Bool.and_eq_true, Bool.not_eq_true', List.all_eq_true, Bool.or_eq_true, beq_iff_eq] at h
  refine ⟨?_, h.2⟩
  intro hnil
  have : s.val = "" := String.ext (by simpa using hnil)
  rw [this] at h
  exact absurd h.1 (by decide)

theorem segments_ok (r : ChatRoute) : ∀ x ∈ routeCodec.toSegments r, SegOk x := by
  have lit : ∀ w : String, w ∈ ["g", "t", "p", "dm"] → SegOk w := by
    intro w hw
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hw
    rcases hw with rfl | rfl | rfl | rfl <;> exact ⟨by decide, by decide⟩
  cases r with
  | home => intro x hx; simp [routeCodec] at hx
  | channel g c =>
    intro x hx
    simp only [routeCodec, List.mem_cons, List.not_mem_nil, or_false] at hx
    rcases hx with rfl | rfl | rfl
    · exact lit _ (by simp)
    · exact slug_segOk g
    · exact slug_segOk c
  | thread g c t =>
    intro x hx
    simp only [routeCodec, List.mem_cons, List.not_mem_nil, or_false] at hx
    rcases hx with rfl | rfl | rfl | rfl | rfl
    · exact lit _ (by simp)
    · exact slug_segOk g
    · exact slug_segOk c
    · exact lit _ (by simp)
    · exact slug_segOk t
  | post g f p =>
    intro x hx
    simp only [routeCodec, List.mem_cons, List.not_mem_nil, or_false] at hx
    rcases hx with rfl | rfl | rfl | rfl | rfl
    · exact lit _ (by simp)
    · exact slug_segOk g
    · exact slug_segOk f
    · exact lit _ (by simp)
    · exact slug_segOk p
  | dm d =>
    intro x hx
    simp only [routeCodec, List.mem_cons, List.not_mem_nil, or_false] at hx
    rcases hx with rfl | rfl
    · exact lit _ (by simp)
    · exact slug_segOk d

theorem segOk_char (s : String) (h : SegOk s) (c : Char) (hc : c ∈ s.toList) :
    c ≠ '/' ∧ c ≠ '?' ∧ c ≠ '#' := by
  rcases h.2 c hc with ha | rfl
  · refine ⟨?_, ?_, ?_⟩ <;> (intro heq; subst heq; revert ha; decide)
  · decide

/-- Route bijection at the string level: formatting then parsing returns the same route, for the
    home page, channels, threads, forum posts and direct messages. -/
theorem parseAppUrl_formatRoute (r : ChatRoute) : parseAppUrl (formatRoute r) = some r := by
  have hok := segments_ok r
  have hfree : ∀ x ∈ (routeCodec.toSegments r).map String.toList, x ≠ [] ∧ '/' ∉ x := by
    intro x hx
    obtain ⟨s, hs, rfl⟩ := List.mem_map.mp hx
    exact ⟨(hok s hs).1, fun hc => (segOk_char s (hok s hs) '/' hc).1 rfl⟩
  have hchars : ∀ c ∈ ('/' :: Wire.joinSep '/' ((routeCodec.toSegments r).map String.toList)),
      (c != '?' && c != '#') = true := by
    intro c hc
    simp only [List.mem_cons] at hc
    rcases hc with rfl | hc
    · decide
    · rcases mem_joinSep '/' c _ hc with rfl | ⟨x, hx, hcx⟩
      · decide
      · obtain ⟨s, hs, rfl⟩ := List.mem_map.mp hx
        obtain ⟨_, h2, h3⟩ := segOk_char s (hok s hs) c hcx
        simp [h2, h3]
  change (routeCodec.parseUrl (formatRoute r)).map (·.route) = some r
  rw [UrlCodec.parseUrl_route]
  have hstrip : stripHashRoute (formatRoute r) = formatRoute r := by
    unfold stripHashRoute formatRoute
    rw [String.toList_ofList]
    split
    · rename_i heq; simp at heq
    · rfl
  have hseg : parsePathSegments (formatRoute r) = routeCodec.toSegments r := by
    unfold parsePathSegments
    rw [hstrip]
    unfold dropQueryAndHash formatRoute
    dsimp only
    simp only [String.toList_ofList]
    rw [takeWhile_all _ _ hchars]
    rw [splitSlashAux.eq_3, splitSlashAux_joinSep _ hfree]
    simp [List.map_map, Function.comp_def]
  rw [hseg]
  exact LawfulUrlCodec.ofSegments_toSegments r

/-- Distinct routes have distinct URLs. -/
theorem formatRoute_injective (r₁ r₂ : ChatRoute) (h : formatRoute r₁ = formatRoute r₂) : r₁ = r₂ := by
  have h1 := parseAppUrl_formatRoute r₁
  rw [h, parseAppUrl_formatRoute r₂] at h1
  exact (Option.some.inj h1).symm

/-- Every prerendered (SSG) route of the manifest parses. -/
theorem ssg_routes :
    (["/", "/g/lakeport/general", "/g/lakeport/general/t/t-avatars", "/g/lakeport/lean-proofs",
      "/g/lakeport/lean-proofs/p/p-wf", "/g/lakeport/releases", "/g/provers/tactics", "/g/edge/durable-objects",
      "/dm/maya"].all fun p => (parseAppUrl p).isSome) = true := by
  decide +kernel

/-! ## Navigation clears channel-bound surfaces -/

/-- Focusing a channel clears the thread pane, reply target, open post, overlay and mobile drawer. -/
theorem focus_clears_surfaces (s : ChatState) (c : Channel) :
    (s.focus c).pane.isChannelBound = false ∧ (s.focus c).replyingTo = none ∧ (s.focus c).openPost = none ∧
      (s.focus c).overlay = .none ∧ (s.focus c).mobile = .chat ∧ (s.focus c).channel = c.id := by
  refine ⟨?_, rfl, rfl, rfl, rfl, rfl⟩
  show (if s.pane.isChannelBound = true then RightPane.members else s.pane).isChannelBound = false
  split
  · rfl
  · rename_i hb
    simpa using hb

/-- Selecting a known channel lands on it with no cross-channel thread pane, reply or post. -/
theorem selectChannel_no_leak (s : ChatState) (cid : String) (c : Channel) (hc : s.findChannel cid = some c) :
    (s.selectChannelS cid).channel = c.id ∧ (s.selectChannelS cid).pane.isChannelBound = false ∧
      (s.selectChannelS cid).replyingTo = none ∧ (s.selectChannelS cid).openPost = none := by
  obtain ⟨h1, h2, h3, _, _, h6⟩ := focus_clears_surfaces s c
  unfold ChatState.selectChannelS
  rw [hc]
  dsimp only
  split
  · unfold ChatState.joinVoiceS
    split
    · split
      · exact ⟨h6, h1, h2, h3⟩
      · exact ⟨h6, h1, h2, h3⟩
    · exact ⟨h6, h1, h2, h3⟩
  · exact ⟨h6, h1, h2, h3⟩

/-- Switching community lands on one of its channels with no stale thread pane, reply or post. -/
theorem selectGuild_no_leak (s : ChatState) (gid : String) (c : Channel) (hc : s.landingChannel gid = some c) :
    (s.selectGuildS gid).channel = c.id ∧ (s.selectGuildS gid).pane.isChannelBound = false ∧
      (s.selectGuildS gid).replyingTo = none ∧ (s.selectGuildS gid).openPost = none := by
  obtain ⟨h1, h2, h3, _, _, h6⟩ := focus_clears_surfaces s c
  unfold ChatState.selectGuildS
  rw [hc]
  exact ⟨h6, h1, h2, h3⟩

/-- After any action from a well-formed state, a reply target is a message of the focused channel. -/
theorem reply_target_in_channel (s : ChatState) (a : ChatAction) (h : WellFormedState s) (mid : String)
    (hr : (step s a).1.replyingTo = some mid) :
    ∃ m ∈ (step s a).1.messages, m.id = mid ∧ m.channel = (step s a).1.channel :=
  (step_preserves_wellFormed s a h).2.2.2.2.2.2.2.1 mid hr

/-- After any action from a well-formed state, an open thread pane shows a thread of the focused channel. -/
theorem thread_pane_in_channel (s : ChatState) (a : ChatAction) (h : WellFormedState s) (tid : String)
    (hp : (step s a).1.pane = .thread tid) :
    ∃ t ∈ (step s a).1.threads, t.id = tid ∧ t.channel = (step s a).1.channel :=
  (step_preserves_wellFormed s a h).2.2.2.2.2.2.1.1 tid hp

/-! ## Unread and mention accounting -/

/-- Focusing channel `c` zeroes its unread count and leaves every other channel unchanged. -/
theorem focus_unread_frame (s : ChatState) (c : Channel) (other : String) :
    tallyGet (s.focus c).unread c.id = 0 ∧ tallyGet (s.focus c).mentions c.id = 0 ∧
      (other ≠ c.id → tallyGet (s.focus c).unread other = tallyGet s.unread other ∧
        tallyGet (s.focus c).mentions other = tallyGet s.mentions other) := by
  refine ⟨tallyGet_tallyClear_self _ _, tallyGet_tallyClear_self _ _, fun hne => ⟨?_, ?_⟩⟩
  · exact tallyGet_tallyClear_ne _ _ _ hne
  · exact tallyGet_tallyClear_ne _ _ _ hne

/-- `markGuildRead gid` zeroes every channel of the community. -/
theorem markGuildRead_zeroes (s : ChatState) (gid : String) (c : Channel) (hc : c ∈ s.channels) (hg : c.guild = gid) :
    tallyGet (s.markGuildReadS gid).unread c.id = 0 ∧ tallyGet (s.markGuildReadS gid).mentions c.id = 0 := by
  have hmem : ((s.channels.filter fun c => c.guild == gid).map (·.id)).contains c.id = true := by
    simp only [List.contains_eq_mem, decide_eq_true_eq, List.mem_map, List.mem_filter, beq_iff_eq]
    exact ⟨c, ⟨hc, hg⟩, rfl⟩
  constructor
  · show tallyGet (tallyClearAll s.unread _) c.id = 0
    rw [tallyGet_tallyClearAll, hmem]; rfl
  · show tallyGet (tallyClearAll s.mentions _) c.id = 0
    rw [tallyGet_tallyClearAll, hmem]; rfl

/-- `markGuildRead gid` leaves every channel outside the community untouched. -/
theorem markGuildRead_frame (s : ChatState) (gid k : String)
    (hout : ∀ c ∈ s.channels, c.id = k → c.guild ≠ gid) :
    tallyGet (s.markGuildReadS gid).unread k = tallyGet s.unread k ∧
      tallyGet (s.markGuildReadS gid).mentions k = tallyGet s.mentions k := by
  have hnot : ((s.channels.filter fun c => c.guild == gid).map (·.id)).contains k = false := by
    apply Bool.eq_false_iff.mpr
    intro hcon
    simp only [List.contains_eq_mem, decide_eq_true_eq, List.mem_map, List.mem_filter, beq_iff_eq] at hcon
    obtain ⟨c, ⟨hc, hg⟩, hid⟩ := hcon
    exact hout c hc hid hg
  constructor
  · show tallyGet (tallyClearAll s.unread _) k = tallyGet s.unread k
    rw [tallyGet_tallyClearAll, hnot]; rfl
  · show tallyGet (tallyClearAll s.mentions _) k = tallyGet s.mentions k
    rw [tallyGet_tallyClearAll, hnot]; rfl

theorem receiveMessage_channel (s : ChatState) (m : Message) : (s.receiveMessage m).channel = s.channel := by
  unfold ChatState.receiveMessage
  split
  · rfl
  · split
    · rfl
    · unfold ChatState.countMessage; split <;> rfl

/-- A message arriving in the focused channel never raises its unread or mention count. -/
theorem receive_focused_unread (s : ChatState) (m : Message) (hm : m.channel = s.channel) (k : String) :
    tallyGet (s.receiveMessage m).unread k = tallyGet s.unread k ∧
      tallyGet (s.receiveMessage m).mentions k = tallyGet s.mentions k := by
  unfold ChatState.receiveMessage
  split
  · exact ⟨rfl, rfl⟩
  · split
    · exact ⟨rfl, rfl⟩
    · unfold ChatState.countMessage
      split
      · rename_i hc
        simp only [Bool.and_eq_true, bne_iff_ne] at hc
        exact absurd hm hc.1.1
      · exact ⟨rfl, rfl⟩

/-- A fresh root message from a teammate in another channel raises that channel's unread count by
    exactly one and no other channel's. -/
theorem receive_other_unread (s : ChatState) (m : Message)
    (hch : s.channels.any (fun c => c.id == m.channel) = true) (hth : m.thread = none)
    (hk : isKnown s.messages m = false) (hne : m.channel ≠ s.channel) (hau : m.author ≠ s.me) :
    tallyGet (s.receiveMessage m).unread m.channel = tallyGet s.unread m.channel + 1 ∧
      ∀ k, k ≠ m.channel → tallyGet (s.receiveMessage m).unread k = tallyGet s.unread k := by
  have hok : threadOk s.threads m = true := by simp [threadOk, hth]
  have c1 : (!(s.channels.any fun c => c.id == m.channel) || !(threadOk s.threads m)) = false := by simp [hch, hok]
  have c3 : (m.channel != ((s.appendMessage m).ackMessage m).channel && m.author != ((s.appendMessage m).ackMessage m).me &&
      m.thread.isNone) = true := by
    show (m.channel != s.channel && m.author != s.me && m.thread.isNone) = true
    simp [hne, hau, hth]
  unfold ChatState.receiveMessage
  simp only [c1, hk, Bool.false_eq_true, ite_false]
  unfold ChatState.countMessage
  simp only [c3, ite_true]
  refine ⟨?_, fun k hk' => ?_⟩
  · show tallyGet (tallyBump s.unread m.channel 1) m.channel = tallyGet s.unread m.channel + 1
    simp [tallyGet_tallyBump]
  · show tallyGet (tallyBump s.unread m.channel 1) k = tallyGet s.unread k
    exact tallyGet_tallyBump_ne _ _ _ _ (Ne.symm hk')

/-! ## Single overlay, single mobile surface -/

/-- Opening an overlay replaces whatever overlay was open: there is only ever one modal. -/
theorem setOverlay_exclusive (s : ChatState) (o : Overlay) (h : s.overlay ≠ o) :
    (step s (.setOverlay o)).1.overlay = o := by
  show (if s.overlay == o then Overlay.none else o) = o
  simp [h]

/-- Pressing the same overlay button twice closes it again. -/
theorem setOverlay_twice (s : ChatState) (o : Overlay) (h : s.overlay = .none) (ho : o ≠ .none) :
    (step (step s (.setOverlay o)).1 (.setOverlay o)).1.overlay = .none := by
  show (if (if s.overlay == o then Overlay.none else o) == o then Overlay.none else o) = .none
  simp [h, Ne.symm ho]

end Harbor
