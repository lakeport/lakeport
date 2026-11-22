import LakeportSession.Supervisor.DriverCopyKeepEvents
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem fail_copy_core_frame (s : State) (token : Token) :
    (failCopy s token).state.core = (publish s (Supervisor.prepare s.core (.copyFailed token))).state.core := by
  simp only [failCopy]
  repeat' first | rfl | split | dsimp only

theorem fail_matching_copy_empty (s : State) (copy : Copy) (retry : OriginRetry)
    (before : s.core.copying = some copy) (attempt : retry.attempt = copy.token) :
    (failCopy s retry.attempt).state.core.copying = none := by
  have matched : s.core.copying.any (fun actual => actual.token == retry.attempt) = true := by
    rw [before,attempt]
    simp only [Option.any_some,beq_self_eq_true]
  have raw : Supervisor.prepare s.core (.copyFailed retry.attempt) = ok {s.core with copying := none} [] := by
    simp only [Supervisor.prepare,matched,ite_true]
  rw [fail_copy_core_frame,raw,publish_core]
  exact (finish_empty_slot_fields s.core (ok {s.core with copying := none} []) 0 rfl rfl).2

theorem fail_other_copy_kept (s : State) (response : Token) (retry : OriginRetry)
    (record : s.retries.copy = some retry) (different : response ≠ retry.attempt)
    (binding : (failCopy s response).state.core.binding = s.core.binding)
    (live : barredInstance (failCopy s response).state.core (failCopy s response).state.core.binding.instanceId = false)
    (eligible : LakeportSession.eligible (failCopy s response).state.core.broker retry.origin = true) :
    (failCopy s response).state.retries.copy = some retry := by
  have noMatch : (retry.attempt != response) = true := bne_iff_ne.mpr (Ne.symm different)
  simp only [failCopy] at binding live eligible ⊢
  split
  · rename_i failed
    simp only [ite_eq_left failed] at binding live eligible
    exact publish_copy_kept_under_view s _ 0 retry record binding live eligible
  · rename_i failed
    simp only [ite_eq_right failed,record,noMatch,Bool.or_true,ite_true] at binding live eligible ⊢
    exact publish_copy_kept_under_view s _ 0 retry record binding live eligible

theorem fail_copy_record_kept_if_pending (s : State) (response : Token) (copy : Copy) (retry : OriginRetry)
    (before : s.core.copying = some copy) (record : s.retries.copy = some retry) (attempt : retry.attempt = copy.token)
    (pending : (failCopy s response).state.core.copying = some copy)
    (binding : (failCopy s response).state.core.binding = s.core.binding)
    (live : barredInstance (failCopy s response).state.core (failCopy s response).state.core.binding.instanceId = false)
    (eligible : LakeportSession.eligible (failCopy s response).state.core.broker retry.origin = true) :
    (failCopy s response).state.retries.copy = some retry := by
  by_cases same : response = retry.attempt
  · subst response
    rw [fail_matching_copy_empty s copy retry before attempt] at pending
    cases pending
  · exact fail_other_copy_kept s response retry record same binding live eligible
end LakeportSession.Supervisor.Driver
