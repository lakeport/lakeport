import LakeportSession.Supervisor.DriverSlotAdministrative
import LakeportSession.Supervisor.DriverProfiles
import LakeportSession.Supervisor.DriverForeignEvents
import LakeportSession.Supervisor.DriverPausedStates
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety

theorem receive_slot_flight (s : State) (message : External) (old : SlotFlight s)
    (exclusive : Calls.Exclusive s.core) (foreign : ForeignPurpose s.core)
    (healthy : ProfileHealthy s) (health : LocalPausedInv s.core) : SlotFlight (receive s message).state := by
  cases message with
  | input binding bytes => exact receive_input_slot_flight s binding bytes old
  | rejected token => exact reject_call_slot_flight s token old health
  | accepted reply => exact accept_call_slot_flight s reply old exclusive
  | trapped token failure => exact receive_trapped_slot_flight s token failure old health exclusive foreign
  | presentationFailed publication => exact presentation_failure_slot_flight s publication old
  | remountPrepared token generation buffer => exact remount_prepared_slot_flight s token generation buffer old exclusive
  | hostAck publication => exact start_ack_slot_flight s publication none old
  | presented token commit count ready => exact receive_presented_slot_flight s token commit count ready old exclusive
  | copied copy => exact receive_copied_slot_flight s copy old exclusive
  | copyFailed token => exact fail_copy_slot_flight s token old exclusive
  | completion binding origin principal payload => exact receive_completion_slot_flight s binding origin principal payload old
  | observeHost binding idle transient => exact receive_observe_slot_flight s binding idle transient old
  | composition binding node incarnation sequence started => exact receive_composition_slot_flight s binding node incarnation sequence started old
  | dispatchUnknown binding origin => exact receive_unknown_slot_flight s binding origin old
  | remounted token =>
    simp only [receive]
    repeat' first | exact old | exact start_ack_slot_flight s _ _ old | split | dsimp only
  | remountFailed token failure => exact remount_failure_slot_flight s token failure old
  | resume key => exact resume_slot_flight s key old
  | typedPlan bytes => exact receive_typed_plan_slot_flight s bytes old
  | abortCandidate id => exact abort_publish_slot_flight s id old foreign healthy
  | offer candidate profile => exact receive_offer_slot_flight s candidate profile old
  | loaded token effects => exact loaded_publish_slot_flight s token effects old exclusive foreign healthy
  | checkpoint token checkpoint => exact checkpoint_publish_slot_flight s token checkpoint old exclusive
  | validate token receipts dispositions commands buffer claim => exact receive_validate_slot_flight s token receipts dispositions commands buffer claim old exclusive foreign healthy
  | activationAck token => exact activation_ack_publish_slot_flight s token old health

theorem internal_slot_flight (s : State) (intent : Internal) (old : SlotFlight s)
    (foreign : ForeignPurpose s.core) (healthy : ProfileHealthy s) (health : LocalPausedInv s.core) :
    SlotFlight (executeInternal s intent).state := by
  cases intent with
  | ack => exact retry_ack_slot_flight s old
  | drain => exact start_drain_slot_flight s old
  | delivery origin => exact start_delivery_slot_flight s origin old
  | copy origin => exact start_copy_slot_flight s origin old
  | cut id => exact internal_cut_slot_flight s id old
  | activate id buffer => exact internal_activate_slot_flight s id buffer old
  | revertPending id => exact internal_revert_slot_flight s id old health
  | abandonCut id => exact internal_abandon_slot_flight s id old foreign healthy

theorem event_slot_flight (s : State) (event : Event) (old : SlotFlight s)
    (exclusive : Calls.Exclusive s.core) (foreign : ForeignPurpose s.core)
    (healthy : ProfileHealthy s) (health : LocalPausedInv s.core) : SlotFlight (eventStep s event).state := by
  cases event with
  | external message => exact receive_slot_flight s message old exclusive foreign healthy health
  | internal intent => exact internal_slot_flight s intent old foreign healthy health

/-- Proof context only; no runtime field asserts any of these invariants. -/
structure SlotContext (s : State) : Prop where
  slots : SlotFlight s
  exclusive : Calls.Exclusive s.core
  foreign : ForeignPurpose s.core
  profile : ProfileHealthy s
  identity : CutIdentity s.core
  paused : LocalPausedInv s.core

theorem event_slot_context (s : State) (event : Event) (old : SlotContext s) : SlotContext (eventStep s event).state :=
  ⟨event_slot_flight s event old.slots old.exclusive old.foreign old.profile old.paused,
    event_exclusive s event old.exclusive,event_foreign s event old.foreign,event_profile s event old.profile,
    event_cut_identity s event old.identity,event_local_paused s event old.identity old.paused⟩

theorem trace_slot_context (s : State) (events : List Event) (old : SlotContext s) : SlotContext (trace s events) := by
  induction events generalizing s with
  | nil => exact old
  | cons event rest ih => exact ih _ (event_slot_context s event old)

/-- Every retained flying retry has the exact current pending call/copy token,
with its purpose and delivery/copy origin. This is one-way correspondence;
pending-authority-to-intent completeness is a separate obligation. -/
theorem boot_trace_slot_flight (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial) :
    SlotFlight (trace initial events) := by
  have seed : SlotContext initial :=
    ⟨boot_slot_flight binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial booted,
      boot_trace_exclusive binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
      boot_trace_foreign binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
      boot_profile_healthy binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial booted,
      boot_trace_cut_identity binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
      boot_trace_local_paused binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted⟩
  exact (trace_slot_context initial events seed).slots
end LakeportSession.Supervisor.Driver
