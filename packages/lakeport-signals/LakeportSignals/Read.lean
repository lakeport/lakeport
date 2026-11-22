import LakeportSignals.Durability
namespace Lakeport.Signals

/-- Higher-order transient free read tree. No write or IO constructor. Never checkpoint this tree. -/
inductive ReadM (ds : DataDecls) (α : Type) where
  | pure (value : α)
  | read {code : DataCode} (handle : TypedHandle code) (next : Val ds code → ReadM ds α)

namespace ReadM

def bind (program : ReadM ds α) (next : α → ReadM ds β) : ReadM ds β :=
  match program with
  | .pure a => next a
  | .read h k => .read h (fun v => bind (k v) next)

instance : Monad (ReadM ds) where
  pure := .pure
  bind := bind

theorem pure_bind (value : α) (next : α → ReadM ds β) :
    bind (.pure value) next = next value := rfl

theorem bind_pure (program : ReadM ds α) : bind program .pure = program := by
  induction program with
  | pure a => rfl
  | read h k ih =>
    simp only [bind]
    congr
    funext value
    exact ih value

theorem bind_assoc (program : ReadM ds α) (f : α → ReadM ds β) (g : β → ReadM ds γ) :
    bind (bind program f) g = bind program (fun a => bind (f a) g) := by
  induction program with
  | pure a => rfl
  | read h k ih =>
    simp only [bind]
    congr
    funext value
    exact ih value
end ReadM

/-- Partial coherent typed lookup. Some codes have no finite inhabitants. Liveness is separate. -/
abbrev Snapshot (ds : DataDecls) := {c : DataCode} → TypedHandle c → Option (Val ds c)

structure Observation where
  code : DataCode
  handle : RawHandle
  value : Term
  deriving Repr, DecidableEq

def observe (handle : TypedHandle c) (value : Val ds c) : Observation :=
  ⟨c, handle.val, value.val⟩

inductive ReadErr where
  | unavailable (handle : RawHandle)
  deriving Repr, DecidableEq

/-- Successful runs are indexed by one fixed oracle; arbitrary unconstrained reads would be nondeterministic. -/
inductive Run (oracle : Snapshot ds) : ReadM ds α → List Observation → α → Prop where
  | pure : Run oracle (.pure value) [] value
  | read (seen : oracle handle = some value) : Run oracle (next value) trace result →
      Run oracle (.read handle next) (observe handle value :: trace) result

/-- Evaluates the finite free read tree only, not recursive graph Ev or a fuel scheduler.
    This foundation returns no partial trace on unavailable reads. -/
def replay (oracle : Snapshot ds) (program : ReadM ds α) : Except ReadErr (α × List Observation) :=
  match program with
  | .pure value => .ok (value, [])
  | .read handle next =>
    match oracle handle with
    | none => .error (.unavailable handle.val)
    | some value =>
      match replay oracle (next value) with
      | .error err => .error err
      | .ok tail => .ok (tail.1, observe handle value :: tail.2)

theorem run_exact (oracle : Snapshot ds) (program : ReadM ds α) (trace result)
    (h : Run oracle program trace result) : replay oracle program = .ok (result, trace) := by
  induction h with
  | pure => rfl
  | read seen _ ih => simp [replay, seen, ih]

theorem replay_runs (oracle : Snapshot ds) (program : ReadM ds α)
    (h : replay oracle program = .ok (result, trace)) : Run oracle program trace result := by
  induction program generalizing trace result with
  | pure value => simp only [replay, Except.ok.injEq, Prod.mk.injEq] at h; rcases h with ⟨rfl, rfl⟩; exact .pure
  | @read c handle next ih =>
    simp only [replay] at h
    cases hs : oracle handle with
    | none => simp [hs] at h
    | some value =>
      simp only [hs] at h
      cases ht : replay oracle (next value) with
      | error err => simp [ht] at h
      | ok tail =>
        simp only [ht, Except.ok.injEq, Prod.mk.injEq] at h
        rcases tail with ⟨x, xs⟩
        rcases h with ⟨rfl, rfl⟩
        exact .read hs (ih value ht)

theorem fixed_oracle_determinism (oracle : Snapshot ds) (program : ReadM ds α)
    (h₁ : Run oracle program trace₁ result₁) (h₂ : Run oracle program trace₂ result₂) :
    result₁ = result₂ ∧ trace₁ = trace₂ := by
  have he := Except.ok.inj ((run_exact oracle program _ _ h₁).symm.trans (run_exact oracle program _ _ h₂))
  exact ⟨congrArg Prod.fst he, congrArg Prod.snd he⟩

/-- Agreement only at successful typed observations, not at every possible handle. -/
def AgreesOn (a b : Snapshot ds) (trace : List Observation) : Prop :=
  ∀ (c : DataCode) (h : TypedHandle c) (value : Val ds c),
    a h = some value → observe h value ∈ trace → b h = some value

theorem run_frame (a b : Snapshot ds) (program : ReadM ds α)
    (run : Run a program trace result) (agree : AgreesOn a b trace) : Run b program trace result := by
  induction run with
  | pure => exact .pure
  | @read c handle value resultType next tail result seen hr ih =>
    apply Run.read (agree c handle value seen (by simp))
    apply ih
    intro c' h' value' hs hm
    exact agree c' h' value' hs (List.mem_cons_of_mem _ hm)

theorem replay_frame (a b : Snapshot ds) (program : ReadM ds α)
    (success : replay a program = .ok (result, trace))
    (agree : AgreesOn a b trace) : replay b program = .ok (result, trace) :=
  run_exact b program trace result (run_frame a b program (replay_runs a program success) agree)

abbrev CodeId := Nat
/-- Static registry code may contain logical pure functions; not retained graph state. -/
structure CodeSpec (ds : DataDecls) where
  id : CodeId
  parameter : DataCode
  output : DataCode
  body : Val ds parameter → ReadM ds (Val ds output)

abbrev Registry (ds : DataDecls) := List (CodeSpec ds)
def Registry.valid (registry : Registry ds) : Prop := (registry.map CodeSpec.id).Nodup

/-- Retained node data has no function or ReadM field. Parameters are checked Terms. -/
structure NodeInstance (ds : DataDecls) where
  codeId : CodeId
  parameterCode : DataCode
  parameter : Val ds parameterCode
  owner : Nat
  generation : Nat
  moduleEpoch : Nat

/-- Historical foundation-only matching predicate, weaker than Activates.
    It establishes neither admission nor graph compatibility; use activate. -/
def InstanceMatches (registry : Registry ds) (node : NodeInstance ds) : Prop :=
  ∃ spec ∈ registry, spec.id = node.codeId ∧ spec.parameter = node.parameterCode
end Lakeport.Signals
