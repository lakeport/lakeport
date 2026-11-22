import LakeportSession.Supervisor.DriverProfileView
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def profileMetadata (s : State) (core : Supervisor.State) : State :=
  {s with core := core,profile := profileAfter s core,     drainsLeft := min s.drainsLeft (profileAfter s core).maxDrainChain,profileSnapshot := snapshotAfter s core}
def ProfileCompatible (s : State) (core : Supervisor.State) : Prop := ProfileHealthy (profileMetadata s core)

theorem compatible_of_adopt (s : State) (core : Supervisor.State)
    (healthy : ProfileHealthy (adoptCore s (ok core))) : ProfileCompatible s core := by
  exact profile_healthy_frame (adoptCore s (ok core)) (profileMetadata s core) healthy rfl rfl rfl rfl rfl rfl (Nat.min_le_right _ _)

theorem adopt_compatible (s : State) (result : Supervisor.Result) (old : ProfileHealthy s)
    (compatible : ProfileCompatible s result.state) : ProfileHealthy (adoptCore s result) := by
  by_cases rejected : (result.error.isSome && result.error != some .appContractFault) = true
  · simpa only [adoptCore,ite_eq_left rejected] using old
  · refine profile_healthy_frame (profileMetadata s result.state) (adoptCore s result) compatible ?_ ?_ ?_ ?_ ?_ ?_ ?_
    all_goals simp only [adoptCore,ite_eq_right rejected]
    all_goals first | rfl | exact Nat.min_le_right _ _

theorem compatible_frame (s : State) (next : Supervisor.State) (h : ProfileHealthy s)
    (binding : next.binding = s.core.binding) (grants : next.grants = s.core.grants)
    (reload : next.reload = s.core.reload) (phase : paused next = paused s.core) : ProfileCompatible s next :=
  compatible_of_adopt s next (adopt_profile_frame s (ok next) h binding grants reload phase)

theorem compatible_clear (s : State) (next : Supervisor.State) (h : ProfileHealthy s)
    (binding : next.binding = s.core.binding) (grants : next.grants = s.core.grants)
    (reload : next.reload = none) : ProfileCompatible s next :=
  compatible_of_adopt s next (adopt_profile_clear s (ok next) h binding grants reload)

theorem profile_after_congr (s : State) (first second : Supervisor.State) (binding : second.binding = first.binding) :
    profileAfter s second = profileAfter s first := by
  unfold profileAfter
  rw [binding]

theorem snapshot_after_congr (s : State) (first second : Supervisor.State) (reload : second.reload = first.reload) :
    snapshotAfter s second = snapshotAfter s first := by
  unfold snapshotAfter
  rw [reload]

theorem compatible_view (s : State) (first second : Supervisor.State) (h : ProfileCompatible s first)
    (view : profileView second = profileView first) : ProfileCompatible s second := by
  have binding : second.binding = first.binding := congrArg ProfileCoreView.binding view
  have grants : second.grants = first.grants := congrArg ProfileCoreView.grants view
  have reload : second.reload = first.reload := congrArg ProfileCoreView.reload view
  have phase : paused second = paused first := congrArg (fun v => v.phase == .activePendingPatch) view
  apply profile_healthy_frame (profileMetadata s first) _ h binding grants reload phase
    (profile_after_congr s first second binding) (snapshot_after_congr s first second reload)
  exact Nat.min_le_right _ _

theorem published_profile_view (s next : Supervisor.State) (actions : List Action)
    (published : publishActions s actions = some next) : profileView next = profileView s := by
  unfold publishActions at published
  cases hb : batch s.broker actions with
  | none => simp [hb] at published
  | some broker =>
    simp only [hb,Option.map_some,Option.some.injEq] at published
    subst next
    rfl

theorem fault_profile_view (s : Supervisor.State) : profileView (fault s).state =
    ⟨s.binding,s.grants,(if paused s then s.phase else .serving),(if paused s then s.reload else none)⟩ := by
  unfold fault
  dsimp only
  split
  · rfl
  · rename_i next published
    have view := published_profile_view s next _ published
    have binding : next.binding = s.binding := congrArg ProfileCoreView.binding view
    have grants : next.grants = s.grants := congrArg ProfileCoreView.grants view
    simp only [profileView,binding,grants]

theorem compatible_fault (s : State) (healthy : ProfileHealthy s) : ProfileCompatible s (fault s.core).state := by
  have view := fault_profile_view s.core
  cases phase : paused s.core with
  | false =>
    have binding : (fault s.core).state.binding = s.core.binding := congrArg ProfileCoreView.binding view
    have grants : (fault s.core).state.grants = s.core.grants := congrArg ProfileCoreView.grants view
    have reload : (fault s.core).state.reload = none := by
      have equal := congrArg ProfileCoreView.reload view
      simpa only [profileView,phase,Bool.false_eq_true,ite_false] using equal
    exact compatible_clear s _ healthy binding grants reload
  | true =>
    have same : profileView (fault s.core).state = profileView s.core := by
      simpa only [phase,ite_true,profileView] using view
    exact compatible_view s s.core _ (compatible_frame s s.core healthy rfl rfl rfl rfl) same

theorem finish_compatible (s : State) (proposal : Supervisor.Result) (nonce : Nat)
    (old : ProfileHealthy s) (source : ProfileCompatible s proposal.state) :
    ProfileCompatible s (finishCore s.core proposal nonce).state := by
  unfold finishCore
  dsimp only
  split
  · exact compatible_frame s s.core old rfl rfl rfl rfl
  · rcases admitted_profile_view s.core proposal with kept | failed
    · exact compatible_view s proposal.state _ source kept
    · exact compatible_view s (fault s.core).state _ (compatible_fault s old) failed.1

theorem publish_profile (s : State) (proposal : Supervisor.Result) (nonce : Nat)
    (old : ProfileHealthy s) (source : ProfileCompatible s proposal.state) : ProfileHealthy (publish s proposal nonce).state :=
  adopt_compatible s _ old (finish_compatible s proposal nonce old source)
end LakeportSession.Supervisor.Driver
