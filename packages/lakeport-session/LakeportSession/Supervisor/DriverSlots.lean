import LakeportSession.Supervisor.DriverSlotRecovery
import LakeportSession.Supervisor.DriverTraces
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem slots_same_core_retries (s next : State) (old : SlotLive s)
    (core : next.core = s.core) (retries : next.retries = s.retries) : SlotLive next := by
  constructor
  · simpa only [core,retries] using old.ack
  · simpa only [core,retries] using old.delivery
  · simpa only [core,retries] using old.copy

theorem receive_slots_live (s : State) (message : External) (old : SlotLive s) : SlotLive (receive s message).state := by
  cases message with
  | input binding bytes =>
    have safe := publish_slots_live s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact slots_same_core_retries _ _ safe rfl rfl | dsimp only | split
  | rejected token =>
    exact rejected_slots_live s token old
  | accepted reply =>
    exact accepted_slots_live s reply old
  | trapped token failure =>
    have safe := publish_slots_live s (Supervisor.prepare s.core (.trapped token failure)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact slots_same_core_retries _ _ safe rfl rfl | dsimp only | split
  | presentationFailed pub =>
    have safe := publish_slots_live s (presentationFailedCore s.core pub) 0 old
    simp only [receive]
    repeat' first | exact safe | exact slots_same_core_retries _ _ safe rfl rfl | dsimp only | split
  | remountPrepared token generation buffer =>
    have safe := publish_slots_live s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact slots_same_core_retries _ _ safe rfl rfl | dsimp only | split
  | hostAck pub =>
    exact start_ack_slots_live s pub none old
  | presented token commit count empty =>
    have safe := publish_slots_live s (presentedReply s.core token commit count empty) 0 old
    simp only [receive]
    repeat' first | exact safe | exact slots_same_core_retries _ _ safe rfl rfl | dsimp only | split
  | copied copy =>
    have safe := publish_slots_live s (copied s.core copy) copy.token.nonce old
    simp only [receive]
    repeat' first | exact safe | exact slots_same_core_retries _ _ safe rfl rfl | dsimp only | split
  | copyFailed token =>
    exact copy_failure_slots_live s token old
  | completion binding origin principal payload =>
    have safe := publish_slots_live s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact slots_same_core_retries _ _ safe rfl rfl | dsimp only | split
  | observeHost binding idle transient =>
    have safe := publish_slots_live s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact slots_same_core_retries _ _ safe rfl rfl | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := publish_slots_live s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact slots_same_core_retries _ _ safe rfl rfl | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := publish_slots_live s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact slots_same_core_retries _ _ safe rfl rfl | dsimp only | split
  | remounted token =>
    simp only [receive]
    repeat' first | exact old | exact start_ack_slots_live s _ _ old | dsimp only | split
  | remountFailed token failure =>
    exact remount_failure_slots_live s token failure old
  | resume key =>
    exact resume_slots_live s key old
  | typedPlan bytes =>
    have safe := publish_slots_live s (Supervisor.prepare s.core (.typedPlan bytes)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact slots_same_core_retries _ _ safe rfl rfl | dsimp only | split
  | abortCandidate id =>
    have safe := publish_slots_live s (reloadStep s.core (.abortCandidate id)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact slots_same_core_retries _ _ safe rfl rfl | dsimp only | split
  | offer candidate profile =>
    have safe := publish_slots_live s (offerCore s.core candidate) 0 old
    simp only [receive]
    repeat' first | exact old | exact safe | exact slots_same_core_retries _ _ safe rfl rfl | dsimp only | split
  | loaded token effects =>
    have safe := publish_slots_live s (reloadStep s.core (.loaded token effects)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact slots_same_core_retries _ _ safe rfl rfl | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := publish_slots_live s (checkpointCore s.core token checkpoint) 0 old
    simp only [receive]
    repeat' first | exact safe | exact slots_same_core_retries _ _ safe rfl rfl | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact old
    | some reload =>
      have safe := publish_slots_live s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0 old
      simp only [receive,hr]
      repeat' first | exact old | exact safe | exact slots_same_core_retries _ _ safe rfl rfl | dsimp only | split
  | activationAck token =>
    have safe := publish_slots_live s (reloadStep s.core (.activationAck token)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact slots_same_core_retries _ _ safe rfl rfl | dsimp only | split

theorem internal_slots_live (s : State) (intent : Internal) (old : SlotLive s) : SlotLive (executeInternal s intent).state := by
  cases intent with
  | ack => exact retry_ack_slots_live s old
  | drain => exact drain_slots_live s old
  | delivery origin => exact delivery_slots_live s origin old
  | copy origin => exact copy_slots_live s origin old
  | cut id =>
    have safe := publish_slots_live s (cutCore s.core) 0 old
    simp only [executeInternal]
    repeat' first | exact safe | exact slots_same_core_retries _ _ safe rfl rfl | exact old | dsimp only | split
  | activate id buffer =>
    have safe := publish_slots_live s (reloadStep s.core (.activate id buffer)) 0 old
    simp only [executeInternal]
    repeat' first | exact safe | exact slots_same_core_retries _ _ safe rfl rfl | exact old | dsimp only | split
  | revertPending id =>
    have safe := publish_slots_live s (reloadStep s.core (.revert id)) 0 old
    simp only [executeInternal]
    repeat' first | exact safe | exact slots_same_core_retries _ _ safe rfl rfl | exact old | dsimp only | split
  | abandonCut id =>
    have safe := publish_slots_live s (reloadStep s.core (.abortCandidate id)) 0 old
    simp only [executeInternal]
    repeat' first | exact safe | exact slots_same_core_retries _ _ safe rfl rfl | exact old | dsimp only | split
theorem event_slots_live (s : State) (event : Event) (old : SlotLive s) :
    SlotLive (eventStep s event).state := by
  cases event with
  | external message => exact receive_slots_live s message old
  | internal intent => exact internal_slots_live s intent old

theorem trace_slots_live (s : State) (events : List Event) (old : SlotLive s) :
    SlotLive (trace s events) := by
  induction events generalizing s with
  | nil => exact old
  | cons event rest ih => exact ih _ (event_slots_live s event old)

theorem boot_trace_slots_live (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (s : State) (events : List Event)
    (admitted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok s) :
    SlotLive (trace s events) := by
  apply trace_slots_live
  unfold boot at admitted
  split at admitted
  · simp only [Except.ok.injEq] at admitted
    subst s
    exact empty_slots_live _ rfl
  · simp at admitted

end LakeportSession.Supervisor.Driver
