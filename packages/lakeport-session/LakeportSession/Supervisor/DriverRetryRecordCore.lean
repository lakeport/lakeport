import LakeportSession.Supervisor.DriverRetryRecords
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Exact entire projected record inheritance, including origin/count/status. -/
def ManagedRecordInherited (kind : ManagedRetryClass) (before after : State) : Prop :=
  ∀ retry, managedRetry after kind = some retry → managedRetry before kind = some retry

theorem managed_record_frame (kind : ManagedRetryClass) (before after : State)
    (same : managedRetry after kind = managedRetry before kind) : ManagedRecordInherited kind before after := by
  intro retry present
  exact same.symm.trans present

theorem managed_record_empty (kind : ManagedRetryClass) (before after : State)
    (empty : managedRetry after kind = none) : ManagedRecordInherited kind before after := by
  intro retry present
  rw [empty] at present
  cases present

theorem managed_mapped_filter_record {α : Type} (previous : Option α) (predicate : α → Bool)
    (project : α → ManagedRetryRecord) (retry : ManagedRetryRecord)
    (stored : (previous.filter predicate).map project = some retry) : previous.map project = some retry := by
  obtain ⟨original,filtered,same⟩ := Option.map_eq_some_iff.mp stored
  exact Option.map_eq_some_iff.mpr ⟨original,(Option.filter_eq_some_iff.mp filtered).1,same⟩

theorem managed_record_trans (kind : ManagedRetryClass) (a b c : State)
    (first : ManagedRecordInherited kind a b) (second : ManagedRecordInherited kind b c) : ManagedRecordInherited kind a c :=
  fun retry present => first retry (second retry present)

theorem adopt_managed_record (s : State) (result : Supervisor.Result) (kind : ManagedRetryClass) :
    ManagedRecordInherited kind s (adoptCore s result) := by
  intro retry present
  cases kind <;> simp only [managedRetry] at present ⊢
  all_goals simp only [adoptCore] at present
  all_goals repeat' first
    | exact present
    | (solve | cases present)
    | (solve | exact managed_mapped_filter_record _ _ _ retry present)
    | split at present
    | dsimp only at present

theorem publish_managed_record (s : State) (result : Supervisor.Result) (nonce : Nat) (kind : ManagedRetryClass) :
    ManagedRecordInherited kind s (publish s result nonce).state := adopt_managed_record s _ kind

theorem managed_record_after_frame (kind : ManagedRetryClass) (before middle after : State)
    (old : ManagedRecordInherited kind before middle) (same : managedRetry after kind = managedRetry middle kind) :
    ManagedRecordInherited kind before after :=
  managed_record_trans kind before middle after old (managed_record_frame kind middle after same)
end LakeportSession.Supervisor.Driver
