import LakeportSession.Supervisor.DriverCallAbsenceCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def CallAbsent (result : Result) : Prop := ∀ token, .call token ∉ result.directives

theorem denied_call_absent (s : State) (error : Error) : CallAbsent (denied s error) := by intro token member; cases member
theorem unchanged_call_absent (s : State) : CallAbsent (unchanged s) := by intro token member; cases member
theorem publish_call_absent (s : State) (result : Supervisor.Result) (nonce : Nat) (free : CallFree result) :
    CallAbsent (publish s result nonce) := publish_call_free s result nonce free

theorem copy_call_absent (s : State) (id : OriginId) : CallAbsent (startCopy s id) := by
  have safe := publish_call_absent s (requestCopy s.core id) 0 (no_call_from_empty _ (Calls.copy_request_no_calls s.core id))
  simp only [startCopy]
  repeat' first | exact safe | exact denied_call_absent s .stale | exact unchanged_call_absent s | dsimp only | split

theorem reject_call_absent (s : State) (token : Token) : CallAbsent (rejectCall s token) := by
  have safe := publish_call_absent s (Supervisor.prepare s.core (.rejected token)) 0 (call_free_rejected s.core token)
  simp only [rejectCall]
  repeat' first | exact safe | exact denied_call_absent s .stale | exact unchanged_call_absent s | dsimp only | split

theorem fail_copy_call_absent (s : State) (token : Token) : CallAbsent (failCopy s token) := by
  have safe := publish_call_absent s (Supervisor.prepare s.core (.copyFailed token)) 0 (call_free_copy_failed s.core token)
  simp only [failCopy]
  repeat' first | exact safe | exact denied_call_absent s .stale | exact unchanged_call_absent s | dsimp only | split

theorem accept_call_absent (s : State) (reply : Accepted) : CallAbsent (acceptCall s reply) := by
  have safe := publish_call_absent s (acceptCore s.core reply) 0 (call_free_accept_core s.core reply)
  simp only [acceptCall]
  repeat' first | exact safe | exact denied_call_absent s .stale | exact unchanged_call_absent s | dsimp only | split

theorem remount_failure_call_absent (s : State) (token : Token) (failure : RemountFailure) : CallAbsent (firstRemountFailure s token failure) := by
  have safe := publish_call_absent s (fault s.core) 0 (call_free_fault s.core)
  simp only [firstRemountFailure]
  repeat' first | exact safe | exact denied_call_absent s .stale | exact unchanged_call_absent s | dsimp only | split

theorem resume_call_absent (s : State) (key : RetryKey) : CallAbsent (resume s key) := by
  simp only [resume]
  repeat' first | exact denied_call_absent s .stale | exact unchanged_call_absent s | dsimp only | split

end LakeportSession.Supervisor.Driver
