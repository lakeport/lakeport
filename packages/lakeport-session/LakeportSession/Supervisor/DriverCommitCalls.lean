import LakeportSession.Supervisor.DriverCommitCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def CommitAbsent (result : Result) : Prop := ∀ id, .commitBegin id ∉ result.actions

theorem denied_commit_absent (s : State) (error : Error) : CommitAbsent (denied s error) := by intro id member; cases member
theorem unchanged_commit_absent (s : State) : CommitAbsent (unchanged s) := by intro id member; cases member
theorem publish_commit_absent (s : State) (result : Supervisor.Result) (nonce : Nat) (free : CommitFree result) :
    CommitAbsent (publish s result nonce) := publish_commit_free s result nonce free

theorem start_ack_commit_absent (s : State) (pub : Publication) (remount : Option Token) : CommitAbsent (startAck s pub remount) := by
  have safe := publish_commit_absent s (ackCore s.core pub) 0 (ack_commit_free s.core pub)
  simp only [startAck]
  repeat' first | exact safe | exact denied_commit_absent s .stale | exact unchanged_commit_absent s | dsimp only | split

theorem drain_commit_absent (s : State)  : CommitAbsent (startDrain s) := by
  have safe := publish_commit_absent s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 (prepare_commit_free s.core (.drainObserver s.core.binding s.profile.observerGrant) (by intros; simp))
  simp only [startDrain]
  repeat' first | exact safe | exact denied_commit_absent s .stale | exact unchanged_commit_absent s | dsimp only | split

theorem delivery_commit_absent (s : State) (id : OriginId) : CommitAbsent (startDelivery s id) := by
  have safe := publish_commit_absent s (deliveryCore s.core id) 0 (delivery_commit_free s.core id)
  simp only [startDelivery]
  repeat' first | exact safe | exact denied_commit_absent s .stale | exact unchanged_commit_absent s | dsimp only | split

theorem copy_commit_absent (s : State) (id : OriginId) : CommitAbsent (startCopy s id) := by
  have safe := publish_commit_absent s (requestCopy s.core id) 0 (prepare_commit_free s.core (.requestCopy id) (by intros; simp))
  simp only [startCopy]
  repeat' first | exact safe | exact denied_commit_absent s .stale | exact unchanged_commit_absent s | dsimp only | split

theorem reject_commit_absent (s : State) (token : Token) : CommitAbsent (rejectCall s token) := by
  have safe := publish_commit_absent s (Supervisor.prepare s.core (.rejected token)) 0 (prepare_commit_free s.core (.rejected token) (by intros; simp))
  simp only [rejectCall]
  repeat' first | exact safe | exact denied_commit_absent s .stale | exact unchanged_commit_absent s | dsimp only | split

theorem fail_copy_commit_absent (s : State) (token : Token) : CommitAbsent (failCopy s token) := by
  have safe := publish_commit_absent s (Supervisor.prepare s.core (.copyFailed token)) 0 (prepare_commit_free s.core (.copyFailed token) (by intros; simp))
  simp only [failCopy]
  repeat' first | exact safe | exact denied_commit_absent s .stale | exact unchanged_commit_absent s | dsimp only | split

theorem accept_commit_absent (s : State) (reply : Accepted) : CommitAbsent (acceptCall s reply) := by
  have safe := publish_commit_absent s (acceptCore s.core reply) 0 (accept_core_commit_free s.core reply)
  simp only [acceptCall]
  repeat' first | exact safe | exact denied_commit_absent s .stale | exact unchanged_commit_absent s | dsimp only | split

theorem remount_failure_commit_absent (s : State) (token : Token) (failure : RemountFailure) : CommitAbsent (firstRemountFailure s token failure) := by
  have safe := publish_commit_absent s (fault s.core) 0 (fault_no_commit s.core)
  simp only [firstRemountFailure]
  repeat' first | exact safe | exact denied_commit_absent s .stale | exact unchanged_commit_absent s | dsimp only | split

theorem retry_ack_commit_absent (s : State) : CommitAbsent (retryAck s) := by
  cases stored : s.retries.ack with
  | none => simp only [retryAck,stored]; exact denied_commit_absent s .wrongPhase
  | some previous =>
    have safe := publish_commit_absent s (ackCore s.core previous.publication) 0 (ack_commit_free s.core _)
    simp only [retryAck,stored]
    repeat' first | exact safe | exact denied_commit_absent s .stale | split | dsimp only

theorem resume_commit_absent (s : State) (key : RetryKey) : CommitAbsent (resume s key) := by
  simp only [resume]
  repeat' first | exact denied_commit_absent s .stale | exact unchanged_commit_absent s | split | dsimp only
end LakeportSession.Supervisor.Driver
