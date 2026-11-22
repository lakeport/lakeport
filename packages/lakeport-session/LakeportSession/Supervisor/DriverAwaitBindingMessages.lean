import LakeportSession.Supervisor.DriverAwaitBindingPrepare
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem await_binding_prepare (s : Supervisor.State) (message : Message) (old : AwaitBinding s) :
    AwaitBinding (Supervisor.prepare s message).state := by
  cases message with
  | drainObserver binding grant =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact await_binding_frame s _ old rfl rfl
      | exact await_binding_begin s _ _ _ old
      | (solve | apply await_binding_invalidate; exact await_binding_begin s _ _ _ old)
      | split
      | dsimp only
  | input binding bytes grant =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact await_binding_frame s _ old rfl rfl
      | exact await_binding_begin s _ _ _ old
      | (solve | apply await_binding_invalidate; exact await_binding_begin s _ _ _ old)
      | split
      | dsimp only
  | rejected token =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact await_binding_frame s _ old rfl rfl
      | exact await_binding_reload s _ old
      | split
      | dsimp only
  | accepted reply =>
    exact await_binding_accepted s reply old
  | trapped token failure =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact await_binding_frame s _ old rfl rfl
      | exact await_binding_reload s _ old
      | exact await_binding_fault s old
      | split
      | dsimp only
  | presentationFailed pub =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact await_binding_frame s _ old rfl rfl
      | exact await_binding_begin s _ _ _ old
      | exact await_binding_fault s old
      | split
      | dsimp only
  | remountPrepared token generation buffer =>
    exact await_binding_remount_prepared s token generation buffer old
  | hostAck pub =>
    simp only [Supervisor.prepare,ack]
    repeat' first
      | exact await_binding_frame s _ old rfl rfl
      | exact await_binding_begin s _ _ _ old
      | split
      | dsimp only
  | presented token commit count empty =>
    exact await_binding_presented s token commit count empty old
  | requestCopy origin =>
    exact await_binding_request_copy s origin old
  | copied copy =>
    exact await_binding_copied s copy old
  | copyFailed token =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact await_binding_frame s _ old rfl rfl
      | split
      | dsimp only
  | completion binding origin principal payload =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact await_binding_frame s _ old rfl rfl
      | exact await_binding_completion s _ _ _ old
      | split
      | dsimp only
  | requestDelivery origin =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact await_binding_frame s _ old rfl rfl
      | exact await_binding_begin s _ _ _ old
      | (solve | apply await_binding_delivery_map; exact await_binding_begin s _ _ _ old)
      | split
      | dsimp only
  | delivered token origin commit =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact await_binding_frame s _ old rfl rfl
      | split
      | dsimp only
  | observeHost binding idle transient =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact await_binding_frame s _ old rfl rfl
      | split
      | dsimp only
  | composition binding node incarnation sequence started =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact await_binding_frame s _ old rfl rfl
      | split
      | dsimp only
  | dispatchUnknown binding origin =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact await_binding_frame s _ old rfl rfl
      | split
      | dsimp only
    all_goals
      rename_i next published
      exact await_binding_published s next _ published old
  | remounted token =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact await_binding_frame s _ old rfl rfl
      | exact await_binding_begin s _ _ _ old
      | split
      | dsimp only
  | typedPlan bytes => exact await_binding_reload s _ old
  | abortCandidate id => exact await_binding_reload s _ old
  | offer candidate => exact await_binding_reload s _ old
  | loaded token effects => exact await_binding_reload s _ old
  | turnEnd => exact await_binding_reload s _ old
  | checkpoint token checkpoint => exact await_binding_reload s _ old
  | validate token receipts dispositions commands buffer claim => exact await_binding_reload s _ old
  | activate id buffer => exact await_binding_reload s _ old
  | activationAck token => exact await_binding_reload s _ old
  | revert id => exact await_binding_reload s _ old

end LakeportSession.Supervisor.Driver
