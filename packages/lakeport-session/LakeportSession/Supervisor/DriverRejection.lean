import LakeportSession.Supervisor.DriverProfileView
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def OrdinaryOld (old : State) (result : Result) : Prop :=
  ∀ error, result.error = some error → error ≠ .appContractFault → result.state = old

theorem ordinary_denied (s : State) (error : Error) : OrdinaryOld s (denied s error) := by
  intro _ _ _
  rfl

theorem ordinary_publish (s : State) (proposal : Supervisor.Result) (nonce : Nat) : OrdinaryOld s (publish s proposal nonce) := by
  intro error reported different
  apply publish_ordinary_exact_old s proposal nonce
  have optionalDifferent : (some error : Option Error) ≠ some .appContractFault := by
    intro equal; exact different (Option.some.inj equal)
  simpa only [reported,Option.isSome_some,Bool.true_and,bne_iff_ne] using optionalDifferent

theorem ordinary_not_some (s : State) (result : Result) (none : result.error.isSome ≠ true) : OrdinaryOld s result := by
  intro error reported _
  apply False.elim
  apply none
  rw [reported]
  rfl

theorem ordinary_no_error (s : State) (result : Result) (none : result.error = Option.none) : OrdinaryOld s result := by
  intro error reported _
  rw [none] at reported
  cases reported

theorem ordinary_app_fault (s : State) (result : Result) (fault : result.error = some .appContractFault) : OrdinaryOld s result := by
  intro error reported different
  have equal := Option.some.inj (reported.symm.trans fault)
  exact False.elim (different equal)

theorem finish_app_fault (s : Supervisor.State) (proposal : Supervisor.Result) (nonce : Nat)
    (fault : proposal.error = some .appContractFault) : (finishCore s proposal nonce).error = some .appContractFault := by
  simp only [finishCore,fault,Option.isSome_some,bne_self_eq_false,Bool.and_false,Bool.false_eq_true,ite_false]
  rcases TargetPolicy.admitted_fields s proposal with kept | failed
  · exact kept.2.2.2.2.2.trans fault
  · exact failed.2.2.2.2.2

theorem publish_fault_error (s : State) : (publish s (fault s.core)).error = some .appContractFault := by
  apply finish_app_fault s.core _ 0
  unfold fault
  dsimp only
  split <;> rfl

theorem ordinary_start_ack (s : State) (pub : Publication) (remount : Option Token) : OrdinaryOld s (startAck s pub remount) := by
  have old := ordinary_publish s (ackCore s.core pub) 0
  simp only [startAck]
  repeat' first | exact ordinary_denied s _ | exact old | (solve | apply ordinary_not_some s; simp_all) | split | dsimp only

theorem ordinary_retry_ack (s : State) : OrdinaryOld s (retryAck s) := by
  cases hp : s.retries.ack with
  | none => simp only [retryAck,hp]; exact ordinary_denied s _
  | some previous =>
    have old := ordinary_publish s (ackCore s.core previous.publication) 0
    simp only [retryAck,hp]
    repeat' first | exact ordinary_denied s _ | exact old | (solve | apply ordinary_not_some s; simp_all) | split | dsimp only

theorem ordinary_drain (s : State) : OrdinaryOld s (startDrain s) := by
  have old := ordinary_publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0
  simp only [startDrain]
  repeat' first | exact ordinary_denied s _ | exact old | (solve | apply ordinary_not_some s; simp_all) | split | dsimp only

theorem ordinary_delivery (s : State) (id : OriginId) : OrdinaryOld s (startDelivery s id) := by
  have old := ordinary_publish s (deliveryCore s.core id) 0
  simp only [startDelivery]
  repeat' first | exact ordinary_denied s _ | exact old | (solve | apply ordinary_not_some s; simp_all) | split | dsimp only

theorem ordinary_copy (s : State) (id : OriginId) : OrdinaryOld s (startCopy s id) := by
  have old := ordinary_publish s (requestCopy s.core id) 0
  simp only [startCopy]
  repeat' first | exact ordinary_denied s _ | exact old | (solve | apply ordinary_not_some s; simp_all) | split | dsimp only

theorem ordinary_rejected_reply (s : State) (token : Token) : OrdinaryOld s (rejectCall s token) := by
  have old := ordinary_publish s (Supervisor.prepare s.core (.rejected token)) 0
  simp only [rejectCall]
  repeat' first | exact old | (solve | apply ordinary_not_some s; simp_all) | split | dsimp only

theorem ordinary_copy_failure (s : State) (token : Token) : OrdinaryOld s (failCopy s token) := by
  have old := ordinary_publish s (Supervisor.prepare s.core (.copyFailed token)) 0
  simp only [failCopy]
  repeat' first | exact old | (solve | apply ordinary_not_some s; simp_all) | split | dsimp only

theorem ordinary_accepted (s : State) (reply : Accepted) : OrdinaryOld s (acceptCall s reply) := by
  have old := ordinary_publish s (acceptCore s.core reply) 0
  simp only [acceptCall]
  repeat' first | exact old | (solve | apply ordinary_not_some s; simp_all) | split | dsimp only

theorem ordinary_resume (s : State) (key : RetryKey) : OrdinaryOld s (resume s key) := by
  simp only [resume]
  repeat' first | exact ordinary_denied s _ | exact ordinary_no_error s _ rfl | split | dsimp only

theorem ordinary_remount_failure (s : State) (token : Token) (failure : RemountFailure) :
    OrdinaryOld s (firstRemountFailure s token failure) := by
  have fault := publish_fault_error s
  simp only [firstRemountFailure]
  repeat' first
    | exact ordinary_denied s _
    | exact ordinary_no_error s _ rfl
    | exact ordinary_app_fault s _ fault
    | split
    | dsimp only
theorem receive_ordinary_exact_old (s : State) (message : External) : OrdinaryOld s (receive s message) := by
  cases message with
  | input binding bytes =>
    have safe := ordinary_publish s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0
    simp only [receive]
    repeat' first | exact safe | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split
  | rejected token =>
    exact ordinary_rejected_reply s token
  | accepted reply =>
    exact ordinary_accepted s reply
  | trapped token failure =>
    have safe := ordinary_publish s (Supervisor.prepare s.core (.trapped token failure)) 0
    simp only [receive]
    repeat' first | exact safe | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split
  | presentationFailed pub =>
    have safe := ordinary_publish s (presentationFailedCore s.core pub) 0
    simp only [receive]
    repeat' first | exact safe | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split
  | remountPrepared token generation buffer =>
    have safe := ordinary_publish s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0
    simp only [receive]
    repeat' first | exact safe | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split
  | hostAck pub =>
    exact ordinary_start_ack s pub none
  | presented token commit count empty =>
    have safe := ordinary_publish s (presentedReply s.core token commit count empty) 0
    simp only [receive]
    repeat' first | exact safe | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split
  | copied copy =>
    have safe := ordinary_publish s (copied s.core copy) copy.token.nonce
    simp only [receive]
    repeat' first | exact safe | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split
  | copyFailed token =>
    exact ordinary_copy_failure s token
  | completion binding origin principal payload =>
    have safe := ordinary_publish s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0
    simp only [receive]
    repeat' first | exact safe | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split
  | observeHost binding idle transient =>
    have safe := ordinary_publish s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0
    simp only [receive]
    repeat' first | exact safe | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := ordinary_publish s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0
    simp only [receive]
    repeat' first | exact safe | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := ordinary_publish s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0
    simp only [receive]
    repeat' first | exact safe | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split
  | remounted token =>
    simp only [receive]
    repeat' first | exact ordinary_denied s _ | exact ordinary_start_ack s _ _ | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split
  | remountFailed token failure =>
    exact ordinary_remount_failure s token failure
  | resume key =>
    exact ordinary_resume s key
  | typedPlan bytes =>
    have safe := ordinary_publish s (Supervisor.prepare s.core (.typedPlan bytes)) 0
    simp only [receive]
    repeat' first | exact safe | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split
  | abortCandidate id =>
    have safe := ordinary_publish s (reloadStep s.core (.abortCandidate id)) 0
    simp only [receive]
    repeat' first | exact safe | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split
  | offer candidate profile =>
    have safe := ordinary_publish s (offerCore s.core candidate) 0
    simp only [receive]
    repeat' first | exact ordinary_denied s _ | exact safe | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split
  | loaded token effects =>
    have safe := ordinary_publish s (reloadStep s.core (.loaded token effects)) 0
    simp only [receive]
    repeat' first | exact safe | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := ordinary_publish s (checkpointCore s.core token checkpoint) 0
    simp only [receive]
    repeat' first | exact safe | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact ordinary_denied s _
    | some reload =>
      have safe := ordinary_publish s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0
      simp only [receive,hr]
      repeat' first | exact ordinary_denied s _ | exact safe | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split
  | activationAck token =>
    have safe := ordinary_publish s (reloadStep s.core (.activationAck token)) 0
    simp only [receive]
    repeat' first | exact safe | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split

theorem internal_ordinary_exact_old (s : State) (intent : Internal) : OrdinaryOld s (executeInternal s intent) := by
  cases intent with
  | ack => exact ordinary_retry_ack s
  | drain => exact ordinary_drain s
  | delivery origin => exact ordinary_delivery s origin
  | copy origin => exact ordinary_copy s origin
  | cut id =>
    have safe := ordinary_publish s (cutCore s.core) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact ordinary_denied s _ | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split
  | activate id buffer =>
    have safe := ordinary_publish s (reloadStep s.core (.activate id buffer)) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact ordinary_denied s _ | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split
  | revertPending id =>
    have safe := ordinary_publish s (reloadStep s.core (.revert id)) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact ordinary_denied s _ | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split
  | abandonCut id =>
    have safe := ordinary_publish s (reloadStep s.core (.abortCandidate id)) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact ordinary_denied s _ | (solve | apply ordinary_not_some s; simp_all) | dsimp only | split
end LakeportSession.Supervisor.Driver
