import LakeportSession.Supervisor.DriverAwaitBindingReload
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem await_binding_completion (s : Supervisor.State) (id : OriginId) (principal : Nat) (payload : Payload)
    (old : AwaitBinding s) : AwaitBinding (completion s id principal payload).state := by
  simp only [completion]
  repeat' first
    | exact await_binding_frame s _ old rfl rfl
    | split
    | dsimp only
  all_goals
    rename_i next published
    exact await_binding_published s next _ published old

theorem await_binding_request_copy (s : Supervisor.State) (id : OriginId) (old : AwaitBinding s) :
    AwaitBinding (requestCopy s id).state := by
  simp only [requestCopy]
  repeat' first | exact await_binding_frame s _ old rfl rfl | split | dsimp only

theorem await_binding_copied (s : Supervisor.State) (copy : Copy) (old : AwaitBinding s) :
    AwaitBinding (copied s copy).state := by
  simp only [copied]
  repeat' first | exact await_binding_frame s _ old rfl rfl | split | dsimp only

theorem await_binding_delivery_map (s : Supervisor.State) (id : OriginId) (old : AwaitBinding s) :
    AwaitBinding {s with flight := s.flight.map (fun f => {f with delivery := some id}),reload := none,phase := .serving} :=
  await_binding_frame s _ old rfl rfl

theorem await_binding_remount_prepared (s : Supervisor.State) (token : Token) (generation buffer : Nat)
    (old : AwaitBinding s) : AwaitBinding (Supervisor.prepare s (.remountPrepared token generation buffer)).state := by
  simp only [Supervisor.prepare]
  repeat' first
    | exact await_binding_frame s _ old rfl rfl
    | exact await_binding_fault s old
    | split
    | dsimp only
  rename_i pub stored admitted
  exact await_binding_install _ _ rfl (old pub stored)

theorem await_binding_ack_core (s : Supervisor.State) (pub : Publication) (old : AwaitBinding s) :
    AwaitBinding (ackCore s pub).state := by
  unfold ackCore
  split
  · exact old
  · exact await_binding_begin s _ _ _ old

theorem await_binding_presentation_failure_core (s : Supervisor.State) (pub : Publication) (old : AwaitBinding s) :
    AwaitBinding (presentationFailedCore s pub).state := by
  unfold presentationFailedCore
  repeat' first | exact old | exact await_binding_fault s old | exact await_binding_begin s _ _ _ old | split | dsimp only

theorem await_binding_delivery_core (s : Supervisor.State) (id : OriginId) (old : AwaitBinding s) :
    AwaitBinding (deliveryCore s id).state := by
  unfold deliveryCore
  repeat' first
    | exact old
    | exact await_binding_begin s _ _ _ old
    | (solve | apply await_binding_invalidate; exact await_binding_frame _ _ (await_binding_begin s _ _ _ old) rfl rfl)
    | split
    | dsimp only

theorem await_binding_offer_core (s : Supervisor.State) (candidate : Candidate) (old : AwaitBinding s) :
    AwaitBinding (offerCore s candidate).state := by
  unfold offerCore
  repeat' first | exact await_binding_frame s _ old rfl rfl | split | dsimp only

theorem await_binding_cut_core (s : Supervisor.State) (old : AwaitBinding s) : AwaitBinding (cutCore s).state := by
  unfold cutCore
  repeat' first | exact await_binding_frame s _ old rfl rfl | split | dsimp only

theorem await_binding_checkpoint_core (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint) (old : AwaitBinding s) :
    AwaitBinding (checkpointCore s token checkpoint).state := by
  unfold checkpointCore
  repeat' first | exact await_binding_frame s _ old rfl rfl | exact await_binding_candidate_fault s _ old | split | dsimp only

end LakeportSession.Supervisor.Driver
