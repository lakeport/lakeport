import LakeportSession.Supervisor.DriverReleaseCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def ReleaseAbsent (result : Result) : Prop := ∀ id, .releaseRecorded id ∉ result.actions

theorem denied_release_absent (s : State) (error : Error) : ReleaseAbsent (denied s error) := by intro id member; cases member
theorem unchanged_release_absent (s : State) : ReleaseAbsent (unchanged s) := by intro id member; cases member
theorem publish_release_absent (s : State) (result : Supervisor.Result) (nonce : Nat) (free : ReleaseFree result) :
    ReleaseAbsent (publish s result nonce) := publish_release_free s result nonce free

theorem start_ack_release_absent (s : State) (pub : Publication) (remount : Option Token) : ReleaseAbsent (startAck s pub remount) := by
  have safe := publish_release_absent s (ackCore s.core pub) 0 (ack_release_free s.core pub)
  simp only [startAck]
  repeat' first | exact safe | exact denied_release_absent s .stale | exact unchanged_release_absent s | dsimp only | split

theorem drain_release_absent (s : State)  : ReleaseAbsent (startDrain s) := by
  have safe := publish_release_absent s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 (prepare_release_free s.core (.drainObserver s.core.binding s.profile.observerGrant) (by intros; simp))
  simp only [startDrain]
  repeat' first | exact safe | exact denied_release_absent s .stale | exact unchanged_release_absent s | dsimp only | split

theorem delivery_release_absent (s : State) (id : OriginId) : ReleaseAbsent (startDelivery s id) := by
  have safe := publish_release_absent s (deliveryCore s.core id) 0 (delivery_release_free s.core id)
  simp only [startDelivery]
  repeat' first | exact safe | exact denied_release_absent s .stale | exact unchanged_release_absent s | dsimp only | split

theorem copy_release_absent (s : State) (id : OriginId) : ReleaseAbsent (startCopy s id) := by
  have safe := publish_release_absent s (requestCopy s.core id) 0 (prepare_release_free s.core (.requestCopy id) (by intros; simp))
  simp only [startCopy]
  repeat' first | exact safe | exact denied_release_absent s .stale | exact unchanged_release_absent s | dsimp only | split

theorem reject_release_absent (s : State) (token : Token) : ReleaseAbsent (rejectCall s token) := by
  have safe := publish_release_absent s (Supervisor.prepare s.core (.rejected token)) 0 (prepare_release_free s.core (.rejected token) (by intros; simp))
  simp only [rejectCall]
  repeat' first | exact safe | exact denied_release_absent s .stale | exact unchanged_release_absent s | dsimp only | split

theorem fail_copy_release_absent (s : State) (token : Token) : ReleaseAbsent (failCopy s token) := by
  have safe := publish_release_absent s (Supervisor.prepare s.core (.copyFailed token)) 0 (prepare_release_free s.core (.copyFailed token) (by intros; simp))
  simp only [failCopy]
  repeat' first | exact safe | exact denied_release_absent s .stale | exact unchanged_release_absent s | dsimp only | split

theorem accept_release_absent (s : State) (reply : Accepted) : ReleaseAbsent (acceptCall s reply) := by
  have safe := publish_release_absent s (acceptCore s.core reply) 0 (accept_core_release_free s.core reply)
  simp only [acceptCall]
  repeat' first | exact safe | exact denied_release_absent s .stale | exact unchanged_release_absent s | dsimp only | split

theorem remount_failure_release_absent (s : State) (token : Token) (failure : RemountFailure) : ReleaseAbsent (firstRemountFailure s token failure) := by
  have safe := publish_release_absent s (fault s.core) 0 (fault_no_release s.core)
  simp only [firstRemountFailure]
  repeat' first | exact safe | exact denied_release_absent s .stale | exact unchanged_release_absent s | dsimp only | split

theorem retry_ack_release_absent (s : State) : ReleaseAbsent (retryAck s) := by
  cases stored : s.retries.ack with
  | none => simp only [retryAck,stored]; exact denied_release_absent s .wrongPhase
  | some previous =>
    have safe := publish_release_absent s (ackCore s.core previous.publication) 0 (ack_release_free s.core _)
    simp only [retryAck,stored]
    repeat' first | exact safe | exact denied_release_absent s .stale | split | dsimp only

theorem resume_release_absent (s : State) (key : RetryKey) : ReleaseAbsent (resume s key) := by
  simp only [resume]
  repeat' first | exact denied_release_absent s .stale | exact unchanged_release_absent s | split | dsimp only
end LakeportSession.Supervisor.Driver
