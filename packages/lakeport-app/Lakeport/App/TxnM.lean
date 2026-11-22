import Lakeport.App.Project
import LakeportSignals.Metatheory
namespace Lakeport.App
open Signals
inductive Action (s : Schema) where
  | event (value : s.Event)
  | subscribe (declaration : SubDecl)
  | unsubscribe (key : SubKey)

structure Staged (s : Schema) where
  canonical : Canonical s
  subscriptions : SubTable := {}

def StagedWF (s : Schema) (state : Staged s) : Prop :=
  SchemaWF s state.canonical ∧
  SubsWF state.canonical.table s.reactions s.maxSubscriptions state.subscriptions

/-- Transient free transaction tree. Continuations never occur in Canonical. -/
inductive TxnM (s : Schema) (α : Type) where
  | pure (value : α)
  | dispatch (event : Action s) (next : TxnM s α)
  | read {β : Type} (body : ReadM s.declarations β) (next : β → TxnM s α)
  | reject
namespace TxnM

def bind (program : TxnM s α) (next : α → TxnM s β) : TxnM s β :=
  match program with
  | .pure a => next a
  | .dispatch e tail => .dispatch e (bind tail next)
  | .read body tail => .read body (fun a => bind (tail a) next)
  | .reject => .reject
instance : Monad (TxnM s) where
  pure := .pure
  bind := bind
@[simp] theorem pure_bind (a : α) (next : α → TxnM s β) : bind (.pure a) next = next a := rfl
@[simp] theorem bind_pure (program : TxnM s α) : bind program .pure = program := by
  induction program with
  | pure a => rfl
  | reject => rfl
  | dispatch e tail ih => simp [bind, ih]
  | read body next ih => simp only [bind]; congr; funext a; exact ih a
 theorem bind_assoc (program : TxnM s α) (f : α → TxnM s β) (g : β → TxnM s γ) :
    bind (bind program f) g = bind program (fun a => bind (f a) g) := by
  induction program with
  | pure a => rfl
  | reject => rfl
  | dispatch e tail ih => simp [bind, ih]
  | read body next ih => simp only [bind]; congr; funext a; exact ih a
end TxnM

/-- Retained named transaction reference: the payload is literally closed Term syntax. -/
structure TxnRef (ds : DataDecls) where
  codeId : Nat
  parameterCode : DataCode
  parameter : Val ds parameterCode
  deriving DecidableEq

/-- Static code, never retained in checkpoints or observer records. -/
structure TxnSpec (s : Schema) where
  codeId : Nat
  parameterCode : DataCode
  body : Val s.declarations parameterCode → TxnM s Unit
structure CheckedTxnRegistry (s : Schema) where
  specs : List (TxnSpec s)
  unique : (specs.map TxnSpec.codeId).Nodup
  known : specs.all (fun spec => refsKnown s.declarations spec.parameterCode) = true

inductive TxnActivationError where
  | missingCode | parameterCode | parameterIllTyped
  deriving Repr, DecidableEq

def checkTxnRef (s : Schema) (codeId : Nat) (code : DataCode) (term : Term) :
    Except TxnActivationError (TxnRef s.declarations) :=
  if typed : WT s.declarations code term then .ok ⟨codeId, code, ⟨term, typed⟩⟩
  else .error .parameterIllTyped

def txnBody (spec : TxnSpec s) (ref : TxnRef s.declarations)
    (eq : spec.parameterCode = ref.parameterCode) : TxnM s Unit :=
  spec.body (eq.symm ▸ ref.parameter)

def activateTxn (registry : CheckedTxnRegistry s) (ref : TxnRef s.declarations) :
    Except TxnActivationError (TxnM s Unit) :=
  match registry.specs.find? (fun spec => spec.codeId == ref.codeId) with
  | none => .error .missingCode
  | some spec => if eq : spec.parameterCode = ref.parameterCode then .ok (txnBody spec ref eq)
    else .error .parameterCode

def TxnActivates (registry : CheckedTxnRegistry s) (ref : TxnRef s.declarations)
    (body : TxnM s Unit) : Prop :=
  ∃ spec ∈ registry.specs, spec.codeId = ref.codeId ∧
    ∃ eq : spec.parameterCode = ref.parameterCode, body = txnBody spec ref eq

theorem activateTxn_sound (registry : CheckedTxnRegistry s) (ref : TxnRef s.declarations)
    (body : TxnM s Unit) (done : activateTxn registry ref = .ok body) :
    TxnActivates registry ref body := by
  unfold activateTxn at done
  cases found : registry.specs.find? (fun spec => spec.codeId == ref.codeId) with
  | none => simp [found] at done
  | some spec =>
    simp only [found] at done
    split at done
    · rename_i eq
      cases done
      exact ⟨spec, List.mem_of_find?_eq_some found, by simpa using List.find?_some found, eq, rfl⟩
    · contradiction

structure Scratch (s : Schema) where
  state : Staged s
  commands : List Term
  remaining : Nat
  step : Nat

def stage (s : Schema) (state : Canonical s) (event : s.Event) (step : Nat) :
    Except TxnFault (Lakeport.Prepared (Canonical s) Term) :=
  match s.prepare state.decoded event with
  | .error error => .error ⟨.domain (s.errorCode error), step, none, []⟩
  | .ok prepared =>
    match s.reconcile state.decoded state.table prepared.state with
    | .error _ => .error ⟨.schema, step, none, []⟩
    | .ok rawTable =>
      let table := rawTable.prune
      if IdentityTransition state.table table then
        let next := encoded s prepared.state table
        match checkProjection s next with
        | .error _ => .error ⟨.schema, step, none, []⟩
        | .ok _ => .ok ⟨next, prepared.commands.map s.commandRepr.toTerm⟩
      else .error ⟨.schema, step, none, []⟩

def declarationFault (decl : SubDecl) (step : Nat) (issued : List RawHandle) (error : DeclarationError) : TxnFault :=
  match error with
  | .capacity => ⟨.resource, step, none, []⟩
  | .deadTarget | .unboundTarget | .targetCode => ⟨.subscription error, step, some decl.target, issued⟩
  | .deadOwner | .unboundOwner => ⟨.subscription error, step, some decl.key.owner, issued⟩
  | _ => ⟨.subscription error, step, none, []⟩

def applyAction (s : Schema) (state : Staged s) (action : Action s) (step : Nat) :
    Except TxnFault (Lakeport.Prepared (Staged s) Term) :=
  match action with
  | .event event =>
    match stage s state.canonical event step with
    | .error fault => .error fault
    | .ok prepared =>
      let pruned := prune prepared.state.table s.reactions state.subscriptions
      match checkSubs prepared.state.table s.reactions s.maxSubscriptions state.subscriptions pruned with
      | .error _ => .error ⟨.schema, step, none, []⟩
      | .ok subs => .ok ⟨⟨prepared.state, subs⟩, prepared.commands⟩
  | .subscribe declaration =>
    match subscribe state.canonical.table s.reactions s.maxSubscriptions state.subscriptions declaration with
    | .error error => .error (declarationFault declaration step state.canonical.table.authority.issued error)
    | .ok subs => .ok ⟨{state with subscriptions := subs}, []⟩
  | .unsubscribe key =>
    match checkSubs state.canonical.table s.reactions s.maxSubscriptions state.subscriptions
        (unsubscribe state.subscriptions key) with
    | .error _ => .error ⟨.schema, step, none, []⟩
    | .ok subs => .ok ⟨{state with subscriptions := subs}, []⟩

def faultHandle : Fault → RawHandle
  | .cycle h | .resolution h _ | .missing h | .unavailable h | .illTyped h | .activation h => h

/-- Fixed depth for all reads; each ReadM read costs one step plus valAt costs.
    Dispatch and pure work do not consume this graph-demand budget. -/
def run (s : Schema) (depth : Nat) (program : TxnM s α) (scratch : Scratch s) :
    Except TxnFault (α × Scratch s) :=
  match program with
  | .pure value => .ok (value, scratch)
  | .reject => .error ⟨.rejected, scratch.step, none, []⟩
  | .dispatch event next =>
    match applyAction s scratch.state event scratch.step with
    | .error fault => .error fault
    | .ok p => run s depth next
        ⟨p.state, scratch.commands ++ p.commands, scratch.remaining, scratch.step + 1⟩
  | .read body next =>
    let graph := graphOf s scratch.state.canonical
    match runBody (fun stack h budget => valAt graph s.registry depth stack h budget)
        [] body scratch.remaining with
    | .outOfFuel => .error ⟨.fuel, scratch.step, none, []⟩
    | .done (.fault error) _ _ _ _ => .error ⟨.semantic, scratch.step, some (faultHandle error), scratch.state.canonical.table.authority.issued⟩
    | .done (.ok value) _ _ remaining _ =>
        run s depth (next value) {scratch with remaining := remaining, step := scratch.step + 1}

theorem run_bind (s : Schema) (depth : Nat) (program : TxnM s α)
    (next : α → TxnM s β) (scratch : Scratch s) :
    run s depth (TxnM.bind program next) scratch =
      match run s depth program scratch with
      | .error error => .error error
      | .ok (value, scratch') => run s depth (next value) scratch' := by
  induction program generalizing scratch with
  | pure a => rfl
  | reject => rfl
  | dispatch e tail ih =>
    simp only [TxnM.bind, run]
    cases hs : applyAction s scratch.state e scratch.step with
    | error fault => rfl
    | ok prepared => exact ih _
  | read body tail ih =>
    simp only [TxnM.bind, run]
    split
    · rfl
    · rfl
    · exact ih _ _

theorem run_budget (s : Schema) (depth : Nat) (program : TxnM s α)
    (before after : Scratch s) (value : α)
    (done : run s depth program before = .ok (value, after)) :
    after.remaining ≤ before.remaining := by
  induction program generalizing before after value with
  | pure a => cases done; exact Nat.le_refl _
  | reject => contradiction
  | dispatch e tail ih =>
    simp only [run] at done
    split at done
    · contradiction
    · rename_i prepared _
      exact ih ⟨prepared.state, before.commands ++ prepared.commands, before.remaining, before.step + 1⟩ after value done
  | read body tail ih =>
    simp only [run] at done
    split at done
    · contradiction
    · contradiction
    · rename_i value' _ _ remaining bound _
      exact Nat.le_trans (ih value' _ _ _ done) bound

theorem staged_read_more (s : Schema) (state : Canonical s) (depth budget : Nat)
    (body : ReadM s.declarations α) (outcome : Outcome α) (direct : List DirectObs)
    (footprint : List RawHandle) (remaining : Nat) (bound : remaining ≤ budget) (extra : Nat)
    (done : runBody (fun stack h fuel => valAt (graphOf s state) s.registry depth stack h fuel)
      [] body budget = .done outcome direct footprint remaining bound) :
    ∃ bound', runBody (fun stack h fuel => valAt (graphOf s state) s.registry depth stack h fuel)
      [] body (budget + extra) = .done outcome direct footprint (remaining + extra) bound' := by
  apply runBody_more _ _ ?_ budget [] α body outcome direct footprint remaining bound extra done
  intro c stack h fuel out observations foot rem le k completed
  simpa using valAt_more (graphOf s state) s.registry depth stack c h fuel out observations foot rem le 0 k completed

theorem run_more (s : Schema) (depth : Nat) (program : TxnM s α)
    (before after : Scratch s) (value : α) (extra : Nat)
    (done : run s depth program before = .ok (value, after)) :
    run s depth program {before with remaining := before.remaining + extra} =
      .ok (value, {after with remaining := after.remaining + extra}) := by
  induction program generalizing before after value with
  | pure a => cases done; rfl
  | reject => contradiction
  | dispatch event next ih =>
    simp only [run] at done ⊢
    cases hs : applyAction s before.state event before.step with
    | error fault => simp [hs] at done
    | ok prepared =>
      simp only [hs] at done ⊢
      exact ih ⟨prepared.state, before.commands ++ prepared.commands, before.remaining, before.step + 1⟩ after value done
  | read body next ih =>
    simp only [run] at done ⊢
    cases hr : runBody (fun stack h fuel => valAt (graphOf s before.state.canonical) s.registry depth stack h fuel)
        [] body before.remaining with
    | outOfFuel => simp [hr] at done
    | done outcome direct foot rem bound =>
      cases outcome with
      | fault error => simp [hr] at done
      | ok result =>
        obtain ⟨bound', more⟩ := staged_read_more s before.state.canonical depth before.remaining body (.ok result) direct foot rem bound extra hr
        simp only [hr] at done
        simp only [more]
        exact ih result {before with remaining := rem, step := before.step + 1} after value done

theorem stage_preserves (s : Schema) (before : Canonical s) (event : s.Event) (step : Nat)
    (after : Lakeport.Prepared (Canonical s) Term) (done : stage s before event step = .ok after) :
    SchemaWF s after.state ∧ IdentityTransition before.table after.state.table := by
  unfold stage at done
  split at done
  · contradiction
  · split at done
    · contradiction
    · dsimp only at done
      split at done
      · rename_i identity
        try dsimp only at done
        split at done
        · contradiction
        · rename_i checked _
          cases done
          exact ⟨checked_schemaWF _ _ checked, identity⟩
      · contradiction

theorem stage_disposed_empty (s : Schema) (before : Canonical s) (event : s.Event) (step : Nat)
    (after : Lakeport.Prepared (Canonical s) Term) (done : stage s before event step = .ok after) :
    after.state.table.authority.disposed = [] := by
  unfold stage at done
  split at done
  · contradiction
  · split at done
    · contradiction
    · dsimp only at done
      split at done
      · try dsimp only at done
        split at done
        · contradiction
        · cases done
          rfl
      · contradiction

theorem stage_domain (s : Schema) (before : Canonical s) (event : s.Event) (step : Nat)
    (after : Lakeport.Prepared (Canonical s) Term) (done : stage s before event step = .ok after) :
    ∃ prepared, s.prepare before.decoded event = .ok prepared ∧
      after.state.decoded = prepared.state ∧ after.commands = prepared.commands.map s.commandRepr.toTerm := by
  unfold stage at done
  split at done
  · contradiction
  · rename_i prepared hp
    split at done
    · contradiction
    · dsimp only at done
      split at done
      · try dsimp only at done
        split at done
        · contradiction
        · cases done
          exact ⟨prepared, hp, decoded_encoded s _ _, rfl⟩
      · contradiction

/-- First-order sequence builder; sequencing is still the same transient TxnM. -/
def dispatches (s : Schema) : List s.Event → TxnM s Unit
  | [] => .pure ()
  | event :: events => .dispatch (.event event) (dispatches s events)

/-- Domain-only oracle: ordered original preparation, no graph or evaluator. -/
inductive DomainFold (s : Schema) : s.Domain → List s.Event → s.Domain → List s.Command → Prop where
  | nil (domain : s.Domain) : DomainFold s domain [] domain []
  | cons (domain : s.Domain) (event : s.Event) (events : List s.Event)
      (prepared : Lakeport.Prepared s.Domain s.Command) (final : s.Domain) (commands : List s.Command) :
      s.prepare domain event = .ok prepared →
      DomainFold s prepared.state events final commands →
      DomainFold s domain (event :: events) final (prepared.commands ++ commands)

theorem applyAction_preserves (s : Schema) (before : Staged s) (action : Action s) (step : Nat)
    (after : Lakeport.Prepared (Staged s) Term) (valid : StagedWF s before)
    (done : applyAction s before action step = .ok after) :
    StagedWF s after.state ∧ SubsExtends before.subscriptions after.state.subscriptions := by
  cases action with
  | event event =>
    simp only [applyAction] at done
    cases hs : stage s before.canonical event step with
    | error error => simp [hs] at done
    | ok prepared =>
      simp only [hs] at done
      try dsimp only at done
      cases hc : checkSubs prepared.state.table s.reactions s.maxSubscriptions before.subscriptions
          (prune prepared.state.table s.reactions before.subscriptions) with
      | error error => simp [hc] at done
      | ok subs =>
        simp only [hc, Except.ok.injEq] at done
        cases done
        have checked := checkSubs_sound _ _ _ _ _ _ hc
        exact ⟨⟨(stage_preserves s _ _ _ _ hs).1, checked.1⟩, checked.2⟩
  | subscribe declaration =>
    simp only [applyAction] at done
    cases hs : subscribe before.canonical.table s.reactions s.maxSubscriptions before.subscriptions declaration with
    | error error => cases error <;> simp [hs] at done
    | ok subs =>
      simp only [hs, Except.ok.injEq] at done
      cases done
      have checked := subscribe_preserves _ _ _ _ _ _ hs
      exact ⟨⟨valid.1, checked.1⟩, checked.2⟩
  | unsubscribe key =>
    simp only [applyAction] at done
    cases hs : checkSubs before.canonical.table s.reactions s.maxSubscriptions before.subscriptions
        (unsubscribe before.subscriptions key) with
    | error error => simp [hs] at done
    | ok subs =>
      simp only [hs, Except.ok.injEq] at done
      cases done
      have checked := checkSubs_sound _ _ _ _ _ _ hs
      exact ⟨⟨valid.1, checked.1⟩, checked.2⟩

theorem run_preserves (s : Schema) (depth : Nat) (program : TxnM s α)
    (before after : Scratch s) (value : α) (valid : StagedWF s before.state)
    (done : run s depth program before = .ok (value, after)) :
    StagedWF s after.state ∧ SubsExtends before.state.subscriptions after.state.subscriptions := by
  induction program generalizing before after value with
  | pure a => cases done; exact ⟨valid, subs_extends_refl _⟩
  | reject => contradiction
  | dispatch action tail ih =>
    simp only [run] at done
    split at done
    · contradiction
    · rename_i prepared staged
      have checked := applyAction_preserves s before.state action before.step prepared valid staged
      have rest := ih ⟨prepared.state, before.commands ++ prepared.commands, before.remaining, before.step + 1⟩ after value checked.1 done
      exact ⟨rest.1, subs_extends_trans _ _ _ checked.2 rest.2⟩
  | read body next ih =>
    simp only [run] at done
    split at done
    · contradiction
    · contradiction
    · rename_i readValue _ _ rem _ _
      exact ih readValue {before with remaining := rem, step := before.step + 1} after value valid done

/-- Independent action fold: no ReadM, graph evaluator or observation oracle. -/
inductive ActionFold (s : Schema) : Staged s → List (Action s) → Staged s → List Term → Prop where
  | nil (state : Staged s) : ActionFold s state [] state []
  | cons (state : Staged s) (action : Action s) (actions : List (Action s))
      (step : Nat) (prepared : Lakeport.Prepared (Staged s) Term) (final : Staged s) (commands : List Term) :
      applyAction s state action step = .ok prepared →
      ActionFold s prepared.state actions final commands →
      ActionFold s state (action :: actions) final (prepared.commands ++ commands)

def dispatchActions (s : Schema) : List (Action s) → TxnM s Unit
  | [] => .pure ()
  | action :: actions => .dispatch action (dispatchActions s actions)

theorem dispatchActions_fold (s : Schema) (depth : Nat) (actions : List (Action s))
    (before after : Scratch s) (done : run s depth (dispatchActions s actions) before = .ok ((), after)) :
    ∃ commands, ActionFold s before.state actions after.state commands ∧
      after.commands = before.commands ++ commands := by
  induction actions generalizing before after with
  | nil => cases done; exact ⟨[], .nil _, by simp⟩
  | cons action actions ih =>
    simp only [dispatchActions, run] at done
    cases hs : applyAction s before.state action before.step with
    | error error => simp [hs] at done
    | ok prepared =>
      simp only [hs] at done
      obtain ⟨commands, folded, order⟩ := ih
        ⟨prepared.state, before.commands ++ prepared.commands, before.remaining, before.step + 1⟩ after done
      exact ⟨prepared.commands ++ commands, .cons _ _ _ _ _ _ _ hs folded,
        by simpa only [List.append_assoc] using order⟩

theorem actionFold_append (s : Schema) (a b c : Staged s) (xs ys : List (Action s))
    (left right : List Term) (first : ActionFold s a xs b left) (second : ActionFold s b ys c right) :
    ActionFold s a (xs ++ ys) c (left ++ right) := by
  induction first with
  | nil state => exact second
  | cons state action actions step prepared final commands staged tail ih =>
    simpa only [List.cons_append, List.append_assoc] using
      ActionFold.cons state action (actions ++ ys) step prepared c (commands ++ right) staged (ih second)

theorem applyEvent_domain (s : Schema) (before : Staged s) (event : s.Event) (step : Nat)
    (after : Lakeport.Prepared (Staged s) Term) (done : applyAction s before (.event event) step = .ok after) :
    ∃ prepared, s.prepare before.canonical.decoded event = .ok prepared ∧
      after.state.canonical.decoded = prepared.state ∧ after.commands = prepared.commands.map s.commandRepr.toTerm := by
  simp only [applyAction] at done
  cases hs : stage s before.canonical event step with
  | error error => simp [hs] at done
  | ok prepared =>
    simp only [hs] at done
    try dsimp only at done
    split at done
    · contradiction
    · cases done
      exact stage_domain s before.canonical event step prepared hs

def eventsOf (s : Schema) : List (Action s) → List s.Event
  | [] => []
  | .event event :: actions => event :: eventsOf s actions
  | _ :: actions => eventsOf s actions

theorem actionFold_domain (s : Schema) (before after : Staged s) (actions : List (Action s)) (commands : List Term)
    (folded : ActionFold s before actions after commands) :
    ∃ original, DomainFold s before.canonical.decoded (eventsOf s actions) after.canonical.decoded original ∧
      commands = original.map s.commandRepr.toTerm := by
  induction folded with
  | nil state => exact ⟨[], .nil _, rfl⟩
  | cons state action actions step prepared final commands staged tail ih =>
    obtain ⟨original, domainFold, order⟩ := ih
    cases action with
    | event event =>
      obtain ⟨p, hp, hd, hc⟩ := applyEvent_domain s state event step prepared staged
      refine ⟨p.commands ++ original, ?_, ?_⟩
      · exact .cons _ _ _ p _ _ hp (hd ▸ domainFold)
      · simp only [List.map_append, hc, order]
    | subscribe declaration =>
      simp only [applyAction] at staged
      split at staged <;> try contradiction
      cases staged
      exact ⟨original, domainFold, order⟩
    | unsubscribe key =>
      simp only [applyAction] at staged
      split at staged <;> try contradiction
      cases staged
      exact ⟨original, domainFold, order⟩

/-- Successful transient executions record only dispatched actions. Read evidence
    determines the actual continuation; ActionFold itself contains no evaluator. -/
inductive ExecTrace (s : Schema) (depth : Nat) :
    {α : Type} → TxnM s α → Scratch s → α → Scratch s → List (Action s) → Prop where
  | pure (before : Scratch s) (value : α) : ExecTrace s depth (.pure value) before value before []
  | dispatch (before : Scratch s) (action : Action s) (next : TxnM s α)
      (prepared : Lakeport.Prepared (Staged s) Term) (value : α) (after : Scratch s) (actions : List (Action s)) :
      applyAction s before.state action before.step = .ok prepared →
      ExecTrace s depth next ⟨prepared.state, before.commands ++ prepared.commands, before.remaining, before.step + 1⟩ value after actions →
      ExecTrace s depth (.dispatch action next) before value after (action :: actions)
  | read (before : Scratch s) (body : ReadM s.declarations β) (next : β → TxnM s α)
      (readValue : β) (direct : List DirectObs) (footprint : List RawHandle) (remaining : Nat)
      (bound : remaining ≤ before.remaining) (value : α) (after : Scratch s) (actions : List (Action s)) :
      runBody (fun stack h fuel => valAt (graphOf s before.state.canonical) s.registry depth stack h fuel)
        [] body before.remaining = .done (.ok readValue) direct footprint remaining bound →
      ExecTrace s depth (next readValue) {before with remaining := remaining, step := before.step + 1} value after actions →
      ExecTrace s depth (.read body next) before value after actions

theorem execTrace_run (s : Schema) (depth : Nat) (program : TxnM s α) (before after : Scratch s)
    (value : α) (actions : List (Action s)) (trace : ExecTrace s depth program before value after actions) :
    run s depth program before = .ok (value, after) := by
  induction trace with
  | pure before value => rfl
  | dispatch before action next prepared value after actions staged tail ih => simp only [run, staged, ih]
  | read before body next readValue direct footprint remaining bound value after actions observed tail ih =>
      simp only [run, observed, ih]

theorem run_execTrace (s : Schema) (depth : Nat) (program : TxnM s α) (before after : Scratch s)
    (value : α) (done : run s depth program before = .ok (value, after)) :
    ∃ actions, ExecTrace s depth program before value after actions := by
  induction program generalizing before after value with
  | pure a => cases done; exact ⟨[], .pure _ _⟩
  | reject => contradiction
  | dispatch action next ih =>
    simp only [run] at done
    cases staged : applyAction s before.state action before.step with
    | error error => simp [staged] at done
    | ok prepared =>
      simp only [staged] at done
      obtain ⟨actions, trace⟩ := ih
        ⟨prepared.state, before.commands ++ prepared.commands, before.remaining, before.step + 1⟩ after value done
      exact ⟨action :: actions, .dispatch _ _ _ _ _ _ _ staged trace⟩
  | read body next ih =>
    simp only [run] at done
    cases observed : runBody (fun stack h fuel => valAt (graphOf s before.state.canonical) s.registry depth stack h fuel)
        [] body before.remaining with
    | outOfFuel => simp [observed] at done
    | done outcome direct footprint remaining bound =>
      cases outcome with
      | fault error => simp [observed] at done
      | ok readValue =>
        simp only [observed] at done
        obtain ⟨actions, trace⟩ := ih readValue {before with remaining := remaining, step := before.step + 1} after value done
        exact ⟨actions, .read _ _ _ _ _ _ _ _ _ _ _ observed trace⟩

theorem execTrace_bind (s : Schema) (depth : Nat) (program : TxnM s α) (next : α → TxnM s β)
    (a b c : Scratch s) (value : α) (result : β) (xs ys : List (Action s))
    (first : ExecTrace s depth program a value b xs) (second : ExecTrace s depth (next value) b result c ys) :
    ExecTrace s depth (TxnM.bind program next) a result c (xs ++ ys) := by
  induction first with
  | pure before value => exact second
  | dispatch before action tail prepared value after actions staged trace ih =>
    exact .dispatch _ _ _ _ _ _ _ staged (ih next second)
  | read before body tail readValue direct footprint remaining bound value after actions observed trace ih =>
    exact .read _ _ _ _ _ _ _ _ _ _ _ observed (ih next second)

theorem execTrace_fold (s : Schema) (depth : Nat) (program : TxnM s α)
    (before after : Scratch s) (value : α) (actions : List (Action s))
    (trace : ExecTrace s depth program before value after actions) :
    ∃ commands, ActionFold s before.state actions after.state commands ∧
      after.commands = before.commands ++ commands := by
  induction trace with
  | pure before value => exact ⟨[], .nil _, by simp⟩
  | dispatch before action next prepared value after actions staged tail ih =>
    obtain ⟨commands, folded, order⟩ := ih
    exact ⟨prepared.commands ++ commands, .cons _ _ _ _ _ _ _ staged folded,
      by simpa only [List.append_assoc] using order⟩
  | read before body next readValue direct footprint remaining bound value after actions observed tail ih => exact ih

theorem run_eq_fold_trace (s : Schema) (depth : Nat) (program : TxnM s α)
    (before after : Scratch s) (value : α) (done : run s depth program before = .ok (value, after)) :
    ∃ actions commands, ExecTrace s depth program before value after actions ∧
      ActionFold s before.state actions after.state commands ∧ after.commands = before.commands ++ commands := by
  obtain ⟨actions, trace⟩ := run_execTrace s depth program before after value done
  obtain ⟨commands, folded, order⟩ := execTrace_fold s depth program before after value actions trace
  exact ⟨actions, commands, trace, folded, order⟩

theorem run_domain_fold_trace (s : Schema) (depth : Nat) (program : TxnM s α)
    (before after : Scratch s) (value : α) (done : run s depth program before = .ok (value, after)) :
    ∃ actions commands, ExecTrace s depth program before value after actions ∧
      DomainFold s before.state.canonical.decoded (eventsOf s actions) after.state.canonical.decoded commands ∧
      after.commands = before.commands ++ commands.map s.commandRepr.toTerm := by
  obtain ⟨actions, terms, trace, folded, order⟩ := run_eq_fold_trace s depth program before after value done
  obtain ⟨commands, domainFold, encoded⟩ := actionFold_domain s _ _ _ _ folded
  exact ⟨actions, commands, trace, domainFold, by simpa only [encoded] using order⟩

/-- The oracle is independent RunBody on exactly the current staged graph. -/
theorem staged_read_sound (s : Schema) (state : Canonical s) (depth budget : Nat)
    (body : ReadM s.declarations α) (outcome : Outcome α) (direct : List DirectObs)
    (footprint : List RawHandle) (remaining : Nat) (bound : remaining ≤ budget)
    (done : runBody (fun stack h fuel => valAt (graphOf s state) s.registry depth stack h fuel)
      [] body budget = .done outcome direct footprint remaining bound) :
    RunBody (graphOf s state) s.registry [] body outcome direct footprint := by
  apply runBody_sound (graphOf s state) s.registry _ ?_ budget [] α body outcome direct footprint remaining bound done
  intro c stack h fuel out observations foot rem le completed
  exact (valAt_sound (graphOf s state) s.registry depth stack c h fuel out observations foot rem le completed).2

theorem staged_read_frame (s : Schema) (a b : Canonical s) (depth budget : Nat)
    (body : ReadM s.declarations α) (outcome : Outcome α) (direct : List DirectObs)
    (footprint : List RawHandle) (remaining : Nat) (bound : remaining ≤ budget)
    (done : runBody (fun stack h fuel => valAt (graphOf s a) s.registry depth stack h fuel)
      [] body budget = .done outcome direct footprint remaining bound)
    (frame : FrameOn (graphOf s a) (graphOf s b) s.registry footprint) :
    RunBody (graphOf s b) s.registry [] body outcome direct footprint :=
  ev_frame _ _ s.registry (staged_read_sound s a depth budget body outcome direct footprint remaining bound done) frame

/-- One-shot adapter only: no settle, observer notification, or host publication. -/
def prepareTxn (s : Schema) (depth budget : Nat) (old : Staged s) (program : TxnM s α) :
    Except ExternalAbort (Lakeport.Prepared (Staged s) Term) :=
  match checkProjection s old.canonical with
  | .error _ => .error ⟨.schema, 0, .none⟩
  | .ok _ =>
   if SubsWF old.canonical.table s.reactions s.maxSubscriptions old.subscriptions then
    match run s depth program ⟨old, [], budget, 0⟩ with
    | .error fault => .error (sanitize old.canonical.table fault)
    | .ok (_, scratch) => .ok ⟨scratch.state, scratch.commands⟩
   else .error ⟨.schema, 0, .none⟩

theorem prepareTxn_old_live (s : Schema) (depth budget : Nat) (old : Staged s)
    (program : TxnM s α) (abort : ExternalAbort) (h : RawHandle)
    (rejected : prepareTxn s depth budget old program = .error abort)
    (subject : abort.subject = .oldLive h) : Live old.canonical.table h := by
  unfold prepareTxn at rejected
  split at rejected
  · cases rejected
    contradiction
  · split at rejected
    · split at rejected
      · cases rejected
        exact sanitize_old_live old.canonical.table _ h subject
      · contradiction
    · cases rejected
      contradiction

theorem read_keeps_state (s : Schema) (depth : Nat) (body : ReadM s.declarations α)
    (before after : Scratch s) (value : α)
    (done : run s depth (.read body .pure) before = .ok (value, after)) :
    after.state = before.state ∧ after.commands = before.commands := by
  simp only [run] at done
  split at done
  · contradiction
  · contradiction
  · cases done
    exact ⟨rfl, rfl⟩

def attempt (s : Schema) (depth budget : Nat) (old : Staged s) (program : TxnM s α) :
    Lakeport.Output (Staged s) Term ExternalAbort :=
  Lakeport.commit old (prepareTxn s depth budget old program)

theorem rejected_exact_old (s : Schema) (depth budget : Nat) (old : Staged s)
    (program : TxnM s α) (rejected : (attempt s depth budget old program).rejected ≠ none) :
    (attempt s depth budget old program).state = old ∧
    (attempt s depth budget old program).commands = [] :=
  Lakeport.commit_rejected_atomic old _ rejected
end Lakeport.App

