import LakeportSession.Supervisor.DriverAdvanceControlZero
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! Kernel frame for the M09 waiting-key-liveness invariant: how each kernel
proposal used by the driver can change the pause phase, the remount barrier,
the observer-queue flag, the awaited publication and the pending flight. -/

def QPurpose (p : Purpose) : Prop := p = .input ∨ p = .delivery ∨ p = .drainObserver

def FreshOK (c : Supervisor.State) (p : Purpose) : Prop :=
  (p = .input → c.observerQueueEmpty = true) ∧ (p = .delivery → c.observerQueueEmpty = true) ∧
  (p = .presentationAck → c.awaiting.isSome = true)

structure KFrame (c next : Supervisor.State) (tok : Option Token) : Prop where
  phase : paused next = true → paused c = true ∨ next.binding ≠ c.binding
  barrier : next.remountBarrier = true → c.remountBarrier = true ∨ next.binding ≠ c.binding
  queue : next.observerQueueEmpty = true → c.observerQueueEmpty = true ∨
    (∃ f, c.flight = some f ∧ f.token.purpose = .presentationAck) ∨
    ∃ f, c.flight = some f ∧ tok = some f.token ∧ QPurpose f.token.purpose
  await : next.awaiting.isSome = true → c.awaiting.isSome = true ∨ next.binding ≠ c.binding ∨
    ∃ f, c.flight = some f ∧ tok = some f.token ∧ QPurpose f.token.purpose
  fresh : ∀ f, next.flight = some f → (∃ g, c.flight = some g ∧ g.token = f.token) ∨ FreshOK c f.token.purpose

theorem freshok_control (c : Supervisor.State) (p : Purpose) (h1 : p ≠ .input) (h2 : p ≠ .delivery) (h3 : p ≠ .presentationAck) :
    FreshOK c p := ⟨fun e => absurd e h1,fun e => absurd e h2,fun e => absurd e h3⟩

/-- The common shape: same binding/barrier/queue; awaited publication kept or
cleared; phase kept or left unpaused; flight kept or cleared. -/
theorem kf_of (c next : Supervisor.State) (tok : Option Token)
    (phase : paused next = paused c ∨ paused next = false)
    (barrier : next.remountBarrier = c.remountBarrier) (queue : next.observerQueueEmpty = c.observerQueueEmpty)
    (await : next.awaiting = c.awaiting ∨ next.awaiting = none) (flight : ∀ f, next.flight = some f → c.flight = some f) :
    KFrame c next tok := by
  constructor
  · intro h
    rcases phase with same | off
    · exact Or.inl (same ▸ h)
    · rw [off] at h; cases h
  · intro h; exact Or.inl (barrier ▸ h)
  · intro h; exact Or.inl (queue ▸ h)
  · intro h
    rcases await with same | none'
    · exact Or.inl (same ▸ h)
    · rw [none'] at h; cases h
  · intro f hf
    exact Or.inl ⟨f,flight f hf,rfl⟩

theorem kf_refl (c : Supervisor.State) (tok : Option Token) : KFrame c c tok :=
  kf_of c c tok (Or.inl rfl) rfl rfl (Or.inl rfl) (fun _ h => h)

theorem kf_fresh (c next : Supervisor.State) (tok : Option Token) (f : Flight)
    (phase : paused next = paused c ∨ paused next = false)
    (barrier : next.remountBarrier = c.remountBarrier) (queue : next.observerQueueEmpty = c.observerQueueEmpty)
    (await : next.awaiting = c.awaiting) (flight : next.flight = some f) (ok : FreshOK c f.token.purpose) :
    KFrame c next tok := by
  have base := kf_of c {next with flight := none} tok phase barrier queue (Or.inl await) (fun _ h => by cases h)
  exact ⟨base.phase,base.barrier,base.queue,base.await,fun g hg => by rw [flight] at hg; cases hg; exact Or.inr ok⟩

theorem kf_trans_invalidate (c x : Supervisor.State) (tok : Option Token) (h : KFrame c x tok) :
    KFrame c (invalidateCut x) tok := by
  unfold invalidateCut
  split
  · exact h
  · exact ⟨fun p => by simp [paused] at p,h.barrier,h.queue,h.await,h.fresh⟩

theorem kf_fault (c : Supervisor.State) (tok : Option Token) : KFrame c (fault c).state tok := by
  unfold fault
  dsimp only
  split
  · refine kf_of _ _ _ ?_ rfl rfl (Or.inl rfl) (fun _ h => by cases h)
    split
    · exact Or.inl (by simp_all [paused])
    · exact Or.inr (by simp [paused])
  · rename_i next h
    unfold publishActions at h
    obtain ⟨b,_,equal⟩ := Option.map_eq_some_iff.mp h
    subst equal
    refine kf_of _ _ _ ?_ rfl rfl (Or.inr rfl) (fun _ h => by cases h)
    split
    · exact Or.inl (by simp_all [paused])
    · exact Or.inr (by simp [paused])

theorem kf_candidate_fault (c : Supervisor.State) (target : Nat) (tok : Option Token) :
    KFrame c (candidateFault c target).state tok :=
  kf_of _ _ _ (Or.inr (by simp [candidateFault,paused])) rfl rfl (Or.inl rfl) (fun _ h => by cases h)

theorem kf_publish_actions (c : Supervisor.State) (actions : List Action) (next : Supervisor.State) (tok : Option Token)
    (h : publishActions c actions = some next) : KFrame c next tok := by
  unfold publishActions at h
  obtain ⟨b,_,equal⟩ := Option.map_eq_some_iff.mp h
  subst equal
  exact kf_of _ _ _ (Or.inl rfl) rfl rfl (Or.inl rfl) (fun _ h => h)

theorem kf_begin (c : Supervisor.State) (p : Purpose) (bytes : ByteArray) (g : Grant) (tok : Option Token)
    (ok : FreshOK c p) : KFrame c (beginCall c p bytes g).state tok := by
  unfold beginCall
  by_cases busy : (c.flight.isSome || c.copying.isSome || (c.remountBarrier && p != .presentationAck) || paused c ||
      barredInstance c c.binding.instanceId) = true
  · rw [ite_eq_left busy]; exact kf_refl _ _
  · rw [ite_eq_right busy]
    by_cases full : (!capacity c (if p == .input || p == .delivery || p == .drainObserver then grantReservation g else ⟨0,0,0⟩)) = true
    · rw [ite_eq_left full]; exact kf_refl _ _
    · rw [ite_eq_right full]
      exact kf_fresh _ _ _ _ (Or.inl rfl) rfl rfl rfl rfl ok

theorem route_bump_ne (b c : Binding) : ({b with route := ⟨c.route.value + 1⟩} : Binding) ≠ c := by
  intro e
  have := congrArg (fun x : Binding => x.route.value) e
  simp only at this
  omega

theorem route_bump_ne' (c : Binding) (i : Nat) : ({c with instanceId := i, route := ⟨c.route.value + 1⟩} : Binding) ≠ c := by
  intro e
  have := congrArg (fun x : Binding => x.route.value) e
  simp only at this
  omega

/-- Binding-changing proposals (activation, revert). -/
theorem kf_rebind (c next : Supervisor.State) (tok : Option Token) (binding : next.binding ≠ c.binding)
    (queue : next.observerQueueEmpty = true → c.observerQueueEmpty = true)
    (flight : ∀ f, next.flight = some f → f.token.purpose = .rebuild) : KFrame c next tok := by
  refine ⟨fun _ => Or.inr binding,fun _ => Or.inr binding,fun h => Or.inl (queue h),fun _ => Or.inr (Or.inl binding),?_⟩
  intro f hf
  have rebuild := flight f hf
  exact Or.inr (freshok_control c _ (by rw [rebuild]; intro e; cases e) (by rw [rebuild]; intro e; cases e)
    (by rw [rebuild]; intro e; cases e))

end LakeportSession.Supervisor.Driver
