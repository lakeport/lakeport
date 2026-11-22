import LakeportSession.Supervisor.DriverPublication
import LakeportSession.Supervisor.SupervisorReservation
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation

theorem reserve_offer_core (s : Supervisor.State) (candidate : Candidate) (old : SupervisorReserve s) :
    SupervisorReserve (offerCore s candidate).state := by
  unfold offerCore
  repeat' first
    | exact reserve_frame s _ old rfl rfl rfl
    | (solve | exact reserve_control_flight s _ old _ rfl rfl rfl rfl (by rfl))
    | split
    | dsimp only

theorem reserve_cut_core (s : Supervisor.State) (old : SupervisorReserve s) : SupervisorReserve (cutCore s).state := by
  unfold cutCore
  repeat' first
    | exact reserve_frame s _ old rfl rfl rfl
    | (solve | exact reserve_control_flight s _ old _ rfl rfl rfl rfl (by rfl))
    | split
    | dsimp only

theorem reserve_checkpoint_core (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint) (old : SupervisorReserve s) :
    SupervisorReserve (checkpointCore s token checkpoint).state := by
  unfold checkpointCore
  repeat' first
    | exact reserve_frame s _ old rfl rfl rfl
    | exact reserve_candidate_fault s _ old
    | (solve | exact reserve_control_flight s _ old _ rfl rfl rfl rfl (by rfl))
    | split
    | dsimp only

theorem reserve_accept_core (s : Supervisor.State) (reply : Accepted) (old : SupervisorReserve s) :
    SupervisorReserve (acceptCore s reply).state := by
  unfold acceptCore
  split
  · exact reserve_candidate_fault s _ old
  · exact reserve_accepted s reply old

theorem reserve_ack_core (s : Supervisor.State) (pub : Publication) (old : SupervisorReserve s) :
    SupervisorReserve (ackCore s pub).state := by
  unfold ackCore
  split
  · exact old
  · exact reserve_begin s _ _ _ old

theorem reserve_presentation_failure_core (s : Supervisor.State) (pub : Publication) (old : SupervisorReserve s) :
    SupervisorReserve (presentationFailedCore s pub).state := by
  unfold presentationFailedCore
  repeat' first | exact old | exact reserve_fault s old | exact reserve_begin s _ _ _ old | split | dsimp only

theorem reserve_delivery_core (s : Supervisor.State) (id : OriginId) (old : SupervisorReserve s) :
    SupervisorReserve (deliveryCore s id).state := by
  unfold deliveryCore
  repeat' first
    | exact old
    | exact reserve_begin s _ _ _ old
    | (solve | apply reserve_invalidate; exact reserve_delivery_map _ id (reserve_begin s _ _ _ old))
    | split
    | dsimp only

theorem journal_offer_core (s : Supervisor.State) (candidate : Candidate) : Journal s (offerCore s candidate) := by
  unfold offerCore
  repeat' first | exact journal_frame s _ rfl rfl | split | dsimp only

theorem journal_cut_core (s : Supervisor.State) : Journal s (cutCore s) := by
  unfold cutCore
  repeat' first | exact journal_frame s _ rfl rfl | split | dsimp only

theorem journal_checkpoint_core (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint) :
    Journal s (checkpointCore s token checkpoint) := by
  unfold checkpointCore
  repeat' first | exact journal_frame s _ rfl rfl | split | dsimp only

theorem journal_accept_core (s : Supervisor.State) (reply : Accepted) : Journal s (acceptCore s reply) := by
  unfold acceptCore
  split
  · exact journal_frame s _ rfl rfl
  · exact journal_accepted s reply

theorem journal_ack_core (s : Supervisor.State) (pub : Publication) : Journal s (ackCore s pub) := by
  unfold ackCore
  split
  · exact journal_frame s _ rfl rfl
  · exact journal_begin s _ _ _

theorem journal_presentation_failure_core (s : Supervisor.State) (pub : Publication) : Journal s (presentationFailedCore s pub) := by
  unfold presentationFailedCore
  repeat' first | exact journal_frame s _ rfl rfl | exact journal_fault s | exact journal_begin s _ _ _ | split | dsimp only

theorem journal_delivery_core (s : Supervisor.State) (id : OriginId) : Journal s (deliveryCore s id) := by
  unfold deliveryCore
  repeat' first
    | exact journal_frame s _ rfl rfl
    | exact journal_begin s _ _ _
    | (solve | exact journal_invalidate s _ (journal_delivery_map s _ id (journal_begin s _ _ _)))
    | split
    | dsimp only

theorem admitted_driver_reserve (s : Supervisor.State) (result : Supervisor.Result)
    (old : SupervisorReserve s) (proposed : SupervisorReserve result.state) : SupervisorReserve (admitProposal s result).state := by
  unfold admitProposal
  dsimp only
  split
  · exact finalized_supervisor_reserve s result proposed
  · exact finalized_supervisor_reserve s _ (target_fault_supervisor_reserve s _ old)

theorem finish_reserve (s : Supervisor.State) (result : Supervisor.Result) (nonce : Nat)
    (old : SupervisorReserve s) (proposed : SupervisorReserve result.state) (journal : Journal s result) :
    SupervisorReserve (finishCore s result nonce).state := by
  unfold finishCore
  dsimp only
  split
  · exact old
  · have consistent := admitted_journal s result journal
    unfold Journal at consistent
    rw [←consistent]
    exact admitted_driver_reserve s result old proposed

theorem publish_reserve (s : State) (result : Supervisor.Result) (nonce : Nat)
    (old : SupervisorReserve s.core) (proposed : SupervisorReserve result.state) (journal : Journal s.core result) :
    SupervisorReserve (publish s result nonce).state.core := by
  rw [publish_core]
  exact finish_reserve s.core result nonce old proposed journal

end LakeportSession.Supervisor.Driver
