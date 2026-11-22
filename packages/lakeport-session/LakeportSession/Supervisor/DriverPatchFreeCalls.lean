import LakeportSession.Supervisor.DriverPatchFreePrepare
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def PatchAbsent (result : Result) : Prop :=
  ∀ key : PatchKey, .patch key.binding key.presentation key.generation key.buffer key.nonce ∉ result.directives

theorem denied_patch_absent (s : State) (error : Error) : PatchAbsent (denied s error) := by intro key member; cases member
theorem unchanged_patch_absent (s : State) : PatchAbsent (unchanged s) := by intro key member; cases member

theorem publish_patch_absent (s : State) (result : Supervisor.Result) (nonce : Nat) (free : PatchFree result) :
    PatchAbsent (publish s result nonce) := publish_patch_free s result nonce free
theorem start_ack_patch_absent (s : State) (pub : Publication) (remount : Option Token) : PatchAbsent (startAck s pub remount) := by
  have safe := publish_patch_absent s (ackCore s.core pub) 0 (patch_free_ack_core s.core _)
  simp only [startAck]
  repeat' first | exact safe | exact denied_patch_absent s .stale | exact unchanged_patch_absent s | dsimp only | split

theorem retry_ack_patch_absent (s : State) : PatchAbsent (retryAck s) := by
  cases hp : s.retries.ack with
  | none => simp only [retryAck, hp]; exact denied_patch_absent s .wrongPhase
  | some previous =>
    have safe := publish_patch_absent s (ackCore s.core previous.publication) 0 (patch_free_ack_core s.core _)
    simp only [retryAck, hp]
    repeat' first | exact safe | exact denied_patch_absent s .stale | dsimp only | split

theorem drain_patch_absent (s : State) : PatchAbsent (startDrain s) := by
  have safe := publish_patch_absent s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 (by apply patch_free_prepare <;> intros <;> simp)
  simp only [startDrain]
  repeat' first | exact safe | exact denied_patch_absent s .stale | exact unchanged_patch_absent s | dsimp only | split

theorem delivery_patch_absent (s : State) (id : OriginId) : PatchAbsent (startDelivery s id) := by
  have safe := publish_patch_absent s (deliveryCore s.core id) 0 (patch_free_delivery_core s.core _)
  simp only [startDelivery]
  repeat' first | exact safe | exact denied_patch_absent s .stale | exact unchanged_patch_absent s | dsimp only | split

theorem copy_patch_absent (s : State) (id : OriginId) : PatchAbsent (startCopy s id) := by
  have safe := publish_patch_absent s (requestCopy s.core id) 0 (patch_free_request_copy s.core _)
  simp only [startCopy]
  repeat' first | exact safe | exact denied_patch_absent s .stale | exact unchanged_patch_absent s | dsimp only | split

theorem reject_patch_absent (s : State) (token : Token) : PatchAbsent (rejectCall s token) := by
  have safe := publish_patch_absent s (Supervisor.prepare s.core (.rejected token)) 0 (by apply patch_free_prepare <;> intros <;> simp)
  simp only [rejectCall]
  repeat' first | exact safe | exact denied_patch_absent s .stale | exact unchanged_patch_absent s | dsimp only | split

theorem fail_copy_patch_absent (s : State) (token : Token) : PatchAbsent (failCopy s token) := by
  have safe := publish_patch_absent s (Supervisor.prepare s.core (.copyFailed token)) 0 (by apply patch_free_prepare <;> intros <;> simp)
  simp only [failCopy]
  repeat' first | exact safe | exact denied_patch_absent s .stale | exact unchanged_patch_absent s | dsimp only | split

theorem resume_patch_absent (s : State) (key : RetryKey) : PatchAbsent (resume s key) := by
  simp only [resume]
  repeat' first | exact denied_patch_absent s .stale | exact unchanged_patch_absent s | dsimp only | split

theorem remount_failure_patch_absent (s : State) (token : Token) (failure : RemountFailure) : PatchAbsent (firstRemountFailure s token failure) := by
  have safe := publish_patch_absent s (fault s.core) 0 (patch_free_fault s.core)
  simp only [firstRemountFailure]
  repeat' first | exact safe | exact denied_patch_absent s .stale | exact unchanged_patch_absent s | dsimp only | split

end LakeportSession.Supervisor.Driver
