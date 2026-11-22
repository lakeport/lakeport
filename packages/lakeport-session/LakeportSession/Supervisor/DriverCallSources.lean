import LakeportSession.Supervisor.DriverCallAbsenceCalls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Proof-only exhaustive call-site classification; it supplies no scheduling authority. -/
def ExternalCallSite : External → Prop
  | .input _ _ | .presentationFailed _ | .hostAck _ | .remounted _ | .offer _ _ | .checkpoint _ _ => True
  | .rejected _ | .accepted _ | .trapped _ _ | .remountPrepared _ _ _ | .presented _ _ _ _ |
    .copied _ | .copyFailed _ | .completion _ _ _ _ | .observeHost _ _ _ | .composition _ _ _ _ _ |
    .dispatchUnknown _ _ | .remountFailed _ _ | .resume _ | .typedPlan _ | .abortCandidate _ |
    .loaded _ _ | .validate _ _ _ _ _ _ | .activationAck _ => False

def InternalCallSite : Internal → Prop
  | .ack | .drain | .delivery _ | .cut _ => True
  | .copy _ | .activate _ _ | .revertPending _ | .abandonCut _ => False

theorem receive_call_absent_other (s : State) (message : External) (notSite : ¬ExternalCallSite message) :
    CallAbsent (receive s message) := by
  cases message with
  | input binding bytes => exact False.elim (notSite True.intro)
  | presentationFailed pub => exact False.elim (notSite True.intro)
  | hostAck pub => exact False.elim (notSite True.intro)
  | remounted token => exact False.elim (notSite True.intro)
  | offer candidate profile => exact False.elim (notSite True.intro)
  | checkpoint token checkpoint => exact False.elim (notSite True.intro)
  | rejected token => exact reject_call_absent s token
  | accepted reply => exact accept_call_absent s reply
  | copyFailed token => exact fail_copy_call_absent s token
  | remountFailed token failure => exact remount_failure_call_absent s token failure
  | resume key => exact resume_call_absent s key
  | trapped token failure => exact publish_call_absent s (Supervisor.prepare s.core (.trapped token failure)) 0 (call_free_trapped s.core token failure)
  | remountPrepared token generation buffer => exact publish_call_absent s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0 (call_free_remount_prepared s.core token generation buffer)
  | presented token commit count empty => exact publish_call_absent s (presentedReply s.core token commit count empty) 0 (no_call_from_empty _ (Calls.presented_no_calls s.core token commit count empty))
  | copied copy => exact publish_call_absent s (copied s.core copy) copy.token.nonce (no_call_from_empty _ (Calls.copied_no_calls s.core copy))
  | completion binding origin principal payload => exact publish_call_absent s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0 (call_free_completion_input s.core binding origin principal payload)
  | observeHost binding idle transient => exact publish_call_absent s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0 (call_free_observe_host s.core binding idle transient)
  | composition binding node incarnation sequence started => exact publish_call_absent s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0 (call_free_composition s.core binding node incarnation sequence started)
  | dispatchUnknown binding origin => exact publish_call_absent s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0 (call_free_unknown s.core binding origin)
  | typedPlan bytes => exact publish_call_absent s (reloadStep s.core (.typedPlan bytes)) 0 (by apply call_free_reload <;> intros <;> simp)
  | abortCandidate id => exact publish_call_absent s (reloadStep s.core (.abortCandidate id)) 0 (by apply call_free_reload <;> intros <;> simp)
  | loaded token effects => exact publish_call_absent s (reloadStep s.core (.loaded token effects)) 0 (by apply call_free_reload <;> intros <;> simp)
  | activationAck token => exact publish_call_absent s (reloadStep s.core (.activationAck token)) 0 (by apply call_free_reload <;> intros <;> simp)
  | validate token receipts dispositions commands buffer claim =>
    have safe := publish_call_absent s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0 (by apply call_free_reload <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | exact denied_call_absent s .denied | split | dsimp only

theorem internal_call_absent_other (s : State) (intent : Internal) (notSite : ¬InternalCallSite intent) :
    CallAbsent (executeInternal s intent) := by
  cases intent with
  | ack => exact False.elim (notSite True.intro)
  | drain => exact False.elim (notSite True.intro)
  | delivery origin => exact False.elim (notSite True.intro)
  | cut id => exact False.elim (notSite True.intro)
  | copy origin => exact copy_call_absent s origin
  | activate id buffer =>
    have safe := publish_call_absent s (reloadStep s.core (.activate id buffer)) 0 (by apply call_free_reload <;> intros <;> simp)
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_call_absent s .stale | split | dsimp only
  | revertPending id =>
    have safe := publish_call_absent s (reloadStep s.core (.revert id)) 0 (by apply call_free_reload <;> intros <;> simp)
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_call_absent s .stale | split | dsimp only
  | abandonCut id =>
    have safe := publish_call_absent s (reloadStep s.core (.abortCandidate id)) 0 (by apply call_free_reload <;> intros <;> simp)
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_call_absent s .stale | split | dsimp only

end LakeportSession.Supervisor.Driver
