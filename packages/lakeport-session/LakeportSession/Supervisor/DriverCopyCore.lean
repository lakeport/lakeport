import LakeportSession.Supervisor.DriverReservationCore
import LakeportSession.Supervisor.CopyInvariant
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation CopySafety

/-- Only coordinator-retained copy data or an actual successful frozen peek can
create a post-copy. Physical host copying is not asserted. -/
def CopyChange (before after : Supervisor.State) : Prop :=
  ∀ copy, after.copying = some copy → before.copying = some copy ∨ peek before.broker copy.origin = some copy.payload

theorem copy_change_frame (s next : Supervisor.State) (same : next.copying = s.copying) : CopyChange s next := by
  intro copy stored
  exact Or.inl (same.symm.trans stored)

theorem copy_change_clear (s next : Supervisor.State) (empty : next.copying = none) : CopyChange s next := by
  intro copy stored
  rw [empty] at stored
  cases stored

theorem copy_change_delta (s next : Supervisor.State) (message : Message) (delta : CopyDelta s message next) :
    CopyChange s next := by
  intro copy stored
  rcases delta copy stored with inherited | fresh
  · exact Or.inl inherited
  · exact Or.inr fresh.2

theorem copy_matches_change_journal (s : Supervisor.State) (result : Supervisor.Result)
    (old : CopyMatches s) (change : CopyChange s result.state) (journal : Journal s result) : CopyMatches result.state := by
  intro copy stored
  have known : lookup s.broker copy.origin = some copy.payload := by
    rcases change copy stored with inherited | copied
    · exact old copy inherited
    · exact peek_payload_lookup s.broker copy.origin copy.payload copied
  rw [journal]
  exact immutable_payload_trace s.broker result.actions copy.origin copy.payload known

theorem copy_matches_prepare (s : Supervisor.State) (message : Message) (old : CopyMatches s) :
    CopyMatches (Supervisor.prepare s message).state :=
  copy_matches_change_journal s _ old
    (copy_change_delta s _ message (prepare_copy_delta s message)) (prepare_journal s message)

theorem copy_matches_reload (s : Supervisor.State) (message : Message) (old : CopyMatches s) :
    CopyMatches (reloadStep s message).state :=
  copy_matches_change_journal s _ old
    (copy_change_delta s _ message (delta_reload s message message)) (journal_reload s message)

theorem copy_matches_fault (s : Supervisor.State) (old : CopyMatches s) : CopyMatches (fault s).state :=
  copy_matches_change_journal s _ old
    (copy_change_delta s _ (.typedPlan ByteArray.empty) (delta_fault s (.typedPlan ByteArray.empty))) (journal_fault s)

theorem copy_change_invalidate (s next : Supervisor.State) (old : CopyChange s next) : CopyChange s (invalidateCut next) := by
  unfold invalidateCut
  split <;> exact old

theorem copy_change_begin (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) :
    CopyChange s (beginCall s purpose bytes grant).state := by
  unfold beginCall
  repeat' first | (solve | exact copy_change_frame s _ rfl) | split | dsimp only

theorem copy_change_offer_core (s : Supervisor.State) (candidate : Candidate) : CopyChange s (offerCore s candidate).state := by
  unfold offerCore
  repeat' first | (solve | exact copy_change_frame s _ rfl) | split | dsimp only

theorem copy_change_cut_core (s : Supervisor.State) : CopyChange s (cutCore s).state := by
  unfold cutCore
  repeat' first | (solve | exact copy_change_frame s _ rfl) | split | dsimp only

theorem copy_change_checkpoint_core (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint) :
    CopyChange s (checkpointCore s token checkpoint).state := by
  unfold checkpointCore
  repeat' first | (solve | exact copy_change_frame s _ rfl) | split | dsimp only

theorem copy_change_ack_core (s : Supervisor.State) (pub : Publication) : CopyChange s (ackCore s pub).state := by
  unfold ackCore
  split
  · exact copy_change_frame s _ rfl
  · exact copy_change_begin s _ _ _

theorem copy_change_accept_core (s : Supervisor.State) (reply : Accepted) : CopyChange s (acceptCore s reply).state := by
  unfold acceptCore
  split
  · exact copy_change_frame s _ rfl
  · exact copy_change_delta s _ (.accepted reply) (delta_accepted s (.accepted reply) reply)

theorem copy_change_presentation_failure_core (s : Supervisor.State) (pub : Publication) :
    CopyChange s (presentationFailedCore s pub).state := by
  unfold presentationFailedCore
  repeat' first
    | (solve | exact copy_change_frame s _ rfl)
    | exact copy_change_begin s _ _ _
    | exact copy_change_delta s _ (.presentationFailed pub) (delta_fault s (.presentationFailed pub))
    | split
    | dsimp only

theorem copy_change_delivery_core (s : Supervisor.State) (id : OriginId) : CopyChange s (deliveryCore s id).state := by
  unfold deliveryCore
  repeat' first
    | (solve | exact copy_change_frame s _ rfl)
    | exact copy_change_begin s _ _ _
    | (solve | exact copy_change_invalidate s _ (copy_change_begin s _ _ _))
    | split
    | dsimp only
end LakeportSession.Supervisor.Driver
