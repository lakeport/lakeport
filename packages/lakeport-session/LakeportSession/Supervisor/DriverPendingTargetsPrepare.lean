import LakeportSession.Supervisor.DriverPendingTargetsPlans
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem pending_revert_flight_or_error (s : Supervisor.State) (id : Nat) :
    (reloadStep s (.revert id)).state.flight = none ∨ (reloadStep s (.revert id)).error.isSome = true := by
  simp only [reloadStep]
  repeat' first | exact Or.inl rfl | exact Or.inr rfl | split | dsimp only

theorem pending_plan_prepare (s : Supervisor.State) (message : Message) :
    PendingAuthorityPlan s (Supervisor.prepare s message) := by
  cases message with
  | input binding bytes grant =>
    simp only [Supervisor.prepare,beginCall,invalidateCut]
    repeat' first
      | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
      | (solve | exact pending_plan_call s _ _ _ rfl rfl)
      | split
      | dsimp only
  | drainObserver binding grant =>
    simp only [Supervisor.prepare,beginCall,invalidateCut]
    repeat' first
      | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
      | (solve | exact pending_plan_call s _ _ _ rfl rfl)
      | split
      | dsimp only
  | rejected token =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
      | (solve | exact pending_plan_empty s _ rfl)
      | (solve | exact pending_plan_reload s (.revert _))
      | split
      | dsimp only
  | trapped token failure =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
      | (solve | exact pending_plan_empty s _ rfl)
      | exact pending_plan_fault s
      | (solve | exact pending_plan_reload s (.revert _))
      | split
      | dsimp only
    all_goals apply pending_plan_empty s _
    all_goals
      rcases pending_revert_flight_or_error s _ with empty | failed
      · exact empty
      · simp_all
  | presentationFailed publication =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
      | exact pending_plan_fault s
      | (solve | exact pending_plan_begin s .remount ByteArray.empty _)
      | split
      | dsimp only
  | remountPrepared token generation buffer =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
      | (solve | exact pending_plan_empty s _ rfl)
      | exact pending_plan_fault s
      | split
      | dsimp only
  | hostAck publication =>
    simp only [Supervisor.prepare,ack]
    repeat' first
      | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
      | (solve | exact pending_plan_begin s .presentationAck ByteArray.empty _)
      | split
      | dsimp only
  | remounted token =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
      | (solve | exact pending_plan_begin s .presentationAck ByteArray.empty _)
      | split
      | dsimp only
  | copyFailed token =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
      | split
      | dsimp only
  | observeHost binding idle transient =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
      | split
      | dsimp only
  | composition binding node incarnation sequence started =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
      | split
      | dsimp only
  | dispatchUnknown binding id =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
      | split
      | dsimp only
    apply pending_plan_quiet_frame s _
    · exact (Calls.published_fields s _ _ (by assumption)).1
    · exact pending_published_reload s _ _ (by assumption)
    · rfl
    · rfl
  | completion binding id principal payload =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
      | (solve | exact pending_plan_completion s id principal payload)
      | split
      | dsimp only
  | requestDelivery id =>
    simp only [Supervisor.prepare,beginCall]
    repeat' first
      | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
      | (solve | exact pending_plan_call s _ _ _ rfl rfl)
      | split
      | dsimp only
  | accepted reply => exact pending_plan_accepted s reply
  | presented token commit count ready => exact pending_plan_presented s token commit count ready
  | requestCopy id => exact pending_plan_copy_request s id
  | copied copy => exact pending_plan_copied s copy
  | delivered token id commit => exact pending_plan_quiet_frame s _ rfl rfl rfl rfl
  | typedPlan bytes => exact pending_plan_reload s (.typedPlan bytes)
  | abortCandidate id => exact pending_plan_reload s (.abortCandidate id)
  | offer candidate => exact pending_plan_reload s (.offer candidate)
  | loaded token effects => exact pending_plan_reload s (.loaded token effects)
  | turnEnd => exact pending_plan_reload s (.turnEnd)
  | checkpoint token checkpoint => exact pending_plan_reload s (.checkpoint token checkpoint)
  | validate token receipts dispositions commands buffer claim => exact pending_plan_reload s (.validate token receipts dispositions commands buffer claim)
  | activate id buffer => exact pending_plan_reload s (.activate id buffer)
  | activationAck token => exact pending_plan_reload s (.activationAck token)
  | revert id => exact pending_plan_reload s (.revert id)
end LakeportSession.Supervisor.Driver
