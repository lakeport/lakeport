import LakeportSession.Supervisor.DriverPendingOriginPrepare
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem pending_origin_offer_core (s : Supervisor.State) (candidate : Candidate) : PendingOrigin s (offerCore s candidate) := by
  simp only [offerCore]
  repeat' first | (solve | exact pending_origin_frame s _ rfl) | (solve | exact pending_origin_call s _ _ _ rfl rfl) | split

theorem pending_origin_cut_core (s : Supervisor.State) : PendingOrigin s (cutCore s) := by
  simp only [cutCore]
  repeat' first | (solve | exact pending_origin_frame s _ rfl) | (solve | exact pending_origin_call s _ _ _ rfl rfl) | split | dsimp only

theorem pending_origin_checkpoint_core (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint) :
    PendingOrigin s (checkpointCore s token checkpoint) := by
  simp only [checkpointCore]
  repeat' first
    | (solve | exact pending_origin_frame s _ rfl)
    | (solve | exact pending_origin_candidate_fault s _)
    | (solve | exact pending_origin_call s _ _ _ rfl rfl)
    | split
    | dsimp only

theorem pending_origin_ack_core (s : Supervisor.State) (publication : Publication) : PendingOrigin s (ackCore s publication) := by
  simp only [ackCore]
  split
  · exact pending_origin_frame s _ rfl
  · exact pending_origin_begin s _ _ _

theorem pending_origin_accept_core (s : Supervisor.State) (reply : Accepted) : PendingOrigin s (acceptCore s reply) := by
  simp only [acceptCore]
  split
  · exact pending_origin_candidate_fault s _
  · exact pending_origin_accepted s reply

theorem pending_origin_presentation_failure_core (s : Supervisor.State) (publication : Publication) :
    PendingOrigin s (presentationFailedCore s publication) := by
  simp only [presentationFailedCore]
  split
  · exact pending_origin_frame s _ rfl
  · split
    · exact pending_origin_fault s
    · exact pending_origin_begin s _ _ _

theorem pending_origin_delivery_core (s : Supervisor.State) (id : OriginId) : PendingOrigin s (deliveryCore s id) := by
  simp only [deliveryCore,beginCall,invalidateCut]
  repeat' first | (solve | exact pending_origin_frame s _ rfl) | (solve | exact pending_origin_call s _ _ _ rfl rfl) | split | dsimp only

def PendingResultOrigin (s : State) (result : Result) : Prop := PendingOrigin s.core (erase result)

theorem pending_origin_published (s : State) (result : Supervisor.Result) (nonce : Nat) (old : PendingOrigin s.core result) :
    PendingResultOrigin s (publish s result nonce) := publish_pending_origin s result nonce old

theorem pending_origin_denied (s : State) (error : Error) : PendingResultOrigin s (denied s error) :=
  pending_origin_frame s.core _ rfl

theorem pending_origin_unchanged (s : State) : PendingResultOrigin s (unchanged s) := pending_origin_frame s.core _ rfl
end LakeportSession.Supervisor.Driver
