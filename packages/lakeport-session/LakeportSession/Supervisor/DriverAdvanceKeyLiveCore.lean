import LakeportSession.Supervisor.DriverAdvanceKeyFrameCores
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety

/-! M09 record frame: retained retry records sit on the live binding, imply a
live unpaused instance, respect the remount barrier, and a retained drain record
implies a non-empty observer queue with no awaited publication and no
input/delivery/ack call. -/

def AnyRecord (s : State) : Prop :=
  s.retries.ack.isSome = true ∨ s.retries.drain.isSome = true ∨ s.retries.delivery.isSome = true ∨ s.retries.copy.isSome = true

structure RecordFrame (s : State) : Prop where
  ack : ∀ r, s.retries.ack = some r → r.attempt.binding = s.core.binding
  drain : ∀ r, s.retries.drain = some r → r.attempt.binding = s.core.binding
  delivery : ∀ r, s.retries.delivery = some r → r.attempt.binding = s.core.binding ∧ r.attempt.purpose = .delivery
  copy : ∀ r, s.retries.copy = some r → r.attempt.binding = s.core.binding
  live : AnyRecord s → barredInstance s.core s.core.binding.instanceId = false ∧ paused s.core = false
  barrier : s.core.remountBarrier = true → s.retries.drain = none ∧ s.retries.delivery = none ∧ s.retries.copy = none ∧
    (s.retries.ack.isSome = true → s.remountLeg = .evidenced)
  drainCtx : s.retries.drain.isSome = true → s.core.observerQueueEmpty = false ∧ s.core.awaiting = none ∧
    ∀ f, s.core.flight = some f → f.token.purpose ≠ .input ∧ f.token.purpose ≠ .delivery ∧ f.token.purpose ≠ .presentationAck

theorem rf_empty (s : State) (h : s.retries = {}) : RecordFrame s := by
  have a : s.retries.ack = none := by rw [h]
  have d : s.retries.drain = none := by rw [h]
  have v : s.retries.delivery = none := by rw [h]
  have c : s.retries.copy = none := by rw [h]
  refine ⟨?_,?_,?_,?_,?_,?_,?_⟩
  · intro r hr; rw [a] at hr; cases hr
  · intro r hr; rw [d] at hr; cases hr
  · intro r hr; rw [v] at hr; cases hr
  · intro r hr; rw [c] at hr; cases hr
  · intro any; simp [AnyRecord,a,d,v,c] at any
  · intro _; exact ⟨d,v,c,fun e => by simp [a] at e⟩
  · intro e; simp [d] at e

/-- Context available at every checked-boot trace state. -/
structure PostCtx (t : State) : Prop where
  slots : SlotFlight t
  foreign : ForeignPurpose t.core
  copyBinding : CopyCurrentBinding t.core
  flightLive : ∀ f, t.core.flight = some f → barredInstance t.core f.token.binding.instanceId = false
  copyLive : ∀ c, t.core.copying = some c → barredInstance t.core c.token.binding.instanceId = false
  pausedInv : LocalPausedInv t.core

theorem post_ctx (initial : State) (events : List Event) (checked : CheckedBoot initial) : PostCtx (trace initial events) := by
  obtain ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩ := checked
  have targets := public_targets_live initial events ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩
  exact ⟨boot_trace_slot_flight b a g bu c p ge q h po j pr initial events booted,
    boot_trace_foreign b a g bu c p ge q h po j pr initial events booted,
    boot_trace_copy_binding b a g bu c p ge q h po j pr initial events booted,targets.1,targets.2,
    boot_trace_local_paused b a g bu c p ge q h po j pr initial events booted⟩

/-- A flying record's attempt is the live pending call/copy of the post state. -/
theorem flying_live (t : State) (ctx : PostCtx t) (tok : Token) (purpose : tok.purpose ≠ .load ∧ tok.purpose ≠ .rebuild)
    (f : Flight) (hf : t.core.flight = some f) (same : f.token = tok) :
    tok.binding = t.core.binding ∧ barredInstance t.core t.core.binding.instanceId = false ∧ paused t.core = false := by
  have bind : f.token.binding = t.core.binding := by
    rcases ctx.foreign f hf with b | l | r
    · exact b
    · rw [same] at l; exact absurd l purpose.1
    · rw [same] at r; exact absurd r purpose.2
  have live := ctx.flightLive f hf
  rw [bind] at live
  refine ⟨same ▸ bind,live,?_⟩
  cases hp : paused t.core with
  | false => rfl
  | true =>
    obtain ⟨_,_,_,_,_,_,_,_,_,_,_,_,_,_,fl⟩ := ctx.pausedInv hp
    have rb := (fl f hf).2
    rw [same] at rb
    exact absurd rb purpose.2

theorem copy_live (t : State) (ctx : PostCtx t) (c : Copy) (hc : t.core.copying = some c) :
    c.token.binding = t.core.binding ∧ barredInstance t.core t.core.binding.instanceId = false ∧ paused t.core = false := by
  have bind := ctx.copyBinding c hc
  have live := ctx.copyLive c hc
  rw [bind] at live
  refine ⟨bind,live,?_⟩
  cases hp : paused t.core with
  | false => rfl
  | true =>
    obtain ⟨_,_,_,_,_,_,_,_,_,_,_,copying,_,_,_⟩ := ctx.pausedInv hp
    rw [copying] at hc
    cases hc

theorem ctl_ne (f : Flight) (tok : Token) (h : f.token = tok)
    (p : f.token.purpose ≠ .load ∧ f.token.purpose ≠ .rebuild) : tok.purpose ≠ .load ∧ tok.purpose ≠ .rebuild := by
  rw [← h]; exact p

/-- Generic preservation: post records are flying (justified by the post-state
context) or carry a pre-record attempt; records keep the binding; drain records
are born only from a non-empty, unawaited, call-free pre-state. -/
theorem rf_post (s t : State) (old : RecordFrame s) (tok : Option Token) (k : KFrame s.core t.core tok) (ctx : PostCtx t)
    (tokOK : t.retries.drain.isSome = true → ∀ f, s.core.flight = some f → tok = some f.token → QPurpose f.token.purpose → False)
    (ack : ∀ r, t.retries.ack = some r → r.status = .flying ∨ ∃ p, s.retries.ack = some p ∧ p.attempt = r.attempt)
    (drain : ∀ r, t.retries.drain = some r → r.status = .flying ∨ ∃ p, s.retries.drain = some p ∧ p.attempt = r.attempt)
    (delivery : ∀ r, t.retries.delivery = some r → r.status = .flying ∨ ∃ p, s.retries.delivery = some p ∧ p.attempt = r.attempt)
    (copy : ∀ r, t.retries.copy = some r → r.status = .flying ∨ ∃ p, s.retries.copy = some p ∧ p.attempt = r.attempt)
    (sameBinding : AnyRecord t → t.core.binding = s.core.binding)
    (notBarred : AnyRecord t → barredInstance t.core t.core.binding.instanceId = false)
    (leg : t.core.remountBarrier = true → t.retries.ack.isSome = true → t.remountLeg = .evidenced)
    (noBarrierBirth : t.core.remountBarrier = true → (t.retries.drain.isSome = true → s.retries.drain.isSome = true) ∧
      (t.retries.delivery.isSome = true → s.retries.delivery.isSome = true) ∧ (t.retries.copy.isSome = true → s.retries.copy.isSome = true))
    (drainBirth : t.retries.drain.isSome = true → s.retries.drain = none →
      s.core.observerQueueEmpty = false ∧ s.core.awaiting = none ∧ s.core.flight = none) :
    RecordFrame t := by
  have anyA : ∀ r, t.retries.ack = some r → AnyRecord t := fun r h => Or.inl (by simp [h])
  have anyD : ∀ r, t.retries.drain = some r → AnyRecord t := fun r h => Or.inr (Or.inl (by simp [h]))
  have anyV : ∀ r, t.retries.delivery = some r → AnyRecord t := fun r h => Or.inr (Or.inr (Or.inl (by simp [h])))
  have anyC : ∀ r, t.retries.copy = some r → AnyRecord t := fun r h => Or.inr (Or.inr (Or.inr (by simp [h])))
  have preAny : (∃ p, s.retries.ack = some p) ∨ (∃ p, s.retries.drain = some p) ∨ (∃ p, s.retries.delivery = some p) ∨
      (∃ p, s.retries.copy = some p) → AnyRecord s := by
    rintro (⟨p,h⟩ | ⟨p,h⟩ | ⟨p,h⟩ | ⟨p,h⟩)
    · exact Or.inl (by simp [h])
    · exact Or.inr (Or.inl (by simp [h]))
    · exact Or.inr (Or.inr (Or.inl (by simp [h])))
    · exact Or.inr (Or.inr (Or.inr (by simp [h])))
  -- unpaused from a pre record via the kernel phase frame
  have fromPre : AnyRecord s → AnyRecord t → paused t.core = false := by
    intro ps pt
    cases hp : paused t.core with
    | false => rfl
    | true =>
      rcases k.phase hp with pre | moved
      · rw [(old.live ps).2] at pre; cases pre
      · exact absurd (sameBinding pt) moved
  refine ⟨?_,?_,?_,?_,?_,?_,?_⟩
  · intro r hr
    rcases ack r hr with fly | ⟨p,hp,same⟩
    · obtain ⟨f,hf,tokEq,purpose⟩ := ctx.slots.ack r hr fly
      exact (flying_live t ctx _ (ctl_ne _ _ tokEq (by rw [purpose]; decide)) f hf tokEq).1
    · rw [← same,old.ack p hp,sameBinding (anyA r hr)]
  · intro r hr
    rcases drain r hr with fly | ⟨p,hp,same⟩
    · obtain ⟨f,hf,tokEq,purpose⟩ := ctx.slots.drain r hr fly
      exact (flying_live t ctx _ (ctl_ne _ _ tokEq (by rw [purpose]; decide)) f hf tokEq).1
    · rw [← same,old.drain p hp,sameBinding (anyD r hr)]
  · intro r hr
    rcases delivery r hr with fly | ⟨p,hp,same⟩
    · obtain ⟨f,hf,tokEq,purpose,_⟩ := ctx.slots.delivery r hr fly
      exact ⟨(flying_live t ctx _ (ctl_ne _ _ tokEq (by rw [purpose]; decide)) f hf tokEq).1,
        by rw [← tokEq,purpose]⟩
    · obtain ⟨b,pp⟩ := old.delivery p hp
      rw [← same]
      exact ⟨by rw [b,sameBinding (anyV r hr)],pp⟩
  · intro r hr
    rcases copy r hr with fly | ⟨p,hp,same⟩
    · obtain ⟨c,hc,tokEq,_⟩ := ctx.slots.copy r hr fly
      rw [← tokEq]
      exact (copy_live t ctx c hc).1
    · rw [← same,old.copy p hp,sameBinding (anyC r hr)]
  · intro pt
    refine ⟨notBarred pt,?_⟩
    rcases pt with a | d | v | c
    · obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp a
      rcases ack r hr with fly | ⟨p,hp,_⟩
      · obtain ⟨f,hf,tokEq,purpose⟩ := ctx.slots.ack r hr fly
        exact (flying_live t ctx _ (ctl_ne _ _ tokEq (by rw [purpose]; decide)) f hf tokEq).2.2
      · exact fromPre (preAny (Or.inl ⟨p,hp⟩)) (anyA r hr)
    · obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp d
      rcases drain r hr with fly | ⟨p,hp,_⟩
      · obtain ⟨f,hf,tokEq,purpose⟩ := ctx.slots.drain r hr fly
        exact (flying_live t ctx _ (ctl_ne _ _ tokEq (by rw [purpose]; decide)) f hf tokEq).2.2
      · exact fromPre (preAny (Or.inr (Or.inl ⟨p,hp⟩))) (anyD r hr)
    · obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp v
      rcases delivery r hr with fly | ⟨p,hp,_⟩
      · obtain ⟨f,hf,tokEq,purpose,_⟩ := ctx.slots.delivery r hr fly
        exact (flying_live t ctx _ (ctl_ne _ _ tokEq (by rw [purpose]; decide)) f hf tokEq).2.2
      · exact fromPre (preAny (Or.inr (Or.inr (Or.inl ⟨p,hp⟩)))) (anyV r hr)
    · obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp c
      rcases copy r hr with fly | ⟨p,hp,_⟩
      · obtain ⟨cc,hc,_,_⟩ := ctx.slots.copy r hr fly
        exact (copy_live t ctx cc hc).2.2
      · exact fromPre (preAny (Or.inr (Or.inr (Or.inr ⟨p,hp⟩)))) (anyC r hr)
  · intro bar
    obtain ⟨nd,nv,nc⟩ := noBarrierBirth bar
    have preBarrier : AnyRecord t → s.core.remountBarrier = true := by
      intro pt
      rcases k.barrier bar with pre | moved
      · exact pre
      · exact absurd (sameBinding pt) moved
    refine ⟨?_,?_,?_,leg bar⟩
    · cases hd : t.retries.drain with
      | none => rfl
      | some r =>
        have pre := nd (by simp [hd])
        rw [(old.barrier (preBarrier (anyD r hd))).1] at pre
        cases pre
    · cases hv : t.retries.delivery with
      | none => rfl
      | some r =>
        have pre := nv (by simp [hv])
        rw [(old.barrier (preBarrier (anyV r hv))).2.1] at pre
        cases pre
    · cases hc : t.retries.copy with
      | none => rfl
      | some r =>
        have pre := nc (by simp [hc])
        rw [(old.barrier (preBarrier (anyC r hc))).2.2.1] at pre
        cases pre
  · intro some'
    obtain ⟨r,hr⟩ := Option.isSome_iff_exists.mp some'
    have same := sameBinding (anyD r hr)
    -- pre facts: queue non-empty, no awaited publication, no input/delivery/ack call
    have pre : s.core.observerQueueEmpty = false ∧ s.core.awaiting = none ∧
        ∀ f, s.core.flight = some f → f.token.purpose ≠ .input ∧ f.token.purpose ≠ .delivery ∧ f.token.purpose ≠ .presentationAck := by
      cases hs : s.retries.drain with
      | some p => exact old.drainCtx (by simp [hs])
      | none =>
        obtain ⟨q,a,fl⟩ := drainBirth some' hs
        exact ⟨q,a,fun f hf => by rw [fl] at hf; cases hf⟩
    obtain ⟨q,a,fl⟩ := pre
    refine ⟨?_,?_,?_⟩
    · cases hq : t.core.observerQueueEmpty with
      | false => rfl
      | true =>
        rcases k.queue hq with pq | ⟨f,hf,purpose⟩ | ⟨f,hf,tk,qp⟩
        · rw [q] at pq; cases pq
        · exact absurd purpose (fl f hf).2.2
        · exact (tokOK some' f hf tk qp).elim
    · cases ha : t.core.awaiting with
      | none => rfl
      | some pub =>
        rcases k.await (by simp [ha]) with pa | moved | ⟨f,hf,tk,qp⟩
        · rw [a] at pa; cases pa
        · exact absurd same moved
        · exact (tokOK some' f hf tk qp).elim
    · intro f hf
      rcases k.fresh f hf with ⟨g,hg,gt⟩ | ⟨fi,fd,fa⟩
      · rw [← gt]; exact fl g hg
      · refine ⟨fun e => ?_,fun e => ?_,fun e => ?_⟩
        · rw [q] at fi; exact absurd (fi e) (by simp)
        · rw [q] at fd; exact absurd (fd e) (by simp)
        · rw [a] at fa; exact absurd (fa e) (by simp)

end LakeportSession.Supervisor.Driver
