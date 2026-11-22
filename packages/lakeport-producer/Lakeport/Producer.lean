import Lakeport.App
namespace Lakeport.Producer
open App Signals
variable {s : Schema} {plan : RuntimePlan s}
def eventProgram (event : s.Event) : TxnM s Unit := .dispatch (.event event) (.pure ())
structure Companion (s : Schema) (plan : RuntimePlan s) where
  field : plan.view.Field → String → TxnM s Unit
  registry : CheckedTxnRegistry s
  event : s.Event → ViewApi.ElementEvent → TxnM s Unit := fun e _ => eventProgram e
inductive Request where
  | press (term : Term)
  | event (term : Term) (payload : ViewApi.ElementEvent)
  | edit (term : Term) (text : String)
  | named (id : Nat) (code : DataCode) (term : Term)
  | unsupportedEvent
  | drain
inductive Refusal where
  | busy | halted | route (error : RouteError) | activation (error : TxnActivationError) | deferred
  | unsupportedEvent
  deriving Repr, DecidableEq
inductive Outcome (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) where
  | accepted (proposal : Proposal s plan old)
  | consumedReject (diagnostic : ExternalAbort)
  | notConsumed (reason : Refusal)
def classify (decision : Decision s plan old) : Outcome s plan old :=
  match decision with
  | .prepared p => .accepted p
  | .rejected d => .consumedReject d
  | .deferred => .notConsumed .deferred
  | .halted => .notConsumed .halted
def prepare (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (old : Aggregate plan) (request : Request) (fuel : Nat) : Outcome s plan old :=
  match old.ready, request with
  | .halted, _ => .notConsumed .halted
  | _, .drain => classify (prepareQueued s plan old fuel)
  | .drainObserver, _ => .notConsumed .busy
  | .acceptExternal, .unsupportedEvent => .notConsumed .unsupportedEvent
  | .acceptExternal, .press term =>
    match decodeEvent plan.view old.staged.canonical plan.view.eventCode term with
    | .error e => .notConsumed (.route e)
    | .ok e => classify (prepareExternal s plan old (eventProgram e) fuel)
  | .acceptExternal, .event term payload =>
    match decodeEvent plan.view old.staged.canonical plan.view.eventCode term with
    | .error e => .notConsumed (.route e)
    | .ok e => classify (prepareExternal s plan old (companion.event e payload) fuel)
  | .acceptExternal, .edit term text =>
    match decodeField plan.view old.staged.canonical plan.view.fieldCode term with
    | .error e => .notConsumed (.route e)
    | .ok f => classify (prepareExternal s plan old (companion.field f text) fuel)
  | .acceptExternal, .named id code term =>
    match prepareNamedTermExternal s plan companion.registry old id code term fuel with
    | .error e => .notConsumed (.activation e)
    | .ok d => classify d

/-- Historical lossy App-report projection. New consumers must use AppAdapter.interface and ProducerNeutral.publish to preserve refusal reasons. -/
def report (old : Aggregate plan) : Outcome s plan old → Report plan
  | .accepted p => applyHost old true (.prepared p)
  | .consumedReject d => applyHost old true (.rejected d)
  | .notConsumed r => match r with
    | .halted => applyHost old true .halted
    | _ => applyHost old true .deferred
inductive Publication (plan : RuntimePlan s) where
  | installed (report : Report plan)
  | notDelivered (old : Aggregate plan)
/-- Historical publication of the lossy report projection; not the neutral API. -/
def publish (old : Aggregate plan) (deliver : Bool) (outcome : Outcome s plan old) : Publication plan :=
  if deliver then .installed (report old outcome) else .notDelivered old
def Publication.state : Publication plan → Aggregate plan
  | .installed r => r.state | .notDelivered old => old
def Publication.commands : Publication plan → List Term
  | .installed r => r.commands | .notDelivered _ => []
def Publication.inputConsumed : Publication plan → Bool
  | .installed r => r.inputConsumed | .notDelivered _ => false

theorem installed_correspondence (old : Aggregate plan) (d : Decision s plan old) :
    publish old true (classify d) = .installed (applyHost old true d) := by cases d <;> rfl
theorem not_delivered_exact (old : Aggregate plan) (o : Outcome s plan old) :
    (publish old false o).state = old ∧ (publish old false o).commands = [] ∧
      (publish old false o).inputConsumed = false := ⟨rfl,rfl,rfl⟩
theorem rejected_publication_discriminator (old : Aggregate plan) (d : ExternalAbort) :
    (applyHost old false (.rejected d)).inputConsumed = true ∧
    (publish old false (.consumedReject d)).inputConsumed = false := ⟨rfl,rfl⟩
theorem accepted_commit (old : Aggregate plan) (p : Proposal s plan old) :
    (report old (.accepted p)).state.commitId.value = old.commitId.value + 1 := p.commitStep
theorem accepted_progress (old : Aggregate plan) (p : Proposal s plan old) (queued : p.kind ≠ .external) :
    queueRank s (report old (.accepted p)).state < queueRank s old := p.queueProgress queued

def checkCommand (s : Schema) (code : DataCode) (term : Term) : Option s.Command :=
  if code = s.commandCode then
    match s.commandRepr.ofTerm term with
    | none => none
    | some c => if s.commandRepr.toTerm c = term then some c else none
  else none
theorem command_sound (s : Schema) (code : DataCode) (term : Term) (c : s.Command)
    (h : checkCommand s code term = some c) :
    code = s.commandCode ∧ s.commandRepr.toTerm c = term ∧ WT s.declarations code term := by
  unfold checkCommand at h
  split at h
  · rename_i eq
    split at h
    · contradiction
    · split at h
      · cases h; exact ⟨eq, by assumption, eq ▸ (by simpa only [← (by assumption : s.commandRepr.toTerm _ = term)] using s.commandRepr.wellTyped _)⟩
      · contradiction
  · contradiction
theorem command_roundtrip (s : Schema) (c : s.Command) :
    checkCommand s s.commandCode (s.commandRepr.toTerm c) = some c := by
  simp [checkCommand, s.commandRepr.roundtrip]
theorem halted_gate (companion : Companion s plan) (old : Aggregate plan) (request : Request) (fuel : Nat)
    (h : old.ready = .halted) : prepare s plan companion old request fuel = .notConsumed .halted := by
  simp [prepare, h]
theorem event_image (companion : Companion s plan) (old : Aggregate plan) (term : Term) (e : s.Event)
    (fuel : Nat) (ready : old.ready = .acceptExternal)
    (decoded : decodeEvent plan.view old.staged.canonical plan.view.eventCode term = .ok e) :
    prepare s plan companion old (.press term) fuel = classify (prepareExternal s plan old (eventProgram e) fuel) := by
  simp [prepare, ready, decoded]
theorem field_image (companion : Companion s plan) (old : Aggregate plan) (term : Term) (f : plan.view.Field)
    (text : String) (fuel : Nat) (ready : old.ready = .acceptExternal)
    (decoded : decodeField plan.view old.staged.canonical plan.view.fieldCode term = .ok f) :
    prepare s plan companion old (.edit term text) fuel = classify (prepareExternal s plan old (companion.field f text) fuel) := by
  simp [prepare, ready, decoded]
theorem named_image (companion : Companion s plan) (old : Aggregate plan) (id : Nat) (code : DataCode)
    (term : Term) (fuel : Nat) (ready : old.ready = .acceptExternal) (d : Decision s plan old)
    (activated : prepareNamedTermExternal s plan companion.registry old id code term fuel = .ok d) :
    prepare s plan companion old (.named id code term) fuel = classify d := by simp [prepare, ready, activated]
theorem drain_image (companion : Companion s plan) (old : Aggregate plan) (fuel : Nat)
    (ready : old.ready ≠ .halted) :
    prepare s plan companion old .drain fuel = classify (prepareQueued s plan old fuel) := by
  unfold prepare; cases h : old.ready <;> simp_all

theorem live_event_decode (old : Aggregate plan) (term : Term)
    (member : .inl term ∈ routeTerms old.tree.tree) :
    ∃ e, decodeEvent plan.view old.staged.canonical plan.view.eventCode term = .ok e := by
  have valid := List.all_eq_true.mp old.routes (.inl term) member
  change routeValid _ _ term = true at valid
  unfold routeValid at valid
  cases h : admitRoute plan.view.eventRepr (plan.view.eventCurrent old.staged.canonical) plan.view.eventCode term with
  | error err => simp [h] at valid
  | ok e => exact ⟨e, h⟩
theorem live_field_decode (old : Aggregate plan) (term : Term)
    (member : .inr term ∈ routeTerms old.tree.tree) :
    ∃ f, decodeField plan.view old.staged.canonical plan.view.fieldCode term = .ok f := by
  have valid := List.all_eq_true.mp old.routes (.inr term) member
  change routeValid _ _ term = true at valid
  unfold routeValid at valid
  cases h : admitRoute plan.view.fieldRepr (plan.view.fieldCurrent old.staged.canonical) plan.view.fieldCode term with
  | error err => simp [h] at valid
  | ok f => exact ⟨f, h⟩
theorem busy_press_gate (companion : Companion s plan) (old : Aggregate plan) (term : Term) (fuel : Nat)
    (h : old.ready = .drainObserver) : prepare s plan companion old (.press term) fuel = .notConsumed .busy := by simp [prepare,h]
theorem busy_edit_gate (companion : Companion s plan) (old : Aggregate plan) (term : Term) (text : String) (fuel : Nat)
    (h : old.ready = .drainObserver) : prepare s plan companion old (.edit term text) fuel = .notConsumed .busy := by simp [prepare,h]
theorem busy_named_gate (companion : Companion s plan) (old : Aggregate plan) (id : Nat) (code : DataCode) (term : Term) (fuel : Nat)
    (h : old.ready = .drainObserver) : prepare s plan companion old (.named id code term) fuel = .notConsumed .busy := by simp [prepare,h]
theorem administrative_preserved (old : Aggregate plan) (p : Proposal s plan old)
    (h : p.kind = .adminConsumed ∨ p.kind = .skipped) :
    (report old (.accepted p)).commands = [] ∧ (report old (.accepted p)).inputConsumed = false ∧
    (report old (.accepted p)).state.commitId.value = old.commitId.value + 1 := by
  obtain ⟨head,tail,queue,state,commands⟩ := p.administrative h
  refine ⟨commands, ?_, p.commitStep⟩
  rcases h with h | h <;> simp [report,applyHost,h]
theorem refusal_unconsumed (old : Aggregate plan) (r : Refusal) :
    (report old (.notConsumed r)).state = old ∧ (report old (.notConsumed r)).commands = [] ∧
    (report old (.notConsumed r)).inputConsumed = false := by cases r <;> exact ⟨rfl,rfl,rfl⟩
theorem event_decode_failure (companion : Companion s plan) (old : Aggregate plan) (term : Term) (fuel : Nat)
    (ready : old.ready = .acceptExternal) (err : RouteError)
    (bad : decodeEvent plan.view old.staged.canonical plan.view.eventCode term = .error err) :
    prepare s plan companion old (.press term) fuel = .notConsumed (.route err) := by simp [prepare,ready,bad]
theorem field_decode_failure (companion : Companion s plan) (old : Aggregate plan) (term : Term) (text : String) (fuel : Nat)
    (ready : old.ready = .acceptExternal) (err : RouteError)
    (bad : decodeField plan.view old.staged.canonical plan.view.fieldCode term = .error err) :
    prepare s plan companion old (.edit term text) fuel = .notConsumed (.route err) := by simp [prepare,ready,bad]
theorem event_payload_image (companion : Companion s plan) (old : Aggregate plan) (term : Term)
    (payload : ViewApi.ElementEvent) (e : s.Event) (fuel : Nat) (ready : old.ready = .acceptExternal)
    (decoded : decodeEvent plan.view old.staged.canonical plan.view.eventCode term = .ok e) :
    prepare s plan companion old (.event term payload) fuel =
      classify (prepareExternal s plan old (companion.event e payload) fuel) := by
  simp [prepare, ready, decoded]
theorem busy_event_gate (companion : Companion s plan) (old : Aggregate plan) (term : Term)
    (payload : ViewApi.ElementEvent) (fuel : Nat) (h : old.ready = .drainObserver) :
    prepare s plan companion old (.event term payload) fuel = .notConsumed .busy := by
  simp [prepare, h]
theorem event_payload_decode_failure (companion : Companion s plan) (old : Aggregate plan) (term : Term)
    (payload : ViewApi.ElementEvent) (fuel : Nat) (ready : old.ready = .acceptExternal) (err : RouteError)
    (bad : decodeEvent plan.view old.staged.canonical plan.view.eventCode term = .error err) :
    prepare s plan companion old (.event term payload) fuel = .notConsumed (.route err) := by
  simp [prepare, ready, bad]
theorem default_event_matches_press (companion : Companion s plan) (old : Aggregate plan) (term : Term)
    (payload : ViewApi.ElementEvent) (fuel : Nat)
    (hdefault : ∀ e, companion.event e payload = eventProgram e) :
    prepare s plan companion old (.event term payload) fuel =
      prepare s plan companion old (.press term) fuel := by
  unfold prepare
  cases old.ready with
  | halted => rfl
  | drainObserver => rfl
  | acceptExternal =>
    cases hdec : decodeEvent plan.view old.staged.canonical plan.view.eventCode term with
    | error err => simp [hdec]
    | ok e => simp [hdec, hdefault]
theorem command_canonical (s : Schema) (code : DataCode) (term : Term) (c : s.Command)
    (checked : checkCommand s code term = some c) : ∃ command, s.commandRepr.toTerm command = term :=
  ⟨c,(command_sound s code term c checked).2.1⟩
end Lakeport.Producer
