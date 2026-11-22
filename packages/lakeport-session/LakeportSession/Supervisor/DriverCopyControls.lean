import LakeportSession.Supervisor.DriverCopyCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation CopySafety

theorem copy_matches_offer_core (s : Supervisor.State) (candidate : Candidate) (old : CopyMatches s) :
    CopyMatches (offerCore s candidate).state := copy_matches_change_journal s _ old (copy_change_offer_core s candidate) (journal_offer_core s candidate)

theorem copy_matches_cut_core (s : Supervisor.State)  (old : CopyMatches s) :
    CopyMatches (cutCore s).state := copy_matches_change_journal s _ old (copy_change_cut_core s) (journal_cut_core s)

theorem copy_matches_checkpoint_core (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint) (old : CopyMatches s) :
    CopyMatches (checkpointCore s token checkpoint).state := copy_matches_change_journal s _ old (copy_change_checkpoint_core s token checkpoint) (journal_checkpoint_core s token checkpoint)

theorem copy_matches_ack_core (s : Supervisor.State) (pub : Publication) (old : CopyMatches s) :
    CopyMatches (ackCore s pub).state := copy_matches_change_journal s _ old (copy_change_ack_core s pub) (journal_ack_core s pub)

theorem copy_matches_accept_core (s : Supervisor.State) (reply : Accepted) (old : CopyMatches s) :
    CopyMatches (acceptCore s reply).state := copy_matches_change_journal s _ old (copy_change_accept_core s reply) (journal_accept_core s reply)

theorem copy_matches_presentation_failure_core (s : Supervisor.State) (pub : Publication) (old : CopyMatches s) :
    CopyMatches (presentationFailedCore s pub).state := copy_matches_change_journal s _ old (copy_change_presentation_failure_core s pub) (journal_presentation_failure_core s pub)

theorem copy_matches_delivery_core (s : Supervisor.State) (id : OriginId) (old : CopyMatches s) :
    CopyMatches (deliveryCore s id).state := copy_matches_change_journal s _ old (copy_change_delivery_core s id) (journal_delivery_core s id)

theorem copy_matches_request (s : Supervisor.State) (id : OriginId) (old : CopyMatches s) :
    CopyMatches (requestCopy s id).state := copy_matches_change_journal s _ old (copy_change_delta s _ (.requestCopy id) (delta_request s id)) (journal_request_copy s id)

theorem copy_matches_copied (s : Supervisor.State) (copy : Copy) (old : CopyMatches s) :
    CopyMatches (copied s copy).state := copy_matches_change_journal s _ old (copy_change_delta s _ (.copied copy) (delta_copied s (.copied copy) copy)) (journal_copied s copy)

theorem copy_matches_presented (s : Supervisor.State) (token : Token) (commit : PresentationCommitId) (count : Nat) (ready : Bool) (old : CopyMatches s) :
    CopyMatches (presentedReply s token commit count ready).state := copy_matches_change_journal s _ old (copy_change_delta s _ (.presented token commit count ready) (delta_presented s (.presented token commit count ready) token commit count ready)) (journal_presented s token commit count ready)

theorem admitted_copy_matches (s : Supervisor.State) (result : Supervisor.Result)
    (old : CopyMatches s) (proposed : CopyMatches result.state) : CopyMatches (admitProposal s result).state := by
  unfold admitProposal
  dsimp only
  split
  · exact proposed
  · exact copy_matches_fault s old

theorem finish_copy_matches (s : Supervisor.State) (result : Supervisor.Result) (nonce : Nat)
    (old : CopyMatches s) (proposed : CopyMatches result.state) (journal : Journal s result) :
    CopyMatches (finishCore s result nonce).state := by
  unfold finishCore
  dsimp only
  split
  · exact old
  · have consistent := admitted_journal s result journal
    unfold Journal at consistent
    rw [←consistent]
    exact admitted_copy_matches s result old proposed

theorem publish_copy_matches (s : State) (result : Supervisor.Result) (nonce : Nat)
    (old : CopyMatches s.core) (proposed : CopyMatches result.state) (journal : Journal s.core result) :
    CopyMatches (publish s result nonce).state.core := by
  rw [publish_core]
  exact finish_copy_matches s.core result nonce old proposed journal
end LakeportSession.Supervisor.Driver
