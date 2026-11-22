import LakeportSession.Supervisor.DriverAdvanceEquivalence
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! M05 full checked-boot equivalence: every pending flight whose derived
authority is `effectsDenied` carries a zero-command grant, on every checked-boot
trace. Hence the `maxCommands == 0` guard in `peekCall` never decides on a
reachable state. Model proof only. -/

def ControlZero (c : Supervisor.State) : Prop :=
  ∀ f, c.flight = some f → authorityFor f = .effectsDenied → f.grant.maxCommands = 0

theorem cz_none (c : Supervisor.State) (h : c.flight = none) : ControlZero c := by
  intro f hf
  rw [h] at hf
  cases hf

theorem cz_same (c next : Supervisor.State) (h : next.flight = c.flight) (old : ControlZero c) : ControlZero next := by
  intro f hf
  rw [h] at hf
  exact old f hf

theorem cz_fresh (c : Supervisor.State) (f : Flight) (h : c.flight = some f)
    (zero : authorityFor f = .effectsDenied → f.grant.maxCommands = 0) : ControlZero c := by
  intro g hg
  rw [h] at hg
  cases hg
  exact zero

theorem cz_fault (c : Supervisor.State) : ControlZero (fault c).state := by
  unfold fault
  dsimp only
  split <;> exact cz_none _ rfl

theorem cz_candidate_fault (c : Supervisor.State) (target : Nat) : ControlZero (candidateFault c target).state :=
  cz_none _ rfl

theorem cz_invalidate (x : Supervisor.State) (old : ControlZero x) : ControlZero (invalidateCut x) := by
  unfold invalidateCut
  split
  · exact old
  · exact old

theorem cz_publish_actions (c : Supervisor.State) (actions : List Action) (next : Supervisor.State)
    (h : publishActions c actions = some next) : next.flight = c.flight := by
  unfold publishActions at h
  obtain ⟨b,_,equal⟩ := Option.map_eq_some_iff.mp h
  rw [←equal]

theorem cz_begin (c : Supervisor.State) (p : Purpose) (bytes : ByteArray) (g : Grant) (old : ControlZero c)
    (hg : p ≠ .input → p ≠ .drainObserver → p ≠ .delivery → g.maxCommands = 0) :
    ControlZero (beginCall c p bytes g).state := by
  unfold beginCall
  by_cases busy : (c.flight.isSome || c.copying.isSome || (c.remountBarrier && p != .presentationAck) || paused c ||
      barredInstance c c.binding.instanceId) = true
  · rw [ite_eq_left busy]
    exact old
  · rw [ite_eq_right busy]
    by_cases full : (!capacity c (if p == .input || p == .delivery || p == .drainObserver then grantReservation g else ⟨0,0,0⟩)) = true
    · rw [ite_eq_left full]
      exact old
    · rw [ite_eq_right full]
      apply cz_fresh _ _ rfl
      intro control
      apply hg <;> (intro e; subst e; simp [authorityFor] at control)

theorem cz_prepare (c : Supervisor.State) (m : Message) (old : ControlZero c)
    (safe : match m with
      | .drainObserver _ _ | .input _ _ _ | .rejected _ | .trapped _ _ | .remountPrepared _ _ _ | .completion _ _ _ _
      | .observeHost _ _ _ | .composition _ _ _ _ _ | .dispatchUnknown _ _ | .typedPlan _ | .copyFailed _ => True
      | _ => False) :
    ControlZero (Supervisor.prepare c m).state := by
  cases m with
  | drainObserver b g =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact old
      | exact cz_invalidate _ (cz_begin c _ _ g old (fun _ n _ => absurd rfl n))
      | exact cz_begin c _ _ g old (fun _ n _ => absurd rfl n)
      | split
      | dsimp only
  | input b bytes g =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact old
      | exact cz_invalidate _ (cz_begin c _ _ g old (fun n _ _ => absurd rfl n))
      | exact cz_begin c _ _ g old (fun n _ _ => absurd rfl n)
      | split
      | dsimp only
  | rejected t =>
    simp only [Supervisor.prepare,reloadStep]
    repeat' first
      | exact old
      | exact cz_none _ rfl
      | split
      | dsimp only
  | trapped t failure =>
    simp only [Supervisor.prepare,reloadStep]
    repeat' first
      | exact old
      | exact cz_none _ rfl
      | exact cz_fault c
      | split
      | dsimp only
  | remountPrepared t generation buffer =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact old
      | exact cz_none _ rfl
      | exact cz_fault c
      | split
      | dsimp only
  | completion b id principal p =>
    simp only [Supervisor.prepare,Supervisor.completion]
    repeat' first
      | exact old
      | (rename_i next h; exact cz_same _ _ (cz_publish_actions _ _ _ h) old)
      | split
      | dsimp only
  | observeHost b h t =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact old
      | exact cz_same _ _ rfl old
      | split
      | dsimp only
  | composition b node incarnation sequence started =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact old
      | exact cz_same _ _ rfl old
      | split
      | dsimp only
  | dispatchUnknown b id =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact old
      | (rename_i next h; exact cz_same _ _ (cz_publish_actions _ _ _ h) old)
      | split
      | dsimp only
  | typedPlan bytes =>
    simp only [Supervisor.prepare,reloadStep]
    exact old
  | copyFailed t =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact old
      | exact cz_same _ _ rfl old
      | split
      | dsimp only
  | _ => cases safe

theorem cz_filter (c next : Supervisor.State) (keep : Flight → Bool) (h : next.flight = c.flight.filter keep)
    (old : ControlZero c) : ControlZero next := by
  intro f hf
  rw [h] at hf
  exact old f (Option.filter_eq_some_iff.mp hf).1

theorem cz_map_delivery (x : Supervisor.State) (id : OriginId) (old : ControlZero x) :
    ControlZero {x with flight := x.flight.map (fun f => {f with delivery := some id})} := by
  intro f hf
  obtain ⟨f0,h0,equal⟩ := Option.map_eq_some_iff.mp hf
  subst equal
  exact old f0 h0

theorem cz_reload (c : Supervisor.State) (m : Message) (old : ControlZero c)
    (safe : match m with
      | .abortCandidate _ | .loaded _ _ | .validate _ _ _ _ _ _ | .activationAck _ | .activate _ _ | .revert _ => True
      | _ => False) :
    ControlZero (reloadStep c m).state := by
  cases m with
  | abortCandidate id =>
    simp only [reloadStep]
    repeat' first
      | exact old
      | exact cz_filter c _ _ rfl old
      | split
      | dsimp only
  | loaded t effects =>
    simp only [reloadStep]
    repeat' first
      | exact old
      | exact cz_none _ rfl
      | exact cz_candidate_fault _ _
      | split
      | dsimp only
  | validate t rs ds commands buffer claim =>
    simp only [reloadStep]
    repeat' first
      | exact old
      | exact cz_none _ rfl
      | exact cz_candidate_fault _ _
      | split
      | dsimp only
  | activationAck t =>
    simp only [reloadStep]
    repeat' first
      | exact old
      | exact cz_none _ rfl
      | split
      | dsimp only
  | activate id buffer =>
    simp only [reloadStep]
    repeat' first
      | exact old
      | exact cz_fresh _ _ rfl (fun _ => rfl)
      | split
      | dsimp only
  | revert id =>
    simp only [reloadStep]
    repeat' first
      | exact old
      | exact cz_none _ rfl
      | split
      | dsimp only
  | _ => cases safe

theorem cz_offer (c : Supervisor.State) (candidate : Candidate) (old : ControlZero c) : ControlZero (offerCore c candidate).state := by
  simp only [offerCore]
  repeat' first
    | exact old
    | exact cz_fresh _ _ rfl (fun _ => rfl)
    | split
    | dsimp only

theorem cz_cut (c : Supervisor.State) (old : ControlZero c) : ControlZero (cutCore c).state := by
  simp only [cutCore]
  repeat' first
    | exact old
    | exact cz_fresh _ _ rfl (fun _ => rfl)
    | split
    | dsimp only

theorem cz_checkpoint (c : Supervisor.State) (t : Token) (cp : Checkpoint) (old : ControlZero c) :
    ControlZero (checkpointCore c t cp).state := by
  simp only [checkpointCore]
  repeat' first
    | exact old
    | exact cz_candidate_fault _ _
    | exact cz_fresh _ _ rfl (fun _ => rfl)
    | split
    | dsimp only

theorem cz_ack (c : Supervisor.State) (pub : Publication) (old : ControlZero c) : ControlZero (ackCore c pub).state := by
  simp only [ackCore]
  split
  · exact old
  · exact cz_begin c _ _ _ old (fun _ _ _ => rfl)

theorem cz_presentation_failed (c : Supervisor.State) (pub : Publication) (old : ControlZero c) :
    ControlZero (presentationFailedCore c pub).state := by
  simp only [presentationFailedCore]
  split
  · exact old
  · split
    · exact cz_fault c
    · exact cz_begin c _ _ _ old (fun _ _ _ => rfl)

theorem cz_presented (c : Supervisor.State) (t : Token) (commit : PresentationCommitId) (count : Nat) (empty : Bool)
    (old : ControlZero c) : ControlZero (presentedReply c t commit count empty).state := by
  simp only [presentedReply]
  repeat' first
    | exact old
    | exact cz_none _ rfl
    | exact cz_fault c
    | split
    | dsimp only

theorem cz_copied (c : Supervisor.State) (copy : Copy) (old : ControlZero c) : ControlZero (copied c copy).state := by
  simp only [copied]
  repeat' first
    | exact old
    | exact cz_same _ _ rfl old
    | split
    | dsimp only

theorem cz_accept (c : Supervisor.State) (reply : Accepted) (old : ControlZero c) : ControlZero (acceptCore c reply).state := by
  simp only [acceptCore,acceptReply]
  repeat' first
    | exact old
    | exact cz_none _ rfl
    | exact cz_fault c
    | exact cz_candidate_fault _ _
    | split
    | dsimp only

theorem cz_delivery (c : Supervisor.State) (id : OriginId) (old : ControlZero c) : ControlZero (deliveryCore c id).state := by
  simp only [deliveryCore]
  repeat' first
    | exact old
    | exact cz_begin c _ _ _ old (fun _ _ n => absurd rfl n)
    | exact cz_invalidate _ (cz_map_delivery _ id (cz_begin c _ _ _ old (fun _ _ n => absurd rfl n)))
    | split
    | dsimp only

theorem cz_request_copy (c : Supervisor.State) (id : OriginId) (old : ControlZero c) : ControlZero (requestCopy c id).state := by
  simp only [requestCopy]
  repeat' first
    | exact old
    | exact cz_same _ _ rfl old
    | split
    | dsimp only

theorem cz_finish (old : Supervisor.State) (p : Supervisor.Result) (n : Nat) (h0 : ControlZero old) (hp : ControlZero p.state) :
    ControlZero (finishCore old p n).state := by
  unfold finishCore
  split
  · exact h0
  · intro f hf
    change (admitProposal old p).state.flight = some f at hf
    unfold admitProposal at hf
    dsimp only at hf
    split at hf
    · exact hp f hf
    · exact cz_fault old f hf

theorem cz_publish (s : State) (p : Supervisor.Result) (n : Nat) (old : ControlZero s.core) (hp : ControlZero p.state) :
    ControlZero (publish s p n).state.core := by
  have finished := cz_finish s.core p n old hp
  unfold publish
  dsimp only
  unfold adoptCore
  split
  · exact old
  · exact finished

theorem cz_receive (s : State) (message : External) (old : ControlZero s.core) : ControlZero (receive s message).state.core := by
  cases message with
  | input binding bytes =>
    have h := cz_publish s _ 0 old (cz_prepare _ (.input binding bytes s.profile.inputGrant) old trivial)
    simp only [receive]
    repeat' first | exact h | split | dsimp only
  | rejected token =>
    have h := cz_publish s _ 0 old (cz_prepare _ (.rejected token) old trivial)
    simp only [receive,rejectCall]
    repeat' first | exact h | split | dsimp only
  | accepted reply =>
    have h := cz_publish s _ 0 old (cz_accept _ reply old)
    simp only [receive,acceptCall]
    repeat' first | exact h | split | dsimp only
  | trapped token failure => exact cz_publish s _ 0 old (cz_prepare _ (.trapped token failure) old trivial)
  | presentationFailed pub => exact cz_publish s _ 0 old (cz_presentation_failed _ pub old)
  | remountPrepared token generation buffer =>
    exact cz_publish s _ 0 old (cz_prepare _ (.remountPrepared token generation buffer) old trivial)
  | hostAck pub =>
    have h := cz_publish s _ 0 old (cz_ack _ pub old)
    simp only [receive,startAck]
    repeat' first | exact old | exact h | split | dsimp only
  | presented token commit count empty => exact cz_publish s _ 0 old (cz_presented _ token commit count empty old)
  | copied copy => exact cz_publish s _ _ old (cz_copied _ copy old)
  | copyFailed token =>
    have h := cz_publish s _ 0 old (cz_prepare _ (.copyFailed token) old trivial)
    simp only [receive,failCopy]
    repeat' first | exact h | split | dsimp only
  | completion binding origin principal payload =>
    exact cz_publish s _ 0 old (cz_prepare _ (.completion binding origin principal payload) old trivial)
  | observeHost binding idle transient => exact cz_publish s _ 0 old (cz_prepare _ (.observeHost binding idle transient) old trivial)
  | composition binding node incarnation sequence started =>
    exact cz_publish s _ 0 old (cz_prepare _ (.composition binding node incarnation sequence started) old trivial)
  | dispatchUnknown binding origin => exact cz_publish s _ 0 old (cz_prepare _ (.dispatchUnknown binding origin) old trivial)
  | remounted token =>
    simp only [receive]
    split
    · exact old
    · split
      · exact old
      · rename_i pub _
        have h := cz_publish s _ 0 old (cz_ack _ pub old)
        simp only [startAck]
        repeat' first | exact old | exact h | split | dsimp only
  | remountFailed token failure =>
    have h := cz_publish s _ 0 old (cz_fault s.core)
    simp only [receive,firstRemountFailure]
    repeat' first | exact old | exact h | split | dsimp only
  | resume key =>
    simp only [receive,resume]
    split
    · exact old
    · exact old
  | typedPlan bytes => exact cz_publish s _ 0 old (cz_prepare _ (.typedPlan bytes) old trivial)
  | abortCandidate id => exact cz_publish s _ 0 old (cz_reload _ (.abortCandidate id) old trivial)
  | offer candidate profile =>
    have h := cz_publish s _ 0 old (cz_offer _ candidate old)
    simp only [receive]
    repeat' first | exact old | exact h | split | dsimp only
  | loaded token effects => exact cz_publish s _ 0 old (cz_reload _ (.loaded token effects) old trivial)
  | checkpoint token checkpoint => exact cz_publish s _ 0 old (cz_checkpoint _ token checkpoint old)
  | validate token receipts dispositions commands buffer claim =>
    have h := cz_publish s _ 0 old (cz_reload _ (.validate token receipts dispositions commands buffer claim) old trivial)
    simp only [receive]
    repeat' first | exact old | exact h | split | dsimp only
  | activationAck token => exact cz_publish s _ 0 old (cz_reload _ (.activationAck token) old trivial)

theorem cz_internal (s : State) (intent : Internal) (old : ControlZero s.core) :
    ControlZero (executeInternal s intent).state.core := by
  cases intent with
  | ack =>
    simp only [executeInternal,retryAck]
    split
    · exact old
    · rename_i previous _
      have h := cz_publish s _ 0 old (cz_ack _ previous.publication old)
      repeat' first | exact old | exact h | split | dsimp only
  | drain =>
    have h := cz_publish s _ 0 old (cz_prepare _ (.drainObserver s.core.binding s.profile.observerGrant) old trivial)
    simp only [executeInternal,startDrain]
    repeat' first | exact old | exact h | split | dsimp only
  | delivery origin =>
    have h := cz_publish s _ 0 old (cz_delivery _ origin old)
    simp only [executeInternal,startDelivery]
    repeat' first | exact old | exact h | split | dsimp only
  | copy origin =>
    have h := cz_publish s _ 0 old (cz_request_copy _ origin old)
    simp only [executeInternal,startCopy]
    repeat' first | exact old | exact h | split | dsimp only
  | cut id =>
    have h := cz_publish s _ 0 old (cz_cut _ old)
    simp only [executeInternal]
    repeat' first | exact old | exact h | split | dsimp only
  | activate id buffer =>
    have h := cz_publish s _ 0 old (cz_reload _ (.activate id buffer) old trivial)
    simp only [executeInternal]
    repeat' first | exact old | exact h | split | dsimp only
  | revertPending id =>
    have h := cz_publish s _ 0 old (cz_reload _ (.revert id) old trivial)
    simp only [executeInternal]
    repeat' first | exact old | exact h | split | dsimp only
  | abandonCut id =>
    have h := cz_publish s _ 0 old (cz_reload _ (.abortCandidate id) old trivial)
    simp only [executeInternal]
    repeat' first | exact old | exact h | split | dsimp only

theorem cz_trace (s : State) (events : List Event) (old : ControlZero s.core) : ControlZero (trace s events).core := by
  induction events generalizing s with
  | nil => exact old
  | cons event rest ih =>
    apply ih
    cases event with
    | external message => exact cz_receive s message old
    | internal intent => exact cz_internal s intent old

/-- M05 equivalence: on every checked-boot trace, every pending flight with
control (`effectsDenied`) authority carries a zero-command grant, so the
`peekCall` control guard never refuses a reachable call. -/
theorem boot_trace_control_flight_zero (initial : State) (events : List Event) (checked : CheckedBoot initial)
    (flight : Flight) (pending : (trace initial events).core.flight = some flight)
    (control : authorityFor flight = .effectsDenied) : flight.grant.maxCommands = 0 := by
  have start : ControlZero initial.core := by
    obtain ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩ := checked
    unfold boot at booted
    split at booted
    · simp only [Except.ok.injEq] at booted
      subst initial
      exact cz_none _ rfl
    · simp at booted
  exact cz_trace initial events start flight pending control

/-- Corollary in the guard's own terms: the peeked kernel flight passes the guard. -/
theorem boot_trace_peek_control_guard (initial : State) (events : List Event) (checked : CheckedBoot initial)
    (token : Token) (flight : Flight) (peeked : Supervisor.peekCall (trace initial events).core token = some flight)
    (control : authorityFor flight = .effectsDenied) : (flight.grant.maxCommands == 0) = true := by
  have pending : (trace initial events).core.flight = some flight := (Option.filter_eq_some_iff.mp peeked).1
  simp only [boot_trace_control_flight_zero initial events checked flight pending control,beq_self_eq_true]

end LakeportSession.Supervisor.Driver
