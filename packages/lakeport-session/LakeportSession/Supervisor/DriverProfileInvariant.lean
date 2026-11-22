import LakeportSession.Supervisor.DriverState
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Proof-only correlation, not a claim about decoder or physical app state. -/
def SnapshotRelation (s : State) (snapshot : ProfileSnapshot) : Prop :=
  ∃ reload, s.core.reload = some reload ∧
    reload.candidate = snapshot.candidate ∧ reload.oldBinding = snapshot.offeredFrom ∧ reload.cut = snapshot.cut ∧
    snapshot.oldProfile.valid reload.oldGrants = true ∧
    snapshot.candidateProfile.valid reload.candidate.grants = true ∧
    (∀ cut, reload.cut = some cut → cut.binding = snapshot.offeredFrom ∧ cut.candidate = snapshot.candidate.id) ∧
    snapshot.candidate.instanceId ≠ snapshot.offeredFrom.instanceId ∧
    ((paused s.core = false ∧ s.core.binding = snapshot.offeredFrom ∧ s.core.grants = reload.oldGrants ∧ s.profile = snapshot.oldProfile) ∨
     (paused s.core = true ∧ ∃ cut, reload.cut = some cut ∧
       s.core.binding = {snapshot.offeredFrom with instanceId := snapshot.candidate.instanceId,route := ⟨snapshot.offeredFrom.route.value + 1⟩} ∧
       s.core.grants = snapshot.candidate.grants ∧ s.profile = snapshot.candidateProfile))

structure ProfileHealthy (s : State) : Prop where
  current : s.profile.valid s.core.grants = true
  drainBound : s.drainsLeft ≤ s.profile.maxDrainChain
  presence : s.core.reload.isSome = s.profileSnapshot.isSome
  snapshot : ∀ snapshot, s.profileSnapshot = some snapshot → SnapshotRelation s snapshot

theorem boot_profile_healthy (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (s : State)
    (admitted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok s) :
    ProfileHealthy s := by
  unfold boot at admitted
  split at admitted
  · rename_i valid
    simp only [Except.ok.injEq] at admitted
    subst s
    exact ⟨valid,Nat.le_refl _,rfl,by intro snapshot absent; cases absent⟩
  · simp at admitted

theorem snapshot_relation_frame (s next : State) (snapshot : ProfileSnapshot) (h : SnapshotRelation s snapshot)
    (binding : next.core.binding = s.core.binding) (grants : next.core.grants = s.core.grants)
    (reload : next.core.reload = s.core.reload) (phase : paused next.core = paused s.core)
    (profile : next.profile = s.profile) : SnapshotRelation next snapshot := by
  simpa only [SnapshotRelation,binding,grants,reload,phase,profile] using h

theorem profile_healthy_frame (s next : State) (h : ProfileHealthy s)
    (binding : next.core.binding = s.core.binding) (grants : next.core.grants = s.core.grants)
    (reload : next.core.reload = s.core.reload) (phase : paused next.core = paused s.core)
    (profile : next.profile = s.profile) (snapshot : next.profileSnapshot = s.profileSnapshot)
    (budget : next.drainsLeft ≤ next.profile.maxDrainChain) : ProfileHealthy next := by
  constructor
  · simpa only [profile,grants] using h.current
  · exact budget
  · simpa only [reload,snapshot] using h.presence
  · intro retained found
    rw [snapshot] at found
    exact snapshot_relation_frame s next retained (h.snapshot retained found) binding grants reload phase profile

theorem profile_after_same_binding (s : State) (next : Supervisor.State)
    (binding : next.binding = s.core.binding) : profileAfter s next = s.profile := by
  cases hs : s.profileSnapshot <;> simp only [profileAfter,hs,binding,bne_self_eq_false,Bool.false_eq_true,ite_false]

theorem snapshot_after_same_reload (s : State) (next : Supervisor.State) (h : ProfileHealthy s)
    (reload : next.reload = s.core.reload) : snapshotAfter s next = s.profileSnapshot := by
  cases hs : s.profileSnapshot with
  | none => simp [snapshotAfter,hs]
  | some snapshot =>
    obtain ⟨retained,present,candidate,oldBinding,cut,rest⟩ := h.snapshot snapshot hs
    simp only [snapshotAfter,hs,reload,present,candidate,oldBinding,beq_self_eq_true,Bool.and_self,ite_true]
    rw [cut]

theorem adopt_profile_frame (s : State) (result : Supervisor.Result) (h : ProfileHealthy s)
    (binding : result.state.binding = s.core.binding) (grants : result.state.grants = s.core.grants)
    (reload : result.state.reload = s.core.reload) (phase : paused result.state = paused s.core) :
    ProfileHealthy (adoptCore s result) := by
  unfold adoptCore
  split
  · exact h
  · have profile := profile_after_same_binding s result.state binding
    have snapshot := snapshot_after_same_reload s result.state h reload
    apply profile_healthy_frame s _ h binding grants reload phase profile snapshot
    exact Nat.min_le_right _ _

theorem adopt_profile_clear (s : State) (result : Supervisor.Result) (h : ProfileHealthy s)
    (binding : result.state.binding = s.core.binding) (grants : result.state.grants = s.core.grants)
    (reload : result.state.reload = none) : ProfileHealthy (adoptCore s result) := by
  unfold adoptCore
  split
  · exact h
  · have profile := profile_after_same_binding s result.state binding
    have snapshot : snapshotAfter s result.state = none := by simp [snapshotAfter,reload]
    constructor
    · simpa only [profile,grants] using h.current
    · exact Nat.min_le_right _ _
    · change result.state.reload.isSome = (snapshotAfter s result.state).isSome
      rw [reload,snapshot]
      rfl
    · intro retained absent
      change snapshotAfter s result.state = some retained at absent
      rw [snapshot] at absent
      cases absent
end LakeportSession.Supervisor.Driver
