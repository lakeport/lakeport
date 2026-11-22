import LakeportSession.Supervisor.DriverPendingOriginPlans
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem pending_origin_prepare (s : Supervisor.State) (message : Message) :
    PendingOrigin s (Supervisor.prepare s message) := by
  cases message with
  | input binding bytes grant =>
    simp only [Supervisor.prepare,beginCall,invalidateCut]
    repeat' first
      | (solve | exact pending_origin_frame s _ rfl)
      | (solve | exact pending_origin_call s _ _ _ rfl rfl)
      | split
      | dsimp only
  | drainObserver binding grant =>
    simp only [Supervisor.prepare,beginCall,invalidateCut]
    repeat' first
      | (solve | exact pending_origin_frame s _ rfl)
      | (solve | exact pending_origin_call s _ _ _ rfl rfl)
      | split
      | dsimp only
  | rejected token =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_origin_frame s _ rfl)
      | (solve | exact pending_origin_empty s _ rfl)
      | (solve | exact pending_origin_reload s (.revert _))
      | split
      | dsimp only
  | trapped token failure =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_origin_frame s _ rfl)
      | (solve | exact pending_origin_empty s _ rfl)
      | exact pending_origin_fault s
      | (solve | exact pending_origin_reload s (.revert _))
      | (solve | exact pending_origin_append s (reloadStep s (.revert _)) _ (pending_origin_reload s (.revert _)))
      | split
      | dsimp only
  | presentationFailed publication =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_origin_frame s _ rfl)
      | exact pending_origin_fault s
      | (solve | exact pending_origin_begin s .remount ByteArray.empty _)
      | split
      | dsimp only
  | remountPrepared token generation buffer =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_origin_frame s _ rfl)
      | (solve | exact pending_origin_empty s _ rfl)
      | exact pending_origin_fault s
      | split
      | dsimp only
  | hostAck publication =>
    simp only [Supervisor.prepare,ack]
    repeat' first
      | (solve | exact pending_origin_frame s _ rfl)
      | (solve | exact pending_origin_begin s .presentationAck ByteArray.empty _)
      | split
      | dsimp only
  | remounted token =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_origin_frame s _ rfl)
      | (solve | exact pending_origin_begin s .presentationAck ByteArray.empty _)
      | split
      | dsimp only
  | copyFailed token =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_origin_frame s _ rfl)
      | split
      | dsimp only
  | observeHost binding idle transient =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_origin_frame s _ rfl)
      | split
      | dsimp only
  | composition binding node incarnation sequence started =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_origin_frame s _ rfl)
      | split
      | dsimp only
  | dispatchUnknown binding id =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_origin_frame s _ rfl)
      | split
      | dsimp only
    exact pending_origin_frame s _ (Calls.published_fields s _ _ (by assumption)).1
  | completion binding id principal payload =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_origin_frame s _ rfl)
      | (solve | exact pending_origin_completion s id principal payload)
      | split
      | dsimp only
  | requestDelivery id =>
    simp only [Supervisor.prepare,beginCall]
    repeat' first
      | (solve | exact pending_origin_frame s _ rfl)
      | (solve | exact pending_origin_call s _ _ _ rfl rfl)
      | split
      | dsimp only
  | accepted reply => exact pending_origin_accepted s reply
  | presented token commit count ready => exact pending_origin_presented s token commit count ready
  | requestCopy id => exact pending_origin_copy_request s id
  | copied copy => exact pending_origin_copied s copy
  | delivered token id commit => exact pending_origin_frame s _ rfl
  | typedPlan bytes => exact pending_origin_reload s (.typedPlan bytes)
  | abortCandidate id => exact pending_origin_reload s (.abortCandidate id)
  | offer candidate => exact pending_origin_reload s (.offer candidate)
  | loaded token effects => exact pending_origin_reload s (.loaded token effects)
  | turnEnd => exact pending_origin_reload s (.turnEnd)
  | checkpoint token checkpoint => exact pending_origin_reload s (.checkpoint token checkpoint)
  | validate token receipts dispositions commands buffer claim => exact pending_origin_reload s (.validate token receipts dispositions commands buffer claim)
  | activate id buffer => exact pending_origin_reload s (.activate id buffer)
  | activationAck token => exact pending_origin_reload s (.activationAck token)
  | revert id => exact pending_origin_reload s (.revert id)
end LakeportSession.Supervisor.Driver
