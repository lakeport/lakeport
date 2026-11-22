import LakeportSession.Supervisor.ValidationOrigin
namespace LakeportSession.Supervisor.ActivationSafety
set_option autoImplicit false

/-- Only these three ordinary serving intents. This does not classify checkpoint,
acknowledgment, remount or candidate-rebuild control calls. -/
def OrdinaryRequest : Message → Prop
  | .input _ _ _ | .drainObserver _ _ | .requestDelivery _ => True
  | _ => False

theorem begin_phase (s : State) (purpose : Purpose) (bytes : ByteArray) (g : Grant) :
    (beginCall s purpose bytes g).state.phase = s.phase := by
  unfold beginCall
  repeat' first | (solve | rfl) | split | dsimp only

theorem invalidate_after_offer (s : State) (notOffered : s.phase ≠ .offered) (notLoaded : s.phase ≠ .loaded) :
    (invalidateCut s).reload = none := by
  simp [invalidateCut, notOffered, notLoaded]

theorem input_prepared (s : State) (binding : Binding) (bytes : ByteArray) (grant : Grant)
    (success : (prepare s (.input binding bytes grant)).error = none) :
    prepare s (.input binding bytes grant) =
      {beginCall s .input bytes grant with state := invalidateCut (beginCall s .input bytes grant).state} := by
  simp only [prepare] at success ⊢
  repeat' first
    | split at success
    | (solve | simp_all [reject])
    | dsimp only at success
  all_goals simp_all

theorem drain_prepared (s : State) (binding : Binding) (grant : Grant)
    (success : (prepare s (.drainObserver binding grant)).error = none) :
    prepare s (.drainObserver binding grant) =
      {beginCall s .drainObserver ByteArray.empty grant with state := invalidateCut (beginCall s .drainObserver ByteArray.empty grant).state} := by
  simp only [prepare] at success ⊢
  repeat' first
    | split at success
    | (solve | simp_all [reject])
    | dsimp only at success
  all_goals simp_all

theorem prepared_delivery_clears (s : State) (id : OriginId)
    (success : (prepare s (.requestDelivery id)).error = none) :
    (prepare s (.requestDelivery id)).state.reload = none := by
  simp only [prepare] at success ⊢
  repeat' first
    | split at success
    | (solve | simp_all [reject])
    | dsimp only at success
  all_goals simp_all
  rename_i noDelivery
  split
  · rename_i delivered
    obtain ⟨d, member, same⟩ := delivered
    exact False.elim (noDelivery d member same)
  · rfl

theorem prepared_ordinary_clears (s : State) (m : Message) (ordinary : OrdinaryRequest m)
    (success : (prepare s m).error = none) (notOffered : s.phase ≠ .offered) (notLoaded : s.phase ≠ .loaded) :
    (prepare s m).state.reload = none := by
  cases m with
  | input binding bytes grant =>
    rw [input_prepared s binding bytes grant success]
    exact invalidate_after_offer _ (by rw [begin_phase]; exact notOffered) (by rw [begin_phase]; exact notLoaded)
  | drainObserver binding grant =>
    rw [drain_prepared s binding grant success]
    exact invalidate_after_offer _ (by rw [begin_phase]; exact notOffered) (by rw [begin_phase]; exact notLoaded)
  | requestDelivery id => exact prepared_delivery_clears s id success
  | _ => contradiction

/-- The cut is invalidated when the ordinary call is admitted, before any later
AppCommit/NoCommit reply. Control-call exclusion is a separate obligation. -/
theorem ordinary_call_invalidates_cut (s : State) (m : Message) (ordinary : OrdinaryRequest m)
    (success : (step s m).error = none) (notOffered : s.phase ≠ .offered) (notLoaded : s.phase ≠ .loaded) :
    (step s m).state.reload = none := by
  rw [step_success_reload s m success]
  exact prepared_ordinary_clears s m ordinary (step_success_flight s m success).2 notOffered notLoaded

end LakeportSession.Supervisor.ActivationSafety
