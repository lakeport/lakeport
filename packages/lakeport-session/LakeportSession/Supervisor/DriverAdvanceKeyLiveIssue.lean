import LakeportSession.Supervisor.DriverAdvanceKeyLiveWrappers
import LakeportSession.Supervisor.DriverAdvanceNecessity
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! Record-frame preservation through the issuing wrappers. -/

theorem flying_ack_live (t : State) (ctx : PostCtx t) (r : AckRetry) (h : t.retries.ack = some r) (fly : r.status = .flying) :
    barredInstance t.core t.core.binding.instanceId = false := by
  obtain ⟨f,hf,tokEq,purpose⟩ := ctx.slots.ack r h fly
  exact (flying_live t ctx _ (ctl_ne _ _ tokEq (by rw [purpose]; decide)) f hf tokEq).2.1

theorem flying_drain_live (t : State) (ctx : PostCtx t) (r : DrainRetry) (h : t.retries.drain = some r) (fly : r.status = .flying) :
    barredInstance t.core t.core.binding.instanceId = false := by
  obtain ⟨f,hf,tokEq,purpose⟩ := ctx.slots.drain r h fly
  exact (flying_live t ctx _ (ctl_ne _ _ tokEq (by rw [purpose]; decide)) f hf tokEq).2.1

theorem flying_delivery_live (t : State) (ctx : PostCtx t) (r : OriginRetry) (h : t.retries.delivery = some r) (fly : r.status = .flying) :
    barredInstance t.core t.core.binding.instanceId = false := by
  obtain ⟨f,hf,tokEq,purpose,_⟩ := ctx.slots.delivery r h fly
  exact (flying_live t ctx _ (ctl_ne _ _ tokEq (by rw [purpose]; decide)) f hf tokEq).2.1

theorem flying_copy_live (t : State) (ctx : PostCtx t) (r : OriginRetry) (h : t.retries.copy = some r) (fly : r.status = .flying) :
    barredInstance t.core t.core.binding.instanceId = false := by
  obtain ⟨c,hc,_,_⟩ := ctx.slots.copy r h fly
  exact (copy_live t ctx c hc).2.1

theorem drain_core_inv (c : Supervisor.State) (g : Grant) (h : (Supervisor.prepare c (.drainObserver c.binding g)).error = none) :
    c.awaiting = none ∧ c.observerQueueEmpty = false ∧ c.flight = none ∧ c.remountBarrier = false := by
  simp only [Supervisor.prepare,bne_self_eq_false,Bool.false_eq_true,ite_false] at h
  split at h
  · rw [reject_error] at h; cases h
  · rename_i guards
    simp only [Bool.or_eq_true,not_or,Bool.not_eq_true',Option.isSome_iff_ne_none,ne_eq,Classical.not_not] at guards
    have begun : (beginCall c .drainObserver ByteArray.empty g).error = none := by
      split at h
      · exact h
      · exact h
    obtain ⟨nf,_,nbar,_⟩ := begin_inv _ _ _ _ begun
    exact ⟨guards.1.2,by simpa using guards.2,nf,by simpa using nbar⟩

theorem delivery_core_barrier (c : Supervisor.State) (id : OriginId) (h : (deliveryCore c id).error = none) : c.remountBarrier = false := by
  unfold deliveryCore at h
  split at h
  · rw [reject_error] at h; cases h
  · split at h
    · rw [reject_error] at h; cases h
    · split at h
      · rename_i o p _ _
        split at h
        · rw [reject_error] at h; cases h
        · have begun : (beginCall c .delivery p.body o.grant).error = none := by
            dsimp only at h
            split at h
            · exact h
            · exact h
          simpa using (begin_inv _ _ _ _ begun).2.2.1
      · rw [reject_error] at h; cases h

theorem copy_core_barrier (c : Supervisor.State) (id : OriginId) (h : (requestCopy c id).error = none) : c.remountBarrier = false := by
  unfold requestCopy at h
  split at h
  · rw [reject_error] at h; cases h
  · rename_i busy
    simp only [Bool.or_eq_true,not_or,Bool.not_eq_true,Bool.not_eq_false,idle,Bool.and_eq_true,Bool.not_eq_true'] at busy
    exact busy.2.2

theorem pub_error_none (s : State) (P : Supervisor.Result) (n : Nat) (h : (publish s P n).error.isSome = false) : P.error = none :=
  publish_error_none s P n (by simpa using h)

theorem bar_contra (s t : State) (k : KFrame s.core t.core none) (same : t.core.binding = s.core.binding)
    (pre : s.core.remountBarrier = false) (bar : t.core.remountBarrier = true) : False := by
  rcases k.barrier bar with b | moved
  · rw [pre] at b; cases b
  · exact moved same

macro "shape_leaf" : tactic => `(tactic| first
  | exact Or.inl rfl
  | exact Or.inr (Or.inl ⟨rfl,rfl,rfl⟩)
  | exact Or.inr (Or.inr ⟨Bool.eq_false_iff.mpr ‹_›,_,_,‹_›,rfl⟩))

/-- Issue shape: unchanged, publication only, or publication plus one fresh flying record. -/
theorem start_drain_shape (s : State) :
    let R := publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))
    (startDrain s).state = s ∨ SameAs (startDrain s).state R.state ∨
    (R.error.isSome = false ∧ ∃ f count, R.state.core.flight = some f ∧
      (startDrain s).state = {R.state with drainsLeft := s.drainsLeft - 1, retries := {R.state.retries with drain := some ⟨f.token,count,.flying⟩}}) := by
  intro R
  unfold startDrain
  repeat' (first | split | dsimp only)
  all_goals shape_leaf

theorem rf_start_drain (s : State) (old : RecordFrame s) (ctx : PostCtx (startDrain s).state) :
    RecordFrame (startDrain s).state := by
  have k := kf_prepare_drain s.core s.core.binding s.profile.observerGrant none
  have stable := (stable_drain s.core s.core.binding s.profile.observerGrant).1
  have pp := pub_props s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 old
  have kk := pub_kframe s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 k
  have same := pub_binding s _ 0 stable
  rcases start_drain_shape s with h | h | ⟨err,f,count,hf,h⟩
  · rw [h]; exact old
  · exact rf_same _ _ h ctx (rf_pub s _ 0 old k)
  · rw [h] at ctx ⊢
    have inv := drain_core_inv s.core _ (pub_error_none s _ 0 err)
    apply rf_issue s _ _ 0 old k ctx rfl same
    · intro r h; exact Or.inr (Or.inl h)
    · intro r h
      simp only [Option.some.injEq] at h
      subst h
      exact Or.inl rfl
    · intro r h; exact Or.inr (Or.inl h)
    · intro r h; exact Or.inr (Or.inl h)
    · intro _; exact flying_drain_live _ ctx _ rfl rfl
    · intro _ some'
      right
      refine ⟨rfl,?_⟩
      obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp some'
      simp [pp.ack r hr]
    · intro bar
      exact (bar_contra s _ kk same inv.2.2.2 bar).elim
    · intro _ _ _
      exact ⟨inv.2.1,inv.1,inv.2.2.1⟩

theorem start_delivery_shape (s : State) (id : OriginId) :
    let R := publish s (deliveryCore s.core id)
    (startDelivery s id).state = s ∨ SameAs (startDelivery s id).state R.state ∨
    (R.error.isSome = false ∧ ∃ f count, R.state.core.flight = some f ∧
      (startDelivery s id).state = {R.state with retries := {R.state.retries with delivery := some ⟨id,f.token,count,.flying⟩}}) := by
  intro R
  unfold startDelivery
  repeat' (first | split | dsimp only)
  all_goals shape_leaf

theorem rf_start_delivery (s : State) (id : OriginId) (old : RecordFrame s) (ctx : PostCtx (startDelivery s id).state) :
    RecordFrame (startDelivery s id).state := by
  have k := kf_delivery s.core id none
  have pp := pub_props s (deliveryCore s.core id) 0 old
  have kk := pub_kframe s (deliveryCore s.core id) 0 k
  have same := pub_binding s _ 0 (stable_delivery s.core id).1
  rcases start_delivery_shape s id with h | h | ⟨err,f,count,hf,h⟩
  · rw [h]; exact old
  · exact rf_same _ _ h ctx (rf_pub s _ 0 old k)
  · rw [h] at ctx ⊢
    have nbar := delivery_core_barrier s.core id (pub_error_none s _ 0 err)
    apply rf_issue s _ _ 0 old k ctx rfl same
    · intro r h; exact Or.inr (Or.inl h)
    · intro r h; exact Or.inr (Or.inl h)
    · intro r h
      simp only [Option.some.injEq] at h
      subst h
      exact Or.inl rfl
    · intro r h; exact Or.inr (Or.inl h)
    · intro _; exact flying_delivery_live _ ctx _ rfl rfl
    · intro _ some'
      right
      refine ⟨rfl,?_⟩
      obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp some'
      simp [pp.ack r hr]
    · intro bar
      exact (bar_contra s _ kk same nbar bar).elim
    · intro h _ hr
      simp [hr] at h

theorem start_copy_shape (s : State) (id : OriginId) :
    let R := publish s (requestCopy s.core id)
    (startCopy s id).state = s ∨ SameAs (startCopy s id).state R.state ∨
    (R.error.isSome = false ∧ ∃ c count, R.state.core.copying = some c ∧
      (startCopy s id).state = {R.state with retries := {R.state.retries with copy := some ⟨id,c.token,count,.flying⟩}}) := by
  intro R
  unfold startCopy
  repeat' (first | split | dsimp only)
  all_goals shape_leaf

theorem rf_start_copy (s : State) (id : OriginId) (old : RecordFrame s) (ctx : PostCtx (startCopy s id).state) :
    RecordFrame (startCopy s id).state := by
  have k := kf_request_copy s.core id none
  have pp := pub_props s (requestCopy s.core id) 0 old
  have kk := pub_kframe s (requestCopy s.core id) 0 k
  have same := pub_binding s _ 0 (stable_copy_request s.core id).1
  rcases start_copy_shape s id with h | h | ⟨err,c,count,hc,h⟩
  · rw [h]; exact old
  · exact rf_same _ _ h ctx (rf_pub s _ 0 old k)
  · rw [h] at ctx ⊢
    have nbar := copy_core_barrier s.core id (pub_error_none s _ 0 err)
    apply rf_issue s _ _ 0 old k ctx rfl same
    · intro r h; exact Or.inr (Or.inl h)
    · intro r h; exact Or.inr (Or.inl h)
    · intro r h; exact Or.inr (Or.inl h)
    · intro r h
      simp only [Option.some.injEq] at h
      subst h
      exact Or.inl rfl
    · intro _; exact flying_copy_live _ ctx _ rfl rfl
    · intro _ some'
      right
      refine ⟨rfl,?_⟩
      obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp some'
      simp [pp.ack r hr]
    · intro bar
      exact (bar_contra s _ kk same nbar bar).elim
    · intro h _ hr
      simp [hr] at h

theorem retry_ack_shape (s : State) :
    (retryAck s).state = s ∨ ∃ previous, s.retries.ack = some previous ∧
      (SameAs (retryAck s).state (publish s (ackCore s.core previous.publication)).state ∨
       ((publish s (ackCore s.core previous.publication)).error.isSome = false ∧ ∃ f,
         (publish s (ackCore s.core previous.publication)).state.core.flight = some f ∧
         (retryAck s).state = {(publish s (ackCore s.core previous.publication)).state with retries := {(publish s (ackCore s.core previous.publication)).state.retries with ack := some {previous with attempt := f.token,attemptsIssued := previous.attemptsIssued + 1,status := .flying}}})) := by
  unfold retryAck
  repeat' (first | split | dsimp only)
  all_goals first
    | exact Or.inl rfl
    | exact Or.inr ⟨_,‹_›,Or.inl ⟨rfl,rfl,rfl⟩⟩
    | exact Or.inr ⟨_,‹_›,Or.inr ⟨Bool.eq_false_iff.mpr ‹_›,_,‹_›,rfl⟩⟩

theorem rf_retry_ack (s : State) (old : RecordFrame s) (ctx : PostCtx (retryAck s).state) : RecordFrame (retryAck s).state := by
  rcases retry_ack_shape s with h | ⟨previous,stored,h | ⟨err,f,hf,h⟩⟩
  · rw [h]; exact old
  · exact rf_same _ _ h ctx (rf_pub s _ 0 old (kf_ack _ _ _))
  · have k := kf_ack s.core previous.publication none
    have pp := pub_props s (ackCore s.core previous.publication) 0 old
    have same := pub_binding s _ 0 (stable_ack s.core previous.publication).1
    rw [h] at ctx ⊢
    apply rf_issue s _ _ 0 old k ctx rfl same
    · intro r h
      simp only [Option.some.injEq] at h
      subst h
      exact Or.inl rfl
    · intro r h; exact Or.inr (Or.inl h)
    · intro r h; exact Or.inr (Or.inl h)
    · intro r h; exact Or.inr (Or.inl h)
    · intro _; exact flying_ack_live _ ctx _ rfl rfl
    · intro _ _
      right
      exact ⟨rfl,by simp [stored]⟩
    · intro _
      refine ⟨fun h => Or.inr h,fun h => Or.inr h,fun h => Or.inr h⟩
    · intro h _ hr
      simp [hr] at h

theorem start_ack_none_shape (s : State) (pub : Publication) :
    let R := publish s (ackCore s.core pub)
    (startAck s pub none).state = s ∨ SameAs (startAck s pub none).state R.state ∨
    (R.error.isSome = false ∧ s.core.remountBarrier = false ∧ ∃ f, R.state.core.flight = some f ∧
      (startAck s pub none).state = {R.state with retries := {R.state.retries with ack := some ⟨.hostAck pub f.token,pub,f.token,1,.flying⟩}}) := by
  intro R
  unfold startAck
  repeat' (first | dsimp only | split)
  all_goals first
    | (exfalso; cases ‹(none : Option Token) = some _›)
    | (exfalso; exact absurd ‹(none : Option Token).isSome = true› (by simp))
    | exact Or.inl rfl
    | exact Or.inr (Or.inl ⟨rfl,rfl,rfl⟩)
    | exact Or.inr (Or.inr ⟨Bool.eq_false_iff.mpr ‹_›,Bool.eq_false_iff.mpr ‹_›,_,‹_›,rfl⟩)

theorem rf_start_ack_none (s : State) (pub : Publication) (old : RecordFrame s) (ctx : PostCtx (startAck s pub none).state) :
    RecordFrame (startAck s pub none).state := by
  have k := kf_ack s.core pub none
  have kk := pub_kframe s (ackCore s.core pub) 0 k
  have same := pub_binding s _ 0 (stable_ack s.core pub).1
  rcases start_ack_none_shape s pub with h | h | ⟨err,nbar,f,hf,h⟩
  · rw [h]; exact old
  · exact rf_same _ _ h ctx (rf_pub s _ 0 old k)
  · rw [h] at ctx ⊢
    apply rf_issue s _ _ 0 old k ctx rfl same
    · intro r h
      simp only [Option.some.injEq] at h
      subst h
      exact Or.inl rfl
    · intro r h; exact Or.inr (Or.inl h)
    · intro r h; exact Or.inr (Or.inl h)
    · intro r h; exact Or.inr (Or.inl h)
    · intro _; exact flying_ack_live _ ctx _ rfl rfl
    · intro bar _
      exact (bar_contra s _ kk same nbar bar).elim
    · intro _
      refine ⟨fun h => Or.inr h,fun h => Or.inr h,fun h => Or.inr h⟩
    · intro h _ hr
      simp [hr] at h

theorem start_ack_some_shape (s : State) (pub : Publication) (token : Token) :
    let R := publish s (ackCore s.core pub)
    (startAck s pub (some token)).state = s ∨ SameAs (startAck s pub (some token)).state R.state ∨
    (R.error.isSome = false ∧ ∃ f, R.state.core.flight = some f ∧
      (startAck s pub (some token)).state = {R.state with retries := {R.state.retries with ack := some ⟨.remounted token pub f.token,pub,f.token,1,.flying⟩}, remountLeg := .evidenced}) := by
  intro R
  unfold startAck
  repeat' (first | dsimp only | split)
  all_goals first
    | (exfalso; cases ‹(some token) = none›)
    | (exfalso; exact absurd ‹¬(some token).isSome = true› (by simp))
    | exact Or.inl rfl
    | exact Or.inr (Or.inl ⟨rfl,rfl,rfl⟩)
    | exact Or.inr (Or.inr ⟨Bool.eq_false_iff.mpr ‹_›,_,‹_›,rfl⟩)

theorem rf_start_ack_some (s : State) (pub : Publication) (token : Token) (old : RecordFrame s)
    (ctx : PostCtx (startAck s pub (some token)).state) : RecordFrame (startAck s pub (some token)).state := by
  have k := kf_ack s.core pub none
  have same := pub_binding s _ 0 (stable_ack s.core pub).1
  rcases start_ack_some_shape s pub token with h | h | ⟨err,f,hf,h⟩
  · rw [h]; exact old
  · exact rf_same _ _ h ctx (rf_pub s _ 0 old k)
  · rw [h] at ctx ⊢
    apply rf_issue s _ _ 0 old k ctx rfl same
    · intro r h
      simp only [Option.some.injEq] at h
      subst h
      exact Or.inl rfl
    · intro r h; exact Or.inr (Or.inl h)
    · intro r h; exact Or.inr (Or.inl h)
    · intro r h; exact Or.inr (Or.inl h)
    · intro _; exact flying_ack_live _ ctx _ rfl rfl
    · intro _ _; exact Or.inl rfl
    · intro _
      refine ⟨fun h => Or.inr h,fun h => Or.inr h,fun h => Or.inr h⟩
    · intro h _ hr
      simp [hr] at h

end LakeportSession.Supervisor.Driver
