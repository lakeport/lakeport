import LakeportSession.Supervisor.DriverPendingDeliveryPrepare
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem pending_delivery_offer_core (s : Supervisor.State) (candidate : Candidate) : PendingDeliveryFrame s (offerCore s candidate) := by
  simp only [offerCore]
  repeat' first | (solve | exact pending_delivery_fields s _ rfl rfl rfl) | (solve | exact pending_delivery_fields s _ rfl rfl rfl) | split

theorem pending_delivery_cut_core (s : Supervisor.State) : PendingDeliveryFrame s (cutCore s) := by
  simp only [cutCore]
  repeat' first | (solve | exact pending_delivery_fields s _ rfl rfl rfl) | (solve | exact pending_delivery_fields s _ rfl rfl rfl) | split | dsimp only

theorem pending_delivery_checkpoint_core (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint) :
    PendingDeliveryFrame s (checkpointCore s token checkpoint) := by
  simp only [checkpointCore]
  repeat' first
    | (solve | exact pending_delivery_fields s _ rfl rfl rfl)
    | (solve | exact pending_delivery_empty s _ rfl)
    | (solve | exact pending_delivery_fields s _ rfl rfl rfl)
    | split
    | dsimp only

theorem pending_delivery_ack_core (s : Supervisor.State) (publication : Publication) : PendingDeliveryFrame s (ackCore s publication) := by
  simp only [ackCore]
  split
  · exact pending_delivery_fields s _ rfl rfl rfl
  · exact pending_delivery_begin s _ _ _

theorem pending_delivery_accept_core (s : Supervisor.State) (reply : Accepted) : PendingDeliveryFrame s (acceptCore s reply) := by
  simp only [acceptCore]
  split
  · exact pending_delivery_empty s _ rfl
  · exact pending_delivery_accepted s reply

theorem pending_delivery_presentation_failure_core (s : Supervisor.State) (publication : Publication) :
    PendingDeliveryFrame s (presentationFailedCore s publication) := by
  simp only [presentationFailedCore]
  split
  · exact pending_delivery_fields s _ rfl rfl rfl
  · split
    · exact pending_delivery_fault s
    · exact pending_delivery_begin s _ _ _

theorem pending_delivery_delivery_core (s : Supervisor.State) (id : OriginId) : PendingDeliveryFrame s (deliveryCore s id) := by
  simp only [deliveryCore,beginCall,invalidateCut]
  repeat' first | (solve | exact pending_delivery_fields s _ rfl rfl rfl) | (solve | exact pending_delivery_fields s _ rfl rfl rfl) | split | dsimp only

def PendingDeliveryResultFrame (s : State) (result : Result) : Prop := PendingDeliveryFrame s.core (erase result)

theorem pending_delivery_published (s : State) (result : Supervisor.Result) (nonce : Nat)
    (frame : PendingDeliveryFrame s.core result) (journal : Reservation.Journal s.core result) :
    PendingDeliveryResultFrame s (publish s result nonce) := by
  unfold PendingDeliveryResultFrame
  change PendingDeliveryFrame s.core ⟨(publish s result nonce).state.core,(publish s result nonce).error,(publish s result nonce).directives,(publish s result nonce).actions⟩
  rw [publish_core]
  exact finish_pending_delivery_frame s.core result nonce frame journal

theorem pending_delivery_denied (s : State) (error : Error) : PendingDeliveryResultFrame s (denied s error) :=
  pending_delivery_fields s.core _ rfl rfl rfl

theorem pending_delivery_unchanged (s : State) : PendingDeliveryResultFrame s (unchanged s) := pending_delivery_fields s.core _ rfl rfl rfl
end LakeportSession.Supervisor.Driver
