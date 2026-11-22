import LakeportSession.Supervisor.DriverGrantAdministrative
import LakeportSession.Supervisor.DriverReservations
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation ActivationSafety

structure GrantContext (s : State) : Prop where
  profile : ProfileHealthy s
  identity : CutIdentity s.core
  paused : LocalPausedInv s.core
  domain : ValidatedDomain s.core
  reserve : SupervisorReserve s.core
  certificate : GrantCertificate s.core

theorem resume_grants (s : State) (key : RetryKey) (context : GrantContext s) :
    GrantCertificate (resume s key).state.core := by
  unfold resume
  split
  · exact context.certificate
  · cases key <;> exact context.certificate

theorem remount_failure_grants (s : State) (token : Token) (failure : RemountFailure) (context : GrantContext s) :
    GrantCertificate (firstRemountFailure s token failure).state.core := by
  have published := publish_grant_certificate s (fault s.core) 0 context.certificate context.reserve.registered (fault_grant_certificate s.core context.certificate context.reserve.registered) (journal_fault s.core)
  simp only [firstRemountFailure]
  repeat' first | exact context.certificate | exact published | split | dsimp only
theorem start_ack_grants (s : State) (pub : Publication) (remount : Option Token) (context : GrantContext s) : GrantCertificate (startAck s pub remount).state.core := by
  have safe := publish_grant_certificate s (ackCore s.core pub) 0 context.certificate context.reserve.registered (ack_core_grant_certificate s.core _ context.certificate) (by apply journal_ack_core)
  simp only [startAck]
  repeat' first | exact safe | exact context.certificate | exact context.certificate | dsimp only | split

theorem retry_ack_grants (s : State) (context : GrantContext s) : GrantCertificate (retryAck s).state.core := by
  cases hp : s.retries.ack with
  | none => simp only [retryAck, hp]; exact context.certificate
  | some previous =>
    have safe := publish_grant_certificate s (ackCore s.core previous.publication) 0 context.certificate context.reserve.registered (ack_core_grant_certificate s.core _ context.certificate) (by apply journal_ack_core)
    simp only [retryAck, hp]
    repeat' first | exact safe | exact context.certificate | dsimp only | split

theorem drain_grants (s : State) (context : GrantContext s) : GrantCertificate (startDrain s).state.core := by
  have safe := publish_grant_certificate s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 context.certificate context.reserve.registered (observer_grant_certificate s.core _ _ context.certificate) (by apply prepare_journal)
  simp only [startDrain]
  repeat' first | exact safe | exact context.certificate | exact context.certificate | dsimp only | split

theorem delivery_grants (s : State) (id : OriginId) (context : GrantContext s) : GrantCertificate (startDelivery s id).state.core := by
  have safe := publish_grant_certificate s (deliveryCore s.core id) 0 context.certificate context.reserve.registered (delivery_core_grant_certificate s.core _ context.certificate) (by apply journal_delivery_core)
  simp only [startDelivery]
  repeat' first | exact safe | exact context.certificate | exact context.certificate | dsimp only | split

theorem copy_grants (s : State) (id : OriginId) (context : GrantContext s) : GrantCertificate (startCopy s id).state.core := by
  have safe := publish_grant_certificate s (requestCopy s.core id) 0 context.certificate context.reserve.registered (request_copy_grant_certificate s.core _ context.certificate) (by apply journal_request_copy)
  simp only [startCopy]
  repeat' first | exact safe | exact context.certificate | exact context.certificate | dsimp only | split

theorem reject_grants (s : State) (token : Token) (context : GrantContext s) : GrantCertificate (rejectCall s token).state.core := by
  have safe := publish_grant_certificate s (Supervisor.prepare s.core (.rejected token)) 0 context.certificate context.reserve.registered (rejected_grant_certificate s _ context.profile context.paused context.certificate) (by apply prepare_journal)
  simp only [rejectCall]
  repeat' first | exact safe | exact context.certificate | exact context.certificate | dsimp only | split

theorem fail_copy_grants (s : State) (token : Token) (context : GrantContext s) : GrantCertificate (failCopy s token).state.core := by
  have safe := publish_grant_certificate s (Supervisor.prepare s.core (.copyFailed token)) 0 context.certificate context.reserve.registered (copy_failed_grant_certificate s.core _ context.certificate) (by apply prepare_journal)
  simp only [failCopy]
  repeat' first | exact safe | exact context.certificate | exact context.certificate | dsimp only | split

theorem accept_grants (s : State) (reply : Accepted) (context : GrantContext s) : GrantCertificate (acceptCall s reply).state.core := by
  have safe := publish_grant_certificate s (acceptCore s.core reply) 0 context.certificate context.reserve.registered (accept_core_grant_certificate s.core _ context.paused context.certificate context.reserve.registered) (by apply journal_accept_core)
  simp only [acceptCall]
  repeat' first | exact safe | exact context.certificate | exact context.certificate | dsimp only | split

theorem receive_grants (s : State) (message : External) (context : GrantContext s) : GrantCertificate (receive s message).state.core := by
  cases message with
  | input binding bytes =>
    have safe := publish_grant_certificate s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0 context.certificate context.reserve.registered (input_grant_certificate s.core _ _ _ context.certificate) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | rejected token =>
    exact reject_grants s token context
  | accepted reply =>
    exact accept_grants s reply context
  | trapped token failure =>
    have safe := publish_grant_certificate s (Supervisor.prepare s.core (.trapped token failure)) 0 context.certificate context.reserve.registered (trapped_grant_certificate s _ _ context.profile context.paused context.certificate context.reserve.registered) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | presentationFailed pub =>
    have safe := publish_grant_certificate s (presentationFailedCore s.core pub) 0 context.certificate context.reserve.registered (by apply presentation_failure_core_grant_certificate; exact context.certificate; exact context.reserve.registered) (by apply journal_presentation_failure_core)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remountPrepared token generation buffer =>
    have safe := publish_grant_certificate s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0 context.certificate context.reserve.registered (remount_prepared_grant_certificate s.core _ _ _ context.certificate context.reserve.registered) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | hostAck pub =>
    exact start_ack_grants s pub none context
  | presented token commit count empty =>
    have safe := publish_grant_certificate s (presentedReply s.core token commit count empty) 0 context.certificate context.reserve.registered (by apply presented_grant_certificate; exact context.certificate; exact context.reserve.registered) (by apply journal_presented)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copied copy =>
    have safe := publish_grant_certificate s (copied s.core copy) copy.token.nonce context.certificate context.reserve.registered (by apply copied_grant_certificate; exact context.certificate; exact context.reserve.registered) (by apply journal_copied)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copyFailed token =>
    exact fail_copy_grants s token context
  | completion binding origin principal payload =>
    have safe := publish_grant_certificate s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0 context.certificate context.reserve.registered (completion_input_grant_certificate s.core _ _ _ _ context.certificate context.reserve.registered) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | observeHost binding idle transient =>
    have safe := publish_grant_certificate s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0 context.certificate context.reserve.registered (observe_host_grant_certificate s.core _ _ _ context.certificate) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := publish_grant_certificate s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0 context.certificate context.reserve.registered (composition_grant_certificate s.core _ _ _ _ _ context.certificate) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := publish_grant_certificate s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0 context.certificate context.reserve.registered (dispatch_unknown_grant_certificate s.core _ _ context.certificate context.reserve.registered) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remounted token =>
    simp only [receive]
    repeat' first | exact context.certificate | exact start_ack_grants s _ _ context | dsimp only | split
  | remountFailed token failure =>
    exact remount_failure_grants s token failure context
  | resume key =>
    exact resume_grants s key context
  | typedPlan bytes =>
    have safe := publish_grant_certificate s (Supervisor.prepare s.core (.typedPlan bytes)) 0 context.certificate context.reserve.registered (context.certificate) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | abortCandidate id =>
    have safe := publish_grant_certificate s (reloadStep s.core (.abortCandidate id)) 0 context.certificate context.reserve.registered (by apply reload_grant_certificate; exact context.profile; exact context.paused; exact context.domain; exact context.reserve; exact context.certificate) (by apply journal_reload)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | offer candidate profile =>
    have safe := publish_grant_certificate s (offerCore s.core candidate) 0 context.certificate context.reserve.registered (by apply offer_core_grant_certificate; exact context.certificate) (by apply journal_offer_core)
    simp only [receive]
    repeat' first | exact context.certificate | exact safe | dsimp only | split
  | loaded token effects =>
    have safe := publish_grant_certificate s (reloadStep s.core (.loaded token effects)) 0 context.certificate context.reserve.registered (by apply reload_grant_certificate; exact context.profile; exact context.paused; exact context.domain; exact context.reserve; exact context.certificate) (by apply journal_reload)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := publish_grant_certificate s (checkpointCore s.core token checkpoint) 0 context.certificate context.reserve.registered (by apply checkpoint_core_grant_certificate; exact context.paused; exact context.certificate) (by apply journal_checkpoint_core)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact context.certificate
    | some reload =>
      have safe := publish_grant_certificate s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0 context.certificate context.reserve.registered (by apply reload_grant_certificate; exact context.profile; exact context.paused; exact context.domain; exact context.reserve; exact context.certificate) (by apply journal_reload)
      simp only [receive,hr]
      repeat' first | exact context.certificate | exact safe | dsimp only | split
  | activationAck token =>
    have safe := publish_grant_certificate s (reloadStep s.core (.activationAck token)) 0 context.certificate context.reserve.registered (by apply reload_grant_certificate; exact context.profile; exact context.paused; exact context.domain; exact context.reserve; exact context.certificate) (by apply journal_reload)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split

theorem internal_grants (s : State) (intent : Internal) (context : GrantContext s) : GrantCertificate (executeInternal s intent).state.core := by
  cases intent with
  | ack => exact retry_ack_grants s context
  | drain => exact drain_grants s context
  | delivery origin => exact delivery_grants s origin context
  | copy origin => exact copy_grants s origin context
  | cut id =>
    have safe := publish_grant_certificate s (cutCore s.core) 0 context.certificate context.reserve.registered (by apply cut_core_grant_certificate; exact context.certificate) (by apply journal_cut_core)
    simp only [executeInternal]
    repeat' first | exact safe | exact context.certificate | dsimp only | split
  | activate id buffer =>
    have safe := publish_grant_certificate s (reloadStep s.core (.activate id buffer)) 0 context.certificate context.reserve.registered (by apply reload_grant_certificate; exact context.profile; exact context.paused; exact context.domain; exact context.reserve; exact context.certificate) (by apply journal_reload)
    simp only [executeInternal]
    repeat' first | exact safe | exact context.certificate | dsimp only | split
  | revertPending id =>
    have safe := publish_grant_certificate s (reloadStep s.core (.revert id)) 0 context.certificate context.reserve.registered (by apply reload_grant_certificate; exact context.profile; exact context.paused; exact context.domain; exact context.reserve; exact context.certificate) (by apply journal_reload)
    simp only [executeInternal]
    repeat' first | exact safe | exact context.certificate | dsimp only | split
  | abandonCut id =>
    have safe := publish_grant_certificate s (reloadStep s.core (.abortCandidate id)) 0 context.certificate context.reserve.registered (by apply reload_grant_certificate; exact context.profile; exact context.paused; exact context.domain; exact context.reserve; exact context.certificate) (by apply journal_reload)
    simp only [executeInternal]
    repeat' first | exact safe | exact context.certificate | dsimp only | split


theorem event_grant_certificate (s : State) (event : Event) (context : GrantContext s) :
    GrantCertificate (eventStep s event).state.core := by
  cases event with
  | external message => exact receive_grants s message context
  | internal intent => exact internal_grants s intent context

theorem event_grant_context (s : State) (event : Event) (context : GrantContext s) :
    GrantContext (eventStep s event).state :=
  ⟨event_profile s event context.profile,event_cut_identity s event context.identity,
    event_local_paused s event context.identity context.paused,
    event_validated_domain s event context.paused context.domain,
    event_reserve s event context.reserve,event_grant_certificate s event context⟩

theorem trace_grant_context (s : State) (events : List Event) (context : GrantContext s) :
    GrantContext (trace s events) := by
  induction events generalizing s with
  | nil => exact context
  | cons event rest ih => exact ih _ (event_grant_context s event context)

theorem boot_grant_context (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial) :
    GrantContext initial := by
  constructor
  · exact boot_profile_healthy binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial booted
  · exact boot_trace_cut_identity binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted
  · exact boot_trace_local_paused binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted
  · exact boot_trace_validated_domain binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted
  · exact boot_trace_reserve binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted
  · unfold boot at booted
    split at booted
    · simp only [Except.ok.injEq] at booted
      subst initial
      exact bootstrap_grant_certificate binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft
    · simp at booted

theorem boot_trace_grant_authority (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial) :
    GrantAuthority (trace initial events).core := by
  have context := trace_grant_context initial events
    (boot_grant_context binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial booted)
  exact certificate_authority (trace initial events) context.profile context.certificate

end LakeportSession.Supervisor.Driver
