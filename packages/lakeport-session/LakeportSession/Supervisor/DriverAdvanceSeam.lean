import LakeportSession.Supervisor.DriverAdvanceSoundness
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! B-01 automatic seam laws over explicit seam structures (D4). Activation runs
automatically exactly at a valid activation seam; cut runs automatically exactly
at a valid cut seam once ordinary work is quiet (D2). Explicit non-claim:
reachable-state `CutFrame` stability of a seam across later events is not proved. -/

/-- A valid activation seam: validated candidate, matching snapshot and profile,
exact cut identity, unused activation key, live instances, quiescent host. -/
structure ActivationSeam (s : State) (id buffer : Nat) : Prop where
  target : ∃ r snapshot cut, s.core.reload = some r ∧ s.profileSnapshot = some snapshot ∧ r.cut = some cut ∧
    r.patchBuffer = some buffer ∧ id = r.candidate.id ∧ snapshotMatches s snapshot = true ∧
    snapshot.offeredFrom = s.core.binding ∧ snapshot.oldProfile = s.profile ∧
    snapshot.candidateProfile.valid r.candidate.grants = true ∧ barredInstance s.core r.candidate.instanceId = false ∧
    cut.binding = s.core.binding ∧ cut.watermark = watermark s.core ∧ cut.openOrigins = openOrigins s.core ∧
    s.core.activations.contains (s.core.binding.session,cut.nonce,r.candidate.id) = false
  validated : s.core.phase = .validated
  flight : s.core.flight = none
  copying : s.core.copying = none
  awaiting : s.core.awaiting = none
  barrier : s.core.remountBarrier = false
  live : barredInstance s.core s.core.binding.instanceId = false
  composing : s.core.composing = false
  hostIdle : s.core.hostIdle = true
  transient : s.core.transient = false
  observerQueue : s.core.observerQueueEmpty = true

/-- A valid cut seam: loaded candidate, matching snapshot, live instances,
quiescent host and observer, and no admissible ordinary work (D2). -/
structure CutSeam (s : State) (id : Nat) : Prop where
  target : ∃ r snapshot, s.core.reload = some r ∧ s.profileSnapshot = some snapshot ∧ id = r.candidate.id ∧
    snapshotMatches s snapshot = true ∧ barredInstance s.core r.candidate.instanceId = false
  loaded : s.core.phase = .loaded
  flight : s.core.flight = none
  copying : s.core.copying = none
  awaiting : s.core.awaiting = none
  barrier : s.core.remountBarrier = false
  live : barredInstance s.core s.core.binding.instanceId = false
  composing : s.core.composing = false
  hostIdle : s.core.hostIdle = true
  transient : s.core.transient = false
  observerQueue : s.core.observerQueueEmpty = true
  ordinaryQuiet : firstRun (ordinaryLanes s) = none

theorem idle_tier (s : State) (nf : s.core.flight = none) (nc : s.core.copying = none) (np : paused s.core = false)
    (dead : deadCut s = none) (nb : barredInstance s.core s.core.binding.instanceId = false)
    (aw : s.core.awaiting = none) (nbar : s.core.remountBarrier = false) : nextInternal s = idleSelect s := by
  simp only [nextInternal,nf,nc,Option.isSome_none,Bool.or_self,Bool.false_eq_true,ite_false,np,dead,nb,nbar,
    Bool.false_and,aw]

theorem activate_target_none (s : State) (phase : s.core.phase ≠ .validated) : activateTarget s = none := by
  unfold activateTarget
  split
  · split
    · split
      · rename_i guard
        simp only [Bool.and_eq_true,beq_iff_eq] at guard
        exact absurd guard.1.1.1.1.1.1.1.1.1.1.1.1.1 phase
      · rfl
    · rfl
  · rfl

theorem automatic_seam_activation (s : State) (id buffer : Nat) (seam : ActivationSeam s id buffer) :
    nextInternal s = .run (.activate id buffer) ∧ Issued s (advance s) ∧ paused (advance s).state.core = true := by
  obtain ⟨r,snapshot,cut,stored,snap,hcut,hbuf,hid,hmatch,offered,oldProfile,valid,nbc,cb,wm,oo,fresh⟩ := seam.target
  subst hid
  have np : paused s.core = false := by simp [paused,seam.validated]
  have dead : deadCut s = none := by simp [deadCut,seam.validated]
  have target : activateTarget s = some (r.candidate.id,buffer) := by
    simp only [activateTarget,stored,snap,hcut,hbuf,seam.validated,hmatch,offered,oldProfile,valid,nbc,cb,wm,oo,fresh,
      seam.composing,seam.hostIdle,seam.transient,seam.observerQueue,beq_self_eq_true,Bool.not_false,Bool.and_self,
      ite_true]
  have selected : nextInternal s = .run (.activate r.candidate.id buffer) := by
    rw [idle_tier s seam.flight seam.copying np dead seam.live seam.awaiting seam.barrier]
    simp only [idleSelect,target]
  refine ⟨selected,?_⟩
  rw [advance_selected s _ selected]
  exact run_activate s r snapshot cut buffer stored snap hcut hbuf hmatch offered oldProfile valid seam.live nbc
    seam.validated cb wm oo fresh seam.flight seam.copying seam.awaiting seam.barrier seam.composing seam.hostIdle
    seam.transient seam.observerQueue

theorem activation_only_at_seam (s : State) (id buffer : Nat) (h : nextInternal s = .run (.activate id buffer)) :
    ActivationSeam s id buffer := by
  obtain ⟨nf,nc,selected⟩ := selected_of_next s _ h
  cases selected with
  | activate r snapshot cut buffer stored snap hcut hbuf hmatch offered oldProfile valid nb nbc phase cb wm oo fresh aw nbar comp
      host tr queue =>
    exact ⟨⟨r,snapshot,cut,stored,snap,hcut,hbuf,rfl,hmatch,offered,oldProfile,valid,nbc,cb,wm,oo,fresh⟩,phase,nf,nc,aw,nbar,
      nb,comp,host,tr,queue⟩

theorem automatic_seam_cut (s : State) (id : Nat) (seam : CutSeam s id) :
    nextInternal s = .run (.cut id) ∧ Issued s (advance s) := by
  obtain ⟨r,snapshot,stored,snap,hid,hmatch,nbc⟩ := seam.target
  subst hid
  have np : paused s.core = false := by simp [paused,seam.loaded]
  have dead : deadCut s = none := by simp [deadCut,seam.loaded]
  have noActivate := activate_target_none s (by rw [seam.loaded]; intro e; cases e)
  have target : cutTarget s = some r.candidate.id := by
    simp only [cutTarget,stored,snap,seam.loaded,hmatch,nbc,seam.observerQueue,seam.hostIdle,seam.composing,
      seam.transient,beq_self_eq_true,Bool.not_false,Bool.and_self,ite_true]
  have selected : nextInternal s = .run (.cut r.candidate.id) := by
    rw [idle_tier s seam.flight seam.copying np dead seam.live seam.awaiting seam.barrier]
    simp only [idleSelect,noActivate,seam.ordinaryQuiet,target]
  refine ⟨selected,?_⟩
  rw [advance_selected s _ selected]
  exact run_cut s r snapshot stored snap hmatch seam.live nbc seam.loaded seam.flight seam.copying seam.awaiting
    seam.barrier seam.observerQueue seam.hostIdle seam.composing seam.transient

theorem cut_only_at_seam (s : State) (id : Nat) (h : nextInternal s = .run (.cut id)) : CutSeam s id := by
  obtain ⟨nf,nc,selected⟩ := selected_of_next s _ h
  cases selected with
  | cut r snapshot stored snap hmatch nb nbc phase aw nbar queue host comp tr ordinary =>
    exact ⟨⟨r,snapshot,stored,snap,rfl,hmatch,nbc⟩,phase,nf,nc,aw,nbar,nb,comp,host,tr,queue,ordinary⟩

end LakeportSession.Supervisor.Driver
