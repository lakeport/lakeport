import LakeportSession.Supervisor.DriverPublication
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def ReleaseFree (result : Supervisor.Result) : Prop := ∀ id, .releaseRecorded id ∉ result.actions

theorem release_free_nil (result : Supervisor.Result) (empty : result.actions = []) : ReleaseFree result := by
  intro id member
  rw [empty] at member
  cases member

theorem finish_release_source (s : Supervisor.State) (result : Supervisor.Result) (nonce : Nat) (id : OriginId)
    (member : .releaseRecorded id ∈ (finishCore s result nonce).actions) : .releaseRecorded id ∈ result.actions := by
  unfold finishCore at member
  dsimp only at member
  split at member
  · cases member
  · rcases TargetPolicy.admitted_fields s result with good | bad
    · simpa only [good.1] using member
    · exact False.elim (fault_no_release s id (by simpa only [bad.1] using member))

theorem publish_release_free (s : State) (result : Supervisor.Result) (nonce : Nat) (free : ReleaseFree result) :
    ∀ id, .releaseRecorded id ∉ (publish s result nonce).actions := by
  intro id member
  exact free id (finish_release_source s.core result nonce id member)

theorem prepare_release_free (s : Supervisor.State) (message : Message)
    (notPresented : ∀ token commit count ready, message ≠ .presented token commit count ready) :
    ReleaseFree (Supervisor.prepare s message) := by
  intro id member
  obtain ⟨token,commit,count,ready,equal⟩ := prepare_release_message s message id member
  exact notPresented token commit count ready equal

theorem begin_actions_empty (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) :
    (beginCall s purpose bytes grant).actions = [] := by
  unfold beginCall
  repeat' first | rfl | split | dsimp only

theorem offer_release_free (s : Supervisor.State) (candidate : Candidate) : ReleaseFree (offerCore s candidate) := by
  apply release_free_nil
  unfold offerCore
  repeat' first | rfl | split | dsimp only

theorem cut_release_free (s : Supervisor.State) : ReleaseFree (cutCore s) := by
  apply release_free_nil
  unfold cutCore
  repeat' first | rfl | split | dsimp only

theorem checkpoint_release_free (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint) :
    ReleaseFree (checkpointCore s token checkpoint) := by
  apply release_free_nil
  unfold checkpointCore
  repeat' first | rfl | split | dsimp only

theorem ack_release_free (s : Supervisor.State) (pub : Publication) : ReleaseFree (ackCore s pub) := by
  apply release_free_nil
  unfold ackCore
  split
  · rfl
  · exact begin_actions_empty s _ _ _

theorem delivery_release_free (s : Supervisor.State) (id : OriginId) : ReleaseFree (deliveryCore s id) := by
  apply release_free_nil
  unfold deliveryCore
  repeat' first | rfl | exact begin_actions_empty s _ _ _ | split | dsimp only

theorem accept_core_release_free (s : Supervisor.State) (reply : Accepted) : ReleaseFree (acceptCore s reply) := by
  unfold acceptCore
  split
  · exact release_free_nil _ rfl
  · exact accept_no_release s reply

theorem presentation_failure_release_free (s : Supervisor.State) (pub : Publication) : ReleaseFree (presentationFailedCore s pub) := by
  unfold presentationFailedCore
  repeat' first
    | exact fault_no_release s
    | (solve | exact release_free_nil _ rfl)
    | (solve | exact release_free_nil _ (begin_actions_empty s _ _ _))
    | split
    | dsimp only
end LakeportSession.Supervisor.Driver
