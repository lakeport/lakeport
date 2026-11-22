import LakeportSession.Supervisor.DriverAwaitContinuityCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Calls

theorem offer_core_retained_ack (s : Supervisor.State) (candidate : Candidate) : RetainedAck s (offerCore s candidate).state := by
  unfold offerCore
  repeat' first | (solve | exact retained_frame s _ rfl) | (solve | simp [RetainedAck,ok]) | split | dsimp only

theorem cut_core_retained_ack (s : Supervisor.State) : RetainedAck s (cutCore s).state := by
  unfold cutCore
  repeat' first | (solve | exact retained_frame s _ rfl) | (solve | simp [RetainedAck,ok]) | split | dsimp only

theorem checkpoint_core_retained_ack (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint) :
    RetainedAck s (checkpointCore s token checkpoint).state := by
  unfold checkpointCore
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | simp [RetainedAck,ok])
    | split
    | dsimp only

theorem presentation_failure_core_retained_ack (s : Supervisor.State) (pub : Publication) :
    RetainedAck s (presentationFailedCore s pub).state := by
  unfold presentationFailedCore
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | exact retained_fault s
    | exact retained_begin s .remount ByteArray.empty controlGrant (by decide)
    | split
    | dsimp only

theorem accept_core_retained_ack (s : Supervisor.State) (reply : Accepted) : RetainedAck s (acceptCore s reply).state := by
  unfold acceptCore
  split
  · exact retained_no_flight s _ rfl
  · exact retained_accepted s reply

theorem delivery_core_retained_ack (s : Supervisor.State) (id : OriginId) : RetainedAck s (deliveryCore s id).state := by
  unfold deliveryCore
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | exact retained_begin s .delivery _ _ (by decide)
    | (solve | exact retained_invalidate s _ (retained_delivery_map s _ id (retained_begin s .delivery _ _ (by decide))))
    | split
    | dsimp only

theorem prepare_nonhost_retained_ack (s : Supervisor.State) (message : Message)
    (notHost : ∀ pub, message ≠ .hostAck pub) (notRemounted : ∀ token, message ≠ .remounted token) :
    RetainedAck s (Supervisor.prepare s message).state := by
  intro flight pending purpose
  rcases prepare_ack_progress s message flight pending purpose with retained | host
  · exact retained
  · rcases host with ⟨pub,messageEq,rest⟩ | ⟨token,messageEq,rest⟩
    · exact False.elim (notHost pub messageEq)
    · exact False.elim (notRemounted token messageEq)

theorem admitted_retained_ack (s : Supervisor.State) (result : Supervisor.Result)
    (proposed : RetainedAck s result.state) : RetainedAck s (admitProposal s result).state := by
  unfold admitProposal
  dsimp only
  split
  · exact proposed
  · exact retained_fault s

theorem finish_retained_ack (s : Supervisor.State) (result : Supervisor.Result) (nonce : Nat)
    (proposed : RetainedAck s result.state) : RetainedAck s (finishCore s result nonce).state := by
  unfold finishCore
  dsimp only
  split
  · exact retained_frame s _ rfl
  · exact admitted_retained_ack s result proposed

theorem publish_retained_ack (s : State) (result : Supervisor.Result) (nonce : Nat)
    (proposed : RetainedAck s.core result.state) : RetainedAck s.core (publish s result nonce).state.core := by
  rw [publish_core]
  exact finish_retained_ack s.core result nonce proposed
end LakeportSession.Supervisor.Driver
