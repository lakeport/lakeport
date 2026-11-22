import LakeportSession.Supervisor.DriverPublication
import LakeportSession.Supervisor.Acknowledgments
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Calls

theorem offer_core_await_progress (s : Supervisor.State) (candidate : Candidate) : AwaitProgress s (offerCore s candidate).state := by
  unfold offerCore
  repeat' first | (solve | exact Or.inl rfl) | split | dsimp only

theorem cut_core_await_progress (s : Supervisor.State) : AwaitProgress s (cutCore s).state := by
  unfold cutCore
  repeat' first | (solve | exact Or.inl rfl) | split | dsimp only

theorem checkpoint_core_await_progress (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint) :
    AwaitProgress s (checkpointCore s token checkpoint).state := by
  unfold checkpointCore
  repeat' first | (solve | exact Or.inl rfl) | (solve | exact Or.inr rfl) | split | dsimp only

theorem ack_core_await_progress (s : Supervisor.State) (pub : Publication) : AwaitProgress s (ackCore s pub).state := by
  unfold ackCore
  split
  · exact Or.inl rfl
  · exact await_begin s _ _ _

theorem presentation_failure_core_await_progress (s : Supervisor.State) (pub : Publication) :
    AwaitProgress s (presentationFailedCore s pub).state := by
  unfold presentationFailedCore
  repeat' first | (solve | exact Or.inl rfl) | exact await_fault s | exact await_begin s _ _ _ | split | dsimp only

theorem accept_core_await_progress (s : Supervisor.State) (reply : Accepted) : AwaitProgress s (acceptCore s reply).state := by
  unfold acceptCore
  split
  · exact Or.inr rfl
  · exact await_accepted s reply

theorem delivery_core_await_progress (s : Supervisor.State) (id : OriginId) : AwaitProgress s (deliveryCore s id).state := by
  unfold deliveryCore
  repeat' first
    | (solve | exact Or.inl rfl)
    | exact await_begin s _ _ _
    | (solve | exact await_invalidate s _ (await_delivery_map s _ id (await_begin s _ _ _)))
    | split
    | dsimp only

theorem admitted_await_progress (s : Supervisor.State) (result : Supervisor.Result)
    (proposed : AwaitProgress s result.state) : AwaitProgress s (admitProposal s result).state := by
  unfold admitProposal
  dsimp only
  split
  · exact proposed
  · exact await_fault s

theorem finish_await_progress (s : Supervisor.State) (result : Supervisor.Result) (nonce : Nat)
    (proposed : AwaitProgress s result.state) : AwaitProgress s (finishCore s result nonce).state := by
  unfold finishCore
  dsimp only
  split
  · exact Or.inl rfl
  · exact admitted_await_progress s result proposed

theorem publish_await_progress (s : State) (result : Supervisor.Result) (nonce : Nat)
    (proposed : AwaitProgress s.core result.state) : AwaitProgress s.core (publish s result nonce).state.core := by
  rw [publish_core]
  exact finish_await_progress s.core result nonce proposed
end LakeportSession.Supervisor.Driver
