import LakeportSession.Supervisor.DriverPublication
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def CommitFree (result : Supervisor.Result) : Prop := ∀ id, .commitBegin id ∉ result.actions

theorem commit_free_nil (result : Supervisor.Result) (empty : result.actions = []) : CommitFree result := by
  intro id member
  rw [empty] at member
  cases member

theorem finish_commit_source (s : Supervisor.State) (result : Supervisor.Result) (nonce : Nat) (id : OriginId)
    (member : .commitBegin id ∈ (finishCore s result nonce).actions) : .commitBegin id ∈ result.actions := by
  unfold finishCore at member
  dsimp only at member
  split at member
  · cases member
  · rcases TargetPolicy.admitted_fields s result with good | bad
    · simpa only [good.1] using member
    · exact False.elim (fault_no_commit s id (by simpa only [bad.1] using member))

theorem publish_commit_free (s : State) (result : Supervisor.Result) (nonce : Nat) (free : CommitFree result) :
    ∀ id, .commitBegin id ∉ (publish s result nonce).actions := by
  intro id member
  exact free id (finish_commit_source s.core result nonce id member)

theorem prepare_commit_free (s : Supervisor.State) (message : Message)
    (notCopied : ∀ copy, message ≠ .copied copy) : CommitFree (Supervisor.prepare s message) := by
  intro id member
  obtain ⟨copy,equal⟩ := prepare_commit_message s message id member
  exact notCopied copy equal

theorem begin_commit_actions_empty (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) :
    (beginCall s purpose bytes grant).actions = [] := by
  unfold beginCall
  repeat' first | rfl | split | dsimp only

theorem offer_commit_free (s : Supervisor.State) (candidate : Candidate) : CommitFree (offerCore s candidate) := by
  apply commit_free_nil
  unfold offerCore
  repeat' first | rfl | split | dsimp only

theorem cut_commit_free (s : Supervisor.State) : CommitFree (cutCore s) := by
  apply commit_free_nil
  unfold cutCore
  repeat' first | rfl | split | dsimp only

theorem checkpoint_commit_free (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint) :
    CommitFree (checkpointCore s token checkpoint) := by
  apply commit_free_nil
  unfold checkpointCore
  repeat' first | rfl | split | dsimp only

theorem ack_commit_free (s : Supervisor.State) (pub : Publication) : CommitFree (ackCore s pub) := by
  apply commit_free_nil
  unfold ackCore
  split
  · rfl
  · exact begin_commit_actions_empty s _ _ _

theorem delivery_commit_free (s : Supervisor.State) (id : OriginId) : CommitFree (deliveryCore s id) := by
  apply commit_free_nil
  unfold deliveryCore
  repeat' first | rfl | exact begin_commit_actions_empty s _ _ _ | split | dsimp only

theorem accept_core_commit_free (s : Supervisor.State) (reply : Accepted) : CommitFree (acceptCore s reply) := by
  unfold acceptCore
  split
  · exact commit_free_nil _ rfl
  · exact accept_no_commit s reply

theorem presentation_failure_commit_free (s : Supervisor.State) (pub : Publication) : CommitFree (presentationFailedCore s pub) := by
  unfold presentationFailedCore
  repeat' first
    | exact fault_no_commit s
    | (solve | exact commit_free_nil _ rfl)
    | (solve | exact commit_free_nil _ (begin_commit_actions_empty s _ _ _))
    | split
    | dsimp only
end LakeportSession.Supervisor.Driver
