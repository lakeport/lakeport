import LakeportSession.Supervisor.CallProgress
namespace LakeportSession.Supervisor.Calls
set_option autoImplicit false

/-- A proof-level historical mint cause, not retained runtime retry authority. -/
def HostLeg (s : State) (m : Message) : Prop :=
  (∃ p, m = .hostAck p ∧ p.binding = s.binding ∧ s.awaiting = some p) ∨
  (∃ t, m = .remounted t ∧ s.remountToken = some t ∧ t.binding = s.binding ∧ s.remountBarrier = true)

def RetainedAck (s next : State) : Prop :=
  ∀ f, next.flight = some f → f.token.purpose = .presentationAck →
    ∃ previous, s.flight = some previous ∧ f.token = previous.token

def AckProgress (s : State) (m : Message) (next : State) : Prop :=
  ∀ f, next.flight = some f → f.token.purpose = .presentationAck →
    (∃ previous, s.flight = some previous ∧ f.token = previous.token) ∨ HostLeg s m

theorem retained_of_unchanged_nonce (s next : State) (hp : Progress s next)
    (hn : next.nextNonce = s.nextNonce) : RetainedAck s next := by
  intro f hf _
  rcases hp f hf with old | fresh
  · exact old
  · omega

theorem retained_frame (s next : State) (hf : next.flight = s.flight) : RetainedAck s next := by
  intro f he _
  exact ⟨f,hf.symm.trans he,rfl⟩

theorem retained_no_flight (s next : State) (hf : next.flight = none) : RetainedAck s next := by
  intro f he _
  rw [hf] at he
  cases he

theorem retained_nonack (s next : State) (f : Flight) (hf : next.flight = some f)
    (hp : f.token.purpose ≠ .presentationAck) : RetainedAck s next := by
  intro current he hpurpose
  have eq := Option.some.inj (hf.symm.trans he)
  subst current
  exact False.elim (hp hpurpose)

theorem retained_begin (s : State) (p : Purpose) (bytes : ByteArray) (g : Grant)
    (hp : p ≠ .presentationAck) : RetainedAck s (beginCall s p bytes g).state := by
  unfold beginCall
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_nonack s _ _ rfl hp)
    | split
    | dsimp only

theorem retained_fault (s : State) : RetainedAck s (fault s).state :=
  retained_of_unchanged_nonce s _ (fault_progress s) (fault_nonce s)

theorem retained_accepted (s : State) (a : Accepted) : RetainedAck s (acceptReply s a).state :=
  retained_of_unchanged_nonce s _ (accepted_progress s a) (accepted_nonce s a)

theorem retained_presented (s : State) (t : Token) (c : PresentationCommitId) (n : Nat) (ready : Bool) :
    RetainedAck s (presentedReply s t c n ready).state :=
  retained_of_unchanged_nonce s _ (presented_progress s t c n ready) (presented_nonce s t c n ready)

theorem retained_completion (s : State) (id : OriginId) (principal : Nat) (p : Payload) :
    RetainedAck s (completion s id principal p).state :=
  retained_of_unchanged_nonce s _ (completion_progress s id principal p) (completion_nonce s id principal p)

theorem retained_filter (s next : State) (p : Flight → Bool) (hf : next.flight = s.flight.filter p) :
    RetainedAck s next := by
  intro f he _
  rw [hf] at he
  cases hs : s.flight with
  | none => simp [hs] at he
  | some old =>
    simp [hs,Option.filter] at he
    rcases he with ⟨_,rfl⟩
    exact ⟨old,rfl,rfl⟩

theorem retained_reload (s : State) (m : Message) : RetainedAck s (reloadStep s m).state := by
  cases m <;> simp only [reloadStep]
  all_goals
    repeat' first
      | (solve | exact retained_frame s _ rfl)
      | (solve | exact retained_no_flight s _ rfl)
      | (solve | simp [RetainedAck,ok])
      | (solve | exact retained_filter s _ _ rfl)
      | split
      | dsimp only

theorem ack_from_retained (s : State) (m : Message) (next : State) (h : RetainedAck s next) :
    AckProgress s m next := by
  intro f hf hp
  exact Or.inl (h f hf hp)

theorem ack_from_leg (s : State) (m : Message) (next : State) (h : HostLeg s m) : AckProgress s m next := by
  intro _ _ _
  exact Or.inr h

theorem host_ack_progress (s : State) (p : Publication) : AckProgress s (.hostAck p) (ack s p).state := by
  unfold ack
  split
  · exact ack_from_retained s _ _ (retained_frame s _ rfl)
  · split
    · exact ack_from_retained s _ _ (retained_frame s _ rfl)
    · apply ack_from_leg
      apply Or.inl
      refine ⟨p,rfl,?_,?_⟩ <;> simp_all

theorem remounted_ack_progress (s : State) (t : Token) : AckProgress s (.remounted t) (prepare s (.remounted t)).state := by
  simp only [prepare]
  split
  · exact ack_from_retained s _ _ (retained_frame s _ rfl)
  · apply ack_from_leg
    apply Or.inr
    refine ⟨t,rfl,?_,?_,?_⟩ <;> simp_all

theorem retained_invalidate (s next : State) (h : RetainedAck s next) : RetainedAck s (invalidateCut next) := by
  unfold invalidateCut
  split <;> exact h

theorem retained_delivery_map (s next : State) (id : OriginId) (h : RetainedAck s next) :
    RetainedAck s {next with flight := next.flight.map fun f => {f with delivery := some id}} := by
  intro f hf hp
  cases hs : next.flight with
  | none => simp [hs] at hf
  | some old =>
    simp [hs] at hf
    subst f
    exact h old hs hp

theorem retained_copy_request (s : State) (id : OriginId) : RetainedAck s (requestCopy s id).state := by
  unfold requestCopy
  repeat' first | (solve | exact retained_frame s _ rfl) | split | dsimp only

theorem retained_copied (s : State) (c : Copy) : RetainedAck s (copied s c).state := by
  unfold copied
  repeat' first | (solve | exact retained_frame s _ rfl) | split | dsimp only

theorem retained_published (s next : State) (as : List Action) (hp : publishActions s as = some next) : RetainedAck s next :=
  retained_frame s next (published_fields s next as hp).1

theorem retained_message_drainObserver (s : State) (binding : Binding) (grant : Grant) : RetainedAck s (prepare s (.drainObserver binding grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_input (s : State) (binding : Binding) (bytes : ByteArray) (grant : Grant) : RetainedAck s (prepare s (.input binding bytes grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_rejected (s : State) (token : Token) : RetainedAck s (prepare s (.rejected token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_accepted (s : State) (reply : Accepted) : RetainedAck s (prepare s (.accepted reply)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_trapped (s : State) (token : Token) (failure : CallFailure) : RetainedAck s (prepare s (.trapped token failure)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_presentationFailed (s : State) (publication : Publication) : RetainedAck s (prepare s (.presentationFailed publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_remountPrepared (s : State) (token : Token) (generation buffer : Nat) : RetainedAck s (prepare s (.remountPrepared token generation buffer)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat) (observerQueueEmpty : Bool) : RetainedAck s (prepare s (.presented token commit count observerQueueEmpty)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_requestCopy (s : State) (origin : OriginId) : RetainedAck s (prepare s (.requestCopy origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_copied (s : State) (copy : Copy) : RetainedAck s (prepare s (.copied copy)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_copyFailed (s : State) (token : Token) : RetainedAck s (prepare s (.copyFailed token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_completion (s : State) (binding : Binding) (origin : OriginId) (principal : Nat) (payload : Payload) : RetainedAck s (prepare s (.completion binding origin principal payload)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_requestDelivery (s : State) (origin : OriginId) : RetainedAck s (prepare s (.requestDelivery origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_delivered (s : State) (token : Token) (origin : OriginId) (commit : AppCommitId) : RetainedAck s (prepare s (.delivered token origin commit)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_observeHost (s : State) (binding : Binding) (idle transient : Bool) : RetainedAck s (prepare s (.observeHost binding idle transient)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_composition (s : State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool) : RetainedAck s (prepare s (.composition binding node incarnation sequence started)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_dispatchUnknown (s : State) (binding : Binding) (origin : OriginId) : RetainedAck s (prepare s (.dispatchUnknown binding origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_typedPlan (s : State) (bytes : ByteArray) : RetainedAck s (prepare s (.typedPlan bytes)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_abortCandidate (s : State) (candidate : Nat) : RetainedAck s (prepare s (.abortCandidate candidate)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_offer (s : State) (candidate : Candidate) : RetainedAck s (prepare s (.offer candidate)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_loaded (s : State) (token : Token) (effects : List Command) : RetainedAck s (prepare s (.loaded token effects)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_turnEnd (s : State)  : RetainedAck s (prepare s (.turnEnd)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_checkpoint (s : State) (token : Token) (checkpoint : Checkpoint) : RetainedAck s (prepare s (.checkpoint token checkpoint)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_validate (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition) (rebuildCommands : List Command) (buffer : Nat) (claim : RebuildClaim) : RetainedAck s (prepare s (.validate token receipts dispositions rebuildCommands buffer claim)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_activate (s : State) (candidate : Nat) (buffer : Nat) : RetainedAck s (prepare s (.activate candidate buffer)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_activationAck (s : State) (token : Token) : RetainedAck s (prepare s (.activationAck token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem retained_message_revert (s : State) (candidate : Nat) : RetainedAck s (prepare s (.revert candidate)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact retained_frame s _ rfl)
    | (solve | exact retained_no_flight s _ rfl)
    | (solve | exact retained_reload s _)
    | (solve | exact retained_accepted s _)
    | (solve | exact retained_presented s _ _ _ _)
    | (solve | exact retained_completion s _ _ _)
    | (solve | exact retained_copy_request s _)
    | (solve | exact retained_copied s _)
    | (solve | exact retained_fault s)
    | (solve | exact retained_begin s _ _ _ (by decide))
    | (solve | exact retained_invalidate s _ (retained_begin s _ _ _ (by decide)))
    | (solve | exact retained_delivery_map s _ _ (retained_begin s _ _ _ (by decide)))
    | split
    | dsimp only
  all_goals exact retained_published s _ _ (by assumption)

theorem prepare_ack_progress (s : State) (m : Message) : AckProgress s m (prepare s m).state := by
  cases m with
  | drainObserver binding grant => exact ack_from_retained s _ _ (retained_message_drainObserver s binding grant)
  | input binding bytes grant => exact ack_from_retained s _ _ (retained_message_input s binding bytes grant)
  | rejected token => exact ack_from_retained s _ _ (retained_message_rejected s token)
  | accepted reply => exact ack_from_retained s _ _ (retained_message_accepted s reply)
  | trapped token failure => exact ack_from_retained s _ _ (retained_message_trapped s token failure)
  | presentationFailed publication => exact ack_from_retained s _ _ (retained_message_presentationFailed s publication)
  | remountPrepared token generation buffer => exact ack_from_retained s _ _ (retained_message_remountPrepared s token generation buffer)
  | hostAck publication => exact host_ack_progress s publication
  | presented token commit count observerQueueEmpty => exact ack_from_retained s _ _ (retained_message_presented s token commit count observerQueueEmpty)
  | requestCopy origin => exact ack_from_retained s _ _ (retained_message_requestCopy s origin)
  | copied copy => exact ack_from_retained s _ _ (retained_message_copied s copy)
  | copyFailed token => exact ack_from_retained s _ _ (retained_message_copyFailed s token)
  | completion binding origin principal payload => exact ack_from_retained s _ _ (retained_message_completion s binding origin principal payload)
  | requestDelivery origin => exact ack_from_retained s _ _ (retained_message_requestDelivery s origin)
  | delivered token origin commit => exact ack_from_retained s _ _ (retained_message_delivered s token origin commit)
  | observeHost binding idle transient => exact ack_from_retained s _ _ (retained_message_observeHost s binding idle transient)
  | composition binding node incarnation sequence started => exact ack_from_retained s _ _ (retained_message_composition s binding node incarnation sequence started)
  | dispatchUnknown binding origin => exact ack_from_retained s _ _ (retained_message_dispatchUnknown s binding origin)
  | remounted token => exact remounted_ack_progress s token
  | typedPlan bytes => exact ack_from_retained s _ _ (retained_message_typedPlan s bytes)
  | abortCandidate candidate => exact ack_from_retained s _ _ (retained_message_abortCandidate s candidate)
  | offer candidate => exact ack_from_retained s _ _ (retained_message_offer s candidate)
  | loaded token effects => exact ack_from_retained s _ _ (retained_message_loaded s token effects)
  | turnEnd => exact ack_from_retained s _ _ (retained_message_turnEnd s)
  | checkpoint token checkpoint => exact ack_from_retained s _ _ (retained_message_checkpoint s token checkpoint)
  | validate token receipts dispositions rebuildCommands buffer claim => exact ack_from_retained s _ _ (retained_message_validate s token receipts dispositions rebuildCommands buffer claim)
  | activate candidate buffer => exact ack_from_retained s _ _ (retained_message_activate s candidate buffer)
  | activationAck token => exact ack_from_retained s _ _ (retained_message_activationAck s token)
  | revert candidate => exact ack_from_retained s _ _ (retained_message_revert s candidate)

theorem begin_not_contract_fault (s : State) (p : Purpose) (bytes : ByteArray) (g : Grant) :
    (beginCall s p bytes g).error ≠ some .appContractFault := by
  unfold beginCall
  repeat' first | (solve | decide) | (solve | simp [reject,ok]) | split | dsimp only

theorem leg_not_contract_fault (s : State) (m : Message) (h : HostLeg s m) :
    (prepare s m).error ≠ some .appContractFault := by
  rcases h with ⟨p,rfl,_,_⟩ | ⟨t,rfl,_,_,_⟩
  · simp only [prepare,ack]
    repeat' first | (solve | simp [reject]) | (solve | exact begin_not_contract_fault s _ _ _) | split | dsimp only
  · simp only [prepare]
    repeat' first | (solve | simp [reject]) | (solve | exact begin_not_contract_fault s _ _ _) | split | dsimp only

def AdmittedAckProgress (s : State) (m : Message) (next : State) : Prop :=
  ∀ f, next.flight = some f → f.token.purpose = .presentationAck →
    (∃ previous, s.flight = some previous ∧ f.token = previous.token) ∨
      (HostLeg s m ∧ (step s m).error = none)

theorem step_ack_progress (s : State) (m : Message) : AdmittedAckProgress s m (step s m).state := by
  intro f hf hp
  unfold step at hf ⊢
  dsimp only at hf ⊢
  split at hf
  · rename_i hbranch
    simp only [ite_eq_left hbranch]
    exact Or.inl ⟨f,hf,rfl⟩
  · rename_i hbranch
    simp only [ite_eq_right hbranch]
    rcases TargetPolicy.admitted_fields s (prepare s m) with good | bad
    · have hselected : (prepare s m).state.flight = some f := good.2.2.2.1.symm.trans hf
      rcases prepare_ack_progress s m f hselected hp with old | leg
      · exact Or.inl old
      · apply Or.inr
        refine ⟨leg,?_⟩
        rw [good.2.2.2.2.2]
        have nf := leg_not_contract_fault s m leg
        cases he : (prepare s m).error with
        | none => rfl
        | some e => simp_all
    · have hn := bad.2.2.2.1
      rw [hn] at hf
      cases hf

/-- Historical proof witness for an admitted host leg and its actual pending token.
This is not a runtime retry capability or an external physical acknowledgment proof. -/
def AckMinted (s : State) : List Message → Token → Prop
  | [], _ => False
  | m :: rest, token =>
    (HostLeg s m ∧ (step s m).error = none ∧
      ∃ f, (step s m).state.flight = some f ∧ f.token = token) ∨
      AckMinted (step s m).state rest token

theorem trace_ack_origin (s : State) (ms : List Message) (f : Flight)
    (hf : (trace s ms).flight = some f) (hp : f.token.purpose = .presentationAck) :
    (∃ previous, s.flight = some previous ∧ f.token = previous.token) ∨ AckMinted s ms f.token := by
  induction ms generalizing s with
  | nil => exact Or.inl ⟨f,hf,rfl⟩
  | cons m rest ih =>
    rcases ih (step s m).state hf with old | minted
    · rcases old with ⟨previous,hprevious,htoken⟩
      have hpurpose : previous.token.purpose = .presentationAck := by rw [← htoken]; exact hp
      rcases step_ack_progress s m previous hprevious hpurpose with earlier | leg
      · rcases earlier with ⟨initial,hi,he⟩
        exact Or.inl ⟨initial,hi,htoken.trans he⟩
      · exact Or.inr (Or.inl ⟨leg.1,leg.2,previous,hprevious,htoken.symm⟩)
    · exact Or.inr (Or.inr minted)

theorem bootstrap_ack_origin (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (ms : List Message) (f : Flight)
    (hf : (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) ms).flight = some f)
    (hp : f.token.purpose = .presentationAck) :
    AckMinted (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) ms f.token := by
  rcases trace_ack_origin _ ms f hf hp with old | minted
  · rcases old with ⟨previous,hprevious,_⟩
    cases hprevious
  · exact minted

/-- Publication metadata can change only when the pending app flight is cleared. -/
def AwaitProgress (s next : State) : Prop := next.awaiting = s.awaiting ∨ next.flight = none

theorem await_begin (s : State) (p : Purpose) (bytes : ByteArray) (g : Grant) : AwaitProgress s (beginCall s p bytes g).state := by
  unfold beginCall
  repeat' first | (solve | exact Or.inl rfl) | split | dsimp only

theorem await_fault (s : State) : AwaitProgress s (fault s).state := by
  unfold fault
  dsimp only
  split <;> exact Or.inr rfl

theorem await_accepted (s : State) (a : Accepted) : AwaitProgress s (acceptReply s a).state := by
  unfold acceptReply
  repeat' first | (solve | exact Or.inl rfl) | (solve | exact Or.inr rfl) | (solve | exact await_fault s) | split | dsimp only

theorem await_presented (s : State) (t : Token) (c : PresentationCommitId) (n : Nat) (ready : Bool) : AwaitProgress s (presentedReply s t c n ready).state := by
  unfold presentedReply
  repeat' first | (solve | exact Or.inl rfl) | (solve | exact Or.inr rfl) | (solve | exact await_fault s) | split | dsimp only

theorem published_awaiting (s next : State) (as : List Action) (hp : publishActions s as = some next) : next.awaiting = s.awaiting := by
  unfold publishActions at hp
  cases hb : batch s.broker as with
  | none => simp [hb] at hp
  | some b => simp [hb] at hp; cases hp; rfl

theorem await_completion (s : State) (id : OriginId) (principal : Nat) (p : Payload) : AwaitProgress s (completion s id principal p).state := by
  unfold completion
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inl (published_awaiting s _ _ (by assumption)))
    | split
    | dsimp only

theorem await_reload (s : State) (m : Message) : AwaitProgress s (reloadStep s m).state := by
  cases m <;> simp only [reloadStep]
  all_goals repeat' first | (solve | exact Or.inl rfl) | (solve | exact Or.inr rfl) | split | dsimp only

theorem await_ack (s : State) (p : Publication) : AwaitProgress s (ack s p).state := by
  unfold ack
  repeat' first | (solve | exact Or.inl rfl) | (solve | exact await_begin s _ _ _) | split | dsimp only

theorem await_request_copy (s : State) (id : OriginId) : AwaitProgress s (requestCopy s id).state := by
  unfold requestCopy
  repeat' first | (solve | exact Or.inl rfl) | split | dsimp only

theorem await_copied (s : State) (c : Copy) : AwaitProgress s (copied s c).state := by
  unfold copied
  repeat' first | (solve | exact Or.inl rfl) | split | dsimp only

theorem await_invalidate (s next : State) (h : AwaitProgress s next) : AwaitProgress s (invalidateCut next) := by
  unfold invalidateCut
  split <;> exact h

theorem await_delivery_map (s next : State) (id : OriginId) (h : AwaitProgress s next) :
    AwaitProgress s {next with flight := next.flight.map fun f => {f with delivery := some id}} := by
  rcases h with ha | hf
  · exact Or.inl ha
  · exact Or.inr (by simp [hf])

theorem await_message_drainObserver (s : State) (binding : Binding) (grant : Grant) : AwaitProgress s (prepare s (.drainObserver binding grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_input (s : State) (binding : Binding) (bytes : ByteArray) (grant : Grant) : AwaitProgress s (prepare s (.input binding bytes grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_rejected (s : State) (token : Token) : AwaitProgress s (prepare s (.rejected token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_accepted (s : State) (reply : Accepted) : AwaitProgress s (prepare s (.accepted reply)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_trapped (s : State) (token : Token) (failure : CallFailure) : AwaitProgress s (prepare s (.trapped token failure)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_presentationFailed (s : State) (publication : Publication) : AwaitProgress s (prepare s (.presentationFailed publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_remountPrepared (s : State) (token : Token) (generation buffer : Nat) : AwaitProgress s (prepare s (.remountPrepared token generation buffer)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_hostAck (s : State) (publication : Publication) : AwaitProgress s (prepare s (.hostAck publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat) (observerQueueEmpty : Bool) : AwaitProgress s (prepare s (.presented token commit count observerQueueEmpty)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_requestCopy (s : State) (origin : OriginId) : AwaitProgress s (prepare s (.requestCopy origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_copied (s : State) (copy : Copy) : AwaitProgress s (prepare s (.copied copy)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_copyFailed (s : State) (token : Token) : AwaitProgress s (prepare s (.copyFailed token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_completion (s : State) (binding : Binding) (origin : OriginId) (principal : Nat) (payload : Payload) : AwaitProgress s (prepare s (.completion binding origin principal payload)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_requestDelivery (s : State) (origin : OriginId) : AwaitProgress s (prepare s (.requestDelivery origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_delivered (s : State) (token : Token) (origin : OriginId) (commit : AppCommitId) : AwaitProgress s (prepare s (.delivered token origin commit)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_observeHost (s : State) (binding : Binding) (idle transient : Bool) : AwaitProgress s (prepare s (.observeHost binding idle transient)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_composition (s : State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool) : AwaitProgress s (prepare s (.composition binding node incarnation sequence started)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_dispatchUnknown (s : State) (binding : Binding) (origin : OriginId) : AwaitProgress s (prepare s (.dispatchUnknown binding origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_remounted (s : State) (token : Token) : AwaitProgress s (prepare s (.remounted token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_typedPlan (s : State) (bytes : ByteArray) : AwaitProgress s (prepare s (.typedPlan bytes)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_abortCandidate (s : State) (candidate : Nat) : AwaitProgress s (prepare s (.abortCandidate candidate)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_offer (s : State) (candidate : Candidate) : AwaitProgress s (prepare s (.offer candidate)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_loaded (s : State) (token : Token) (effects : List Command) : AwaitProgress s (prepare s (.loaded token effects)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_turnEnd (s : State)  : AwaitProgress s (prepare s (.turnEnd)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_checkpoint (s : State) (token : Token) (checkpoint : Checkpoint) : AwaitProgress s (prepare s (.checkpoint token checkpoint)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_validate (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition) (rebuildCommands : List Command) (buffer : Nat) (claim : RebuildClaim) : AwaitProgress s (prepare s (.validate token receipts dispositions rebuildCommands buffer claim)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_activate (s : State) (candidate : Nat) (buffer : Nat) : AwaitProgress s (prepare s (.activate candidate buffer)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_activationAck (s : State) (token : Token) : AwaitProgress s (prepare s (.activationAck token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem await_message_revert (s : State) (candidate : Nat) : AwaitProgress s (prepare s (.revert candidate)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact Or.inl rfl)
    | (solve | exact Or.inr rfl)
    | (solve | exact await_reload s _)
    | (solve | exact await_accepted s _)
    | (solve | exact await_presented s _ _ _ _)
    | (solve | exact await_completion s _ _ _)
    | (solve | exact await_ack s _)
    | (solve | exact await_request_copy s _)
    | (solve | exact await_copied s _)
    | (solve | exact await_fault s)
    | (solve | exact await_begin s _ _ _)
    | (solve | exact await_invalidate s _ (await_begin s _ _ _))
    | (solve | exact await_delivery_map s _ _ (await_begin s _ _ _))
    | split
    | dsimp only
  all_goals exact Or.inl (published_awaiting s _ _ (by assumption))


theorem prepare_await_progress (s : State) (m : Message) : AwaitProgress s (prepare s m).state := by
  cases m with
  | drainObserver binding grant => exact await_message_drainObserver s binding grant
  | input binding bytes grant => exact await_message_input s binding bytes grant
  | rejected token => exact await_message_rejected s token
  | accepted reply => exact await_message_accepted s reply
  | trapped token failure => exact await_message_trapped s token failure
  | presentationFailed publication => exact await_message_presentationFailed s publication
  | remountPrepared token generation buffer => exact await_message_remountPrepared s token generation buffer
  | hostAck publication => exact await_message_hostAck s publication
  | presented token commit count observerQueueEmpty => exact await_message_presented s token commit count observerQueueEmpty
  | requestCopy origin => exact await_message_requestCopy s origin
  | copied copy => exact await_message_copied s copy
  | copyFailed token => exact await_message_copyFailed s token
  | completion binding origin principal payload => exact await_message_completion s binding origin principal payload
  | requestDelivery origin => exact await_message_requestDelivery s origin
  | delivered token origin commit => exact await_message_delivered s token origin commit
  | observeHost binding idle transient => exact await_message_observeHost s binding idle transient
  | composition binding node incarnation sequence started => exact await_message_composition s binding node incarnation sequence started
  | dispatchUnknown binding origin => exact await_message_dispatchUnknown s binding origin
  | remounted token => exact await_message_remounted s token
  | typedPlan bytes => exact await_message_typedPlan s bytes
  | abortCandidate candidate => exact await_message_abortCandidate s candidate
  | offer candidate => exact await_message_offer s candidate
  | loaded token effects => exact await_message_loaded s token effects
  | turnEnd => exact await_message_turnEnd s
  | checkpoint token checkpoint => exact await_message_checkpoint s token checkpoint
  | validate token receipts dispositions rebuildCommands buffer claim => exact await_message_validate s token receipts dispositions rebuildCommands buffer claim
  | activate candidate buffer => exact await_message_activate s candidate buffer
  | activationAck token => exact await_message_activationAck s token
  | revert candidate => exact await_message_revert s candidate

theorem step_await_progress (s : State) (m : Message) : AwaitProgress s (step s m).state := by
  unfold step
  dsimp only
  split
  · exact Or.inl rfl
  · change AwaitProgress s (admitProposal s (prepare s m)).state
    unfold admitProposal
    dsimp only
    split
    · exact prepare_await_progress s m
    · exact await_fault s

theorem step_pending_awaiting (s : State) (m : Message) (f : Flight)
    (hf : (step s m).state.flight = some f) : (step s m).state.awaiting = s.awaiting := by
  rcases step_await_progress s m with kept | cleared
  · exact kept
  · rw [cleared] at hf
    cases hf

/-- A token below the starting frontier cannot be recreated by a later transition. -/
theorem trace_old_token_present (s : State) (ms : List Message) (f : Flight)
    (hf : (trace s ms).flight = some f) (hn : f.token.nonce < s.nextNonce) :
    ∃ previous, s.flight = some previous ∧ f.token = previous.token := by
  induction ms generalizing s with
  | nil => exact ⟨f,hf,rfl⟩
  | cons m rest ih =>
    have hnnext : f.token.nonce < (step s m).state.nextNonce :=
      Nat.lt_of_lt_of_le hn (step_nonce_monotone s m)
    rcases ih (step s m).state hf hnnext with ⟨middle,hm,ht⟩
    rcases step_progress s m middle hm with old | fresh
    · rcases old with ⟨previous,hp,he⟩
      exact ⟨previous,hp,ht.trans he⟩
    · have eq : f.token.nonce = s.nextNonce := (congrArg Token.nonce ht).trans fresh.1
      omega

/-- Exact awaited metadata remains fixed while an old token is still pending.
No healthy-remount or external-port assumption is used by this frame lemma. -/
theorem trace_old_token_awaiting (s : State) (ms : List Message) (f : Flight)
    (hf : (trace s ms).flight = some f) (hn : f.token.nonce < s.nextNonce) :
    (trace s ms).awaiting = s.awaiting := by
  induction ms generalizing s with
  | nil => rfl
  | cons m rest ih =>
    have hnnext : f.token.nonce < (step s m).state.nextNonce :=
      Nat.lt_of_lt_of_le hn (step_nonce_monotone s m)
    rcases trace_old_token_present (step s m).state rest f hf hnnext with ⟨middle,hm,_⟩
    exact (ih (step s m).state hf hnnext).trans (step_pending_awaiting s m middle hm)

theorem begin_success_no_flight (s : State) (p : Purpose) (bytes : ByteArray) (g : Grant)
    (he : (beginCall s p bytes g).error = none) : s.flight = none := by
  unfold beginCall at he
  repeat' first
    | (solve | cases hf : s.flight <;> simp_all [reject,ok])
    | split at he
    | dsimp only at he

theorem leg_prepare_success_no_flight (s : State) (m : Message) (leg : HostLeg s m)
    (he : (prepare s m).error = none) : s.flight = none := by
  rcases leg with ⟨p,rfl,_,_⟩ | ⟨t,rfl,_,_,_⟩
  · simp only [prepare,ack] at he
    repeat' first
      | (solve | simp [reject] at he)
      | (solve | exact begin_success_no_flight s _ _ _ he)
      | split at he
      | dsimp only at he
  · simp only [prepare] at he
    repeat' first
      | (solve | simp [reject] at he)
      | (solve | exact begin_success_no_flight s _ _ _ he)
      | split at he
      | dsimp only at he

theorem leg_step_success_no_flight (s : State) (m : Message) (leg : HostLeg s m)
    (he : (step s m).error = none) (f : Flight) (hf : (step s m).state.flight = some f) : s.flight = none := by
  unfold step at he hf
  dsimp only at he hf
  split at he
  · simp_all
  · rcases TargetPolicy.admitted_fields s (prepare s m) with good | bad
    · exact leg_prepare_success_no_flight s m leg (good.2.2.2.2.2.symm.trans he)
    · simp_all

theorem admitted_leg_frontier (s : State) (m : Message) (leg : HostLeg s m)
    (he : (step s m).error = none) (f : Flight) (hf : (step s m).state.flight = some f) :
    f.token.nonce = s.nextNonce ∧ (step s m).state.nextNonce = s.nextNonce + 1 := by
  have hn := leg_step_success_no_flight s m leg he f hf
  rcases step_progress s m f hf with old | fresh
  · rcases old with ⟨previous,hprevious,_⟩
    rw [hn] at hprevious
    cases hprevious
  · exact fresh

/-- The exact eventual awaited Publication accompanies the historical admitted leg.
The remount leg's full publication/token coherence is a separate reachable invariant. -/
def AckAuthorizedTrace (s : State) : List Message → Token → Publication → Prop
  | [], _, _ => False
  | m :: rest, token, publication =>
    (HostLeg s m ∧ (step s m).error = none ∧ s.awaiting = some publication ∧
      ∃ f, (step s m).state.flight = some f ∧ f.token = token) ∨
      AckAuthorizedTrace (step s m).state rest token publication

theorem minted_publication_authorized (s : State) (ms : List Message) (token : Token) (p : Publication)
    (hm : AckMinted s ms token) (f : Flight) (hf : (trace s ms).flight = some f)
    (ht : f.token = token) (ha : (trace s ms).awaiting = some p) :
    AckAuthorizedTrace s ms token p := by
  induction ms generalizing s with
  | nil => cases hm
  | cons m rest ih =>
    rcases hm with head | tail
    · rcases head with ⟨leg,accepted,minted,hfield,hmt⟩
      have frontier := admitted_leg_frontier s m leg accepted minted hfield
      have hnonce : f.token.nonce = s.nextNonce :=
        (congrArg Token.nonce ht).trans ((congrArg Token.nonce hmt).symm.trans frontier.1)
      have below : f.token.nonce < (step s m).state.nextNonce := by rw [hnonce,frontier.2]; omega
      have frame := (trace_old_token_awaiting (step s m).state rest f hf below).trans
        (step_pending_awaiting s m minted hfield)
      exact Or.inl ⟨leg,accepted,frame.symm.trans ha,minted,hfield,hmt⟩
    · exact Or.inr (ih (step s m).state tail hf ha)

theorem bootstrap_ack_publication (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (ms : List Message) (f : Flight) (p : Publication)
    (hf : (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) ms).flight = some f)
    (hp : f.token.purpose = .presentationAck)
    (ha : (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) ms).awaiting = some p) :
    AckAuthorizedTrace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) ms f.token p :=
  minted_publication_authorized _ ms f.token p (bootstrap_ack_origin binding artifact grants budget commit presentation generation ready idle policy jobsLeft ms f hf hp) f hf rfl ha

end LakeportSession.Supervisor.Calls
