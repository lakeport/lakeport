import LakeportSession.Supervisor.DriverAdvanceKeyLiveIssue
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! Record-frame preservation for copy failure, first-leg remount failure and
accepted replies (the only step that may empty the observer queue under a
retained drain record, which it then drops by token). -/

/-- Publication-level form of `rf_pub` taking the post-publication kernel frame directly. -/
theorem rf_pub_core (s : State) (P : Supervisor.Result) (n : Nat) (old : RecordFrame s)
    (kk : KFrame s.core (publish s P n).state.core none) (ctx : PostCtx (publish s P n).state) :
    RecordFrame (publish s P n).state := by
  have pp := pub_props s P n old
  apply rf_post s _ old none kk ctx (fun _ _ _ h _ => by cases h)
  · intro r h; exact Or.inr ⟨r,pp.ack r h,rfl⟩
  · intro r h; exact Or.inr ⟨r,pp.drain r h,rfl⟩
  · intro r h; exact Or.inr ⟨r,pp.delivery r h,rfl⟩
  · intro r h; exact Or.inr ⟨r,pp.copy r h,rfl⟩
  · exact fun any => (pp.kept any).1
  · exact fun any => (pp.kept any).2
  · intro bar some'
    obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp some'
    obtain ⟨same,live⟩ := pp.kept (Or.inl some')
    rw [pp.leg bar same live]
    have preBar : s.core.remountBarrier = true := by
      rcases kk.barrier bar with pre | moved
      · exact pre
      · exact absurd same moved
    exact (old.barrier preBar).2.2.2 (by simp [pp.ack r hr])
  · intro _
    refine ⟨fun h => ?_,fun h => ?_,fun h => ?_⟩
    · obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp h; simp [pp.drain r hr]
    · obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp h; simp [pp.delivery r hr]
    · obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp h; simp [pp.copy r hr]
  · intro h none'
    obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp h
    rw [pp.drain r hr] at none'
    cases none'

theorem copy_failed_core (c : Supervisor.State) (t : Token) (n : Nat) :
    (finishCore c (Supervisor.prepare c (.copyFailed t)) n).state.quarantined = c.quarantined ∧
    (finishCore c (Supervisor.prepare c (.copyFailed t)) n).state.retiredInstances = c.retiredInstances ∧
    (finishCore c (Supervisor.prepare c (.copyFailed t)) n).state.binding = c.binding := by
  simp only [Supervisor.prepare]
  split
  · have allowed : targetsAllowed (withRetirements c (ok {c with copying := none})).state
        (withRetirements c (ok {c with copying := none})).directives = true := by
      apply allowed_of_live c _ rfl rfl
      intro d member
      simp only [ok] at member
      cases member
    rw [finish_clean c _ n rfl allowed]
    simp only [cleanFinish,withRetirements,recordTargetHistories,ok,List.nil_append]
    rcases retirement_shape c {c with copying := none} with e | ⟨id,e,_⟩
    · simp [e,quarantineIds,retirementIds]
    · exfalso
      unfold candidateRetirement at e
      split at e
      · cases e
      · rename_i r h
        simp [h] at e
  · simp [finishCore,reject]

theorem fail_copy_shape (s : State) (token : Token) :
    let R := publish s (Supervisor.prepare s.core (.copyFailed token))
    SameAs (failCopy s token).state R.state ∨
    (R.error.isSome = false ∧ ∃ previous, s.retries.copy = some previous ∧
      (failCopy s token).state = {R.state with retries := {R.state.retries with copy := some {previous with status := afterRejection previous.attemptsIssued s.profile.maxCopyAttempts}}}) := by
  intro R
  unfold failCopy
  repeat' (first | dsimp only | split)
  all_goals first
    | exact Or.inl ⟨rfl,rfl,rfl⟩
    | exact Or.inr ⟨Bool.eq_false_iff.mpr ‹_›,_,‹_›,rfl⟩

theorem rf_fail_copy (s : State) (token : Token) (old : RecordFrame s) (ctx : PostCtx (failCopy s token).state) :
    RecordFrame (failCopy s token).state := by
  have k := kf_prepare_copy_failed s.core token none
  have pp := pub_props s (Supervisor.prepare s.core (.copyFailed token)) 0 old
  have facts := copy_failed_core s.core token 0
  have same : (publish s (Supervisor.prepare s.core (.copyFailed token))).state.core.binding = s.core.binding := by
    rw [publish_core]; exact facts.2.2
  rcases fail_copy_shape s token with h | ⟨_,previous,stored,h⟩
  · exact rf_same _ _ h ctx (rf_pub s _ 0 old k)
  · rw [h] at ctx ⊢
    have sLive := (old.live (Or.inr (Or.inr (Or.inr (by simp [stored]))))).1
    apply rf_issue s _ _ 0 old k ctx rfl same
    · intro r h; exact Or.inr (Or.inl h)
    · intro r h; exact Or.inr (Or.inl h)
    · intro r h; exact Or.inr (Or.inl h)
    · intro r h
      simp only [Option.some.injEq] at h
      subst h
      exact Or.inr (Or.inr ⟨previous,stored,rfl⟩)
    · intro _
      show barredInstance (publish s _ 0).state.core (publish s _ 0).state.core.binding.instanceId = false
      rw [publish_core]
      simp only [barredInstance,facts.1,facts.2.1,facts.2.2]
      simpa [barredInstance] using sLive
    · intro _ some'
      right
      refine ⟨rfl,?_⟩
      obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp some'
      simp [pp.ack r hr]
    · intro _
      refine ⟨fun h => Or.inr h,fun h => Or.inr h,fun _ => Or.inl (by simp [stored])⟩
    · intro h _ hr
      simp [hr] at h

theorem first_leg_parts (s : State) (token : Token) (h : firstLeg s token = true) :
    s.remountLeg = .issued ∧ s.core.remountBarrier = true := by
  simp only [firstLeg,Bool.and_eq_true,beq_iff_eq] at h
  exact ⟨h.1.1.1.1.1.1,h.1.2⟩

theorem first_leg_no_ack (s : State) (token : Token) (old : RecordFrame s) (h : firstLeg s token = true) :
    s.retries.ack = none := by
  obtain ⟨leg,bar⟩ := first_leg_parts s token h
  cases ha : s.retries.ack with
  | none => rfl
  | some r =>
    have ev := (old.barrier bar).2.2.2 (by simp [ha])
    rw [leg] at ev
    cases ev

theorem remount_failure_shape (s : State) (token : Token) (failure : RemountFailure) :
    (firstRemountFailure s token failure).state = s ∨
    (firstLeg s token = true ∧ (firstRemountFailure s token failure).state = {s with remountLeg := .refused}) ∨
    (firstLeg s token = true ∧ (firstRemountFailure s token failure).state = {(publish s (fault s.core)).state with remountLeg := .failed}) := by
  unfold firstRemountFailure
  split
  · exact Or.inl rfl
  · rename_i first
    have hf : firstLeg s token = true := by simpa using first
    cases failure
    · exact Or.inr (Or.inl ⟨hf,rfl⟩)
    all_goals exact Or.inr (Or.inr ⟨hf,rfl⟩)

theorem rf_remount_failure (s : State) (token : Token) (failure : RemountFailure) (old : RecordFrame s)
    (ctx : PostCtx (firstRemountFailure s token failure).state) : RecordFrame (firstRemountFailure s token failure).state := by
  rcases remount_failure_shape s token failure with h | ⟨hf,h⟩ | ⟨hf,h⟩
  · rw [h]; exact old
  · rw [h]
    have noAck := first_leg_no_ack s token old hf
    obtain ⟨a,d,v,c,l,b,dc⟩ := old
    refine ⟨a,d,v,c,l,fun bar => ?_,dc⟩
    obtain ⟨bd,bv,bc,_⟩ := b bar
    exact ⟨bd,bv,bc,fun e => by simp [noAck] at e⟩
  · rw [h] at ctx ⊢
    have noAck := first_leg_no_ack s token old hf
    have k := kf_fault s.core none
    have pp := pub_props s (fault s.core) 0 old
    have same := pub_binding s _ 0 (stable_fault s.core).1
    apply rf_issue s _ _ 0 old k ctx rfl same
    · intro r h; exact Or.inr (Or.inl h)
    · intro r h; exact Or.inr (Or.inl h)
    · intro r h; exact Or.inr (Or.inl h)
    · intro r h; exact Or.inr (Or.inl h)
    · intro any; exact (pp.kept any).2
    · intro _ some'
      exfalso
      obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp some'
      rw [pp.ack r hr] at noAck
      cases noAck
    · intro _
      refine ⟨fun h => Or.inr h,fun h => Or.inr h,fun h => Or.inr h⟩
    · intro h _ hr
      simp [hr] at h

theorem kf_retok (c x : Supervisor.State) (t1 t2 : Option Token) (k : KFrame c x t1)
    (queue : x.observerQueueEmpty = c.observerQueueEmpty) (await : x.awaiting = c.awaiting ∨ x.awaiting = none) :
    KFrame c x t2 := by
  refine ⟨k.phase,k.barrier,fun h => Or.inl (queue ▸ h),?_,k.fresh⟩
  intro h
  rcases await with same | none'
  · exact Or.inl (same ▸ h)
  · rw [none'] at h; cases h

theorem accept_cases (c : Supervisor.State) (reply : Accepted) :
    (acceptCore c reply).error = none ∨ ((acceptCore c reply).state.observerQueueEmpty = c.observerQueueEmpty ∧
      ((acceptCore c reply).state.awaiting = c.awaiting ∨ (acceptCore c reply).state.awaiting = none)) := by
  simp only [acceptCore]
  split
  · exact Or.inr ⟨rfl,Or.inl rfl⟩
  · simp only [acceptReply]
    repeat' (first | dsimp only | split)
    all_goals first
      | exact Or.inl rfl
      | exact Or.inr ⟨rfl,Or.inl rfl⟩
      | (right
         unfold fault
         dsimp only
         split
         · exact ⟨rfl,Or.inl rfl⟩
         · rename_i next h
           obtain ⟨b,rfl⟩ := pa_eq _ _ _ h
           exact ⟨rfl,Or.inr rfl⟩)

theorem finish_err_kframe (c : Supervisor.State) (P : Supervisor.Result) (n : Nat)
    (h : (finishCore c P n).error.isSome = true) (kP : P.error.isSome = true → KFrame c P.state none) :
    KFrame c (finishCore c P n).state none := by
  unfold finishCore at h ⊢
  split
  · exact kf_refl _ _
  · rename_i ordinary
    simp only [ordinary,Bool.false_eq_true,ite_false] at h
    apply kf_broker
    unfold admitProposal at h ⊢
    dsimp only at h ⊢
    by_cases allowed : targetsAllowed (withRetirements c P).state (withRetirements c P).directives = true
    · rw [ite_eq_left allowed] at h ⊢
      have k := kP (by simpa [withRetirements] using h)
      exact ⟨k.phase,k.barrier,k.queue,k.await,k.fresh⟩
    · rw [ite_eq_right allowed]
      have f := kf_fault c none
      exact ⟨f.phase,f.barrier,f.queue,f.await,f.fresh⟩

theorem pub_kframe_tok (s : State) (P : Supervisor.Result) (n : Nat) (tok : Option Token) (k : KFrame s.core P.state tok) :
    KFrame s.core (publish s P n).state.core tok := by
  rw [publish_core]
  exact kf_finish s.core P n tok k

theorem accept_shape (s : State) (reply : Accepted) :
    let R := publish s (acceptCore s.core reply)
    (R.error.isSome = true ∧ SameAs (acceptCall s reply).state R.state) ∨
    (R.error.isSome = false ∧ (acceptCall s reply).state = {R.state with retries := {R.state.retries with drain := R.state.retries.drain.filter (fun r => r.attempt != reply.token), delivery := R.state.retries.delivery.filter (fun r => r.attempt != reply.token)}}) := by
  intro R
  unfold acceptCall
  dsimp only
  split
  · exact Or.inl ⟨‹_›,rfl,rfl,rfl⟩
  · exact Or.inr ⟨Bool.eq_false_iff.mpr ‹_›,rfl⟩

/-- Accepted replies: the only queue-emptying step under a retained drain record is
the drain call's own reply, whose record `acceptCall` drops by token. -/
theorem rf_accept (s : State) (reply : Accepted) (old : RecordFrame s) (slots : SlotFlight s)
    (idle : ∀ r, s.retries.drain = some r → r.status ≠ .flying → ∀ f, s.core.flight = some f → f.token.purpose ≠ .drainObserver)
    (ctx : PostCtx (acceptCall s reply).state) : RecordFrame (acceptCall s reply).state := by
  have pp := pub_props s (acceptCore s.core reply) 0 old
  rcases accept_shape s reply with ⟨err,h⟩ | ⟨err,h⟩
  · have kk : KFrame s.core (publish s (acceptCore s.core reply)).state.core none := by
      rw [publish_core]
      apply finish_err_kframe
      · exact err
      · intro pe
        rcases accept_cases s.core reply with none' | ⟨q,a⟩
        · rw [none'] at pe; cases pe
        · exact kf_retok _ _ _ _ (kf_accept s.core reply) q a
    exact rf_same _ _ h ctx (rf_pub_core s _ 0 old kk)
  · rw [h] at ctx ⊢
    have kk := pub_kframe_tok s _ 0 _ (kf_accept s.core reply)
    have anyR : AnyRecord {(publish s (acceptCore s.core reply)).state with retries := {(publish s (acceptCore s.core reply)).state.retries with drain := (publish s (acceptCore s.core reply)).state.retries.drain.filter (fun r => r.attempt != reply.token), delivery := (publish s (acceptCore s.core reply)).state.retries.delivery.filter (fun r => r.attempt != reply.token)}} →
        AnyRecord (publish s (acceptCore s.core reply)).state := by
      rintro (a | d | v | c)
      · exact Or.inl a
      · obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp d
        exact Or.inr (Or.inl (by simp [(Option.filter_eq_some_iff.mp hr).1]))
      · obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp v
        exact Or.inr (Or.inr (Or.inl (by simp [(Option.filter_eq_some_iff.mp hr).1])))
      · exact Or.inr (Or.inr (Or.inr c))
    refine rf_post s _ old (some reply.token) kk ctx ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_
    · intro some' f hf tk qp
      obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp some'
      obtain ⟨inR,differs⟩ := Option.filter_eq_some_iff.mp hr
      have pre := pp.drain r inR
      simp only [Option.some.injEq] at tk
      by_cases fly : r.status = .flying
      · obtain ⟨g,hg,gt,_⟩ := slots.drain r pre fly
        rw [hf] at hg
        cases hg
        rw [← tk] at gt
        simp [gt] at differs
      · obtain ⟨_,_,fl⟩ := old.drainCtx (by simp [pre])
        obtain ⟨ni,nd,_⟩ := fl f hf
        rcases qp with i | d | dr
        · exact ni i
        · exact nd d
        · exact idle r pre fly f hf dr
    · intro r h; exact Or.inr ⟨r,pp.ack r h,rfl⟩
    · intro r h; exact Or.inr ⟨r,pp.drain r (Option.filter_eq_some_iff.mp h).1,rfl⟩
    · intro r h; exact Or.inr ⟨r,pp.delivery r (Option.filter_eq_some_iff.mp h).1,rfl⟩
    · intro r h; exact Or.inr ⟨r,pp.copy r h,rfl⟩
    · intro any; exact (pp.kept (anyR any)).1
    · intro any; exact (pp.kept (anyR any)).2
    · intro bar some'
      obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp some'
      obtain ⟨same,live⟩ := pp.kept (Or.inl some')
      have rb : (publish s (acceptCore s.core reply)).state.core.remountBarrier = true := bar
      show (publish s (acceptCore s.core reply)).state.remountLeg = .evidenced
      rw [pp.leg rb same live]
      have preBar : s.core.remountBarrier = true := by
        rcases kk.barrier bar with pre | moved
        · exact pre
        · exact absurd same moved
      exact (old.barrier preBar).2.2.2 (by simp [pp.ack r hr])
    · intro _
      refine ⟨fun h => ?_,fun h => ?_,fun h => ?_⟩
      · obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp h
        simp [pp.drain r (Option.filter_eq_some_iff.mp hr).1]
      · obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp h
        simp [pp.delivery r (Option.filter_eq_some_iff.mp hr).1]
      · obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp h
        simp [pp.copy r hr]
    · intro h none'
      obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp h
      rw [pp.drain r (Option.filter_eq_some_iff.mp hr).1] at none'
      cases none'

end LakeportSession.Supervisor.Driver
