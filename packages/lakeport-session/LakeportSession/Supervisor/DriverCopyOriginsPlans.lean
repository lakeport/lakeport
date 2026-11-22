import LakeportSession.Supervisor.DriverCopyOriginsCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open CopySafety

theorem copy_origin_request (s : Supervisor.State) (origin : OriginId) : CopyEmissionOrigin s (requestCopy s origin) := by
  unfold requestCopy
  repeat' first | exact copy_origin_frame s _ rfl | split | dsimp only
  intro copy pending
  simp only [ok,Option.some.injEq] at pending
  subst copy
  exact Or.inr List.mem_cons_self

theorem copy_origin_prepare (s : Supervisor.State) (message : Message) : CopyEmissionOrigin s (Supervisor.prepare s message) := by
  cases message
  case requestCopy origin => exact copy_origin_request s origin
  all_goals
    intro copy pending
    rcases prepare_copy_delta s _ copy pending with inherited | fresh
    · exact Or.inl inherited
    · cases fresh.1

theorem copy_origin_reload (s : Supervisor.State) (message : Message) : CopyEmissionOrigin s (reloadStep s message) :=
  copy_origin_delta_quiet s _ (delta_reload s (.typedPlan ByteArray.empty) message)

theorem copy_origin_fault (s : Supervisor.State) : CopyEmissionOrigin s (fault s) :=
  copy_origin_delta_quiet s _ (delta_fault s (.typedPlan ByteArray.empty))

theorem copy_origin_begin (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) :
    CopyEmissionOrigin s (beginCall s purpose bytes grant) :=
  copy_origin_delta_quiet s _ (delta_begin s (.typedPlan ByteArray.empty) purpose bytes grant)

theorem copy_origin_offer_core (s : Supervisor.State) (candidate : Candidate) : CopyEmissionOrigin s (offerCore s candidate) := by
  unfold offerCore
  repeat' first | exact copy_origin_frame s _ rfl | split | dsimp only

theorem copy_origin_cut_core (s : Supervisor.State) : CopyEmissionOrigin s (cutCore s) := by
  unfold cutCore
  repeat' first | exact copy_origin_frame s _ rfl | split | dsimp only

theorem copy_origin_checkpoint_core (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint) :
    CopyEmissionOrigin s (checkpointCore s token checkpoint) := by
  unfold checkpointCore
  repeat' first | exact copy_origin_frame s _ rfl | split | dsimp only

theorem copy_origin_ack_core (s : Supervisor.State) (pub : Publication) : CopyEmissionOrigin s (ackCore s pub) := by
  unfold ackCore
  split
  · exact copy_origin_frame s _ rfl
  · exact copy_origin_begin s _ _ _

theorem copy_origin_accept_core (s : Supervisor.State) (reply : Accepted) : CopyEmissionOrigin s (acceptCore s reply) := by
  unfold acceptCore
  split
  · exact copy_origin_frame s _ rfl
  · exact copy_origin_delta_quiet s _ (delta_accepted s (.typedPlan ByteArray.empty) reply)

theorem copy_origin_presentation_failure_core (s : Supervisor.State) (pub : Publication) :
    CopyEmissionOrigin s (presentationFailedCore s pub) := by
  unfold presentationFailedCore
  repeat' first
    | exact copy_origin_frame s _ rfl
    | exact copy_origin_begin s _ _ _
    | exact copy_origin_fault s
    | split
    | dsimp only

theorem copy_origin_delivery_core (s : Supervisor.State) (origin : OriginId) : CopyEmissionOrigin s (deliveryCore s origin) := by
  unfold deliveryCore beginCall invalidateCut
  repeat' first | exact copy_origin_frame s _ rfl | split | dsimp only

theorem copy_origin_presented (s : Supervisor.State) (token : Token) (commit : PresentationCommitId) (count : Nat) (empty : Bool) :
    CopyEmissionOrigin s (presentedReply s token commit count empty) :=
  copy_origin_delta_quiet s _ (delta_presented s (.typedPlan ByteArray.empty) token commit count empty)

theorem copy_origin_copied (s : Supervisor.State) (copy : Copy) : CopyEmissionOrigin s (copied s copy) :=
  copy_origin_delta_quiet s _ (delta_copied s (.typedPlan ByteArray.empty) copy)
end LakeportSession.Supervisor.Driver
