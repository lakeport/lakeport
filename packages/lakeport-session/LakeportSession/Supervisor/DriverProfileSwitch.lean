import LakeportSession.Supervisor.DriverProfileControl
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem compatible_activate_state (s : State) (next : Supervisor.State) (healthy : ProfileHealthy s)
    (reload : Reload) (cut : Cut) (present : s.core.reload = some reload) (found : reload.cut = some cut)
    (before : paused s.core = false)
    (binding : next.binding = {s.core.binding with instanceId := reload.candidate.instanceId,route := ⟨s.core.binding.route.value + 1⟩})
    (grants : next.grants = reload.candidate.grants) (retained : next.reload = some reload)
    (active : paused next = true) : ProfileCompatible s next := by
  obtain ⟨snapshot,hs,stored,storedPresent,candidate,oldBinding,storedCut,oldValid,newValid,sound,distinct,role⟩ := snapshot_for_reload s healthy reload present
  have same : stored = reload := Option.some.inj (storedPresent.symm.trans present)
  subst stored
  have owner : s.core.binding = snapshot.offeredFrom := by
    rcases role with original | activated
    · exact original.2.1
    · rw [before] at activated
      cases activated.1
  have exactBinding : next.binding = {snapshot.offeredFrom with instanceId := snapshot.candidate.instanceId,route := ⟨snapshot.offeredFrom.route.value + 1⟩} := by
    simpa only [owner,candidate] using binding
  have different : next.binding ≠ s.core.binding := by
    intro equal
    have ids := congrArg Binding.instanceId equal
    rw [exactBinding,owner] at ids
    exact distinct ids
  have moved : (next.binding != s.core.binding) = true := by simpa only [bne_iff_ne] using different
  have target : (next.binding.instanceId == snapshot.candidate.instanceId) = true := by
    simpa only [beq_iff_eq] using congrArg Binding.instanceId exactBinding
  have chosen : profileAfter s next = snapshot.candidateProfile := by
    simp only [profileAfter,hs,moved,target,ite_true]
  have snapshot := snapshot_after_same_reload s next healthy (retained.trans present.symm)
  unfold ProfileCompatible
  constructor
  · simpa only [profileMetadata,chosen,grants] using newValid
  · exact Nat.min_le_right _ _
  · change next.reload.isSome = (snapshotAfter s next).isSome
    simp only [retained,snapshot,hs,Option.isSome_some]
  · intro retainedSnapshot admitted
    change snapshotAfter s next = some retainedSnapshot at admitted
    rw [snapshot,hs] at admitted
    cases Option.some.inj admitted
    refine ⟨reload,retained,candidate,oldBinding,storedCut,oldValid,newValid,sound,distinct,Or.inr ⟨active,cut,found,exactBinding,?_,chosen⟩⟩
    exact grants.trans (congrArg Candidate.grants candidate)

theorem compatible_restore_state (s : State) (next : Supervisor.State) (healthy : ProfileHealthy s)
    (reload : Reload) (present : s.core.reload = some reload) (active : paused s.core = true)
    (binding : next.binding = {reload.oldBinding with route := ⟨s.core.binding.route.value + 1⟩})
    (grants : next.grants = reload.oldGrants) (cleared : next.reload = none) : ProfileCompatible s next := by
  obtain ⟨snapshot,hs,stored,storedPresent,candidate,oldBinding,storedCut,oldValid,newValid,sound,distinct,role⟩ := snapshot_for_reload s healthy reload present
  have same : stored = reload := Option.some.inj (storedPresent.symm.trans present)
  subst stored
  have current : s.core.binding.instanceId = snapshot.candidate.instanceId := by
    rcases role with original | activated
    · have impossible := original.1
      rw [active] at impossible
      cases impossible
    · obtain ⟨_,cut,found,owner,grant,profile⟩ := activated
      exact congrArg Binding.instanceId owner
  have target : next.binding.instanceId = snapshot.offeredFrom.instanceId := by
    rw [binding,oldBinding]
  have different : next.binding ≠ s.core.binding := by
    intro equal
    have ids := congrArg Binding.instanceId equal
    rw [target,current] at ids
    exact distinct ids.symm
  have moved : (next.binding != s.core.binding) = true := by simpa only [bne_iff_ne] using different
  have notCandidate : (next.binding.instanceId == snapshot.candidate.instanceId) = false := by
    simp only [target]
    simp [Ne.symm distinct]
  have original : (next.binding.instanceId == snapshot.offeredFrom.instanceId) = true := by simp only [target,beq_self_eq_true]
  have chosen : profileAfter s next = snapshot.oldProfile := by
    simp only [profileAfter,hs,moved,notCandidate,original,ite_true,Bool.false_eq_true,ite_false]
  have snapshot : snapshotAfter s next = none := by simp only [snapshotAfter,hs,cleared]
  unfold ProfileCompatible
  constructor
  · simpa only [profileMetadata,chosen,grants] using oldValid
  · exact Nat.min_le_right _ _
  · change next.reload.isSome = (snapshotAfter s next).isSome
    simp only [cleared,snapshot,Option.isSome_none]
  · intro retained admitted
    change snapshotAfter s next = some retained at admitted
    rw [snapshot] at admitted
    cases admitted

theorem compatible_activate (s : State) (id buffer : Nat) (healthy : ProfileHealthy s) :
    ProfileCompatible s (reloadStep s.core (.activate id buffer)).state := by
  simp only [reloadStep]
  repeat' first | exact compatible_frame s _ healthy rfl rfl rfl rfl | split | dsimp only
  rename_i reload present xcut cut found allowed
  have before : paused s.core = false := by simp_all [paused] <;> rfl
  refine compatible_activate_state s _ healthy reload cut present found before ?_ ?_ ?_ ?_
  all_goals first | rfl | exact present

theorem compatible_revert (s : State) (id : Nat) (healthy : ProfileHealthy s) :
    ProfileCompatible s (reloadStep s.core (.revert id)).state := by
  simp only [reloadStep]
  repeat' first | exact compatible_frame s _ healthy rfl rfl rfl rfl | split | dsimp only
  rename_i reload present allowed live
  have active : paused s.core = true := by simp_all [paused] <;> rfl
  refine compatible_restore_state s _ healthy reload present active ?_ ?_ ?_
  all_goals rfl
end LakeportSession.Supervisor.Driver
