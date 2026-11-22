import LakeportSession.Supervisor.DriverGrantSwitch
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation ActivationSafety

theorem seal_grant_outcome (before after : Supervisor.State) (reload : Reload)
    (checked : dispositionsOK before reload.candidate reload.dispositions = true)
    (reserve : SupervisorReserve before) (owners : after.owned = before.owned)
    (growth : TerminalGrowth before.broker after.broker)
    (decisions : reload.dispositions ⊆ after.dispositions)
    (grants : after.grants = reload.candidate.grants) (unpaused : paused after = false) :
    GrantCertificate after := by
  unfold GrantCertificate
  rw [retained_grants_serving after unpaused,grants]
  exact seal_open_grant_domain before after reload checked reserve.journal_plan.owner_nodup
    reserve.registered owners growth decisions

theorem seal_grant_certificate (s : Supervisor.State) (token : Token) (health : LocalPausedInv s)
    (domain : ValidatedDomain s) (reserve : SupervisorReserve s) (old : GrantCertificate s) :
    GrantCertificate (reloadStep s (.activationAck token)).state := by
  cases present : s.reload with
  | none => simp only [reloadStep,present]; exact old
  | some reload =>
    simp only [reloadStep,present]
    repeat' first | exact old | split | dsimp only
    rename_i allowed produced published
    have active : paused s = true := by simp_all [paused]
    have checked := domain reload present (Or.inr (by simp_all [paused]))
    have current := paused_candidate_grants s reload health present active
    obtain ⟨broker,accepted,rfl⟩ := published_state s produced _ published
    refine seal_grant_outcome s _ reload checked reserve ?_ ?_ ?_ ?_ ?_
    · rfl
    · have journal := (batch_embedding s.broker _ broker accepted).symm
      change TerminalGrowth s.broker broker
      rw [journal]
      exact terminal_growth_run s.broker _
    · exact fun _ member => List.mem_append_right _ member
    · exact current
    · rfl
end LakeportSession.Supervisor.Driver
