import LakeportSession.Supervisor.DriverProfileOffer
import LakeportSession.Supervisor.DriverTraces
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem publish_stable_profile (s : State) (proposal : Supervisor.Result) (nonce : Nat) (healthy : ProfileHealthy s)
    (stable : StableProfileFields s.core proposal.state) : ProfileHealthy (publish s proposal nonce).state :=
  publish_profile s proposal nonce healthy (stable_compatible s _ healthy stable)

theorem receive_profile (s : State) (message : External) (healthy : ProfileHealthy s) :
    ProfileHealthy (receive s message).state := by
  cases message with
  | input binding bytes =>
    let proposal := Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)
    have stable : StableProfileFields s.core proposal.state := stable_input s.core binding bytes s.profile.inputGrant
    have safe := publish_stable_profile s proposal 0 healthy stable
    have profile := publish_profile_binding s proposal 0 stable.1
    have bound : s.profile.maxDrainChain ≤ (publish s proposal).state.profile.maxDrainChain := by
      rw [profile]
      exact Nat.le_refl _
    simp only [receive]
    repeat' first | exact safe | exact profile_drain_update _ _ safe bound | split | dsimp only
  | rejected token => exact rejected_profile s token healthy
  | accepted reply => exact accepted_profile s reply healthy
  | trapped token failure => exact publish_profile s _ 0 healthy (compatible_trapped s token failure healthy)
  | presentationFailed pub => exact publish_stable_profile s _ 0 healthy (stable_presentation_failure s.core pub)
  | remountPrepared token generation buffer => exact publish_stable_profile s _ 0 healthy (stable_remount_prepared s.core token generation buffer)
  | hostAck pub => exact start_ack_profile s pub none healthy
  | presented token commit count empty => exact publish_stable_profile s _ 0 healthy (stable_presented s.core token commit count empty)
  | copied copy => exact publish_stable_profile s _ copy.token.nonce healthy (stable_copied s.core copy)
  | copyFailed token => exact copy_failure_profile s token healthy
  | completion binding id principal payload => exact publish_stable_profile s _ 0 healthy (stable_completion_message s.core binding id principal payload)
  | observeHost binding idle transient => exact publish_stable_profile s _ 0 healthy (stable_observe_host s.core binding idle transient)
  | composition binding node incarnation sequence started => exact publish_stable_profile s _ 0 healthy (stable_composition s.core binding node incarnation sequence started)
  | dispatchUnknown binding id => exact publish_stable_profile s _ 0 healthy (stable_unknown s.core binding id)
  | remounted token =>
    simp only [receive]
    repeat' first | exact healthy | exact start_ack_profile s _ _ healthy | split | dsimp only
  | remountFailed token failure => exact remount_failure_profile s token failure healthy
  | resume key => exact resume_profile s key healthy
  | typedPlan bytes => exact publish_profile s _ 0 healthy (compatible_frame s _ healthy rfl rfl rfl rfl)
  | abortCandidate id => exact publish_stable_profile s _ 0 healthy (stable_abort s.core id)
  | offer candidate profile => exact receive_offer_profile s candidate profile healthy
  | loaded token effects => exact publish_stable_profile s _ 0 healthy (stable_loaded s.core token effects)
  | checkpoint token checkpoint => exact publish_profile s _ 0 healthy (compatible_checkpoint s token checkpoint healthy)
  | validate token receipts dispositions commands buffer claim =>
    have safe := publish_profile s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0 healthy
      (compatible_validate s token receipts dispositions commands buffer claim healthy)
    simp only [receive]
    repeat' first | exact healthy | exact safe | split | dsimp only
  | activationAck token => exact publish_stable_profile s _ 0 healthy (stable_seal s.core token)

theorem internal_profile (s : State) (intent : Internal) (healthy : ProfileHealthy s) :
    ProfileHealthy (executeInternal s intent).state := by
  cases intent with
  | ack => exact retry_ack_profile s healthy
  | drain => exact drain_profile s healthy
  | delivery id => exact delivery_profile s id healthy
  | copy id => exact copy_profile s id healthy
  | cut id =>
    have safe := publish_profile s (cutCore s.core) 0 healthy (compatible_cut s healthy)
    simp only [executeInternal]
    repeat' first | exact healthy | exact safe | split | dsimp only
  | activate id buffer =>
    have safe := publish_profile s (reloadStep s.core (.activate id buffer)) 0 healthy (compatible_activate s id buffer healthy)
    simp only [executeInternal]
    repeat' first | exact healthy | exact safe | split | dsimp only
  | revertPending id =>
    have safe := publish_profile s (reloadStep s.core (.revert id)) 0 healthy (compatible_revert s id healthy)
    simp only [executeInternal]
    repeat' first | exact healthy | exact safe | split | dsimp only
  | abandonCut id =>
    have safe := publish_stable_profile s (reloadStep s.core (.abortCandidate id)) 0 healthy (stable_abort s.core id)
    simp only [executeInternal]
    repeat' first | exact healthy | exact safe | split | dsimp only

theorem event_profile (s : State) (event : Event) (healthy : ProfileHealthy s) :
    ProfileHealthy (eventStep s event).state := by
  cases event with
  | external message => exact receive_profile s message healthy
  | internal intent => exact internal_profile s intent healthy

theorem trace_profile (s : State) (events : List Event) (healthy : ProfileHealthy s) : ProfileHealthy (trace s events) := by
  induction events generalizing s with
  | nil => exact healthy
  | cons event rest ih => exact ih _ (event_profile s event healthy)

theorem boot_trace_profile (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (s : State) (events : List Event)
    (admitted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok s) :
    ProfileHealthy (trace s events) :=
  trace_profile s events (boot_profile_healthy binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile s admitted)
end LakeportSession.Supervisor.Driver
