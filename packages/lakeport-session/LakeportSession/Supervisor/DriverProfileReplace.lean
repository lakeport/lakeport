import LakeportSession.Supervisor.DriverProfileAlgebra
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem profile_healthy_replace (s next : State) (healthy : ProfileHealthy s) (previous fresh : Reload)
    (oldReload : s.core.reload = some previous) (newReload : next.core.reload = some fresh)
    (candidate : fresh.candidate = previous.candidate) (oldBinding : fresh.oldBinding = previous.oldBinding)
    (oldGrants : fresh.oldGrants = previous.oldGrants)
    (binding : next.core.binding = s.core.binding) (grants : next.core.grants = s.core.grants)
    (phase : paused next.core = paused s.core) (profile : next.profile = s.profile)
    (snapshots : next.profileSnapshot = s.profileSnapshot.map (fun snapshot => {snapshot with cut := fresh.cut}))
    (sound : ∀ cut, fresh.cut = some cut → cut.binding = previous.oldBinding ∧ cut.candidate = fresh.candidate.id)
    (pausedCut : paused next.core = true → fresh.cut.isSome = true)
    (budget : next.drainsLeft ≤ next.profile.maxDrainChain) : ProfileHealthy next := by
  constructor
  · simpa only [profile,grants] using healthy.current
  · exact budget
  · rw [newReload,snapshots]
    have presence := healthy.presence
    rw [oldReload] at presence
    cases hs : s.profileSnapshot <;> simp_all
  · intro retained found
    cases hs : s.profileSnapshot with
    | none => simp only [snapshots,hs,Option.map_none] at found; cases found
    | some snapshot =>
      obtain ⟨stored,present,capturedCandidate,capturedBinding,capturedCut,oldValid,newValid,cutSound,distinct,role⟩ := healthy.snapshot snapshot hs
      have same : stored = previous := Option.some.inj (present.symm.trans oldReload)
      subst stored
      rw [snapshots,hs,Option.map_some] at found
      cases Option.some.inj found
      refine ⟨fresh,newReload,candidate.trans capturedCandidate,oldBinding.trans capturedBinding,rfl,?_,?_,?_,distinct,?_⟩
      · simpa only [oldGrants] using oldValid
      · simpa only [candidate] using newValid
      · intro cut presentCut
        obtain ⟨owner,subject⟩ := sound cut presentCut
        exact ⟨owner.trans capturedBinding,subject.trans (congrArg Candidate.id (candidate.trans capturedCandidate))⟩
      · rcases role with before | after
        · exact Or.inl ⟨phase.trans before.1,binding.trans before.2.1,
            grants.trans (before.2.2.1.trans oldGrants.symm),profile.trans before.2.2.2⟩
        · obtain ⟨active,oldCut,oldFound,oldOwner,oldGrant,oldProfile⟩ := after
          have nonempty := pausedCut (phase.trans active)
          cases hc : fresh.cut with
          | none => simp [hc] at nonempty
          | some cut =>
            exact Or.inr ⟨phase.trans active,cut,rfl,binding.trans oldOwner,
              grants.trans oldGrant,profile.trans oldProfile⟩

theorem snapshot_after_replace (s : State) (next : Supervisor.State) (healthy : ProfileHealthy s)
    (previous fresh : Reload) (oldReload : s.core.reload = some previous) (newReload : next.reload = some fresh)
    (candidate : fresh.candidate = previous.candidate) (oldBinding : fresh.oldBinding = previous.oldBinding) :
    snapshotAfter s next = s.profileSnapshot.map (fun snapshot => {snapshot with cut := fresh.cut}) := by
  cases hs : s.profileSnapshot with
  | none => simp [snapshotAfter,hs,newReload]
  | some snapshot =>
    obtain ⟨stored,present,capturedCandidate,capturedBinding,rest⟩ := healthy.snapshot snapshot hs
    have same : stored = previous := Option.some.inj (present.symm.trans oldReload)
    subst stored
    have exactCandidate := candidate.trans capturedCandidate
    have exactBinding := oldBinding.trans capturedBinding
    simp only [snapshotAfter,hs,newReload,exactCandidate,exactBinding,beq_self_eq_true,Bool.and_self,ite_true,Option.map_some]

theorem compatible_replace (s : State) (next : Supervisor.State) (healthy : ProfileHealthy s) (previous fresh : Reload)
    (oldReload : s.core.reload = some previous) (newReload : next.reload = some fresh)
    (candidate : fresh.candidate = previous.candidate) (oldBinding : fresh.oldBinding = previous.oldBinding)
    (oldGrants : fresh.oldGrants = previous.oldGrants)
    (binding : next.binding = s.core.binding) (grants : next.grants = s.core.grants)
    (phase : paused next = paused s.core)
    (sound : ∀ cut, fresh.cut = some cut → cut.binding = previous.oldBinding ∧ cut.candidate = fresh.candidate.id)
    (pausedCut : paused next = true → fresh.cut.isSome = true) : ProfileCompatible s next :=
  profile_healthy_replace s (profileMetadata s next) healthy previous fresh oldReload newReload candidate oldBinding oldGrants
    binding grants phase (profile_after_same_binding s next binding)
    (snapshot_after_replace s next healthy previous fresh oldReload newReload candidate oldBinding)
    sound pausedCut (Nat.min_le_right _ _)
end LakeportSession.Supervisor.Driver
