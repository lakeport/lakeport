import LakeportSession.Supervisor.RemountHealth
namespace LakeportSession.Supervisor.Calls
set_option autoImplicit false

/-- Successful control calls cannot bypass the actual barred-authority guard. -/
theorem begin_success_not_barred (s : State) (p : Purpose) (bytes : ByteArray) (g : Grant)
    (he : (beginCall s p bytes g).error = none) : barredInstance s s.binding.instanceId = false := by
  unfold beginCall at he
  repeat' first
    | (solve | cases hb : barredInstance s s.binding.instanceId <;> simp_all [reject,ok])
    | split at he
    | dsimp only at he

theorem leg_prepare_success_not_barred (s : State) (m : Message) (leg : HostLeg s m)
    (he : (prepare s m).error = none) : barredInstance s s.binding.instanceId = false := by
  rcases leg with ⟨p,rfl,_,_⟩ | ⟨t,rfl,_,_,_⟩
  · simp only [prepare,ack] at he
    repeat' first
      | (solve | simp [reject] at he)
      | (solve | exact begin_success_not_barred s _ _ _ he)
      | split at he
      | dsimp only at he
  · simp only [prepare] at he
    repeat' first
      | (solve | simp [reject] at he)
      | (solve | exact begin_success_not_barred s _ _ _ he)
      | split at he
      | dsimp only at he

theorem leg_step_success_not_barred (s : State) (m : Message) (leg : HostLeg s m)
    (he : (step s m).error = none) (f : Flight) (hf : (step s m).state.flight = some f) :
    barredInstance s s.binding.instanceId = false := by
  unfold step at he hf
  dsimp only at he hf
  split at he
  · simp_all
  · rcases TargetPolicy.admitted_fields s (prepare s m) with good | bad
    · exact leg_prepare_success_not_barred s m leg (good.2.2.2.2.2.symm.trans he)
    · simp_all

/-- Historical admitted exact Publication acknowledgment and its actual token.
The HostLeg event is an external port claim, not a proof about physical DOM state. -/
def HostAckTrace (s : State) : List Message → Token → Publication → Prop
  | [], _, _ => False
  | m :: rest, token, publication =>
    (m = .hostAck publication ∧ (step s m).error = none ∧
      ∃ f, (step s m).state.flight = some f ∧ f.token = token) ∨
      HostAckTrace (step s m).state rest token publication

theorem host_ack_trace_of_authorized (s : State) (ms : List Message) (token : Token) (p : Publication)
    (id : OriginId) (hid : id ∈ p.origins) (authorized : AckAuthorizedTrace s ms token p)
    (health : RemountHealth s) (onlyAck : BarrierOnlyAck s) : HostAckTrace s ms token p := by
  induction ms generalizing s with
  | nil => cases authorized
  | cons m rest ih =>
    rcases authorized with head | tail
    · rcases head with ⟨leg,accepted,awaited,f,pending,tokenEq⟩
      rcases leg with ordinary | remount
      · rcases ordinary with ⟨p0,messageEq,_,awaited0⟩
        have eq : p0 = p := Option.some.inj (awaited0.symm.trans awaited)
        subst p0
        exact Or.inl ⟨messageEq,accepted,f,pending,tokenEq⟩
      · rcases remount with ⟨t,messageEq,remountEq,bindEq,barrier⟩
        have leg : HostLeg s m := Or.inr ⟨t,messageEq,remountEq,bindEq,barrier⟩
        have live := leg_step_success_not_barred s m leg accepted f pending
        rcases health barrier with barred | metadata
        · rw [live] at barred
          cases barred
        · rcases metadata with ⟨t0,p0,_,_,_,awaited0,_,_,empty⟩
          have eq : p0 = p := Option.some.inj (awaited0.symm.trans awaited)
          rw [eq] at empty
          simp [empty] at hid
    · exact Or.inr (ih (step s m).state tail (step_remount_health s m health onlyAck)
        (step_barrier_only_ack s m onlyAck))

theorem matching_flight (s : State) (t : Token) (h : matching s t = true) :
    ∃ f, s.flight = some f ∧ f.token = t := by
  unfold matching at h
  cases hf : s.flight with
  | none => simp [hf] at h
  | some f =>
    simp [hf] at h
    exact ⟨f,rfl,h.1⟩

/-- A newly released origin from bootstrap has both protocol legs: an earlier
admitted exact host Publication acknowledgment and the current correlated
Presented with exact presentation/count and membership in that same batch.
Presentation-only rollback remounts have no origins and cannot release a command. -/
theorem bootstrap_newly_released_host_ack (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (messages : List Message) (m : Message) (id : OriginId)
    (newRelease : id ∈ (step (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) m).state.broker.released)
    (fresh : id ∉ (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).broker.released) :
    ∃ t c n observed p,
      m = .presented t c n observed ∧
      matching (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) t = true ∧
      (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).awaiting = some p ∧
      p.presentation = c ∧ p.origins.length = n ∧ id ∈ p.origins ∧
      HostAckTrace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages t p := by
  rcases newly_released_provenance _ m id newRelease fresh with ⟨t,c,n,observed,messageEq,matched,purpose,p,awaited,pc,count,member⟩
  rcases matching_flight _ t matched with ⟨f,pending,tokenEq⟩
  have fp : f.token.purpose = .presentationAck := by rw [tokenEq]; exact purpose
  have authorized := bootstrap_ack_publication binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages f p pending fp awaited
  rw [tokenEq] at authorized
  have history := host_ack_trace_of_authorized _ messages t p id member authorized
    (health_disabled _ rfl) (by simp [BarrierOnlyAck,bootstrap])
  exact ⟨t,c,n,observed,p,messageEq,matched,awaited,pc,count,member,history⟩

theorem step_success_prepare (s : State) (m : Message) (he : (step s m).error = none) :
    (prepare s m).error = none := by
  unfold step at he
  dsimp only at he
  split at he
  · simp_all
  · rcases TargetPolicy.admitted_fields s (prepare s m) with good | bad
    · exact good.2.2.2.2.2.symm.trans he
    · simp_all

theorem admitted_remounted_leg (s : State) (t : Token) (he : (step s (.remounted t)).error = none) :
    HostLeg s (.remounted t) := by
  have hp := step_success_prepare s (.remounted t) he
  simp only [prepare] at hp
  split at hp
  · simp [reject] at hp
  · apply Or.inr
    refine ⟨t,rfl,?_,?_,?_⟩ <;> simp_all

/-- A successful remount acknowledgment uses the current exact token/publication
binding; a quarantined barrier with no awaiting Publication cannot admit it. -/
theorem admitted_remount_publication (s : State) (t : Token) (health : RemountHealth s)
    (he : (step s (.remounted t)).error = none) :
    s.remountToken = some t ∧ t.binding = s.binding ∧
      ∃ p, s.awaiting = some p ∧ p.binding = s.binding ∧ p.callNonce = t.nonce ∧ p.origins = [] := by
  have leg := admitted_remounted_leg s t he
  have live := leg_prepare_success_not_barred s (.remounted t) leg (step_success_prepare s (.remounted t) he)
  rcases leg with ⟨p,impossible,_,_⟩ | ⟨token,eq,stored,binding,barrier⟩
  · cases impossible
  · cases eq
    refine ⟨stored,binding,?_⟩
    rcases health barrier with barred | metadata
    · rw [live] at barred
      cases barred
    · rcases metadata with ⟨t0,p,stored0,_,_,awaited,pbinding,pnonce,empty⟩
      have teq : t0 = t := Option.some.inj (stored0.symm.trans stored)
      rw [teq] at pnonce
      exact ⟨p,awaited,pbinding,pnonce,empty⟩

theorem bootstrap_admitted_remount_publication (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat)
    (messages : List Message) (t : Token)
    (he : (step (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages) (.remounted t)).error = none) :
    (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).remountToken = some t ∧
    t.binding = (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).binding ∧
    ∃ p, (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).awaiting = some p ∧
      p.binding = (trace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) messages).binding ∧
      p.callNonce = t.nonce ∧ p.origins = [] :=
  admitted_remount_publication _ t (bootstrap_remount_health binding artifact grants budget commit presentation generation ready idle policy jobsLeft messages) he

end LakeportSession.Supervisor.Calls
