import LakeportSession.Supervisor.DriverProfileReplace
import LakeportSession.Supervisor.DriverProfileStable
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem snapshot_for_reload (s : State) (healthy : ProfileHealthy s) (reload : Reload)
    (present : s.core.reload = some reload) : ∃ snapshot, s.profileSnapshot = some snapshot ∧ SnapshotRelation s snapshot := by
  cases hs : s.profileSnapshot with
  | none => have impossible := healthy.presence; rw [present,hs] at impossible; cases impossible
  | some snapshot => exact ⟨snapshot,rfl,healthy.snapshot snapshot hs⟩

theorem profile_before_fields (s : State) (healthy : ProfileHealthy s) (reload : Reload)
    (present : s.core.reload = some reload) (before : paused s.core = false) :
    s.core.binding = reload.oldBinding ∧ s.core.grants = reload.oldGrants := by
  obtain ⟨snapshot,_,stored,presentStored,candidate,binding,cut,oldValid,newValid,sound,distinct,role⟩ := snapshot_for_reload s healthy reload present
  have same : stored = reload := Option.some.inj (presentStored.symm.trans present)
  subst stored
  rcases role with old | activated
  · exact ⟨old.2.1.trans binding.symm,old.2.2.1⟩
  · have impossible := activated.1
    rw [before] at impossible
    cases impossible

theorem profile_cut_sound (s : State) (healthy : ProfileHealthy s) (reload : Reload) (cut : Cut)
    (present : s.core.reload = some reload) (found : reload.cut = some cut) :
    cut.binding = reload.oldBinding ∧ cut.candidate = reload.candidate.id := by
  obtain ⟨snapshot,_,stored,presentStored,candidate,binding,storedCut,oldValid,newValid,sound,distinct,role⟩ := snapshot_for_reload s healthy reload present
  have same : stored = reload := Option.some.inj (presentStored.symm.trans present)
  subst stored
  obtain ⟨owner,subject⟩ := sound cut found
  exact ⟨owner.trans binding.symm,subject.trans (congrArg Candidate.id candidate.symm)⟩

theorem compatible_checkpoint (s : State) (token : Token) (checkpoint : Checkpoint) (healthy : ProfileHealthy s) :
    ProfileCompatible s (checkpointCore s.core token checkpoint).state := by
  simp only [checkpointCore]
  repeat' first
    | exact compatible_frame s _ healthy rfl rfl rfl rfl
    | exact compatible_clear s _ healthy rfl rfl rfl
    | split | dsimp only
  rename_i reload present xcut cut found notBarred valid
  have before : paused s.core = false := by simp_all [paused] <;> rfl
  refine compatible_replace s _ healthy reload {reload with checkpoint := some checkpoint} present rfl rfl rfl rfl rfl rfl ?_ ?_ ?_
  · change false = paused s.core
    exact before.symm
  · intro retained retainedCut
    exact profile_cut_sound s healthy reload retained present retainedCut
  · intro impossible
    cases impossible

theorem compatible_cut (s : State) (healthy : ProfileHealthy s) : ProfileCompatible s (cutCore s.core).state := by
  simp only [cutCore]
  repeat' first | exact compatible_frame s _ healthy rfl rfl rfl rfl | split | dsimp only
  rename_i reload present allowed
  have before : paused s.core = false := by simp_all [paused] <;> rfl
  have fields := profile_before_fields s healthy reload present before
  let cut : Cut := ⟨s.core.nextNonce,s.core.binding,reload.candidate.id,watermark s.core,openOrigins s.core⟩
  refine compatible_replace s _ healthy reload {reload with cut := some cut} present rfl rfl rfl rfl rfl rfl ?_ ?_ ?_
  · change false = paused s.core
    exact before.symm
  · intro retained retainedCut
    cases Option.some.inj retainedCut
    exact ⟨fields.1,rfl⟩
  · intro impossible
    cases impossible

theorem compatible_validate (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition)
    (commands : List Command) (buffer : Nat) (claim : RebuildClaim) (healthy : ProfileHealthy s) :
    ProfileCompatible s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)).state := by
  simp only [reloadStep]
  repeat' first
    | exact compatible_frame s _ healthy rfl rfl rfl rfl
    | exact compatible_clear s _ healthy rfl rfl rfl
    | split | dsimp only
  rename_i reload present valid empty
  have before : paused s.core = false := by simp_all [paused] <;> rfl
  refine compatible_replace s _ healthy reload {reload with dispositions := dispositions,patchBuffer := some buffer,rebuildClaim := some claim}
    present rfl rfl rfl rfl rfl rfl ?_ ?_ ?_
  · change false = paused s.core
    exact before.symm
  · intro retained retainedCut
    exact profile_cut_sound s healthy reload retained present retainedCut
  · intro impossible
    cases impossible
end LakeportSession.Supervisor.Driver
