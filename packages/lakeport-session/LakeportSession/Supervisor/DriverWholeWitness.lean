import LakeportSession.Supervisor.DriverPublicConsequences
namespace LakeportSession.Supervisor.Driver.WholeWitness
set_option autoImplicit false

/-! Concrete checked-boot multi-step witness through the actual Driver API.
Values are written from protocol requirements (exact echoed tokens and
publication), never from expected internal normal forms. -/

def wBinding : Binding := ⟨⟨1⟩,10,⟨1⟩,7⟩
def wArtifact : Artifact := ⟨⟨#[1]⟩,⟨#[2]⟩,⟨#[3]⟩⟩
def wGrant : Grant := ⟨4,5,6,7,⟨#[8]⟩,⟨#[9]⟩,1,4,4⟩
def wPayload : Payload := ⟨⟨#[8]⟩,⟨#[1,2]⟩⟩
def wRequirements : List (PropertyKind × ByteArray) :=
  [(.invariant,⟨#[1]⟩),(.migration,⟨#[2]⟩),(.activation,⟨#[3]⟩),(.presenter,⟨#[4]⟩)]
def wPolicy : Option Policy := some ⟨wRequirements⟩
def wBudget : Budget := ⟨10,60,80⟩
/-- Two ack attempts and two copy attempts; one attempt for the other classes. -/
def wProfile : Profile := ⟨wGrant,wGrant,2,1,1,2,1⟩

def wInitial : State :=
  {core := bootstrap wBinding wArtifact [wGrant] wBudget ⟨0⟩ ⟨0⟩ 0 true true wPolicy 0,
   profile := wProfile, drainsLeft := wProfile.maxDrainChain}

/-- Host input, then the application's accepted reply echoing the exact input token. -/
def eInput : Event := .external (.input wBinding ⟨#[20]⟩)
def wAccepted : Accepted := ⟨⟨wBinding,0,.input⟩,⟨1⟩,⟨1⟩,42,[⟨wPayload,wGrant⟩],1,true,true,true,0⟩
def eAccepted : Event := .external (.accepted wAccepted)
/-- The host acknowledges exactly the publication the driver published. -/
def wPub : Publication := (trace wInitial [eInput,eAccepted]).core.awaiting.getD ⟨wBinding,⟨0⟩,⟨0⟩,0,0,0,[]⟩
def eHostAck : Event := .external (.hostAck wPub)
/-- The first ack attempt (nonce 1) is rejected, resumed by its exact key, reissued. -/
def eRejectAck : Event := .external (.rejected ⟨wBinding,1,.presentationAck⟩)
def eResumeAck : Event := .external (.resume (.ack wBinding 1 wPub))
def eReissueAck : Event := .internal .ack
/-- Presented reply for the reissued ack attempt (nonce 2), one origin. -/
def ePresented : Event := .external (.presented ⟨wBinding,2,.presentationAck⟩ ⟨1⟩ 1 true)
def wId : OriginId := ⟨⟨1⟩,⟨1⟩,⟨1⟩,0⟩
/-- Copy attempt (nonce 3) fails, is resumed by its exact key and reissued (nonce 4). -/
def eCopy : Event := .internal (.copy wId)
def eCopyFailed : Event := .external (.copyFailed ⟨wBinding,3,.input⟩)
def eResumeCopy : Event := .external (.resume (.copy wBinding 3 wId))
def wCopy : Copy := ⟨⟨wBinding,4,.input⟩,wId,wPayload⟩
def eCopied : Event := .external (.copied wCopy)

def ackEvents : List Event := [eInput,eAccepted,eHostAck,eRejectAck,eResumeAck,eReissueAck]
def copyEvents : List Event := ackEvents ++ [ePresented,eCopy,eCopyFailed,eResumeCopy,eCopy]
def wEvents : List Event := copyEvents ++ [eCopied]
/-- Budget-exhaustion variant: the reissued ack attempt is rejected again. -/
def exhaustEvents : List Event := ackEvents ++ [.external (.rejected ⟨wBinding,2,.presentationAck⟩)]

/-! ## Checked boot -/

theorem w_profile_valid : wProfile.valid [wGrant] = true := by decide +kernel

theorem w_boot : boot wBinding wArtifact [wGrant] wBudget ⟨0⟩ ⟨0⟩ 0 true true wPolicy 0 wProfile = .ok wInitial := by
  unfold boot
  split
  · rfl
  · rename_i invalid
    exact absurd w_profile_valid invalid

theorem w_checked : CheckedBoot wInitial := checked_boot_intro _ _ _ _ _ _ _ _ _ _ _ _ _ w_boot

/-- The zero-ack and zero-copy variants of the same profile are refused by `boot`. -/
theorem w_zero_ack_refused :
    boot wBinding wArtifact [wGrant] wBudget ⟨0⟩ ⟨0⟩ 0 true true wPolicy 0 {wProfile with maxAckAttempts := 0} = .error .denied :=
  boot_invalid_profile_denied _ _ _ _ _ _ _ _ _ _ _ _ (profile_invalid_of_zero_ack _ _ rfl)
theorem w_zero_copy_refused :
    boot wBinding wArtifact [wGrant] wBudget ⟨0⟩ ⟨0⟩ 0 true true wPolicy 0 {wProfile with maxCopyAttempts := 0} = .error .denied :=
  boot_invalid_profile_denied _ _ _ _ _ _ _ _ _ _ _ _ (profile_invalid_of_zero_copy _ _ rfl)

/-! ## Ack leg: admitted host ack, rejection, scoped resume, fresh reissue -/

theorem w_pub_shape : wPub.binding = wBinding ∧ wPub.presentation = ⟨1⟩ ∧ wPub.origins = [wId] := by decide +kernel

theorem w_ack_first :
    Calls.emittedCalls (eventStep (trace wInitial [eInput,eAccepted]) eHostAck).directives = [⟨wBinding,1,.presentationAck⟩] ∧
    (trace wInitial [eInput,eAccepted,eHostAck]).retries.ack.map (fun r => (r.attempt,r.attemptsIssued,r.status)) =
      some (⟨wBinding,1,.presentationAck⟩,1,.flying) := by decide +kernel

theorem w_duplicate_host_ack :
    receive (trace wInitial [eInput,eAccepted,eHostAck]) (.hostAck wPub) = denied (trace wInitial [eInput,eAccepted,eHostAck]) :=
  receive_duplicate_host_ack _ _ (by decide +kernel)

theorem w_ack_rejected_waiting :
    (trace wInitial [eInput,eAccepted,eHostAck,eRejectAck]).retries.ack.map (fun r => (r.attemptsIssued,r.status)) = some (1,.waiting) ∧
    (trace wInitial [eInput,eAccepted,eHostAck,eRejectAck]).core.flight = none ∧
    waitingKeys (trace wInitial [eInput,eAccepted,eHostAck,eRejectAck]) = [.ack wBinding 1 wPub] ∧
    pendingRetryKeys (trace wInitial [eInput,eAccepted,eHostAck,eRejectAck]) = [.ack wBinding 1 wPub] := by decide +kernel

theorem w_ack_resumed_ready :
    (trace wInitial [eInput,eAccepted,eHostAck,eRejectAck,eResumeAck]).retries.ack.map (fun r => (r.attemptsIssued,r.status)) = some (1,.ready) ∧
    pendingRetryKeys (trace wInitial [eInput,eAccepted,eHostAck,eRejectAck,eResumeAck]) = [] ∧
    receive (trace wInitial [eInput,eAccepted,eHostAck,eRejectAck,eResumeAck]) (.resume (.ack wBinding 1 wPub)) =
      denied (trace wInitial [eInput,eAccepted,eHostAck,eRejectAck,eResumeAck]) .stale := by decide +kernel

theorem w_ack_reissued :
    Calls.emittedCalls (eventStep (trace wInitial [eInput,eAccepted,eHostAck,eRejectAck,eResumeAck]) eReissueAck).directives =
      [⟨wBinding,2,.presentationAck⟩] ∧
    (trace wInitial ackEvents).retries.ack.map (fun r => (r.attempt,r.attemptsIssued,r.status)) =
      some (⟨wBinding,2,.presentationAck⟩,2,.flying) := by decide +kernel

theorem w_ack_reissued_record : ∃ retry, (trace wInitial ackEvents).retries.ack = some retry ∧
    retry.attempt = ⟨wBinding,2,.presentationAck⟩ ∧ retry.attemptsIssued = 2 ∧ retry.status = .flying := by
  obtain ⟨retry,stored,equal⟩ := Option.map_eq_some_iff.mp w_ack_reissued.2
  simp only [Prod.mk.injEq] at equal
  exact ⟨retry,stored,equal.1,equal.2.1,equal.2.2⟩

/-- Non-vacuity: the public ack history theorem fires on an actual trace and
yields a real reissue origin with an earlier scoped resume and a fresh token. -/
theorem w_public_ack_reissue : ∃ retry, (trace wInitial ackEvents).retries.ack = some retry ∧
    AckReissueOrigin wInitial ackEvents retry ∧
    ∃ prior suffix previous, ackEvents = (prior ++ [.internal .ack]) ++ suffix ∧ previous.status = .ready ∧
      AckResumeOrigin wInitial prior previous ∧ retry.attempt ≠ previous.attempt := by
  obtain ⟨retry,stored,_,count,flying⟩ := w_ack_reissued_record
  have history := public_ack_retry_history wInitial ackEvents w_checked retry stored
  obtain ⟨origin,prior,suffix,previous,shape,ready,resumed,different,_,_⟩ := history.2.2.2.2.2.2.2 flying (by omega)
  exact ⟨retry,stored,origin,prior,suffix,previous,shape,ready,resumed,different⟩

/-- Non-vacuity of the exact two-way slot correspondence on the reissued attempt. -/
theorem w_public_ack_slot : ∃ flight, (trace wInitial ackEvents).core.flight = some flight ∧
    flight.token = ⟨wBinding,2,.presentationAck⟩ := by
  obtain ⟨retry,stored,attempt,_,flying⟩ := w_ack_reissued_record
  obtain ⟨flight,pending,same,_⟩ :=
    (public_ack_slot_exact wInitial ackEvents w_checked ⟨wBinding,2,.presentationAck⟩).mp ⟨retry,stored,flying,attempt⟩
  exact ⟨flight,pending,same⟩

/-! ## Budget exhaustion parks visibly -/

theorem w_ack_exhausted :
    (trace wInitial exhaustEvents).retries.ack.map (fun r => (r.attemptsIssued,r.status)) = some (2,.exhausted) ∧
    waitingKeys (trace wInitial exhaustEvents) = [] ∧
    executeInternal (trace wInitial exhaustEvents) .ack = denied (trace wInitial exhaustEvents) := by decide +kernel

/-! ## Release, copy failure, scoped copy resume, fresh copy reissue and Go -/

theorem w_presented_released :
    (trace wInitial (ackEvents ++ [ePresented])).retries.ack = none ∧
    (trace wInitial (ackEvents ++ [ePresented])).core.broker.released = [wId] := by decide +kernel

theorem w_copy_failed_waiting :
    (trace wInitial (ackEvents ++ [ePresented,eCopy,eCopyFailed])).retries.copy.map (fun r => (r.attempt,r.attemptsIssued,r.status)) =
      some (⟨wBinding,3,.input⟩,1,.waiting) ∧
    (trace wInitial (ackEvents ++ [ePresented,eCopy,eCopyFailed])).core.copying = none ∧
    pendingRetryKeys (trace wInitial (ackEvents ++ [ePresented,eCopy,eCopyFailed])) = [.copy wBinding 3 wId] := by decide +kernel

theorem w_copy_reissued :
    (managedRetry (trace wInitial copyEvents) .copy).map (fun r => (r.attempt,r.attemptsIssued,r.status,r.origin)) =
      some (⟨wBinding,4,.input⟩,2,.flying,some wId) ∧
    (trace wInitial copyEvents).core.copying.map (fun c => (c.token,c.origin)) = some (⟨wBinding,4,.input⟩,wId) := by decide +kernel

theorem w_copy_reissued_record : ∃ retry, managedRetry (trace wInitial copyEvents) .copy = some retry ∧
    retry.attempt = ⟨wBinding,4,.input⟩ ∧ retry.attemptsIssued = 2 ∧ retry.status = .flying := by
  obtain ⟨retry,stored,equal⟩ := Option.map_eq_some_iff.mp w_copy_reissued.1
  simp only [Prod.mk.injEq] at equal
  exact ⟨retry,stored,equal.1,equal.2.1,equal.2.2.1⟩

/-- Non-vacuity: the public managed history theorem fires for the copy class. -/
theorem w_public_copy_reissue : ∃ retry, managedRetry (trace wInitial copyEvents) .copy = some retry ∧
    ManagedReissueOrigin wInitial .copy copyEvents retry ∧
    ∃ prior event suffix previous, copyEvents = (prior ++ [event]) ++ suffix ∧ previous.status = .ready ∧
      ManagedResumeOrigin wInitial .copy prior previous ∧ retry.attempt ≠ previous.attempt := by
  obtain ⟨retry,stored,_,count,flying⟩ := w_copy_reissued_record
  have history := public_managed_retry_history wInitial copyEvents w_checked .copy retry stored
  obtain ⟨origin,rest⟩ := history.2.2.2.2.2 flying (by omega)
  exact ⟨retry,stored,origin,rest⟩

theorem w_go_dispatched : Directive.dispatchGo ⟨wId⟩ 4 ∈ (eventStep (trace wInitial copyEvents) eCopied).directives := by
  decide +kernel

/-- Non-vacuity: the public Go payload lineage theorem fires on the actual Go. -/
theorem w_public_go : ∃ copy, eCopied = .external (.copied copy) ∧ copy.origin = wId ∧ copy.token.nonce = 4 ∧
    (trace wInitial copyEvents).core.copying = some copy ∧
    lookup (trace wInitial copyEvents).core.broker wId = some copy.payload := by
  obtain ⟨copy,shape,origin,nonce,present,_,payload⟩ :=
    (public_payload_lineage wInitial copyEvents w_checked eCopied).1 ⟨wId⟩ 4 w_go_dispatched
  exact ⟨copy,shape,origin.symm,nonce.symm,present,payload⟩

theorem w_final : (trace wInitial wEvents).retries.copy = none ∧ (trace wInitial wEvents).core.copying = none ∧
    (trace wInitial wEvents).core.nextNonce = 5 := by decide +kernel
end LakeportSession.Supervisor.Driver.WholeWitness
