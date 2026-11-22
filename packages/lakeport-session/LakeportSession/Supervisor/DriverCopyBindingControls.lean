import LakeportSession.Supervisor.DriverCopyBindingPrepare
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem copy_binding_offer_core (s : Supervisor.State) (candidate : Candidate) (old : CopyCurrentBinding s) : CopyCurrentBinding (offerCore s candidate).state := by
  unfold offerCore
  repeat' first | exact copy_binding_frame s _ old rfl rfl | split | dsimp only

theorem copy_binding_cut_core (s : Supervisor.State)  (old : CopyCurrentBinding s) : CopyCurrentBinding (cutCore s).state := by
  unfold cutCore
  repeat' first | exact copy_binding_frame s _ old rfl rfl | split | dsimp only

theorem copy_binding_checkpoint_core (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint) (old : CopyCurrentBinding s) : CopyCurrentBinding (checkpointCore s token checkpoint).state := by
  unfold checkpointCore
  repeat' first | exact copy_binding_frame s _ old rfl rfl | split | dsimp only

theorem copy_binding_delivery_core (s : Supervisor.State) (origin : OriginId) (old : CopyCurrentBinding s) : CopyCurrentBinding (deliveryCore s origin).state := by
  unfold deliveryCore beginCall invalidateCut
  repeat' first | exact copy_binding_frame s _ old rfl rfl | split | dsimp only

theorem copy_binding_ack_core (s : Supervisor.State) (pub : Publication) (old : CopyCurrentBinding s) : CopyCurrentBinding (ackCore s pub).state := by
  unfold ackCore
  split
  · exact old
  · exact copy_binding_begin s _ _ _ old

theorem copy_binding_accept_core (s : Supervisor.State) (reply : Accepted) (old : CopyCurrentBinding s) : CopyCurrentBinding (acceptCore s reply).state := by
  unfold acceptCore
  split
  · exact old
  · exact copy_binding_accepted s reply old

theorem copy_binding_presentation_failure_core (s : Supervisor.State) (pub : Publication) (old : CopyCurrentBinding s) :
    CopyCurrentBinding (presentationFailedCore s pub).state := by
  unfold presentationFailedCore
  repeat' first | exact old | exact copy_binding_fault s | exact copy_binding_begin s _ _ _ old | split | dsimp only
end LakeportSession.Supervisor.Driver
