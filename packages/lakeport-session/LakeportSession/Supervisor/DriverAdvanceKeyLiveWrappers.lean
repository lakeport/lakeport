import LakeportSession.Supervisor.DriverAdvanceKeyLivePublish
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! Record-frame preservation through the driver wrappers that do not issue
new attempts: input, offer, validate, rejection, readiness, first-leg remount
failure. -/

def SameAs (t R : State) : Prop := t.retries = R.retries ∧ t.core = R.core ∧ t.remountLeg = R.remountLeg

theorem ctx_frame (t R : State) (same : SameAs t R) (ctx : PostCtx t) : PostCtx R := by
  obtain ⟨hr,hc,_⟩ := same
  obtain ⟨⟨a,d,v,c⟩,f,cb,fl,cl,pi⟩ := ctx
  refine ⟨⟨?_,?_,?_,?_⟩,?_,?_,?_,?_,?_⟩
  all_goals first
    | (simp only [← hr,← hc]; assumption)
    | (rw [← hc]; assumption)

theorem rf_frame (t R : State) (same : SameAs t R) (h : RecordFrame R) : RecordFrame t := by
  obtain ⟨hr,hc,hl⟩ := same
  obtain ⟨a,d,v,c,l,b,dc⟩ := h
  refine ⟨?_,?_,?_,?_,?_,?_,?_⟩
  all_goals first
    | (simp only [AnyRecord,hr,hc,hl]; assumption)
    | (simp only [AnyRecord,hr,hc,hl] at l ⊢; assumption)

theorem rf_same (t R : State) (same : SameAs t R) (ctx : PostCtx t) (h : PostCtx R → RecordFrame R) : RecordFrame t :=
  rf_frame t R same (h (ctx_frame t R same ctx))

theorem pub_binding (s : State) (P : Supervisor.Result) (n : Nat) (h : P.state.binding = s.core.binding) :
    (publish s P n).state.core.binding = s.core.binding := by
  rw [publish_core]
  exact finish_binding_of s.core P n h

theorem rf_input (s : State) (b : Binding) (bytes : ByteArray) (old : RecordFrame s)
    (ctx : PostCtx (receive s (.input b bytes)).state) : RecordFrame (receive s (.input b bytes)).state := by
  have same : SameAs (receive s (.input b bytes)).state (publish s (Supervisor.prepare s.core (.input b bytes s.profile.inputGrant))).state := by
    simp only [receive]
    split <;> exact ⟨rfl,rfl,rfl⟩
  exact rf_same _ _ same ctx (rf_pub s _ 0 old (kf_prepare_input _ _ _ _ _))

theorem rf_offer (s : State) (candidate : Candidate) (profile : Profile) (old : RecordFrame s)
    (ctx : PostCtx (receive s (.offer candidate profile)).state) : RecordFrame (receive s (.offer candidate profile)).state := by
  have shape : (receive s (.offer candidate profile)).state = s ∨
      SameAs (receive s (.offer candidate profile)).state (publish s (offerCore s.core candidate)).state := by
    simp only [receive]
    split
    · exact Or.inl rfl
    · exact Or.inr (by split <;> exact ⟨rfl,rfl,rfl⟩)
  rcases shape with h | h
  · rw [h]; exact old
  · exact rf_same _ _ h ctx (rf_pub s _ 0 old (kf_offer _ _ _))

theorem rf_validate (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition)
    (commands : List Command) (buffer : Nat) (claim : RebuildClaim) (old : RecordFrame s)
    (ctx : PostCtx (receive s (.validate token receipts dispositions commands buffer claim)).state) :
    RecordFrame (receive s (.validate token receipts dispositions commands buffer claim)).state := by
  have shape : (receive s (.validate token receipts dispositions commands buffer claim)).state = s ∨
      SameAs (receive s (.validate token receipts dispositions commands buffer claim)).state
        (publish s (reloadStep s.core (.validate token receipts dispositions commands buffer claim))).state := by
    simp only [receive]
    split
    · exact Or.inl rfl
    · split
      · exact Or.inl rfl
      · exact Or.inr ⟨rfl,rfl,rfl⟩
  rcases shape with h | h
  · rw [h]; exact old
  · exact rf_same _ _ h ctx (rf_pub s _ 0 old (kf_reload_validate _ _ _ _ _ _ _ _))

theorem rf_resume (s : State) (key : RetryKey) (old : RecordFrame s) : RecordFrame (resume s key).state := by
  unfold resume
  split
  · exact old
  · obtain ⟨a,d,v,c,l,b,dc⟩ := old
    cases key <;> dsimp only
    all_goals
      refine ⟨?_,?_,?_,?_,?_,?_,?_⟩
      all_goals first
        | (intro r hr
           first
             | exact a r hr | exact d r hr | exact v r hr | exact c r hr
             | (obtain ⟨p,hp,rfl⟩ := Option.map_eq_some_iff.mp hr
                first | exact a p hp | exact d p hp | exact v p hp | exact c p hp))
        | (intro any
           apply l
           simpa [AnyRecord] using any)
        | (intro bar
           obtain ⟨bd,bv,bc,ba⟩ := b bar
           simp only [bd,bv,bc,Option.map_none,Option.isSome_map,true_and]
           first | exact ba | exact ⟨rfl,rfl,rfl,ba⟩ | exact ⟨rfl,rfl,ba⟩ | exact ⟨rfl,ba⟩ | exact ba)
        | (intro some'
           first | exact dc some' | exact dc (by simpa using some'))

/-- Preservation for wrappers that keep, re-status or newly issue records on top of a publication. -/
theorem rf_issue (s t : State) (P : Supervisor.Result) (n : Nat) (old : RecordFrame s)
    (k : KFrame s.core P.state none) (ctx : PostCtx t)
    (core : t.core = (publish s P n).state.core) (same : t.core.binding = s.core.binding)
    (ack : ∀ r, t.retries.ack = some r → r.status = .flying ∨ (publish s P n).state.retries.ack = some r ∨
      ∃ p, s.retries.ack = some p ∧ p.attempt = r.attempt)
    (drain : ∀ r, t.retries.drain = some r → r.status = .flying ∨ (publish s P n).state.retries.drain = some r ∨
      ∃ p, s.retries.drain = some p ∧ p.attempt = r.attempt)
    (delivery : ∀ r, t.retries.delivery = some r → r.status = .flying ∨ (publish s P n).state.retries.delivery = some r ∨
      ∃ p, s.retries.delivery = some p ∧ p.attempt = r.attempt)
    (copy : ∀ r, t.retries.copy = some r → r.status = .flying ∨ (publish s P n).state.retries.copy = some r ∨
      ∃ p, s.retries.copy = some p ∧ p.attempt = r.attempt)
    (live : AnyRecord t → barredInstance t.core t.core.binding.instanceId = false)
    (leg : t.core.remountBarrier = true → t.retries.ack.isSome = true →
      t.remountLeg = .evidenced ∨ (t.remountLeg = (publish s P n).state.remountLeg ∧ s.retries.ack.isSome = true))
    (bornBarrier : t.core.remountBarrier = true →
      (t.retries.drain.isSome = true → s.retries.drain.isSome = true ∨ (publish s P n).state.retries.drain.isSome = true) ∧
      (t.retries.delivery.isSome = true → s.retries.delivery.isSome = true ∨ (publish s P n).state.retries.delivery.isSome = true) ∧
      (t.retries.copy.isSome = true → s.retries.copy.isSome = true ∨ (publish s P n).state.retries.copy.isSome = true))
    (drainBirth : t.retries.drain.isSome = true → s.retries.drain = none → (publish s P n).state.retries.drain = none →
      s.core.observerQueueEmpty = false ∧ s.core.awaiting = none ∧ s.core.flight = none) : RecordFrame t := by
  have pp := pub_props s P n old
  have kk : KFrame s.core t.core none := by rw [core]; exact pub_kframe s P n k
  apply rf_post s t old none kk ctx (fun _ _ _ h _ => by cases h)
  · intro r h
    rcases ack r h with fly | inR | pre
    · exact Or.inl fly
    · exact Or.inr ⟨r,pp.ack r inR,rfl⟩
    · exact Or.inr pre
  · intro r h
    rcases drain r h with fly | inR | pre
    · exact Or.inl fly
    · exact Or.inr ⟨r,pp.drain r inR,rfl⟩
    · exact Or.inr pre
  · intro r h
    rcases delivery r h with fly | inR | pre
    · exact Or.inl fly
    · exact Or.inr ⟨r,pp.delivery r inR,rfl⟩
    · exact Or.inr pre
  · intro r h
    rcases copy r h with fly | inR | pre
    · exact Or.inl fly
    · exact Or.inr ⟨r,pp.copy r inR,rfl⟩
    · exact Or.inr pre
  · exact fun _ => same
  · exact live
  · intro bar some'
    rcases leg bar some' with ev | ⟨tl,sa⟩
    · exact ev
    · have any : AnyRecord t := Or.inl some'
      have preBar : s.core.remountBarrier = true := by
        rcases kk.barrier bar with pre | moved
        · exact pre
        · exact absurd same moved
      rw [tl]
      have rb : (publish s P n).state.core.remountBarrier = true := by rw [← core]; exact bar
      have rs : (publish s P n).state.core.binding = s.core.binding := by rw [← core]; exact same
      have rl : barredInstance (publish s P n).state.core (publish s P n).state.core.binding.instanceId = false := by
        rw [← core]; exact live any
      rw [pp.leg rb rs rl]
      exact (old.barrier preBar).2.2.2 sa
  · intro bar
    obtain ⟨bd,bv,bc⟩ := bornBarrier bar
    have lift : ∀ {α : Type} (o : Option α) (q : Option α), (∀ r, q = some r → o = some r) → q.isSome = true → o.isSome = true := by
      intro α o q h hq
      obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp hq
      rw [h r hr]; rfl
    refine ⟨fun h => ?_,fun h => ?_,fun h => ?_⟩
    · rcases bd h with x | x
      · exact x
      · exact lift _ _ pp.drain x
    · rcases bv h with x | x
      · exact x
      · exact lift _ _ pp.delivery x
    · rcases bc h with x | x
      · exact x
      · exact lift _ _ pp.copy x
  · intro h none'
    cases hr : (publish s P n).state.retries.drain with
    | none => exact drainBirth h none' hr
    | some r => rw [pp.drain r hr] at none'; cases none'

theorem rf_reject (s : State) (token : Token) (old : RecordFrame s) (ctx : PostCtx (rejectCall s token).state) :
    RecordFrame (rejectCall s token).state := by
  have k := kf_prepare_rejected s.core token none
  unfold rejectCall at ctx ⊢
  dsimp only at ctx ⊢
  split
  · rename_i guard
    simp only [guard,ite_true] at ctx
    exact rf_pub s _ 0 old k ctx
  · rename_i guard
    simp only [guard,Bool.false_eq_true,ite_false] at ctx
    simp only [Bool.or_eq_true,not_or,bne_iff_ne,ne_eq,Classical.not_not,Bool.not_eq_true] at guard
    obtain ⟨⟨_,bind⟩,live⟩ := guard
    apply rf_issue s _ _ 0 old k ctx rfl bind
    all_goals first
      | (intro r h
         first
           | (right; left; exact h)
           | (obtain ⟨p,hp,rfl⟩ := Option.map_eq_some_iff.mp h
              right; right; exact ⟨p,hp,by split <;> rfl⟩))
      | (intro _; exact live)
      | (intro _ some'
         right
         refine ⟨rfl,?_⟩
         obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp some'
         obtain ⟨p,hp,_⟩ := Option.map_eq_some_iff.mp hr
         simp [hp])
      | (intro _
         refine ⟨fun h => Or.inl ?_,fun h => Or.inl ?_,fun h => Or.inr h⟩
         · obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp h
           obtain ⟨p,hp,_⟩ := Option.map_eq_some_iff.mp hr
           simp [hp]
         · obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp h
           obtain ⟨p,hp,_⟩ := Option.map_eq_some_iff.mp hr
           simp [hp])
      | (intro h none' _
         obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp h
         obtain ⟨p,hp,_⟩ := Option.map_eq_some_iff.mp hr
         rw [hp] at none'
         cases none')

end LakeportSession.Supervisor.Driver
