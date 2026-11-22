import LakeportSession.Supervisor.DriverPublicSlots
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! Public checked-boot theorem behind the M11 equivalence: a retained ack retry
that is waiting or ready has strictly fewer issued attempts than the current
profile maximum. Rejection exhausts at the maximum, resume preserves the count,
and every route change (the only profile change) clears all retry records. -/

def AckBelow (s : State) : Prop :=
  ∀ r, s.retries.ack = some r → (r.status = .waiting ∨ r.status = .ready) → r.attemptsIssued < s.profile.maxAckAttempts

theorem below_frame (s next : State) (old : AckBelow s)
    (profile : next.profile = s.profile) (ack : next.retries.ack = s.retries.ack) : AckBelow next := by
  intro r present
  rw [ack] at present
  rw [profile]
  exact old r present

theorem below_flying (s : State) (r : AckRetry) (leg : RemountLeg) (flying : r.status = .flying) :
    AckBelow {s with retries := {s.retries with ack := some r},remountLeg := leg} := by
  intro other present status
  have equal : r = other := Option.some.inj present
  subst equal
  rw [flying] at status
  rcases status with e | e <;> cases e

theorem below_flying_plain (s : State) (r : AckRetry) (flying : r.status = .flying) :
    AckBelow {s with retries := {s.retries with ack := some r}} := by
  intro other present status
  have equal : r = other := Option.some.inj present
  subst equal
  rw [flying] at status
  rcases status with e | e <;> cases e

theorem adopt_below (s : State) (result : Supervisor.Result) (old : AckBelow s) : AckBelow (adoptCore s result) := by
  by_cases ordinary : (result.error.isSome && result.error != some .appContractFault) = true
  · simp only [adoptCore,ite_eq_left ordinary]
    exact old
  · simp only [adoptCore,ite_eq_right ordinary]
    by_cases changed : (result.state.binding != s.core.binding) = true
    · simp only [changed,Bool.true_or,ite_true]
      intro r present
      cases present
    · have same : result.state.binding = s.core.binding := by simp_all
      have profile := profile_after_same_binding s result.state same
      simp only [profile,changed,Bool.false_or]
      split
      · intro r present
        cases present
      · intro r present
        exact old r (Option.filter_eq_some_iff.mp present).1

theorem publish_below (s : State) (proposal : Supervisor.Result) (nonce : Nat) (old : AckBelow s) :
    AckBelow (publish s proposal nonce).state := adopt_below s _ old

theorem start_ack_below (s : State) (pub : Publication) (remount : Option Token) (old : AckBelow s) :
    AckBelow (startAck s pub remount).state := by
  have published := publish_below s (ackCore s.core pub) 0 old
  simp only [startAck]
  repeat' first
    | exact old
    | exact published
    | (solve | exact below_flying _ _ _ rfl)
    | split
    | dsimp only

theorem retry_ack_below (s : State) (old : AckBelow s) : AckBelow (retryAck s).state := by
  cases stored : s.retries.ack with
  | none => simp only [retryAck,stored]; exact old
  | some previous =>
    have published := publish_below s (ackCore s.core previous.publication) 0 old
    simp only [retryAck,stored]
    repeat' first
      | exact old
      | exact published
      | (solve | exact below_flying_plain _ _ rfl)
      | split
      | dsimp only

theorem rejected_below (s : State) (token : Token) (old : AckBelow s) : AckBelow (rejectCall s token).state := by
  have published := publish_below s (Supervisor.prepare s.core (.rejected token)) 0 old
  simp only [rejectCall]
  split
  · exact published
  · rename_i kept
    have same : (publish s (Supervisor.prepare s.core (.rejected token))).state.core.binding = s.core.binding := by
      simp only [Bool.or_eq_true,not_or,bne_iff_ne,ne_eq,Classical.not_not] at kept
      exact kept.1.2
    have profile := publish_same_binding_profile s _ 0 same
    intro r present status
    simp only at present
    rw [profile]
    rcases Option.map_eq_some_iff.mp present with ⟨previous,found,equal⟩
    subst r
    by_cases c : (previous.status == .flying && previous.attempt == token) = true
    · rw [ite_eq_left c] at status ⊢
      simp only [afterRejection] at status ⊢
      split at status
      · assumption
      · rcases status with e | e <;> cases e
    · rw [ite_eq_right c] at status ⊢
      exact old previous found status

theorem resume_profile_eq (s : State) (key : RetryKey) : (resume s key).state.profile = s.profile := by
  unfold resume
  split <;> rfl

theorem resume_below (s : State) (key : RetryKey) (old : AckBelow s) : AckBelow (resume s key).state := by
  intro r present status
  rw [resume_profile_eq]
  rcases resumed_ack_record_delta s key r present with kept | ⟨previous,stored,waiting,_,_,equal⟩
  · exact old r kept status
  · subst r
    exact old previous stored (Or.inl waiting)

theorem copy_failure_below (s : State) (token : Token) (old : AckBelow s) : AckBelow (failCopy s token).state := by
  have published := publish_below s (Supervisor.prepare s.core (.copyFailed token)) 0 old
  simp only [failCopy]
  repeat' first
    | exact published
    | exact below_frame _ _ published rfl rfl
    | split
    | dsimp only

theorem accepted_below (s : State) (reply : Accepted) (old : AckBelow s) : AckBelow (acceptCall s reply).state := by
  have published := publish_below s (acceptCore s.core reply) 0 old
  simp only [acceptCall]
  split
  · exact published
  · exact below_frame _ _ published rfl rfl

theorem remount_failure_below (s : State) (token : Token) (failure : RemountFailure) (old : AckBelow s) :
    AckBelow (firstRemountFailure s token failure).state := by
  have published := publish_below s (fault s.core) 0 old
  simp only [firstRemountFailure]
  repeat' first
    | exact old
    | exact below_frame _ _ old rfl rfl
    | exact below_frame _ _ published rfl rfl
    | split
    | dsimp only

theorem receive_below (s : State) (message : External) (old : AckBelow s) : AckBelow (receive s message).state := by
  cases message with
  | rejected token => exact rejected_below s token old
  | accepted reply => exact accepted_below s reply old
  | hostAck pub => exact start_ack_below s pub none old
  | copyFailed token => exact copy_failure_below s token old
  | remountFailed token failure => exact remount_failure_below s token failure old
  | resume key => exact resume_below s key old
  | remounted token =>
    simp only [receive]
    repeat' first | exact old | exact start_ack_below s _ _ old | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact old
    | some reload =>
      have safe := publish_below s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0 old
      simp only [receive,hr]
      repeat' first | exact old | exact safe | dsimp only | split
  | offer candidate profile =>
    have safe := publish_below s (offerCore s.core candidate) 0 old
    simp only [receive]
    repeat' first | exact old | exact safe | exact below_frame _ _ safe rfl rfl | dsimp only | split
  | input binding bytes =>
    have safe := publish_below s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact below_frame _ _ safe rfl rfl | dsimp only | split
  | copied copy => exact publish_below s _ _ old
  | trapped token failure => exact publish_below s _ _ old
  | presentationFailed pub => exact publish_below s _ _ old
  | remountPrepared token generation buffer => exact publish_below s _ _ old
  | presented token commit count empty => exact publish_below s _ _ old
  | completion binding origin principal payload => exact publish_below s _ _ old
  | observeHost binding idle transient => exact publish_below s _ _ old
  | composition binding node incarnation sequence started => exact publish_below s _ _ old
  | dispatchUnknown binding origin => exact publish_below s _ _ old
  | typedPlan bytes => exact publish_below s _ _ old
  | abortCandidate id => exact publish_below s _ _ old
  | loaded token effects => exact publish_below s _ _ old
  | checkpoint token checkpoint => exact publish_below s _ _ old
  | activationAck token => exact publish_below s _ _ old

theorem internal_below (s : State) (intent : Internal) (old : AckBelow s) : AckBelow (executeInternal s intent).state := by
  cases intent with
  | ack => exact retry_ack_below s old
  | drain =>
    have safe := publish_below s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 old
    simp only [executeInternal,startDrain]
    repeat' first | exact old | exact safe | exact below_frame _ _ safe rfl rfl | exact below_frame _ _ old rfl rfl | dsimp only | split
  | delivery origin =>
    have safe := publish_below s (deliveryCore s.core origin) 0 old
    simp only [executeInternal,startDelivery]
    repeat' first | exact old | exact safe | exact below_frame _ _ safe rfl rfl | exact below_frame _ _ old rfl rfl | dsimp only | split
  | copy origin =>
    have safe := publish_below s (requestCopy s.core origin) 0 old
    simp only [executeInternal,startCopy]
    repeat' first | exact old | exact safe | exact below_frame _ _ safe rfl rfl | exact below_frame _ _ old rfl rfl | dsimp only | split
  | cut id =>
    have safe := publish_below s (cutCore s.core) 0 old
    simp only [executeInternal]
    repeat' first | exact safe | exact below_frame _ _ old rfl rfl | exact old | dsimp only | split
  | activate id buffer =>
    have safe := publish_below s (reloadStep s.core (.activate id buffer)) 0 old
    simp only [executeInternal]
    repeat' first | exact safe | exact below_frame _ _ old rfl rfl | exact old | dsimp only | split
  | revertPending id =>
    have safe := publish_below s (reloadStep s.core (.revert id)) 0 old
    simp only [executeInternal]
    repeat' first | exact safe | exact below_frame _ _ old rfl rfl | exact old | dsimp only | split
  | abandonCut id =>
    have safe := publish_below s (reloadStep s.core (.abortCandidate id)) 0 old
    simp only [executeInternal]
    repeat' first | exact safe | exact below_frame _ _ old rfl rfl | exact old | dsimp only | split

theorem event_below (s : State) (event : Event) (old : AckBelow s) : AckBelow (eventStep s event).state := by
  cases event with
  | external message => exact receive_below s message old
  | internal intent => exact internal_below s intent old

theorem trace_below (s : State) (events : List Event) (old : AckBelow s) : AckBelow (trace s events) := by
  induction events generalizing s with
  | nil => exact old
  | cons event rest ih => exact ih _ (event_below s event old)

theorem boot_below (initial : State) (checked : CheckedBoot initial) : AckBelow initial := by
  obtain ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩ := checked
  unfold boot at booted
  split at booted
  · simp only [Except.ok.injEq] at booted
    subst initial
    intro r present
    cases present
  · simp at booted

/-- M11 equivalence theorem: on every checked-boot trace, a retained waiting or
ready ack retry is strictly below the current ack-attempt maximum, so the
`attemptsIssued ≥ maxAckAttempts` guard in `retryAck` (and the matching selector
conjunct in `ackSelect`) never decides a reachable ready record. -/
theorem ack_waiting_or_ready_below_max (initial : State) (events : List Event) (checked : CheckedBoot initial)
    (retry : AckRetry) (stored : (trace initial events).retries.ack = some retry)
    (status : retry.status = .waiting ∨ retry.status = .ready) :
    retry.attemptsIssued < (trace initial events).profile.maxAckAttempts :=
  trace_below initial events (boot_below initial checked) retry stored status

end LakeportSession.Supervisor.Driver
