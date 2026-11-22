import LakeportSession.Supervisor.DriverCopyBindingReload
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem copy_binding_prepare (s : Supervisor.State) (message : Message) (old : CopyCurrentBinding s)
    (health : ActivationSafety.LocalPausedInv s) : CopyCurrentBinding (Supervisor.prepare s message).state := by
  cases message with
  | input binding bytes grant =>
    simp only [Supervisor.prepare,beginCall,invalidateCut]
    repeat' first
      | (solve | exact copy_binding_frame s _ old rfl rfl)
      | (solve | exact copy_binding_frame s _ old rfl rfl)
      | split
      | dsimp only
  | drainObserver binding grant =>
    simp only [Supervisor.prepare,beginCall,invalidateCut]
    repeat' first
      | (solve | exact copy_binding_frame s _ old rfl rfl)
      | (solve | exact copy_binding_frame s _ old rfl rfl)
      | split
      | dsimp only
  | rejected token =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact copy_binding_frame s _ old rfl rfl)
      | (solve | exact copy_binding_empty _ rfl)
      | (solve | exact copy_binding_reload s (.revert _) old health)
      | split
      | dsimp only
  | trapped token failure =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact copy_binding_frame s _ old rfl rfl)
      | (solve | exact copy_binding_empty _ rfl)
      | exact copy_binding_fault s
      | (solve | exact copy_binding_reload s (.revert _) old health)
      | split
      | dsimp only
  | presentationFailed publication =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact copy_binding_frame s _ old rfl rfl)
      | exact copy_binding_fault s
      | (solve | exact copy_binding_begin s .remount ByteArray.empty _ old)
      | split
      | dsimp only
  | remountPrepared token generation buffer =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact copy_binding_frame s _ old rfl rfl)
      | (solve | exact copy_binding_empty _ rfl)
      | exact copy_binding_fault s
      | split
      | dsimp only
  | hostAck publication =>
    simp only [Supervisor.prepare,ack]
    repeat' first
      | (solve | exact copy_binding_frame s _ old rfl rfl)
      | (solve | exact copy_binding_begin s .presentationAck ByteArray.empty _ old)
      | split
      | dsimp only
  | remounted token =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact copy_binding_frame s _ old rfl rfl)
      | (solve | exact copy_binding_begin s .presentationAck ByteArray.empty _ old)
      | split
      | dsimp only
  | copyFailed token =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact copy_binding_empty _ rfl
      | (solve | exact copy_binding_frame s _ old rfl rfl)
      | split
      | dsimp only
  | observeHost binding idle transient =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact copy_binding_frame s _ old rfl rfl)
      | split
      | dsimp only
  | composition binding node incarnation sequence started =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact copy_binding_frame s _ old rfl rfl)
      | split
      | dsimp only
  | dispatchUnknown binding id =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact copy_binding_frame s _ old rfl rfl)
      | split
      | dsimp only
    rename_i next published
    exact copy_binding_published s next _ old published
  | completion binding id principal payload =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact copy_binding_frame s _ old rfl rfl)
      | (solve | exact copy_binding_completion s id principal payload old)
      | split
      | dsimp only
  | requestDelivery id =>
    simp only [Supervisor.prepare,beginCall]
    repeat' first
      | (solve | exact copy_binding_frame s _ old rfl rfl)
      | (solve | exact copy_binding_frame s _ old rfl rfl)
      | split
      | dsimp only
  | accepted reply => exact copy_binding_accepted s reply old
  | presented token commit count ready => exact copy_binding_presented s token commit count ready old
  | requestCopy id => exact copy_binding_request s id old
  | copied copy => exact copy_binding_copied s copy old
  | delivered token id commit => exact copy_binding_frame s _ old rfl rfl
  | typedPlan bytes => exact copy_binding_reload s (.typedPlan bytes) old health
  | abortCandidate id => exact copy_binding_reload s (.abortCandidate id) old health
  | offer candidate => exact copy_binding_reload s (.offer candidate) old health
  | loaded token effects => exact copy_binding_reload s (.loaded token effects) old health
  | turnEnd => exact copy_binding_reload s (.turnEnd) old health
  | checkpoint token checkpoint => exact copy_binding_reload s (.checkpoint token checkpoint) old health
  | validate token receipts dispositions commands buffer claim => exact copy_binding_reload s (.validate token receipts dispositions commands buffer claim) old health
  | activate id buffer => exact copy_binding_reload s (.activate id buffer) old health
  | activationAck token => exact copy_binding_reload s (.activationAck token) old health
  | revert id => exact copy_binding_reload s (.revert id) old health
end LakeportSession.Supervisor.Driver
