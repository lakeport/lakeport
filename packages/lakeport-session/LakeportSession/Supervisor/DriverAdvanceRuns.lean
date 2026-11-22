import LakeportSession.Supervisor.DriverAdvanceExec
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! Driver-level results of the selectable intents under their selector
conditions: exact publication, one fresh admission-authority directive, nonce
frontier +1 and a pending call/copy for ordinary/seam intents. -/

/-- A productive, clean, single-authority issue. -/
structure Issued (s : State) (r : Result) : Prop where
  error : r.error = none
  progress : r.progress = .continue
  frontier : r.state.core.nextNonce = s.core.nextNonce + 1
  pending : (r.state.core.flight.isSome || r.state.core.copying.isSome) = true
  authority : (r.directives.filterMap Directive.admissionAuthority).length = 1

theorem issued_frame (s : State) (r r' : Result) (old : Issued s r)
    (error : r'.error = r.error) (progress : r'.progress = r.progress) (directives : r'.directives = r.directives)
    (core : r'.state.core = r.state.core) : Issued s r' := by
  constructor
  · rw [error]; exact old.error
  · rw [progress]; exact old.progress
  · rw [core]; exact old.frontier
  · rw [core]; exact old.pending
  · rw [directives]; exact old.authority

theorem publish_ok_state (s : State) (next : Supervisor.State) (ds : List Directive) (nonce : Nat)
    (allowed : targetsAllowed (withRetirements s.core (ok next ds)).state (withRetirements s.core (ok next ds)).directives = true) :
    (publish s (ok next ds) nonce).error = none ∧ (publish s (ok next ds) nonce).progress = .continue ∧
    (publish s (ok next ds) nonce).state.core =
      {recordTargetHistories s.core next (ds ++ candidateRetirement s.core next) with broker := LakeportSession.run s.core.broker []} ∧
    (publish s (ok next ds) nonce).directives = ordinaryDirectives (ds ++ candidateRetirement s.core next) := by
  rw [publish_clean s (ok next ds) nonce rfl allowed]
  refine ⟨rfl,rfl,?_,?_⟩
  · exact adopt_clean_core s _ rfl
  · simp only [cleanFinish,withRetirements,ok,journal_nil,List.append_nil]

theorem publish_ok_issued (s : State) (next : Supervisor.State) (d : Directive) (b : Binding) (nonce : Nat)
    (auth : d.admissionAuthority = some b) (noq : quarantineIds [d] = []) (nor : retirementIds [d] = [])
    (live : barredInstance s.core b.instanceId = false) (same : b.instanceId = next.binding.instanceId)
    (ord : ∀ rest, ordinaryDirectives (d :: rest) = d :: ordinaryDirectives rest)
    (frontier : next.nextNonce = s.core.nextNonce + 1) (pending : (next.flight.isSome || next.copying.isSome) = true) :
    Issued s (publish s (ok next [d]) nonce) := by
  have allowed := allowed_of_live s.core (ok next [d]) noq nor (by
    intro e member c hc
    simp only [ok,List.mem_singleton] at member
    subst e
    rw [auth] at hc
    cases hc
    exact ⟨live,same⟩)
  obtain ⟨error,progress,core,directives⟩ := publish_ok_state s next [d] nonce allowed
  constructor
  · exact error
  · exact progress
  · rw [core]; exact frontier
  · rw [core]; exact pending
  · rw [directives,List.singleton_append,ord,ordinary_retirement,List.filterMap_cons,auth,retirement_authority]
    rfl

theorem invalidate_fields (x : Supervisor.State) :
    (invalidateCut x).binding = x.binding ∧ (invalidateCut x).flight = x.flight ∧ (invalidateCut x).copying = x.copying ∧
    (invalidateCut x).nextNonce = x.nextNonce := by
  unfold invalidateCut
  split <;> exact ⟨rfl,rfl,rfl,rfl⟩

/-! ## Ordinary intents -/

theorem key_live_ack (s : State) (retry : AckRetry) (live : keyLive s retry.key = true) :
    s.core.awaiting = some retry.publication ∧ retry.publication.binding = s.core.binding ∧
    barredInstance s.core s.core.binding.instanceId = false ∧ paused s.core = false := by
  simp only [keyLive,AckRetry.key,RetryKey.binding,RetryKey.nonce,Bool.and_eq_true,beq_iff_eq,
    Bool.not_eq_true'] at live
  exact ⟨live.2.1.1,live.2.1.2,live.1.1.2,live.1.2⟩

theorem run_ack (s : State) (retry : AckRetry) (stored : s.retries.ack = some retry) (ready : retry.status = .ready)
    (within : retry.attemptsIssued < s.profile.maxAckAttempts) (live : keyLive s retry.key = true)
    (cap : capacity s.core ⟨0,0,0⟩ = true) (nf : s.core.flight = none) (nc : s.core.copying = none) :
    Issued s (executeInternal s .ack) := by
  obtain ⟨aw,pb,nb,np⟩ := key_live_ack s retry live
  have kernel := ack_core_ok s.core retry.publication aw pb np nf nc nb cap
  have issued : Issued s (publish s (ackCore s.core retry.publication) 0) := by
    rw [kernel]
    exact publish_ok_issued s _ _ s.core.binding 0 rfl rfl rfl nb rfl (fun _ => rfl) rfl (by simp)
  have notGe : ¬ retry.attemptsIssued ≥ s.profile.maxAckAttempts := by omega
  apply issued_frame s _ _ issued
  all_goals
    simp only [executeInternal,retryAck,stored,ready,bne_self_eq_false,notGe,decide_false,live,Bool.not_true,
      Bool.or_false,Bool.false_eq_true,ite_false]
    repeat' split
    all_goals first | rfl | exact issued.error

theorem run_drain (s : State)
    (slot : s.retries.drain = none ∨ ∃ retry, s.retries.drain = some retry ∧ retry.status = .ready ∧
      retry.attemptsIssued < s.profile.maxDrainAttempts ∧ keyLive s retry.key = true)
    (budget : s.drainsLeft ≠ 0) (member : s.core.grants.contains s.profile.observerGrant = true)
    (aw : s.core.awaiting = none) (queue : s.core.observerQueueEmpty = false)
    (nf : s.core.flight = none) (nc : s.core.copying = none) (nbar : s.core.remountBarrier = false)
    (np : paused s.core = false) (nb : barredInstance s.core s.core.binding.instanceId = false)
    (cap : capacity s.core (grantReservation s.profile.observerGrant) = true) :
    Issued s (executeInternal s .drain) := by
  have kernel := drain_core_ok s.core s.profile.observerGrant member aw queue nf nc nbar np nb cap
  obtain ⟨fb,ff,fc,fn⟩ := invalidate_fields {s.core with flight := some ⟨⟨s.core.binding,s.core.nextNonce,.drainObserver⟩,s.profile.observerGrant,grantReservation s.profile.observerGrant,ByteArray.empty,none⟩, nextNonce := s.core.nextNonce + 1}
  have issued : Issued s (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0) := by
    rw [kernel]
    exact publish_ok_issued s _ _ s.core.binding 0 rfl rfl rfl nb (by rw [fb]) (fun _ => rfl) (by rw [fn]) (by simp [ff])
  have zero : (s.drainsLeft == 0) = false := by simpa using budget
  apply issued_frame s _ _ issued
  all_goals
    rcases slot with hd | ⟨retry,hd,ready,within,live⟩
    · simp only [executeInternal,startDrain,zero,Bool.false_eq_true,ite_false,hd]
      repeat' split
      all_goals first | rfl | exact issued.error
    · simp only [executeInternal,startDrain,zero,Bool.false_eq_true,ite_false,hd,ready,within,live,beq_self_eq_true,
        decide_true,Bool.and_self,ite_true]
      repeat' split
      all_goals first | rfl | exact issued.error

theorem delivery_live_parts (c : Supervisor.State) (id : OriginId) (live : deliveryLive c id = true) :
    (∃ p, completionFor c.broker id = some p) ∧ c.dispositions.contains (.orphan id) = false ∧
    c.broker.deliveries.any (fun d => d.origin == id) = false := by
  simp only [deliveryLive,Bool.and_eq_true,Bool.not_eq_true'] at live
  exact ⟨Option.isSome_iff_exists.mp live.1.1.2,live.1.2,live.2⟩

theorem delivery_head_live (c : Supervisor.State) (id : OriginId) (head : deliveryHead c = some id) :
    deliveryLive c id = true := by
  obtain ⟨entry,found,origin⟩ := Option.map_eq_some_iff.mp head
  have := List.find?_some found
  rw [origin] at this
  exact this

theorem key_live_delivery (s : State) (retry : OriginRetry) (live : keyLive s retry.deliveryKey = true) :
    deliveryLive s.core retry.origin = true ∧ s.core.remountBarrier = false := by
  simp only [keyLive,OriginRetry.deliveryKey,RetryKey.binding,RetryKey.nonce,Bool.and_eq_true,Bool.not_eq_true'] at live
  simp only [deliveryLive,Bool.and_eq_true,Bool.not_eq_true']
  exact ⟨⟨⟨⟨live.2.1.1.1.2,live.2.1.1.2⟩,live.2.1.2⟩,live.2.2⟩,live.2.1.1.1.1⟩

theorem run_delivery (s : State) (id : OriginId) (o : Owned)
    (slot : (s.retries.delivery = none ∧ deliveryHead s.core = some id) ∨ ∃ retry, s.retries.delivery = some retry ∧
      retry.origin = id ∧ retry.status = .ready ∧ retry.attemptsIssued < s.profile.maxDeliveryAttempts ∧
      keyLive s retry.deliveryKey = true)
    (live : deliveryLive s.core id = true)
    (aw : s.core.awaiting = none) (queue : s.core.observerQueueEmpty = true)
    (owner : s.core.owned.find? (fun o => o.origin == id) = some o)
    (nf : s.core.flight = none) (nc : s.core.copying = none) (nbar : s.core.remountBarrier = false)
    (np : paused s.core = false) (nb : barredInstance s.core s.core.binding.instanceId = false)
    (cap : capacity s.core (grantReservation o.grant) = true) :
    Issued s (executeInternal s (.delivery id)) := by
  obtain ⟨⟨p,completion⟩,orphan,fresh⟩ := delivery_live_parts s.core id live
  have kernel := delivery_core_ok s.core id o p aw queue orphan owner completion fresh nf nc nbar np nb cap
  obtain ⟨fb,ff,fc,fn⟩ := invalidate_fields {s.core with flight := some ⟨⟨s.core.binding,s.core.nextNonce,.delivery⟩,o.grant,grantReservation o.grant,p.body,some id⟩, nextNonce := s.core.nextNonce + 1}
  have issued : Issued s (publish s (deliveryCore s.core id) 0) := by
    rw [kernel]
    exact publish_ok_issued s _ _ s.core.binding 0 rfl rfl rfl nb (by rw [fb]) (fun _ => rfl) (by rw [fn]) (by simp [ff])
  apply issued_frame s _ _ issued
  all_goals
    rcases slot with ⟨hd,head⟩ | ⟨retry,hd,origin,ready,within,keyOk⟩
    · simp only [executeInternal,startDelivery,hd,head,beq_self_eq_true,ite_true]
      repeat' split
      all_goals first | rfl | exact issued.error
    · subst id
      simp only [executeInternal,startDelivery,hd,ready,within,keyOk,beq_self_eq_true,decide_true,Bool.and_self,ite_true]
      repeat' split
      all_goals first | rfl | exact issued.error

theorem run_copy (s : State) (id : OriginId)
    (slot : s.retries.copy = none ∨ ∃ retry, s.retries.copy = some retry ∧ retry.origin = id ∧ retry.status = .ready ∧
      retry.attemptsIssued < s.profile.maxCopyAttempts ∧ keyLive s retry.copyKey = true)
    (head : copyHead s.core = some id) (np : paused s.core = false) (nb : barredInstance s.core s.core.binding.instanceId = false)
    (nf : s.core.flight = none) (nc : s.core.copying = none) (aw : s.core.awaiting = none) (nbar : s.core.remountBarrier = false) :
    Issued s (executeInternal s (.copy id)) := by
  obtain ⟨p,kernel⟩ := copy_core_ok s.core id head np nb nf nc aw nbar
  have issued : Issued s (publish s (requestCopy s.core id) 0) := by
    rw [kernel]
    exact publish_ok_issued s _ _ s.core.binding 0 rfl rfl rfl nb rfl (fun _ => rfl) rfl (by simp)
  apply issued_frame s _ _ issued
  all_goals
    rcases slot with hd | ⟨retry,hd,origin,ready,within,live⟩
    · simp only [executeInternal,startCopy,hd]
      repeat' split
      all_goals first | rfl | exact issued.error
    · subst id
      simp only [executeInternal,startCopy,hd,ready,within,live,beq_self_eq_true,decide_true,Bool.and_self,ite_true]
      repeat' split
      all_goals first | rfl | exact issued.error

end LakeportSession.Supervisor.Driver
