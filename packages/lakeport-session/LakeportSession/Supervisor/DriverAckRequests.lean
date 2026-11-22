import LakeportSession.Supervisor.DriverRequestAuthority
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def controlToken (s : Supervisor.State) (purpose : Purpose) : Token := ⟨s.binding,s.nextNonce,purpose⟩
def controlImage (s : Supervisor.State) (purpose : Purpose) : Supervisor.State :=
  {s with flight := some ⟨controlToken s purpose,controlGrant,⟨0,0,0⟩,ByteArray.empty,none⟩,nextNonce := s.nextNonce + 1}

theorem ack_call_source (s : Supervisor.State) (pub : Publication) (token : Token)
    (emitted : .call token ∈ (ackCore s pub).directives) :
    token = controlToken s .presentationAck ∧
      ackCore s pub = ok (controlImage s .presentationAck) [.call (controlToken s .presentationAck)] ∧
      s.awaiting = some pub ∧ pub.binding = s.binding ∧ paused s = false := by
  unfold ackCore at emitted
  split at emitted
  · cases emitted
  · rename_i scope
    change Directive.call token ∈
      (if s.flight.isSome || s.copying.isSome || (s.remountBarrier && Purpose.presentationAck != .presentationAck) || paused s || barredInstance s s.binding.instanceId then reject s .busy
       else if !capacity s ⟨0,0,0⟩ then reject s .restartNeeded
       else ok (controlImage s .presentationAck) [.call (controlToken s .presentationAck)]).directives at emitted
    split at emitted
    · cases emitted
    · rename_i busy
      split at emitted
      · cases emitted
      · rename_i room
        have equal := Directive.call.inj (List.mem_singleton.mp emitted)
        have pending : s.awaiting = some pub := by simp_all
        have binding : pub.binding = s.binding := by simp_all
        have phase : paused s = false := by cases h : paused s <;> simp_all
        refine ⟨equal,?_,pending,binding,phase⟩
        simp only [ackCore,ite_eq_right scope]
        change (if s.flight.isSome || s.copying.isSome || (s.remountBarrier && Purpose.presentationAck != .presentationAck) || paused s || barredInstance s s.binding.instanceId then reject s .busy
          else if !capacity s ⟨0,0,0⟩ then reject s .restartNeeded
          else ok (controlImage s .presentationAck) [.call (controlToken s .presentationAck)]) = _
        rw [ite_eq_right busy,ite_eq_right room]

theorem publish_ack_call_request (s : State) (pub : Publication) (token : Token)
    (emitted : .call token ∈ (publish s (ackCore s.core pub)).directives) :
    peekRequest (publish s (ackCore s.core pub)).state token =
      some ⟨token,.effectsDenied,.presentationAck pub⟩ := by
  let raw := ackCore s.core pub
  have source := finish_authority_source s.core raw 0 (.call token) token.binding emitted rfl
  obtain ⟨tokenEqual,rawEqual,pending,pubBinding,phase⟩ := ack_call_source s.core pub token source
  change raw = ok (controlImage s.core .presentationAck) [.call (controlToken s.core .presentationAck)] at rawEqual
  have finalState := finish_authority_state s.core raw 0 (.call token) token.binding emitted rfl
  have binding : (publish s raw).state.core.binding = s.core.binding := by rw [publish_core,finalState,rawEqual]; rfl
  have awaiting : (publish s raw).state.core.awaiting = some pub := by rw [publish_core,finalState,rawEqual]; exact pending
  have inactive : paused (publish s raw).state.core = false := by rw [publish_core,finalState,rawEqual]; exact phase
  have flight : (publish s raw).state.core.flight = some ⟨token,controlGrant,⟨0,0,0⟩,ByteArray.empty,none⟩ := by
    rw [publish_core,finalState,rawEqual,tokenEqual]
    rfl
  have tokenBinding : token.binding = (publish s raw).state.core.binding := by rw [binding,tokenEqual]; rfl
  have purpose : token.purpose = .presentationAck := by rw [tokenEqual]; rfl
  have publicationBinding : pub.binding = (publish s raw).state.core.binding := pubBinding.trans binding.symm
  have unbarred := finish_no_barred_target s.core raw 0 (.call token) token.binding emitted rfl
  have live : barredInstance (publish s raw).state.core token.binding.instanceId = false := by
    rw [publish_core]
    simpa only [barredInstance,List.contains_eq_mem,decide_eq_false_iff_not,Bool.or_eq_false_iff] using unbarred
  have request : requestArgs (publish s raw).state ⟨token,controlGrant,⟨0,0,0⟩,ByteArray.empty,none⟩ = some (.presentationAck pub) := by
    simp only [requestArgs,purpose,tokenBinding,beq_self_eq_true,inactive,Bool.not_false,Bool.true_and,awaiting,publicationBinding,Option.isNone_none]
    rfl
  change peekRequest (publish s raw).state token = _
  simp only [peekRequest,flight,bne_self_eq_false,live,Bool.false_or,Bool.false_eq_true,ite_false,authorityFor,purpose,beq_self_eq_true,Bool.not_true,request,Option.map_some]

theorem request_metadata_frame (s next : State) (token : Token)
    (core : next.core = s.core) (profile : next.profile = s.profile)
    (snapshot : next.profileSnapshot = s.profileSnapshot) : peekRequest next token = peekRequest s token := by
  have snapshotFunctions : snapshotMatches next = snapshotMatches s := by
    funext candidate
    simp only [snapshotMatches,core]
  simp only [peekRequest,requestArgs,requestSnapshot,snapshotFunctions,core,profile,snapshot]
  rfl

theorem start_ack_call_request (s : State) (pub : Publication) (remount : Option Token) (token : Token)
    (emitted : .call token ∈ (startAck s pub remount).directives) :
    peekRequest (startAck s pub remount).state token = some ⟨token,.effectsDenied,.presentationAck pub⟩ := by
  have published := publish_ack_call_request s pub token
  simp only [startAck] at emitted ⊢
  repeat' first
    | exact published emitted
    | (solve | simp_all; try exact published emitted)
    | (solve | cases emitted)
    | split at emitted
    | dsimp only at emitted
  all_goals simp_all
  all_goals exact (request_metadata_frame (publish s (ackCore s.core pub)).state _ token rfl rfl rfl).trans published

theorem retry_ack_call_request (s : State) (token : Token)
    (emitted : .call token ∈ (retryAck s).directives) :
    ∃ pub, peekRequest (retryAck s).state token = some ⟨token,.effectsDenied,.presentationAck pub⟩ := by
  cases stored : s.retries.ack with
  | none => simp only [retryAck,stored] at emitted; cases emitted
  | some previous =>
    have published := publish_ack_call_request s previous.publication token
    refine ⟨previous.publication,?_⟩
    by_cases denied : (previous.status != .ready || previous.attemptsIssued ≥ s.profile.maxAckAttempts || !keyLive s previous.key) = true
    · simp only [retryAck,stored,ite_eq_left denied] at emitted
      cases emitted
    · simp only [retryAck,stored,ite_eq_right denied] at emitted ⊢
      by_cases failed : (publish s (ackCore s.core previous.publication)).error.isSome = true
      · simp only [ite_eq_left failed] at emitted ⊢
        exact published emitted
      · simp only [ite_eq_right failed] at emitted ⊢
        cases flight : (publish s (ackCore s.core previous.publication)).state.core.flight with
        | none =>
          simp only [flight] at emitted ⊢
          exact published emitted
        | some f =>
          simp only [flight] at emitted ⊢
          exact (request_metadata_frame (publish s (ackCore s.core previous.publication)).state _ token rfl rfl rfl).trans (published emitted)

theorem host_ack_call_request (s : State) (pub : Publication) (token : Token)
    (emitted : .call token ∈ (receive s (.hostAck pub)).directives) :
    peekRequest (receive s (.hostAck pub)).state token = some ⟨token,.effectsDenied,.presentationAck pub⟩ :=
  start_ack_call_request s pub none token emitted

theorem remounted_ack_call_request (s : State) (remount token : Token)
    (emitted : .call token ∈ (receive s (.remounted remount)).directives) :
    ∃ pub, peekRequest (receive s (.remounted remount)).state token = some ⟨token,.effectsDenied,.presentationAck pub⟩ := by
  by_cases denied : (!firstLeg s remount) = true
  · simp only [receive,ite_eq_left denied] at emitted
    cases emitted
  · simp only [receive,ite_eq_right denied] at emitted ⊢
    cases stored : s.core.awaiting with
    | none => simp only [stored] at emitted; cases emitted
    | some pub =>
      simp only [stored] at emitted ⊢
      exact ⟨pub,start_ack_call_request s pub (some remount) token emitted⟩

theorem internal_ack_call_request (s : State) (token : Token)
    (emitted : .call token ∈ (executeInternal s .ack).directives) :
    ∃ pub, peekRequest (executeInternal s .ack).state token = some ⟨token,.effectsDenied,.presentationAck pub⟩ :=
  retry_ack_call_request s token emitted

end LakeportSession.Supervisor.Driver
