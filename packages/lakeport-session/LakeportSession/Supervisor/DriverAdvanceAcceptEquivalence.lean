import LakeportSession.Supervisor.DriverAdvanceKeyLiveTheorem
import LakeportSession.Supervisor.DriverAdvanceAcceptDelivery
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! M26 checked-boot equivalence: when an accepted reply is admitted, `adoptCore`
has already dropped every delivery record carrying the replied token (the
admitted delivery reply records the delivery, so `deliveryLive` is false), so
`acceptCall`'s delivery filter never decides on a reachable state. -/

def acceptActions (c : Supervisor.State) (a : Accepted) (f : Flight) : List Action :=
  List.map (fun x => Action.enroll x.fst x.snd.payload) ((origins c a.presentation a.commands).zip a.commands) ++
    List.map (fun id => Action.deliveredAppCommit id a.appCommit) f.delivery.toList

theorem fault_error (c : Supervisor.State) : (fault c).error = some .appContractFault := by
  unfold fault
  dsimp only
  split <;> rfl

theorem accept_reply_split (c : Supervisor.State) (a : Accepted) :
    (acceptReply c a).error.isSome = true ∨
    ∃ f next, c.flight = some f ∧ f.token = a.token ∧ publishActions c (acceptActions c a f) = some next ∧
      (acceptReply c a).actions = acceptActions c a f := by
  unfold acceptReply
  repeat' (first | dsimp only | split)
  all_goals first
    | exact Or.inl rfl
    | (left; rw [fault_error]; rfl)
    | (right
       have hm := ‹¬(!matching c a.token) = true›
       have hf := ‹c.flight = some _›
       simp only [matching,Bool.not_eq_true',Bool.not_eq_false,Bool.and_eq_true,hf,Option.any_some,beq_iff_eq] at hm
       exact ⟨_,_,hf,hm.1,‹publishActions _ _ = some _›,rfl⟩)

theorem batch_append (b : Broker) (xs ys : List Action) (n : Broker) (h : batch b (xs ++ ys) = some n) :
    ∃ m, batch b xs = some m ∧ batch m ys = some n := by
  induction xs generalizing b with
  | nil => exact ⟨b,rfl,h⟩
  | cons x rest ih =>
    simp only [List.cons_append,batch] at h ⊢
    by_cases e : (LakeportSession.step b x).error.isSome = true
    · rw [ite_eq_left e] at h; cases h
    · rw [ite_eq_right e] at h ⊢
      exact ih _ h

theorem delivered_records (m : Broker) (o : OriginId) (app : AppCommitId) (n : Broker)
    (h : batch m [.deliveredAppCommit o app] = some n) : n.deliveries.any (fun d => d.origin == o) = true := by
  simp only [batch,LakeportSession.step] at h
  by_cases e : (deliveredAppCommit m o app).error.isSome = true
  · simp [e] at h
  · simp only [e,Bool.false_eq_true,ite_false,Option.some.injEq] at h
    subst h
    unfold deliveredAppCommit at e ⊢
    by_cases c1 : (completionFor m o).isNone = true
    · rw [ite_eq_left c1] at e; simp [LakeportSession.reject] at e
    · rw [ite_eq_right c1] at e ⊢
      cases hf : m.deliveries.find? (fun d => d.origin == o) with
      | some old =>
        simp only [hf] at e ⊢
        by_cases c2 : old.appCommit = app
        · simp only [c2,ite_true,accept]
          have origin := List.find?_some hf
          exact List.any_eq_true.mpr ⟨old,List.mem_of_find?_eq_some hf,origin⟩
        · simp [c2,LakeportSession.reject] at e
      | none =>
        simp only [hf] at e ⊢
        by_cases c3 : room m = true
        · simp [c3,accept]
        · simp [c3,LakeportSession.reject] at e

theorem pa_batch (c next : Supervisor.State) (actions : List Action) (h : publishActions c actions = some next) :
    batch c.broker actions = some next.broker := by
  unfold publishActions at h
  obtain ⟨b,hb,equal⟩ := Option.map_eq_some_iff.mp h
  rw [← equal]
  exact hb

theorem finish_actions_ok (c : Supervisor.State) (P : Supervisor.Result) (n : Nat) (h : (finishCore c P n).error = none) :
    (finishCore c P n).actions = P.actions := by
  unfold finishCore at h ⊢
  split
  · rename_i bad
    simp only [bad,ite_true] at h
    rw [h] at bad
    cases bad
  · rename_i ordinary
    simp only [ordinary,Bool.false_eq_true,ite_false] at h ⊢
    unfold admitProposal at h ⊢
    dsimp only at h ⊢
    by_cases allowed : targetsAllowed (withRetirements c P).state (withRetirements c P).directives = true
    · rw [ite_eq_left allowed]; rfl
    · rw [ite_eq_right allowed] at h
      simp [withRetirements,targetAdmissionFault,fault_error] at h

theorem pub_delivery_live (s : State) (P : Supervisor.Result) (n : Nat) (ok : (publish s P n).error = none) (r : OriginRetry)
    (h : (publish s P n).state.retries.delivery = some r) : deliveryLive (publish s P n).state.core r.origin = true := by
  have err : (finishCore s.core P n).error = none := ok
  unfold publish adoptCore at h ⊢
  dsimp only at h ⊢
  have notOrdinary : ((finishCore s.core P n).error.isSome && (finishCore s.core P n).error != some .appContractFault) = false := by
    rw [err]; rfl
  simp only [notOrdinary,Bool.false_eq_true,ite_false] at h ⊢
  split at h
  · cases h
  · exact (Option.filter_eq_some_iff.mp h).2

/-- M26 equivalence: on every checked-boot trace, once an accepted reply is admitted,
no delivery record surviving publication carries the replied token. -/
theorem boot_trace_accept_delivery_dropped (initial : State) (events : List Event) (checked : CheckedBoot initial)
    (reply : Accepted)
    (ok : (publish (trace initial events) (acceptCore (trace initial events).core reply)).error = none)
    (r : OriginRetry)
    (kept : (publish (trace initial events) (acceptCore (trace initial events).core reply)).state.retries.delivery = some r) :
    r.attempt ≠ reply.token := by
  intro same
  have rf := boot_trace_record_frame initial events checked
  have pp := pub_props (trace initial events) (acceptCore (trace initial events).core reply) 0 rf
  have pre := pp.delivery r kept
  have purpose := (rf.delivery r pre).2
  have live := pub_delivery_live _ _ 0 ok r kept
  have pok := publish_error_none _ _ 0 ok
  obtain ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩ := checked
  have slots := boot_trace_slot_flight b a g bu c p ge q h po j pr initial events booted
  have idle := (public_idle_records_no_call initial events ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩).2.2.1
  cases hp : precandidatePending (trace initial events).core reply.token with
  | some cand =>
    simp only [acceptCore,hp,candidateFault] at pok
    cases pok
  | none =>
    have replyOk : (acceptReply (trace initial events).core reply).error = none := by
      simpa only [acceptCore,hp] using pok
    rcases accept_reply_split (trace initial events).core reply with bad | ⟨f,next,hf,ft,hpa,acts⟩
    · rw [replyOk] at bad; cases bad
    · by_cases fly : r.status = .flying
      · obtain ⟨f',hf',tokEq,_,deliv⟩ := slots.delivery r pre fly
        rw [hf] at hf'
        cases hf'
        have delivered : next.broker.deliveries.any (fun d => d.origin == r.origin) = true := by
          have hb := pa_batch _ _ _ hpa
          simp only [acceptActions,deliv,Option.toList_some,List.map_cons,List.map_nil] at hb
          obtain ⟨m,_,last⟩ := batch_append _ _ _ _ hb
          exact delivered_records m _ _ _ last
        have broker : (publish (trace initial events) (acceptCore (trace initial events).core reply)).state.core.broker = next.broker := by
          rw [publish_core,finish_broker,finish_actions_ok _ _ 0 ok]
          simp only [acceptCore,hp,acts]
          exact batch_embedding _ _ _ (pa_batch _ _ _ hpa)
        simp only [deliveryLive,Bool.and_eq_true,Bool.not_eq_true'] at live
        rw [broker,delivered] at live
        cases live.2
      · have pending := idle r pre fly f hf
        rw [ft,← same,purpose] at pending
        exact pending rfl

/-- In equation form: on admitted accepted replies the delivery filter in
`acceptCall` is the identity on every checked-boot trace. -/
theorem boot_trace_accept_delivery_filter_redundant (initial : State) (events : List Event) (checked : CheckedBoot initial)
    (reply : Accepted)
    (ok : (publish (trace initial events) (acceptCore (trace initial events).core reply)).error = none) :
    (publish (trace initial events) (acceptCore (trace initial events).core reply)).state.retries.delivery.filter
      (fun r => r.attempt != reply.token) =
    (publish (trace initial events) (acceptCore (trace initial events).core reply)).state.retries.delivery := by
  cases hd : (publish (trace initial events) (acceptCore (trace initial events).core reply)).state.retries.delivery with
  | none => rfl
  | some r =>
    have differs := boot_trace_accept_delivery_dropped initial events checked reply ok r hd
    simp [Option.filter,differs]

end LakeportSession.Supervisor.Driver
