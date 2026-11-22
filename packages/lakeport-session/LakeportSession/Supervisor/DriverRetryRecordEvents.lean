import LakeportSession.Supervisor.DriverRetryRecordAccepted
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem receive_managed_record_other (s : State) (message : External) (kind : ManagedRetryClass)
    (notRejected : ∀ token, message ≠ .rejected token) (notResume : ∀ key, message ≠ .resume key)
    (notFailed : ∀ token, message ≠ .copyFailed token) : ManagedRecordInherited kind s (receive s message).state := by
  cases message with
  | input binding bytes =>
    have safe := publish_managed_record s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0 kind
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | rejected token => exact False.elim (notRejected token rfl)
  | accepted reply =>
    exact accept_managed_record s reply kind
  | trapped token failure =>
    have safe := publish_managed_record s (Supervisor.prepare s.core (.trapped token failure)) 0 kind
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | presentationFailed pub =>
    have safe := publish_managed_record s (presentationFailedCore s.core pub) 0 kind
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remountPrepared token generation buffer =>
    have safe := publish_managed_record s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0 kind
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | hostAck pub => exact start_ack_managed_record s pub none kind
  | presented token commit count empty =>
    have safe := publish_managed_record s (presentedReply s.core token commit count empty) 0 kind
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copied copy =>
    have safe := publish_managed_record s (copied s.core copy) copy.token.nonce kind
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copyFailed token =>
    exact False.elim (notFailed token rfl)
  | completion binding origin principal payload =>
    have safe := publish_managed_record s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0 kind
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | observeHost binding idle transient =>
    have safe := publish_managed_record s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0 kind
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := publish_managed_record s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0 kind
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := publish_managed_record s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0 kind
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remounted token =>
    simp only [receive]
    repeat' first | exact managed_record_frame kind s _ rfl | exact start_ack_managed_record s _ _ kind | split | dsimp only
  | remountFailed token failure =>
    exact remount_failure_managed_record s token failure kind
  | resume key => exact False.elim (notResume key rfl)
  | typedPlan bytes =>
    have safe := publish_managed_record s (Supervisor.prepare s.core (.typedPlan bytes)) 0 kind
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | abortCandidate id =>
    have safe := publish_managed_record s (reloadStep s.core (.abortCandidate id)) 0 kind
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | offer candidate profile =>
    have safe := publish_managed_record s (offerCore s.core candidate) 0 kind
    simp only [receive]
    repeat' first | exact managed_record_frame kind s _ rfl | exact safe | dsimp only | split
  | loaded token effects =>
    have safe := publish_managed_record s (reloadStep s.core (.loaded token effects)) 0 kind
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := publish_managed_record s (checkpointCore s.core token checkpoint) 0 kind
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact managed_record_frame kind s _ rfl
    | some reload =>
      have safe := publish_managed_record s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0 kind
      simp only [receive,hr]
      repeat' first | exact managed_record_frame kind s _ rfl | exact safe | dsimp only | split
  | activationAck token =>
    have safe := publish_managed_record s (reloadStep s.core (.activationAck token)) 0 kind
    simp only [receive]
    repeat' first | exact safe | dsimp only | split

/-- Proof-only classification of an already supplied internal intent. It does
not choose an origin, retry, or next event for the host. -/
def managedInternalClass : Internal → Option ManagedRetryClass
  | .drain => some .observer
  | .delivery _ => some .delivery
  | .copy _ => some .copy
  | .ack | .cut _ | .activate _ _ | .revertPending _ | .abandonCut _ => none

theorem internal_managed_record_other (s : State) (intent : Internal) (kind : ManagedRetryClass)
    (different : managedInternalClass intent ≠ some kind) : ManagedRecordInherited kind s (executeInternal s intent).state := by
  cases intent with
  | ack => exact retry_ack_managed_record s kind
  | drain => exact drain_managed_record_other s kind (by intro same; rw [same] at different; exact different rfl)
  | delivery origin => exact delivery_managed_record_other s origin kind (by intro same; rw [same] at different; exact different rfl)
  | copy origin => exact copy_managed_record_other s origin kind (by intro same; rw [same] at different; exact different rfl)
  | cut id =>
    have safe := publish_managed_record s (cutCore s.core) 0 kind
    simp only [executeInternal]
    repeat' first | exact safe | exact managed_record_frame kind s _ rfl | dsimp only | split
  | activate id buffer =>
    have safe := publish_managed_record s (reloadStep s.core (.activate id buffer)) 0 kind
    simp only [executeInternal]
    repeat' first | exact safe | exact managed_record_frame kind s _ rfl | dsimp only | split
  | revertPending id =>
    have safe := publish_managed_record s (reloadStep s.core (.revert id)) 0 kind
    simp only [executeInternal]
    repeat' first | exact safe | exact managed_record_frame kind s _ rfl | dsimp only | split
  | abandonCut id =>
    have safe := publish_managed_record s (reloadStep s.core (.abortCandidate id)) 0 kind
    simp only [executeInternal]
    repeat' first | exact safe | exact managed_record_frame kind s _ rfl | dsimp only | split

end LakeportSession.Supervisor.Driver
