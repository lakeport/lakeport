import LakeportSession.Supervisor.DriverRetryCopyDelta
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def ManagedDelta (s : State) (kind : ManagedRetryClass) (event : Event) (retry : ManagedRetryRecord) : Prop :=
  managedRetry s kind = some retry ∨ ManagedBorn s kind event retry ∨
    (∃ token, ManagedRejectionSite kind token event ∧ ManagedRejected s kind token retry) ∨
    (∃ key, event = .external (.resume key) ∧ ManagedResumed s kind key retry) ∨ ManagedReissued s kind event retry

theorem managed_issue_delta (s : State) (kind : ManagedRetryClass) (event : Event) (retry : ManagedRetryRecord)
    (issued : managedRetry s kind = some retry ∨ ManagedBorn s kind event retry ∨ ManagedReissued s kind event retry) :
    ManagedDelta s kind event retry := by
  rcases issued with unchanged | born | reissued
  · exact Or.inl unchanged
  · exact Or.inr (Or.inl born)
  · exact Or.inr (Or.inr (Or.inr (Or.inr reissued)))

theorem managed_negative_delta (s : State) (kind : ManagedRetryClass) (event : Event) (retry : ManagedRetryRecord) (token : Token)
    (site : ManagedRejectionSite kind token event)
    (changed : managedRetry s kind = some retry ∨ ManagedRejected s kind token retry) : ManagedDelta s kind event retry := by
  rcases changed with unchanged | rejected
  · exact Or.inl unchanged
  · exact Or.inr (Or.inr (Or.inl ⟨token,site,rejected⟩))

theorem receive_managed_delta (s : State) (message : External) (kind : ManagedRetryClass) (retry : ManagedRetryRecord)
    (retained : managedRetry (receive s message).state kind = some retry) : ManagedDelta s kind (.external message) retry := by
  cases message
  case rejected token =>
    cases kind with
    | observer => exact managed_negative_delta s .observer _ retry token rfl (rejected_managed_record_delta s token .observer retry retained)
    | delivery => exact managed_negative_delta s .delivery _ retry token rfl (rejected_managed_record_delta s token .delivery retry retained)
    | copy => exact Or.inl (reject_copy_managed_record s token retry retained)
  case copyFailed token =>
    cases kind with
    | observer => exact Or.inl (fail_copy_managed_record_other s token .observer (by decide) retry retained)
    | delivery => exact Or.inl (fail_copy_managed_record_other s token .delivery (by decide) retry retained)
    | copy => exact managed_negative_delta s .copy _ retry token rfl (failed_copy_managed_record_delta s token .copy retry retained)
  case resume key =>
    rcases resumed_managed_record_delta s key kind retry retained with unchanged | resumed
    · exact Or.inl unchanged
    · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨key,rfl,resumed⟩)))
  all_goals
    apply Or.inl
    refine receive_managed_record_other s _ kind ?_ ?_ ?_ retry retained
    all_goals intros; simp

theorem internal_managed_delta (s : State) (intent : Internal) (kind : ManagedRetryClass) (retry : ManagedRetryRecord)
    (retained : managedRetry (executeInternal s intent).state kind = some retry) : ManagedDelta s kind (.internal intent) retry := by
  cases intent
  case drain =>
    cases kind with
    | observer => exact managed_issue_delta s .observer _ retry (observer_managed_record_delta s retry retained)
    | delivery => exact Or.inl (drain_managed_record_other s .delivery (by decide) retry retained)
    | copy => exact Or.inl (drain_managed_record_other s .copy (by decide) retry retained)
  case delivery origin =>
    cases kind with
    | observer => exact Or.inl (delivery_managed_record_other s origin .observer (by decide) retry retained)
    | delivery => exact managed_issue_delta s .delivery _ retry (delivery_managed_record_delta s origin retry retained)
    | copy => exact Or.inl (delivery_managed_record_other s origin .copy (by decide) retry retained)
  case copy origin =>
    cases kind with
    | observer => exact Or.inl (copy_managed_record_other s origin .observer (by decide) retry retained)
    | delivery => exact Or.inl (copy_managed_record_other s origin .delivery (by decide) retry retained)
    | copy => exact managed_issue_delta s .copy _ retry (copy_managed_record_delta s origin retry retained)
  all_goals
    apply Or.inl
    refine internal_managed_record_other s _ kind ?_ retry retained
    cases kind <;> simp [managedInternalClass]

/-- Exhaustive actual-step record delta. The predicate is derived from every
handler above, never provided as an oracle or stored in executable State. -/
theorem event_managed_delta (s : State) (event : Event) (kind : ManagedRetryClass) (retry : ManagedRetryRecord)
    (retained : managedRetry (eventStep s event).state kind = some retry) : ManagedDelta s kind event retry := by
  cases event with
  | external message => exact receive_managed_delta s message kind retry retained
  | internal intent => exact internal_managed_delta s intent kind retry retained
end LakeportSession.Supervisor.Driver
