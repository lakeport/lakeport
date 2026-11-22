import LakeportSession.Supervisor.DriverCopyKeepFailure
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem inherited_flying_copy_record (s : State) (event : Event) (copy : Copy) (retry : OriginRetry)
    (before : s.core.copying = some copy) (pending : (eventStep s event).state.core.copying = some copy)
    (record : s.retries.copy = some retry) (attempt : retry.attempt = copy.token)
    (origin : retry.origin = copy.origin) (flying : retry.status = .flying)
    (oldBinding : CopyCurrentBinding s.core) (afterBinding : CopyCurrentBinding (eventStep s event).state.core)
    (afterLive : CopyTargetsLive (eventStep s event).state.core) (afterEligible : CopyEligible (eventStep s event).state.core) :
    (eventStep s event).state.retries.copy = some retry := by
  have current := afterBinding copy pending
  have binding : (eventStep s event).state.core.binding = s.core.binding := current.symm.trans (oldBinding copy before)
  have live := afterLive copy pending
  rw [current] at live
  have eligible : LakeportSession.eligible (eventStep s event).state.core.broker retry.origin = true := by
    rw [origin]
    exact afterEligible copy pending
  cases event with
  | external message =>
    cases message
    case copyFailed response =>
      exact fail_copy_record_kept_if_pending s response copy retry before record attempt pending binding live eligible
    case resume key => exact resume_flying_copy_record_kept s key retry record flying
    all_goals
      refine receive_copy_kept_other s _ ?_ ?_ retry record binding live eligible
      all_goals intros; simp
  | internal intent =>
    cases intent
    case copy origin => exact start_flying_copy_record_kept s origin retry record flying
    all_goals
      refine internal_copy_kept_other s _ ?_ retry record binding live eligible
      intro origin
      simp
end LakeportSession.Supervisor.Driver
