import LakeportSession.Supervisor.DriverGrantFrames
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation ActivationSafety

theorem domain_pending_unpaused (s : Supervisor.State) (flight : Flight) (health : LocalPausedInv s)
    (pending : s.flight = some flight)
    (domain : flight.token.purpose = .input ∨ flight.token.purpose = .delivery ∨ flight.token.purpose = .drainObserver) :
    paused s = false := by
  cases phase : paused s with
  | false => rfl
  | true =>
    obtain ⟨reload,cut,buffer,present,found,patch,candidate,old,owner,art,grants,copying,awaiting,barrier,flights⟩ := health phase
    have purpose := (flights flight pending).2
    rcases domain with input | delivery | observer <;> rw [purpose] at * <;> contradiction

theorem accepted_grant_outcome (s next : Supervisor.State) (flight : Flight) (reply : Accepted)
    (health : LocalPausedInv s) (old : GrantCertificate s)
    (registered : ownerIds s.owned ⊆ tableIds s.broker) (pending : s.flight = some flight)
    (domain : flight.token.purpose = .input ∨ flight.token.purpose = .delivery ∨ flight.token.purpose = .drainObserver)
    (checked : commandsOK s flight reply.commands = true)
    (owners : next.owned = s.owned ++ batchOwners s reply.presentation reply.commands)
    (journal : next.broker = LakeportSession.run s.broker
      (batchActions s reply.presentation reply.commands ++ deliveryActions flight.delivery reply.appCommit))
    (orphans : next.dispositions = s.dispositions) (grants : next.grants = s.grants)
    (unpaused : paused next = false) : GrantCertificate next := by
  have before := domain_pending_unpaused s flight health pending domain
  unfold GrantCertificate
  rw [retained_grants_serving next unpaused,grants]
  intro owner member opened notOrphan
  rw [owners] at member
  rcases List.mem_append.mp member with previous | fresh
  · have table := registered (List.mem_map.mpr ⟨owner,previous,rfl⟩)
    have growth : TerminalGrowth s.broker next.broker := by
      rw [journal]; exact terminal_growth_run s.broker _
    have authority : OpenGrantDomain s s.grants := by
      simpa only [GrantCertificate,retained_grants_serving s before] using old
    exact authority owner previous (open_origin_backward s next owner.origin growth table opened)
      (by simpa only [orphans] using notOrphan)
  · exact checked_batch_owner_grants s reply.presentation reply.commands flight checked owner fresh
theorem accepted_grant_certificate (s : Supervisor.State) (reply : Accepted)
    (health : LocalPausedInv s) (old : GrantCertificate s)
    (registered : ownerIds s.owned ⊆ tableIds s.broker) : GrantCertificate (acceptReply s reply).state := by
  unfold acceptReply
  repeat' first
    | (solve | exact old)
    | (solve | exact fault_grant_certificate s old registered)
    | split
    | dsimp only
  all_goals
    rename_i produced published
    obtain ⟨broker,accepted,rfl⟩ := published_state s produced _ published
    apply accepted_grant_outcome s _ _ reply health old registered
    · assumption
    · exact checked_domain_purpose _ (by assumption)
    · simp_all <;> simp [commandsOK]
    · rfl
    · exact (batch_embedding s.broker _ broker accepted).symm
    · rfl
    · rfl
    · first | exact accepted_phase_inactive s | exact retained_phase_inactive s (by assumption) | rfl

end LakeportSession.Supervisor.Driver
