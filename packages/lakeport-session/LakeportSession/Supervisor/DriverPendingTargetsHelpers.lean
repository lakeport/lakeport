import LakeportSession.Supervisor.DriverPendingTargetsCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem pending_plan_quiet_frame (s : Supervisor.State) (result : Supervisor.Result)
    (pending : result.state.flight = s.flight) (reload : result.state.reload = s.reload)
    (quarantines : quarantineIds result.directives = []) (retirements : retirementIds result.directives = []) :
    PendingAuthorityPlan s result := by
  apply pending_plan_frame s result pending
  · rw [retirement_same_reload s result.state reload,List.append_nil]
    exact quarantines
  · rw [retirement_same_reload s result.state reload,List.append_nil]
    exact retirements

theorem retirement_no_quarantine (s next : Supervisor.State) : quarantineIds (candidateRetirement s next) = [] := by
  cases retained : s.reload with
  | none => simp [candidateRetirement,retained,quarantineIds]
  | some reload =>
    simp only [candidateRetirement,retained]
    split <;> rfl

theorem retirement_excludes_other (s next : Supervisor.State) (reload : Reload) (target : Nat)
    (retained : s.reload = some reload) (different : target ≠ reload.candidate.instanceId) :
    target ∉ retirementIds (candidateRetirement s next) := by
  simp only [candidateRetirement,retained]
  split
  · simpa only [retirementIds,Directive.targetClass,List.filterMap_cons,List.filterMap_nil,List.mem_singleton] using different
  · exact List.not_mem_nil

theorem pending_plan_candidate_filter (s next : Supervisor.State) (reload : Reload)
    (retained : s.reload = some reload)
    (pending : next.flight = s.flight.filter (fun f => f.token.binding.instanceId != reload.candidate.instanceId)) :
    PendingAuthorityPlan s (ok next []) := by
  intro flight stored
  change next.flight = some flight at stored
  rw [pending] at stored
  have checked := Option.filter_eq_some_iff.mp stored
  refine Or.inr ⟨flight,checked.1,rfl,?_,?_⟩
  · change flight.token.binding.instanceId ∉ quarantineIds (candidateRetirement s next)
    rw [retirement_no_quarantine]
    exact List.not_mem_nil
  · exact retirement_excludes_other s next reload _ retained (bne_iff_ne.mp checked.2)

theorem pending_published_reload (s next : Supervisor.State) (actions : List Action)
    (published : publishActions s actions = some next) : next.reload = s.reload := by
  unfold publishActions at published
  cases found : batch s.broker actions with
  | none => simp only [found,Option.map_none] at published; cases published
  | some broker =>
    simp only [found,Option.map_some,Option.some.injEq] at published
    cases published
    rfl

theorem pending_plan_call (s next : Supervisor.State) (flight : Flight) (token : Token)
    (pending : next.flight = some flight) (same : flight.token = token) :
    PendingAuthorityPlan s (ok next [.call token]) := by
  apply pending_plan_issued s _ flight pending (.call token) List.mem_cons_self
  rw [same]
  rfl

theorem pending_plan_patch (s next : Supervisor.State) (flight : Flight) (binding : Binding)
    (commit : PresentationCommitId) (generation buffer nonce : Nat)
    (pending : next.flight = some flight) (same : flight.token.binding = binding) :
    PendingAuthorityPlan s (ok next [.patch binding commit generation buffer nonce]) := by
  apply pending_plan_issued s _ flight pending (.patch binding commit generation buffer nonce) List.mem_cons_self
  rw [same]
  rfl
end LakeportSession.Supervisor.Driver
