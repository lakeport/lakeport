import LakeportSession.Supervisor.DriverForeignJournal
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem foreign_prepare (s : Supervisor.State) (message : Message) (old : ForeignPurpose s) :
    ForeignPurpose (Supervisor.prepare s message).state := by
  cases message with
  | input binding bytes grant =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact foreign_frame s _ old rfl rfl)
      | (solve | exact foreign_begin s .input bytes grant old)
      | (solve | exact foreign_invalidate _ (foreign_begin s .input bytes grant old))
      | split
      | dsimp only
  | drainObserver binding grant =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact foreign_frame s _ old rfl rfl)
      | (solve | exact foreign_begin s .drainObserver ByteArray.empty grant old)
      | (solve | exact foreign_invalidate _ (foreign_begin s .drainObserver ByteArray.empty grant old))
      | split
      | dsimp only
  | rejected token =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact foreign_frame s _ old rfl rfl)
      | (solve | exact foreign_empty _ rfl)
      | (solve | exact foreign_reload s (.revert _) old)
      | split
      | dsimp only
  | trapped token failure =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact foreign_frame s _ old rfl rfl)
      | (solve | exact foreign_empty _ rfl)
      | (solve | exact foreign_fault s)
      | (solve | exact foreign_reload s (.revert _) old)
      | split
      | dsimp only
  | presentationFailed publication =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact foreign_frame s _ old rfl rfl)
      | (solve | exact foreign_fault s)
      | (solve | exact foreign_begin s .remount ByteArray.empty _ old)
      | split
      | dsimp only
  | remountPrepared token generation buffer =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact foreign_frame s _ old rfl rfl)
      | (solve | exact foreign_empty _ rfl)
      | (solve | exact foreign_fault s)
      | split
      | dsimp only
  | hostAck publication =>
    simp only [Supervisor.prepare,ack]
    repeat' first
      | (solve | exact foreign_frame s _ old rfl rfl)
      | (solve | exact foreign_begin s .presentationAck ByteArray.empty _ old)
      | split
      | dsimp only
  | remounted token =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact foreign_frame s _ old rfl rfl)
      | (solve | exact foreign_begin s .presentationAck ByteArray.empty _ old)
      | split
      | dsimp only
  | copyFailed token =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact foreign_frame s _ old rfl rfl)
      | split
      | dsimp only
  | observeHost binding idle transient =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact foreign_frame s _ old rfl rfl)
      | split
      | dsimp only
  | composition binding node incarnation sequence started =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact foreign_frame s _ old rfl rfl)
      | split
      | dsimp only
  | dispatchUnknown binding id =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact foreign_frame s _ old rfl rfl)
      | split
      | dsimp only
    all_goals apply foreign_published s _ _ old
    all_goals assumption
  | completion binding id principal payload =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact foreign_frame s _ old rfl rfl)
      | (solve | exact foreign_completion s id principal payload old)
      | split
      | dsimp only
  | requestDelivery id =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | exact foreign_frame s _ old rfl rfl)
      | (solve | exact foreign_begin s .delivery _ _ old)
      | split
      | dsimp only
    all_goals exact foreign_frame _ _ (foreign_delivery_map _ id (foreign_begin s .delivery _ _ old)) rfl rfl
  | accepted reply => exact foreign_accepted s reply old
  | presented token commit count ready => exact foreign_presented s token commit count ready old
  | requestCopy id => exact foreign_copy_request s id old
  | copied copy => exact foreign_copied s copy old
  | delivered token id commit => exact foreign_frame s _ old rfl rfl
  | typedPlan bytes => exact foreign_reload s (.typedPlan bytes) old
  | abortCandidate id => exact foreign_reload s (.abortCandidate id) old
  | offer candidate => exact foreign_reload s (.offer candidate) old
  | loaded token effects => exact foreign_reload s (.loaded token effects) old
  | turnEnd => exact foreign_reload s (.turnEnd) old
  | checkpoint token checkpoint => exact foreign_reload s (.checkpoint token checkpoint) old
  | validate token receipts dispositions commands buffer claim => exact foreign_reload s (.validate token receipts dispositions commands buffer claim) old
  | activate id buffer => exact foreign_reload s (.activate id buffer) old
  | activationAck token => exact foreign_reload s (.activationAck token) old
  | revert id => exact foreign_reload s (.revert id) old
end LakeportSession.Supervisor.Driver
