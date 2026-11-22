import LakeportSession.Supervisor.DriverPendingDeliveryReload
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem pending_delivery_prepare (s : Supervisor.State) (message : Message) :
    PendingDeliveryFrame s (Supervisor.prepare s message) := by
  cases message with
  | input binding bytes grant =>
    simp only [Supervisor.prepare,beginCall,invalidateCut]
    repeat' first
      | (solve | exact pending_delivery_fields s _ rfl rfl rfl)
      | (solve | exact pending_delivery_fields s _ rfl rfl rfl)
      | split
      | dsimp only
  | drainObserver binding grant =>
    simp only [Supervisor.prepare,beginCall,invalidateCut]
    repeat' first
      | (solve | exact pending_delivery_fields s _ rfl rfl rfl)
      | (solve | exact pending_delivery_fields s _ rfl rfl rfl)
      | split
      | dsimp only
  | rejected token =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_delivery_fields s _ rfl rfl rfl)
      | (solve | exact pending_delivery_empty s _ rfl)
      | (solve | exact pending_delivery_reload s (.revert _))
      | split
      | dsimp only
  | trapped token failure =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_delivery_fields s _ rfl rfl rfl)
      | (solve | exact pending_delivery_empty s _ rfl)
      | exact pending_delivery_fault s
      | (solve | exact pending_delivery_reload s (.revert _))
      | split
      | dsimp only
  | presentationFailed publication =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_delivery_fields s _ rfl rfl rfl)
      | exact pending_delivery_fault s
      | (solve | exact pending_delivery_begin s .remount ByteArray.empty _)
      | split
      | dsimp only
  | remountPrepared token generation buffer =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_delivery_fields s _ rfl rfl rfl)
      | (solve | exact pending_delivery_empty s _ rfl)
      | exact pending_delivery_fault s
      | split
      | dsimp only
  | hostAck publication =>
    simp only [Supervisor.prepare,ack]
    repeat' first
      | (solve | exact pending_delivery_fields s _ rfl rfl rfl)
      | (solve | exact pending_delivery_begin s .presentationAck ByteArray.empty _)
      | split
      | dsimp only
  | remounted token =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_delivery_fields s _ rfl rfl rfl)
      | (solve | exact pending_delivery_begin s .presentationAck ByteArray.empty _)
      | split
      | dsimp only
  | copyFailed token =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_delivery_fields s _ rfl rfl rfl)
      | split
      | dsimp only
  | observeHost binding idle transient =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_delivery_fields s _ rfl rfl rfl)
      | split
      | dsimp only
  | composition binding node incarnation sequence started =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_delivery_fields s _ rfl rfl rfl)
      | split
      | dsimp only
  | dispatchUnknown binding id =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_delivery_fields s _ rfl rfl rfl)
      | split
      | dsimp only
    exact published_pending_delivery s _ [.markUnknown id] _ (by assumption) (by intro action member; simp only [List.mem_singleton] at member; subst action; exact True.intro)
  | completion binding id principal payload =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact pending_delivery_fields s _ rfl rfl rfl)
      | (solve | exact pending_delivery_completion s id principal payload)
      | split
      | dsimp only
  | requestDelivery id =>
    simp only [Supervisor.prepare,beginCall]
    repeat' first
      | (solve | exact pending_delivery_fields s _ rfl rfl rfl)
      | (solve | exact pending_delivery_fields s _ rfl rfl rfl)
      | split
      | dsimp only
  | accepted reply => exact pending_delivery_accepted s reply
  | presented token commit count ready => exact pending_delivery_presented s token commit count ready
  | requestCopy id => exact pending_delivery_copy s id
  | copied copy => exact pending_delivery_copied s copy
  | delivered token id commit => exact pending_delivery_fields s _ rfl rfl rfl
  | typedPlan bytes => exact pending_delivery_reload s (.typedPlan bytes)
  | abortCandidate id => exact pending_delivery_reload s (.abortCandidate id)
  | offer candidate => exact pending_delivery_reload s (.offer candidate)
  | loaded token effects => exact pending_delivery_reload s (.loaded token effects)
  | turnEnd => exact pending_delivery_reload s (.turnEnd)
  | checkpoint token checkpoint => exact pending_delivery_reload s (.checkpoint token checkpoint)
  | validate token receipts dispositions commands buffer claim => exact pending_delivery_reload s (.validate token receipts dispositions commands buffer claim)
  | activate id buffer => exact pending_delivery_reload s (.activate id buffer)
  | activationAck token => exact pending_delivery_reload s (.activationAck token)
  | revert id => exact pending_delivery_reload s (.revert id)
end LakeportSession.Supervisor.Driver
