import LakeportSession.Supervisor.Acknowledgments
namespace LakeportSession.Supervisor.Calls
set_option autoImplicit false

/-- Reachable barrier flights are ack-only, even if an earlier fault barred the app. -/
def BarrierOnlyAck (s : State) : Prop :=
  s.remountBarrier = true → ∀ f, s.flight = some f → f.token.purpose = .presentationAck

theorem barrier_frame (s next : State) (h : BarrierOnlyAck s)
    (hb : next.remountBarrier = s.remountBarrier) (hf : next.flight = s.flight) : BarrierOnlyAck next := by
  intro active f pending
  exact h (hb.symm.trans active) f (hf.symm.trans pending)

theorem barrier_clear (next : State) (hf : next.flight = none) : BarrierOnlyAck next := by
  intro _ f pending
  rw [hf] at pending
  cases pending

theorem barrier_disabled (next : State) (hb : next.remountBarrier = false) : BarrierOnlyAck next := by
  intro active
  rw [hb] at active
  cases active

theorem barrier_minted (next : State) (f : Flight) (hf : next.flight = some f)
    (hp : next.remountBarrier = true → f.token.purpose = .presentationAck) : BarrierOnlyAck next := by
  intro active current pending
  have eq := Option.some.inj (hf.symm.trans pending)
  subst current
  exact hp active

theorem barrier_published (s next : State) (as : List Action)
    (hp : publishActions s as = some next) (h : BarrierOnlyAck s) : BarrierOnlyAck next := by
  unfold publishActions at hp
  cases hb : batch s.broker as with
  | none => simp [hb] at hp
  | some b => simp [hb] at hp; cases hp; exact h

theorem barrier_fault (s : State) : BarrierOnlyAck (fault s).state := by
  unfold fault
  dsimp only
  split <;> exact barrier_clear _ rfl

theorem barrier_begin (s : State) (p : Purpose) (bytes : ByteArray) (g : Grant)
    (h : BarrierOnlyAck s) : BarrierOnlyAck (beginCall s p bytes g).state := by
  unfold beginCall
  repeat' first
    | (solve | exact h)
    | (solve |
        intro active f hf
        change s.remountBarrier = true at active
        simp only [ok,Option.some.injEq] at hf
        subst f
        change p = .presentationAck
        simp_all)
    | split
    | dsimp only

theorem barrier_accepted (s : State) (a : Accepted) (h : BarrierOnlyAck s) : BarrierOnlyAck (acceptReply s a).state := by
  unfold acceptReply
  repeat' first
    | (solve | exact h)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_fault s)
    | split
    | dsimp only

theorem barrier_presented (s : State) (t : Token) (c : PresentationCommitId) (n : Nat) (ready : Bool)
    (h : BarrierOnlyAck s) : BarrierOnlyAck (presentedReply s t c n ready).state := by
  unfold presentedReply
  repeat' first
    | (solve | exact h)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_fault s)
    | split
    | dsimp only

theorem barrier_completion (s : State) (id : OriginId) (principal : Nat) (p : Payload)
    (h : BarrierOnlyAck s) : BarrierOnlyAck (completion s id principal p).state := by
  unfold completion
  repeat' first
    | (solve | exact h)
    | (solve | exact barrier_published s _ _ (by assumption) h)
    | split
    | dsimp only

theorem barrier_matching (s : State) (t : Token) (h : BarrierOnlyAck s)
    (hb : s.remountBarrier = true) (hm : matching s t = true) : t.purpose = .presentationAck := by
  unfold matching at hm
  cases hf : s.flight with
  | none => simp [hf] at hm
  | some f =>
    have hp := h hb f hf
    simp [hf] at hm
    rcases hm with ⟨he,_⟩
    rw [he] at hp
    exact hp

theorem barrier_filter (s next : State) (p : Flight → Bool) (h : BarrierOnlyAck s)
    (hb : next.remountBarrier = s.remountBarrier) (hf : next.flight = s.flight.filter p) : BarrierOnlyAck next := by
  intro active f pending
  rw [hf] at pending
  cases hs : s.flight with
  | none => simp [hs] at pending
  | some old =>
    simp [hs,Option.filter] at pending
    rcases pending with ⟨_,rfl⟩
    exact h (hb.symm.trans active) old hs

theorem barrier_reload (s : State) (m : Message) (h : BarrierOnlyAck s) : BarrierOnlyAck (reloadStep s m).state := by
  cases m <;> simp only [reloadStep]
  all_goals
    repeat' first
      | (solve | exact barrier_frame s _ h rfl rfl)
      | (solve | exact barrier_clear _ rfl)
      | (solve | exact barrier_filter s _ _ h rfl rfl)
      | (solve | apply barrier_disabled _; change s.remountBarrier = false; cases hb : s.remountBarrier <;> simp_all [idle])
      | split
      | dsimp only
  all_goals
    intro active current pending
    change s.remountBarrier = true at active
    cases hs : s.flight with
    | none => simp_all [matching]
    | some old =>
      have purpose := h active old hs
      simp_all [matching]

theorem barrier_ack (s : State) (p : Publication) (h : BarrierOnlyAck s) : BarrierOnlyAck (ack s p).state := by
  unfold ack
  repeat' first | (solve | exact h) | (solve | exact barrier_begin s _ _ _ h) | split | dsimp only

theorem barrier_copy_request (s : State) (id : OriginId) (h : BarrierOnlyAck s) : BarrierOnlyAck (requestCopy s id).state := by
  unfold requestCopy
  repeat' first | (solve | exact barrier_frame s _ h rfl rfl) | split | dsimp only

theorem barrier_copied (s : State) (c : Copy) (h : BarrierOnlyAck s) : BarrierOnlyAck (copied s c).state := by
  unfold copied
  repeat' first | (solve | exact barrier_frame s _ h rfl rfl) | split | dsimp only

theorem barrier_invalidate (next : State) (h : BarrierOnlyAck next) : BarrierOnlyAck (invalidateCut next) := by
  unfold invalidateCut
  split <;> exact h

theorem barrier_delivery_map (next : State) (id : OriginId) (h : BarrierOnlyAck next) :
    BarrierOnlyAck {next with flight := next.flight.map fun f => {f with delivery := some id}} := by
  intro active current pending
  cases hs : next.flight with
  | none => simp [hs] at pending
  | some old =>
    simp [hs] at pending
    subst current
    exact h active old hs

theorem barrier_message_drainObserver (s : State) (binding : Binding) (grant : Grant) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.drainObserver binding grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_begin s _ _ _ h)
    | (solve | exact barrier_invalidate _ (barrier_begin s _ _ _ h))
    | split
    | dsimp only

theorem barrier_message_input (s : State) (binding : Binding) (bytes : ByteArray) (grant : Grant) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.input binding bytes grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_begin s _ _ _ h)
    | (solve | exact barrier_invalidate _ (barrier_begin s _ _ _ h))
    | split
    | dsimp only

theorem barrier_message_rejected (s : State) (token : Token) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.rejected token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_reload s _ h)
    | split
    | dsimp only

theorem barrier_message_accepted (s : State) (reply : Accepted) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.accepted reply)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_accepted s _ h)
    | split
    | dsimp only

theorem barrier_message_trapped (s : State) (token : Token) (failure : CallFailure) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.trapped token failure)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_reload s _ h)
    | (solve | exact barrier_fault s)
    | split
    | dsimp only

theorem barrier_message_presentationFailed (s : State) (publication : Publication) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.presentationFailed publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_fault s)
    | (solve | exact barrier_begin s _ _ _ h)
    | split
    | dsimp only

theorem barrier_message_remountPrepared (s : State) (token : Token) (generation buffer : Nat) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.remountPrepared token generation buffer)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_fault s)
    | split
    | dsimp only

theorem barrier_message_hostAck (s : State) (publication : Publication) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.hostAck publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_ack s _ h)
    | split
    | dsimp only

theorem barrier_message_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat) (observerQueueEmpty : Bool) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.presented token commit count observerQueueEmpty)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_presented s _ _ _ _ h)
    | split
    | dsimp only

theorem barrier_message_requestCopy (s : State) (origin : OriginId) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.requestCopy origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_copy_request s _ h)
    | split
    | dsimp only

theorem barrier_message_copied (s : State) (copy : Copy) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.copied copy)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_copied s _ h)
    | split
    | dsimp only

theorem barrier_message_copyFailed (s : State) (token : Token) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.copyFailed token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | split
    | dsimp only

theorem barrier_message_completion (s : State) (binding : Binding) (origin : OriginId) (principal : Nat) (payload : Payload) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.completion binding origin principal payload)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_completion s _ _ _ h)
    | split
    | dsimp only

theorem barrier_message_requestDelivery (s : State) (origin : OriginId) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.requestDelivery origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_begin s _ _ _ h)
    | (solve | exact barrier_delivery_map _ _ (barrier_begin s _ _ _ h))
    | split
    | dsimp only

theorem barrier_message_delivered (s : State) (token : Token) (origin : OriginId) (commit : AppCommitId) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.delivered token origin commit)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | split
    | dsimp only

theorem barrier_message_observeHost (s : State) (binding : Binding) (idle transient : Bool) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.observeHost binding idle transient)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | split
    | dsimp only

theorem barrier_message_composition (s : State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.composition binding node incarnation sequence started)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | split
    | dsimp only

theorem barrier_message_dispatchUnknown (s : State) (binding : Binding) (origin : OriginId) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.dispatchUnknown binding origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | split
    | dsimp only
  all_goals exact barrier_published s _ _ (by assumption) h

theorem barrier_message_remounted (s : State) (token : Token) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.remounted token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_begin s _ _ _ h)
    | split
    | dsimp only

theorem barrier_message_typedPlan (s : State) (bytes : ByteArray) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.typedPlan bytes)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_reload s _ h)
    | split
    | dsimp only

theorem barrier_message_abortCandidate (s : State) (candidate : Nat) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.abortCandidate candidate)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_reload s _ h)
    | split
    | dsimp only

theorem barrier_message_offer (s : State) (candidate : Candidate) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.offer candidate)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_reload s _ h)
    | split
    | dsimp only

theorem barrier_message_loaded (s : State) (token : Token) (effects : List Command) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.loaded token effects)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_reload s _ h)
    | split
    | dsimp only

theorem barrier_message_turnEnd (s : State)  (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.turnEnd)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_reload s _ h)
    | split
    | dsimp only

theorem barrier_message_checkpoint (s : State) (token : Token) (checkpoint : Checkpoint) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.checkpoint token checkpoint)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_reload s _ h)
    | split
    | dsimp only

theorem barrier_message_validate (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition) (rebuildCommands : List Command) (buffer : Nat) (claim : RebuildClaim) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.validate token receipts dispositions rebuildCommands buffer claim)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_reload s _ h)
    | split
    | dsimp only

theorem barrier_message_activate (s : State) (candidate : Nat) (buffer : Nat) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.activate candidate buffer)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_reload s _ h)
    | split
    | dsimp only

theorem barrier_message_activationAck (s : State) (token : Token) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.activationAck token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_reload s _ h)
    | split
    | dsimp only

theorem barrier_message_revert (s : State) (candidate : Nat) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s (.revert candidate)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact barrier_frame s _ h rfl rfl)
    | (solve | exact barrier_clear _ rfl)
    | (solve | exact barrier_reload s _ h)
    | split
    | dsimp only

theorem prepare_barrier_only_ack (s : State) (m : Message) (h : BarrierOnlyAck s) : BarrierOnlyAck (prepare s m).state := by
  cases m with
  | drainObserver binding grant => exact barrier_message_drainObserver s binding grant h
  | input binding bytes grant => exact barrier_message_input s binding bytes grant h
  | rejected token => exact barrier_message_rejected s token h
  | accepted reply => exact barrier_message_accepted s reply h
  | trapped token failure => exact barrier_message_trapped s token failure h
  | presentationFailed publication => exact barrier_message_presentationFailed s publication h
  | remountPrepared token generation buffer => exact barrier_message_remountPrepared s token generation buffer h
  | hostAck publication => exact barrier_message_hostAck s publication h
  | presented token commit count observerQueueEmpty => exact barrier_message_presented s token commit count observerQueueEmpty h
  | requestCopy origin => exact barrier_message_requestCopy s origin h
  | copied copy => exact barrier_message_copied s copy h
  | copyFailed token => exact barrier_message_copyFailed s token h
  | completion binding origin principal payload => exact barrier_message_completion s binding origin principal payload h
  | requestDelivery origin => exact barrier_message_requestDelivery s origin h
  | delivered token origin commit => exact barrier_message_delivered s token origin commit h
  | observeHost binding idle transient => exact barrier_message_observeHost s binding idle transient h
  | composition binding node incarnation sequence started => exact barrier_message_composition s binding node incarnation sequence started h
  | dispatchUnknown binding origin => exact barrier_message_dispatchUnknown s binding origin h
  | remounted token => exact barrier_message_remounted s token h
  | typedPlan bytes => exact barrier_message_typedPlan s bytes h
  | abortCandidate candidate => exact barrier_message_abortCandidate s candidate h
  | offer candidate => exact barrier_message_offer s candidate h
  | loaded token effects => exact barrier_message_loaded s token effects h
  | turnEnd => exact barrier_message_turnEnd s h
  | checkpoint token checkpoint => exact barrier_message_checkpoint s token checkpoint h
  | validate token receipts dispositions rebuildCommands buffer claim => exact barrier_message_validate s token receipts dispositions rebuildCommands buffer claim h
  | activate candidate buffer => exact barrier_message_activate s candidate buffer h
  | activationAck token => exact barrier_message_activationAck s token h
  | revert candidate => exact barrier_message_revert s candidate h

theorem step_barrier_only_ack (s : State) (m : Message) (h : BarrierOnlyAck s) : BarrierOnlyAck (step s m).state := by
  unfold step
  dsimp only
  split
  · exact h
  · change BarrierOnlyAck (admitProposal s (prepare s m)).state
    unfold admitProposal
    dsimp only
    split
    · exact prepare_barrier_only_ack s m h
    · exact barrier_fault s

theorem trace_barrier_only_ack (s : State) (ms : List Message) (h : BarrierOnlyAck s) : BarrierOnlyAck (trace s ms) := by
  induction ms generalizing s with
  | nil => exact h
  | cons m rest ih => exact ih _ (step_barrier_only_ack s m h)

theorem bootstrap_barrier_only_ack (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (ms : List Message) :
    BarrierOnlyAck (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) ms) :=
  trace_barrier_only_ack _ ms (by simp [BarrierOnlyAck,bootstrap])

/-- Publication/token metadata required only while the old app remains live.
No claim equates an external physical host state with this closed data. -/
def RemountMetadata (s : State) : Prop :=
  ∃ t p, s.remountToken = some t ∧ t.binding = s.binding ∧ t.purpose = .remount ∧
    s.awaiting = some p ∧ p.binding = s.binding ∧ p.callNonce = t.nonce ∧ p.origins = []

def RemountHealth (s : State) : Prop :=
  s.remountBarrier = true → barredInstance s s.binding.instanceId = true ∨ RemountMetadata s

theorem metadata_frame (s next : State) (h : RemountMetadata s)
    (hb : next.binding = s.binding) (ht : next.remountToken = s.remountToken)
    (ha : next.awaiting = s.awaiting) : RemountMetadata next := by
  rcases h with ⟨t,p,hst,htb,htp,hsp,hpb,hpn,hpo⟩
  exact ⟨t,p,ht.trans hst,htb.trans hb.symm,htp,ha.trans hsp,hpb.trans hb.symm,hpn,hpo⟩

theorem health_barred (next : State) (h : barredInstance next next.binding.instanceId = true) : RemountHealth next := by
  intro _
  exact Or.inl h

theorem health_disabled (next : State) (h : next.remountBarrier = false) : RemountHealth next := by
  intro active
  rw [h] at active
  cases active

theorem health_frame (s next : State) (h : RemountHealth s)
    (hb : next.binding = s.binding) (hbar : next.remountBarrier = s.remountBarrier)
    (ht : next.remountToken = s.remountToken) (ha : next.awaiting = s.awaiting)
    (hq : next.quarantined = s.quarantined) (hr : next.retiredInstances = s.retiredInstances) : RemountHealth next := by
  intro active
  rcases h (hbar.symm.trans active) with barred | metadata
  · apply Or.inl
    simpa only [barredInstance,hb,hq,hr] using barred
  · exact Or.inr (metadata_frame s next metadata hb ht ha)

theorem published_form (s next : State) (as : List Action) (hp : publishActions s as = some next) :
    ∃ b, next = {s with broker := b} := by
  unfold publishActions at hp
  cases hb : batch s.broker as with
  | none => simp [hb] at hp
  | some b => simp [hb] at hp; exact ⟨b,hp.symm⟩

theorem fault_barred_current (s : State) : barredInstance (fault s).state (fault s).state.binding.instanceId = true := by
  unfold fault
  dsimp only
  split
  · simp [barredInstance]
  · rename_i next hp
    rcases published_form s next _ hp with ⟨b,rfl⟩
    simp [barredInstance]

theorem health_fault (s : State) : RemountHealth (fault s).state :=
  health_barred _ (fault_barred_current s)

theorem barred_append (s : State) (qs rs : List Nat) (id : Nat) (h : barredInstance s id = true) :
    barredInstance {s with quarantined := s.quarantined ++ qs, retiredInstances := s.retiredInstances ++ rs} id = true := by
  simp only [barredInstance,List.contains_append,Bool.or_eq_true] at h ⊢
  rcases h with q | r
  · exact Or.inl (Or.inl q)
  · exact Or.inr (Or.inl r)

theorem health_extension (s next : State) (h : RemountHealth s) (qs rs : List Nat)
    (hb : next.binding = s.binding) (hbar : next.remountBarrier = s.remountBarrier)
    (ht : next.remountToken = s.remountToken) (ha : next.awaiting = s.awaiting)
    (hq : next.quarantined = s.quarantined ++ qs) (hr : next.retiredInstances = s.retiredInstances ++ rs) : RemountHealth next := by
  intro active
  rcases h (hbar.symm.trans active) with barred | metadata
  · apply Or.inl
    have extended := barred_append s qs rs s.binding.instanceId barred
    simpa only [barredInstance,hb,hq,hr] using extended
  · exact Or.inr (metadata_frame s next metadata hb ht ha)

theorem health_candidate_fault (s : State) (id : Nat) (h : RemountHealth s) : RemountHealth (candidateFault s id).state :=
  health_extension s _ h [id] [] rfl rfl rfl rfl rfl (by simp [candidateFault])

theorem health_published (s next : State) (as : List Action) (hp : publishActions s as = some next)
    (h : RemountHealth s) : RemountHealth next := by
  rcases published_form s next as hp with ⟨b,rfl⟩
  exact h

theorem health_begin (s : State) (p : Purpose) (bytes : ByteArray) (g : Grant)
    (h : RemountHealth s) : RemountHealth (beginCall s p bytes g).state := by
  unfold beginCall
  repeat' first | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl) | split | dsimp only

theorem health_accepted (s : State) (a : Accepted) (h : RemountHealth s) (hack : BarrierOnlyAck s) :
    RemountHealth (acceptReply s a).state := by
  unfold acceptReply
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_fault s)
    | split
    | dsimp only
  all_goals
    rcases published_form s _ _ (by assumption) with ⟨b,rfl⟩
    intro active
    change s.remountBarrier = true at active
    have purpose := hack active _ (by assumption)
    simp_all

theorem health_presented (s : State) (t : Token) (c : PresentationCommitId) (n : Nat) (ready : Bool)
    (h : RemountHealth s) : RemountHealth (presentedReply s t c n ready).state := by
  unfold presentedReply
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_fault s)
    | (solve | exact health_disabled _ rfl)
    | split
    | dsimp only

theorem health_completion (s : State) (id : OriginId) (principal : Nat) (p : Payload)
    (h : RemountHealth s) : RemountHealth (completion s id principal p).state := by
  unfold completion
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_published s _ _ (by assumption) h)
    | split
    | dsimp only

theorem health_reload (s : State) (m : Message) (h : RemountHealth s) : RemountHealth (reloadStep s m).state := by
  cases m <;> simp only [reloadStep]
  all_goals
    repeat' first
      | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
      | (solve | exact health_candidate_fault s _ h)
      | (solve | apply health_disabled _; change s.remountBarrier = false; cases hb : s.remountBarrier <;> simp_all [idle])
      | (solve | intro _; apply Or.inr; exact ⟨_,_,rfl,rfl,rfl,rfl,rfl,rfl,rfl⟩)
      | split
      | dsimp only
  all_goals
    rcases published_form s _ _ (by assumption) with ⟨b,rfl⟩
    exact h

theorem health_ack (s : State) (p : Publication) (h : RemountHealth s) : RemountHealth (ack s p).state := by
  unfold ack
  repeat' first | (solve | exact h) | (solve | exact health_begin s _ _ _ h) | split | dsimp only

theorem health_request_copy (s : State) (id : OriginId) (h : RemountHealth s) : RemountHealth (requestCopy s id).state := by
  unfold requestCopy
  repeat' first | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl) | split | dsimp only

theorem health_copied (s : State) (c : Copy) (h : RemountHealth s) : RemountHealth (copied s c).state := by
  unfold copied
  repeat' first | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl) | split | dsimp only

theorem health_invalidate (next : State) (h : RemountHealth next) : RemountHealth (invalidateCut next) := by
  unfold invalidateCut
  split <;> exact h

theorem health_delivery_map (next : State) (id : OriginId) (h : RemountHealth next) :
    RemountHealth {next with flight := next.flight.map fun f => {f with delivery := some id}} := h

theorem health_remount_prepared (s : State) (t : Token) (generation buffer : Nat)
    (h : RemountHealth s) (hack : BarrierOnlyAck s) : RemountHealth (prepare s (.remountPrepared t generation buffer)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_fault s)
    | split
    | dsimp only
  all_goals
    intro active
    change s.remountBarrier = true at active
    have purpose := barrier_matching s t hack active (by simp_all)
    simp_all

theorem health_message_drainObserver (s : State) (binding : Binding) (grant : Grant) (h : RemountHealth s) : RemountHealth (prepare s (.drainObserver binding grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_begin s _ _ _ h)
    | (solve | exact health_invalidate _ (health_begin s _ _ _ h))
    | split
    | dsimp only

theorem health_message_input (s : State) (binding : Binding) (bytes : ByteArray) (grant : Grant) (h : RemountHealth s) : RemountHealth (prepare s (.input binding bytes grant)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_begin s _ _ _ h)
    | (solve | exact health_invalidate _ (health_begin s _ _ _ h))
    | split
    | dsimp only

theorem health_message_rejected (s : State) (token : Token) (h : RemountHealth s) : RemountHealth (prepare s (.rejected token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_reload s _ h)
    | split
    | dsimp only

theorem health_message_accepted (s : State) (reply : Accepted) (h : RemountHealth s) (hack : BarrierOnlyAck s) : RemountHealth (prepare s (.accepted reply)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_accepted s _ h hack)
    | split
    | dsimp only

theorem health_message_trapped (s : State) (token : Token) (failure : CallFailure) (h : RemountHealth s) : RemountHealth (prepare s (.trapped token failure)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_reload s _ h)
    | (solve | exact health_fault s)
    | (solve | exact health_extension s _ h [token.binding.instanceId] [] rfl rfl rfl rfl rfl (by simp [ok]))
    | split
    | dsimp only

theorem health_message_presentationFailed (s : State) (publication : Publication) (h : RemountHealth s) : RemountHealth (prepare s (.presentationFailed publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_fault s)
    | (solve | exact health_begin s _ _ _ h)
    | split
    | dsimp only

theorem health_message_hostAck (s : State) (publication : Publication) (h : RemountHealth s) : RemountHealth (prepare s (.hostAck publication)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_ack s _ h)
    | split
    | dsimp only

theorem health_message_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat) (observerQueueEmpty : Bool) (h : RemountHealth s) : RemountHealth (prepare s (.presented token commit count observerQueueEmpty)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_presented s _ _ _ _ h)
    | split
    | dsimp only

theorem health_message_requestCopy (s : State) (origin : OriginId) (h : RemountHealth s) : RemountHealth (prepare s (.requestCopy origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_request_copy s _ h)
    | split
    | dsimp only

theorem health_message_copied (s : State) (copy : Copy) (h : RemountHealth s) : RemountHealth (prepare s (.copied copy)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_copied s _ h)
    | split
    | dsimp only

theorem health_message_copyFailed (s : State) (token : Token) (h : RemountHealth s) : RemountHealth (prepare s (.copyFailed token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | split
    | dsimp only

theorem health_message_completion (s : State) (binding : Binding) (origin : OriginId) (principal : Nat) (payload : Payload) (h : RemountHealth s) : RemountHealth (prepare s (.completion binding origin principal payload)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_completion s _ _ _ h)
    | split
    | dsimp only

theorem health_message_requestDelivery (s : State) (origin : OriginId) (h : RemountHealth s) : RemountHealth (prepare s (.requestDelivery origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_begin s _ _ _ h)
    | (solve | exact health_delivery_map _ _ (health_begin s _ _ _ h))
    | split
    | dsimp only

theorem health_message_delivered (s : State) (token : Token) (origin : OriginId) (commit : AppCommitId) (h : RemountHealth s) : RemountHealth (prepare s (.delivered token origin commit)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | split
    | dsimp only

theorem health_message_observeHost (s : State) (binding : Binding) (idle transient : Bool) (h : RemountHealth s) : RemountHealth (prepare s (.observeHost binding idle transient)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | split
    | dsimp only

theorem health_message_composition (s : State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool) (h : RemountHealth s) : RemountHealth (prepare s (.composition binding node incarnation sequence started)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | split
    | dsimp only

theorem health_message_dispatchUnknown (s : State) (binding : Binding) (origin : OriginId) (h : RemountHealth s) : RemountHealth (prepare s (.dispatchUnknown binding origin)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | split
    | dsimp only
  all_goals exact health_published s _ _ (by assumption) h

theorem health_message_remounted (s : State) (token : Token) (h : RemountHealth s) : RemountHealth (prepare s (.remounted token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_begin s _ _ _ h)
    | split
    | dsimp only

theorem health_message_typedPlan (s : State) (bytes : ByteArray) (h : RemountHealth s) : RemountHealth (prepare s (.typedPlan bytes)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_reload s _ h)
    | split
    | dsimp only

theorem health_message_abortCandidate (s : State) (candidate : Nat) (h : RemountHealth s) : RemountHealth (prepare s (.abortCandidate candidate)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_reload s _ h)
    | split
    | dsimp only

theorem health_message_offer (s : State) (candidate : Candidate) (h : RemountHealth s) : RemountHealth (prepare s (.offer candidate)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_reload s _ h)
    | split
    | dsimp only

theorem health_message_loaded (s : State) (token : Token) (effects : List Command) (h : RemountHealth s) : RemountHealth (prepare s (.loaded token effects)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_reload s _ h)
    | split
    | dsimp only

theorem health_message_turnEnd (s : State)  (h : RemountHealth s) : RemountHealth (prepare s (.turnEnd)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_reload s _ h)
    | split
    | dsimp only

theorem health_message_checkpoint (s : State) (token : Token) (checkpoint : Checkpoint) (h : RemountHealth s) : RemountHealth (prepare s (.checkpoint token checkpoint)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_reload s _ h)
    | split
    | dsimp only

theorem health_message_validate (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition) (rebuildCommands : List Command) (buffer : Nat) (claim : RebuildClaim) (h : RemountHealth s) : RemountHealth (prepare s (.validate token receipts dispositions rebuildCommands buffer claim)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_reload s _ h)
    | split
    | dsimp only

theorem health_message_activate (s : State) (candidate : Nat) (buffer : Nat) (h : RemountHealth s) : RemountHealth (prepare s (.activate candidate buffer)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_reload s _ h)
    | split
    | dsimp only

theorem health_message_activationAck (s : State) (token : Token) (h : RemountHealth s) : RemountHealth (prepare s (.activationAck token)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_reload s _ h)
    | split
    | dsimp only

theorem health_message_revert (s : State) (candidate : Nat) (h : RemountHealth s) : RemountHealth (prepare s (.revert candidate)).state := by
  simp only [prepare]
  repeat' first
    | (solve | exact health_frame s _ h rfl rfl rfl rfl rfl rfl)
    | (solve | exact health_reload s _ h)
    | split
    | dsimp only

theorem prepare_remount_health (s : State) (m : Message) (h : RemountHealth s) (hack : BarrierOnlyAck s) : RemountHealth (prepare s m).state := by
  cases m with
  | drainObserver binding grant => exact health_message_drainObserver s binding grant h
  | input binding bytes grant => exact health_message_input s binding bytes grant h
  | rejected token => exact health_message_rejected s token h
  | accepted reply => exact health_message_accepted s reply h hack
  | trapped token failure => exact health_message_trapped s token failure h
  | presentationFailed publication => exact health_message_presentationFailed s publication h
  | remountPrepared token generation buffer => exact health_remount_prepared s token generation buffer h hack
  | hostAck publication => exact health_message_hostAck s publication h
  | presented token commit count observerQueueEmpty => exact health_message_presented s token commit count observerQueueEmpty h
  | requestCopy origin => exact health_message_requestCopy s origin h
  | copied copy => exact health_message_copied s copy h
  | copyFailed token => exact health_message_copyFailed s token h
  | completion binding origin principal payload => exact health_message_completion s binding origin principal payload h
  | requestDelivery origin => exact health_message_requestDelivery s origin h
  | delivered token origin commit => exact health_message_delivered s token origin commit h
  | observeHost binding idle transient => exact health_message_observeHost s binding idle transient h
  | composition binding node incarnation sequence started => exact health_message_composition s binding node incarnation sequence started h
  | dispatchUnknown binding origin => exact health_message_dispatchUnknown s binding origin h
  | remounted token => exact health_message_remounted s token h
  | typedPlan bytes => exact health_message_typedPlan s bytes h
  | abortCandidate candidate => exact health_message_abortCandidate s candidate h
  | offer candidate => exact health_message_offer s candidate h
  | loaded token effects => exact health_message_loaded s token effects h
  | turnEnd => exact health_message_turnEnd s h
  | checkpoint token checkpoint => exact health_message_checkpoint s token checkpoint h
  | validate token receipts dispositions rebuildCommands buffer claim => exact health_message_validate s token receipts dispositions rebuildCommands buffer claim h
  | activate candidate buffer => exact health_message_activate s candidate buffer h
  | activationAck token => exact health_message_activationAck s token h
  | revert candidate => exact health_message_revert s candidate h

/-- Raw proposals may add quarantine entries only with matching typed teardown.
Authoritative finalization may add further entries; this is inclusion, not equality. -/
def SupportedHistories (s : State) (r : Result) : Prop :=
  r.state.quarantined ⊆ s.quarantined ++ quarantineIds r.directives ∧
    r.state.retiredInstances = s.retiredInstances

theorem support_frame (s : State) (r : Result)
    (hq : r.state.quarantined = s.quarantined) (hr : r.state.retiredInstances = s.retiredInstances) : SupportedHistories s r := by
  refine ⟨?_,hr⟩
  intro id hi
  rw [hq] at hi
  exact List.mem_append_left _ hi

theorem support_candidate_fault (s : State) (id : Nat) : SupportedHistories s (candidateFault s id) := by
  constructor
  · change (s.quarantined ++ [id]) ⊆ (s.quarantined ++ [id])
    exact List.Subset.refl _
  · rfl

theorem support_fault (s : State) : SupportedHistories s (fault s) := by
  unfold fault
  dsimp only
  split
  · constructor
    · change (s.quarantined ++ [s.binding.instanceId]) ⊆ (s.quarantined ++ [s.binding.instanceId])
      exact List.Subset.refl _
    · rfl
  · rename_i next hp
    rcases published_form s next _ hp with ⟨b,rfl⟩
    constructor
    · change (s.quarantined ++ [s.binding.instanceId]) ⊆ (s.quarantined ++ [s.binding.instanceId])
      exact List.Subset.refl _
    · rfl

theorem support_more_directives (s : State) (r : Result) (extra : List Directive) (h : SupportedHistories s r) :
    SupportedHistories s {r with directives := r.directives ++ extra} := by
  refine ⟨?_,h.2⟩
  intro id hi
  have extended := List.mem_append_left (quarantineIds extra) (h.1 hi)
  simpa only [TargetPolicy.quarantineIds_append,List.append_assoc] using extended

theorem support_begin (s : State) (p : Purpose) (bytes : ByteArray) (g : Grant) : SupportedHistories s (beginCall s p bytes g) := by
  unfold beginCall
  repeat' first | (solve | exact support_frame s _ rfl rfl) | split | dsimp only

theorem support_accepted (s : State) (a : Accepted) : SupportedHistories s (acceptReply s a) := by
  unfold acceptReply
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_fault s)
    | split
    | dsimp only
  all_goals
    rcases published_form s _ _ (by assumption) with ⟨b,rfl⟩
    exact support_frame s _ rfl rfl

theorem support_presented (s : State) (t : Token) (c : PresentationCommitId) (n : Nat) (ready : Bool) :
    SupportedHistories s (presentedReply s t c n ready) := by
  unfold presentedReply
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_fault s)
    | split
    | dsimp only
  all_goals
    rcases published_form s _ _ (by assumption) with ⟨b,rfl⟩
    exact support_frame s _ rfl rfl

theorem support_completion (s : State) (id : OriginId) (principal : Nat) (p : Payload) :
    SupportedHistories s (completion s id principal p) := by
  unfold completion
  repeat' first | (solve | exact support_frame s _ rfl rfl) | split | dsimp only
  all_goals
    rcases published_form s _ _ (by assumption) with ⟨b,rfl⟩
    exact support_frame s _ rfl rfl

theorem support_reload (s : State) (m : Message) : SupportedHistories s (reloadStep s m) := by
  cases m <;> simp only [reloadStep]
  all_goals
    repeat' first
      | (solve | exact support_frame s _ rfl rfl)
      | (solve | exact support_candidate_fault s _)
      | split
      | dsimp only
  all_goals
    rcases published_form s _ _ (by assumption) with ⟨b,rfl⟩
    exact support_frame s _ rfl rfl

theorem support_ack (s : State) (p : Publication) : SupportedHistories s (ack s p) := by
  unfold ack
  repeat' first | (solve | exact support_frame s _ rfl rfl) | (solve | exact support_begin s _ _ _) | split | dsimp only

theorem support_request_copy (s : State) (id : OriginId) : SupportedHistories s (requestCopy s id) := by
  unfold requestCopy
  repeat' first | (solve | exact support_frame s _ rfl rfl) | split | dsimp only

theorem support_copied (s : State) (c : Copy) : SupportedHistories s (copied s c) := by
  unfold copied
  repeat' first | (solve | exact support_frame s _ rfl rfl) | split | dsimp only

theorem support_invalidate (s : State) (r : Result) (h : SupportedHistories s r) :
    SupportedHistories s {r with state := invalidateCut r.state} := by
  unfold invalidateCut
  split <;> exact h

theorem support_delivery_map (s : State) (r : Result) (id : OriginId) (h : SupportedHistories s r) :
    SupportedHistories s {r with state := {r.state with flight := r.state.flight.map fun f => {f with delivery := some id}}} := h

theorem support_message_drainObserver (s : State) (binding : Binding) (grant : Grant) : SupportedHistories s (prepare s (.drainObserver binding grant)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_begin s _ _ _)
    | (solve | exact support_invalidate s _ (support_begin s _ _ _))
    | split
    | dsimp only

theorem support_message_input (s : State) (binding : Binding) (bytes : ByteArray) (grant : Grant) : SupportedHistories s (prepare s (.input binding bytes grant)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_begin s _ _ _)
    | (solve | exact support_invalidate s _ (support_begin s _ _ _))
    | split
    | dsimp only

theorem support_message_rejected (s : State) (token : Token) : SupportedHistories s (prepare s (.rejected token)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_reload s _)
    | split
    | dsimp only

theorem support_message_accepted (s : State) (reply : Accepted) : SupportedHistories s (prepare s (.accepted reply)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_accepted s _)
    | split
    | dsimp only

theorem support_message_trapped (s : State) (token : Token) (failure : CallFailure) : SupportedHistories s (prepare s (.trapped token failure)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_reload s _)
    | (solve | exact support_fault s)
    | (solve | exact support_candidate_fault s token.binding.instanceId)
    | (solve | exact support_more_directives s _ [_] (support_reload s _))
    | split
    | dsimp only

theorem support_message_presentationFailed (s : State) (publication : Publication) : SupportedHistories s (prepare s (.presentationFailed publication)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_fault s)
    | (solve | exact support_begin s _ _ _)
    | split
    | dsimp only

theorem support_message_remountPrepared (s : State) (token : Token) (generation buffer : Nat) : SupportedHistories s (prepare s (.remountPrepared token generation buffer)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_fault s)
    | split
    | dsimp only

theorem support_message_hostAck (s : State) (publication : Publication) : SupportedHistories s (prepare s (.hostAck publication)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_ack s _)
    | split
    | dsimp only

theorem support_message_presented (s : State) (token : Token) (commit : PresentationCommitId) (count : Nat) (observerQueueEmpty : Bool) : SupportedHistories s (prepare s (.presented token commit count observerQueueEmpty)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_presented s _ _ _ _)
    | split
    | dsimp only

theorem support_message_requestCopy (s : State) (origin : OriginId) : SupportedHistories s (prepare s (.requestCopy origin)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_request_copy s _)
    | split
    | dsimp only

theorem support_message_copied (s : State) (copy : Copy) : SupportedHistories s (prepare s (.copied copy)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_copied s _)
    | split
    | dsimp only

theorem support_message_copyFailed (s : State) (token : Token) : SupportedHistories s (prepare s (.copyFailed token)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | split
    | dsimp only

theorem support_message_completion (s : State) (binding : Binding) (origin : OriginId) (principal : Nat) (payload : Payload) : SupportedHistories s (prepare s (.completion binding origin principal payload)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_completion s _ _ _)
    | split
    | dsimp only

theorem support_message_requestDelivery (s : State) (origin : OriginId) : SupportedHistories s (prepare s (.requestDelivery origin)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_begin s _ _ _)
    | (solve | exact support_delivery_map s _ _ (support_begin s _ _ _))
    | split
    | dsimp only

theorem support_message_delivered (s : State) (token : Token) (origin : OriginId) (commit : AppCommitId) : SupportedHistories s (prepare s (.delivered token origin commit)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | split
    | dsimp only

theorem support_message_observeHost (s : State) (binding : Binding) (idle transient : Bool) : SupportedHistories s (prepare s (.observeHost binding idle transient)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | split
    | dsimp only

theorem support_message_composition (s : State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool) : SupportedHistories s (prepare s (.composition binding node incarnation sequence started)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | split
    | dsimp only

theorem support_message_dispatchUnknown (s : State) (binding : Binding) (origin : OriginId) : SupportedHistories s (prepare s (.dispatchUnknown binding origin)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | split
    | dsimp only
  all_goals
    rcases published_form s _ _ (by assumption) with ⟨b,rfl⟩
    exact support_frame s _ rfl rfl

theorem support_message_remounted (s : State) (token : Token) : SupportedHistories s (prepare s (.remounted token)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_begin s _ _ _)
    | split
    | dsimp only

theorem support_message_typedPlan (s : State) (bytes : ByteArray) : SupportedHistories s (prepare s (.typedPlan bytes)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_reload s _)
    | split
    | dsimp only

theorem support_message_abortCandidate (s : State) (candidate : Nat) : SupportedHistories s (prepare s (.abortCandidate candidate)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_reload s _)
    | split
    | dsimp only

theorem support_message_offer (s : State) (candidate : Candidate) : SupportedHistories s (prepare s (.offer candidate)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_reload s _)
    | split
    | dsimp only

theorem support_message_loaded (s : State) (token : Token) (effects : List Command) : SupportedHistories s (prepare s (.loaded token effects)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_reload s _)
    | split
    | dsimp only

theorem support_message_turnEnd (s : State)  : SupportedHistories s (prepare s (.turnEnd)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_reload s _)
    | split
    | dsimp only

theorem support_message_checkpoint (s : State) (token : Token) (checkpoint : Checkpoint) : SupportedHistories s (prepare s (.checkpoint token checkpoint)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_reload s _)
    | split
    | dsimp only

theorem support_message_validate (s : State) (token : Token) (receipts : List Receipt) (dispositions : List Disposition) (rebuildCommands : List Command) (buffer : Nat) (claim : RebuildClaim) : SupportedHistories s (prepare s (.validate token receipts dispositions rebuildCommands buffer claim)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_reload s _)
    | split
    | dsimp only

theorem support_message_activate (s : State) (candidate : Nat) (buffer : Nat) : SupportedHistories s (prepare s (.activate candidate buffer)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_reload s _)
    | split
    | dsimp only

theorem support_message_activationAck (s : State) (token : Token) : SupportedHistories s (prepare s (.activationAck token)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_reload s _)
    | split
    | dsimp only

theorem support_message_revert (s : State) (candidate : Nat) : SupportedHistories s (prepare s (.revert candidate)) := by
  simp only [prepare]
  repeat' first
    | (solve | exact support_frame s _ rfl rfl)
    | (solve | exact support_reload s _)
    | split
    | dsimp only

theorem prepare_histories_supported (s : State) (m : Message) : SupportedHistories s (prepare s m) := by
  cases m with
  | drainObserver binding grant => exact support_message_drainObserver s binding grant
  | input binding bytes grant => exact support_message_input s binding bytes grant
  | rejected token => exact support_message_rejected s token
  | accepted reply => exact support_message_accepted s reply
  | trapped token failure => exact support_message_trapped s token failure
  | presentationFailed publication => exact support_message_presentationFailed s publication
  | remountPrepared token generation buffer => exact support_message_remountPrepared s token generation buffer
  | hostAck publication => exact support_message_hostAck s publication
  | presented token commit count observerQueueEmpty => exact support_message_presented s token commit count observerQueueEmpty
  | requestCopy origin => exact support_message_requestCopy s origin
  | copied copy => exact support_message_copied s copy
  | copyFailed token => exact support_message_copyFailed s token
  | completion binding origin principal payload => exact support_message_completion s binding origin principal payload
  | requestDelivery origin => exact support_message_requestDelivery s origin
  | delivered token origin commit => exact support_message_delivered s token origin commit
  | observeHost binding idle transient => exact support_message_observeHost s binding idle transient
  | composition binding node incarnation sequence started => exact support_message_composition s binding node incarnation sequence started
  | dispatchUnknown binding origin => exact support_message_dispatchUnknown s binding origin
  | remounted token => exact support_message_remounted s token
  | typedPlan bytes => exact support_message_typedPlan s bytes
  | abortCandidate candidate => exact support_message_abortCandidate s candidate
  | offer candidate => exact support_message_offer s candidate
  | loaded token effects => exact support_message_loaded s token effects
  | turnEnd => exact support_message_turnEnd s
  | checkpoint token checkpoint => exact support_message_checkpoint s token checkpoint
  | validate token receipts dispositions rebuildCommands buffer claim => exact support_message_validate s token receipts dispositions rebuildCommands buffer claim
  | activate candidate buffer => exact support_message_activate s candidate buffer
  | activationAck token => exact support_message_activationAck s token
  | revert candidate => exact support_message_revert s candidate

theorem finalized_quarantine_support (s : State) (r : Result) (h : SupportedHistories s r) :
    r.state.quarantined ⊆ (withRetirements s r).state.quarantined := by
  intro id hi
  change id ∈ s.quarantined ++ quarantineIds (r.directives ++ candidateRetirement s r.state)
  rw [TargetPolicy.quarantineIds_append]
  have extended := List.mem_append_left (quarantineIds (candidateRetirement s r.state)) (h.1 hi)
  simpa only [List.append_assoc] using extended

theorem finalized_retirement_support (s : State) (r : Result) (h : SupportedHistories s r) :
    r.state.retiredInstances ⊆ (withRetirements s r).state.retiredInstances := by
  intro id hi
  rw [h.2] at hi
  exact List.mem_append_left _ hi

theorem finalized_barred_support (s : State) (r : Result) (h : SupportedHistories s r) (id : Nat)
    (barred : barredInstance r.state id = true) : barredInstance (withRetirements s r).state id = true := by
  simp only [barredInstance,Bool.or_eq_true] at barred ⊢
  rcases barred with q | retired
  · exact Or.inl (List.contains_iff_mem.mpr (finalized_quarantine_support s r h (List.contains_iff_mem.mp q)))
  · exact Or.inr (List.contains_iff_mem.mpr (finalized_retirement_support s r h (List.contains_iff_mem.mp retired)))

theorem finalized_remount_health (s : State) (r : Result) (h : RemountHealth r.state)
    (hs : SupportedHistories s r) : RemountHealth (withRetirements s r).state := by
  intro active
  change r.state.remountBarrier = true at active
  rcases h active with barred | metadata
  · exact Or.inl (finalized_barred_support s r hs r.state.binding.instanceId barred)
  · exact Or.inr (metadata_frame r.state _ metadata rfl rfl rfl)

theorem support_target_fault (s : State) (ds : List Directive) : SupportedHistories s (targetAdmissionFault s ds) :=
  support_more_directives s (fault s) _ (support_fault s)

theorem admitted_remount_health (s : State) (m : Message) (h : RemountHealth s) (hack : BarrierOnlyAck s) :
    RemountHealth (admitProposal s (prepare s m)).state := by
  unfold admitProposal
  dsimp only
  split
  · exact finalized_remount_health s _ (prepare_remount_health s m h hack) (prepare_histories_supported s m)
  · exact finalized_remount_health s _ (health_fault s) (support_target_fault s _)

theorem step_remount_health (s : State) (m : Message) (h : RemountHealth s) (hack : BarrierOnlyAck s) : RemountHealth (step s m).state := by
  unfold step
  dsimp only
  split
  · exact h
  · exact admitted_remount_health s m h hack

theorem trace_remount_health (s : State) (ms : List Message) (h : RemountHealth s) (hack : BarrierOnlyAck s) : RemountHealth (trace s ms) := by
  induction ms generalizing s with
  | nil => exact h
  | cons m rest ih => exact ih _ (step_remount_health s m h hack) (step_barrier_only_ack s m hack)

theorem bootstrap_remount_health (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (ms : List Message) :
    RemountHealth (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) ms) :=
  trace_remount_health _ ms (health_disabled _ rfl) (by simp [BarrierOnlyAck,bootstrap])

end LakeportSession.Supervisor.Calls
