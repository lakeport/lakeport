import LakeportSession.Supervisor.DriverPendingDeliveryCalls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation
theorem receive_pending_delivery_frame (s : State) (message : External) : PendingDeliveryResultFrame s (receive s message) := by
  cases message with
  | input binding bytes =>
    have safe := pending_delivery_published s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) (0) (pending_delivery_prepare s.core _) (prepare_journal s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only
  | trapped token failure =>
    have safe := pending_delivery_published s (Supervisor.prepare s.core (.trapped token failure)) (0) (pending_delivery_prepare s.core _) (prepare_journal s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only
  | presentationFailed pub =>
    have safe := pending_delivery_published s (presentationFailedCore s.core pub) (0) (pending_delivery_presentation_failure_core s.core pub) (journal_presentation_failure_core s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only
  | remountPrepared token generation buffer =>
    have safe := pending_delivery_published s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) (0) (pending_delivery_prepare s.core _) (prepare_journal s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only
  | presented token commit count empty =>
    have safe := pending_delivery_published s (presentedReply s.core token commit count empty) (0) (pending_delivery_presented s.core token commit count empty) (journal_presented s.core _ _ _ _)
    simp only [receive]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only
  | copied copy =>
    have safe := pending_delivery_published s (copied s.core copy) (copy.token.nonce) (pending_delivery_copied s.core copy) (journal_copied s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only
  | completion binding origin principal payload =>
    have safe := pending_delivery_published s (Supervisor.prepare s.core (.completion binding origin principal payload)) (0) (pending_delivery_prepare s.core _) (prepare_journal s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only
  | observeHost binding idle transient =>
    have safe := pending_delivery_published s (Supervisor.prepare s.core (.observeHost binding idle transient)) (0) (pending_delivery_prepare s.core _) (prepare_journal s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only
  | composition binding node incarnation sequence started =>
    have safe := pending_delivery_published s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) (0) (pending_delivery_prepare s.core _) (prepare_journal s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only
  | dispatchUnknown binding origin =>
    have safe := pending_delivery_published s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) (0) (pending_delivery_prepare s.core _) (prepare_journal s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only
  | typedPlan bytes =>
    have safe := pending_delivery_published s (Supervisor.prepare s.core (.typedPlan bytes)) (0) (pending_delivery_prepare s.core _) (prepare_journal s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only
  | abortCandidate id =>
    have safe := pending_delivery_published s (reloadStep s.core (.abortCandidate id)) (0) (pending_delivery_reload s.core _) (journal_reload s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only
  | loaded token effects =>
    have safe := pending_delivery_published s (reloadStep s.core (.loaded token effects)) (0) (pending_delivery_reload s.core _) (journal_reload s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only
  | checkpoint token checkpoint =>
    have safe := pending_delivery_published s (checkpointCore s.core token checkpoint) (0) (pending_delivery_checkpoint_core s.core token checkpoint) (journal_checkpoint_core s.core _ _)
    simp only [receive]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only
  | activationAck token =>
    have safe := pending_delivery_published s (reloadStep s.core (.activationAck token)) (0) (pending_delivery_reload s.core _) (journal_reload s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only
  | offer candidate profile =>
    have safe := pending_delivery_published s (offerCore s.core candidate) (0) (pending_delivery_offer_core s.core candidate) (journal_offer_core s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only
  | validate token receipts dispositions commands buffer claim =>
    have safe := pending_delivery_published s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) (0) (pending_delivery_reload s.core _) (journal_reload s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only
  | rejected token => exact pending_delivery_reject s token
  | accepted reply => exact pending_delivery_accept s reply
  | hostAck pub => exact pending_delivery_start_ack s pub none
  | copyFailed token => exact pending_delivery_fail_copy s token
  | remountFailed token failure => exact pending_delivery_remount_failure s token failure
  | resume key => exact pending_delivery_resume s key
  | remounted token =>
    simp only [receive]
    repeat' first | exact pending_delivery_denied s _ | exact pending_delivery_start_ack s _ _ | split | dsimp only

theorem internal_pending_delivery_frame (s : State) (intent : Internal) : PendingDeliveryResultFrame s (executeInternal s intent) := by
  cases intent with
  | ack => exact pending_delivery_retry_ack s
  | drain => exact pending_delivery_drain s
  | delivery origin => exact pending_delivery_delivery s origin
  | copy origin => exact pending_delivery_start_copy s origin
  | cut id =>
    have safe := pending_delivery_published s (cutCore s.core) 0 (pending_delivery_cut_core s.core) (journal_cut_core s.core)
    simp only [executeInternal]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only
  | activate id buffer =>
    have safe := pending_delivery_published s (reloadStep s.core (.activate id buffer)) 0 (pending_delivery_reload s.core _) (journal_reload s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only
  | revertPending id =>
    have safe := pending_delivery_published s (reloadStep s.core (.revert id)) 0 (pending_delivery_reload s.core _) (journal_reload s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only
  | abandonCut id =>
    have safe := pending_delivery_published s (reloadStep s.core (.abortCandidate id)) 0 (pending_delivery_reload s.core _) (journal_reload s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only

/-- All actual event outcomes that retain a delivery-purpose Flight preserve
the owner/orphan/delivery channels; arbitrary completion arrivals remain allowed. -/
theorem event_pending_delivery_frame (s : State) (event : Event) : PendingDeliveryResultFrame s (eventStep s event) := by
  cases event with
  | external message => exact receive_pending_delivery_frame s message
  | internal intent => exact internal_pending_delivery_frame s intent

theorem event_delivery_live_if_pending (s : State) (event : Event) (flight : Flight) (origin : OriginId)
    (pending : (eventStep s event).state.core.flight = some flight) (purpose : flight.token.purpose = .delivery)
    (live : deliveryLive s.core origin = true) : deliveryLive (eventStep s event).state.core origin = true := by
  obtain ⟨owners,orphans,delivered⟩ := event_pending_delivery_frame s event flight pending purpose
  exact delivery_live_completion_growth s.core (eventStep s event).state.core origin owners orphans delivered
    (event_completions_grow s event) live
end LakeportSession.Supervisor.Driver
