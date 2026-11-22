import LakeportSession.Supervisor.DriverSlotResume
import LakeportSession.Supervisor.DriverRequestAuthority
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def SlotCopyFlight (s : State) : Prop :=
  ∀ retry, s.retries.copy = some retry → retry.status = .flying →
    ∃ copied, s.core.copying = some copied ∧ copied.token = retry.attempt ∧ copied.origin = retry.origin

theorem slot_copy_adopt_frame (s : State) (result : Supervisor.Result) (old : SlotCopyFlight s)
    (copying : result.state.copying = s.core.copying) : SlotCopyFlight (adoptCore s result) := by
  simp only [adoptCore]
  repeat' first
    | exact old
    | split
    | dsimp only
  all_goals intro retry stored flying
  all_goals first
    | (solve | cases stored)
    | (solve |
        obtain ⟨copied,held,token,origin⟩ := old retry (Option.filter_eq_some_iff.mp stored).1 flying
        exact ⟨copied,copying.trans held,token,origin⟩)

theorem admit_empty_directives (s : Supervisor.State) (raw : Supervisor.Result) (empty : raw.directives = []) :
    admitProposal s raw = withRetirements s raw := by
  have allowed := finalized_all_contexts s raw (by intro context; rw [empty]; rfl)
  unfold admitProposal
  exact if_pos (allowed (withRetirements s raw).state)

theorem finish_empty_copy_frame (s : Supervisor.State) (raw : Supervisor.Result) (nonce : Nat)
    (empty : raw.directives = []) (copying : raw.state.copying = s.copying) :
    (finishCore s raw nonce).state.copying = s.copying := by
  unfold finishCore
  dsimp only
  split
  · rfl
  · rw [admit_empty_directives s raw empty]
    exact copying

theorem publish_empty_copy_flight (s : State) (raw : Supervisor.Result) (nonce : Nat)
    (old : SlotCopyFlight s) (empty : raw.directives = []) (copying : raw.state.copying = s.core.copying) :
    SlotCopyFlight (publish s raw nonce).state :=
  slot_copy_adopt_frame s _ old (finish_empty_copy_frame s.core raw nonce empty copying)

theorem adopt_barred_empty (s : State) (result : Supervisor.Result)
    (ordinary : (result.error.isSome && result.error != some .appContractFault) = false)
    (barred : barredInstance result.state result.state.binding.instanceId = true) :
    (adoptCore s result).retries = {} := by
  simp only [adoptCore,ordinary,Bool.false_eq_true,ite_false,barred,Bool.or_true,ite_true]

theorem rejection_mapped_slot_flight (s next : State) (token : Token) (flight : Flight)
    (old : SlotFlight s) (pending : s.core.flight = some flight) (same : flight.token = token)
    (copyFlight : SlotCopyFlight next) :
    SlotFlight {next with retries := {next.retries with
      ack := s.retries.ack.map (fun r => if r.status == .flying && r.attempt == token then {r with status := afterRejection r.attemptsIssued s.profile.maxAckAttempts} else r),
      drain := s.retries.drain.map (fun r => if r.status == .flying && r.attempt == token then {r with status := afterRejection r.attemptsIssued s.profile.maxDrainAttempts} else r),
      delivery := s.retries.delivery.map (fun r => if r.status == .flying && r.attempt == token then {r with status := afterRejection r.attemptsIssued s.profile.maxDeliveryAttempts} else r)}} := by
  constructor
  · intro retry stored flying
    exact False.elim (rejection_map_ack_not_flying s token flight old pending same retry stored flying)
  · intro retry stored flying
    exact False.elim (rejection_map_drain_not_flying s token flight old pending same retry stored flying)
  · intro retry stored flying
    exact False.elim (rejection_map_delivery_not_flying s token flight old pending same retry stored flying)
  · exact copyFlight
end LakeportSession.Supervisor.Driver
