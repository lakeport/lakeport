import LakeportSignals.Read
namespace Lakeport.Signals

/-- A registry is tied to one checked schema and one module epoch. Public construction
    requires evidence; the executable checker below is the admission boundary. -/
structure CheckedRegistry (ds : DataDecls) (ep : Nat) where
  schema : schemaValid ds = true
  specs : Registry ds
  uniqueIds : Registry.valid specs
  knownCodes : specs.all (fun s => refsKnown ds s.parameter && refsKnown ds s.output) = true

inductive ActivationErr where
  | malformedSchema | duplicateCodeId | missingCodeId
  | unknownCode
  | parameterCode | parameterIllTyped | outputCode
  | owner | generation | moduleEpoch
  deriving Repr, DecidableEq

def checkRegistry (ds : DataDecls) (ep : Nat) (specs : Registry ds) :
    Except ActivationErr (CheckedRegistry ds ep) :=
  if hs : schemaValid ds = true then
    if hu : (specs.map CodeSpec.id).Nodup then
      if hc : specs.all (fun s => refsKnown ds s.parameter && refsKnown ds s.output) = true then
        .ok ⟨hs, specs, hu, hc⟩
      else .error .unknownCode
    else .error .duplicateCodeId
  else .error .malformedSchema

theorem checkRegistry_success_iff (ds : DataDecls) (ep : Nat) (specs : Registry ds) :
    (∃ R, checkRegistry ds ep specs = .ok R) ↔
      schemaValid ds = true ∧ Registry.valid specs ∧
      specs.all (fun s => refsKnown ds s.parameter && refsKnown ds s.output) = true := by
  unfold checkRegistry
  by_cases hs : schemaValid ds = true
  · simp only [hs, ↓reduceDIte]
    by_cases hu : Registry.valid specs
    · simp only [Registry.valid] at hu
      simp only [hu, ↓reduceDIte]
      by_cases hc : specs.all (fun s => refsKnown ds s.parameter && refsKnown ds s.output) = true
      · simp [Registry.valid, hc, hu]
      · simp [hc]
    · have hn : ¬(specs.map CodeSpec.id).Nodup := hu
      simp [hn, hu]
  · simp [hs]

/-- Parameter typing only: accepts every well-typed Term, including handle terms.
    This does not validate the code ID or its parameter signature and does not
    establish Activates. Full admission is activate after this typing step;
    handle authority remains a separate graph/read obligation. -/
def checkNodeParameters (_R : CheckedRegistry ds ep) (id : CodeId) (pc : DataCode)
    (raw : Term) (owner generation : Nat) : Except ActivationErr (NodeInstance ds) :=
  if hw : WT ds pc raw then
    .ok ⟨id, pc, ⟨raw, hw⟩, owner, generation, ep⟩
  else .error .parameterIllTyped

theorem checkNodeParameters_sound (R : CheckedRegistry ds ep) (id : CodeId) (pc : DataCode)
    (raw : Term) (owner generation : Nat) (node : NodeInstance ds)
    (ok : checkNodeParameters R id pc raw owner generation = .ok node) :
    node.parameterCode = pc ∧ node.parameter.val = raw ∧ WT ds pc raw := by
  unfold checkNodeParameters at ok
  split at ok
  · rename_i hw
    cases ok
    exact ⟨rfl, rfl, hw⟩
  · simp at ok

theorem checkNodeParameters_complete (R : CheckedRegistry ds ep) (id : CodeId) (pc : DataCode)
    (raw : Term) (owner generation : Nat) (hw : WT ds pc raw) :
    ∃ node, checkNodeParameters R id pc raw owner generation = .ok node := by
  exact ⟨⟨id, pc, ⟨raw, hw⟩, owner, generation, ep⟩, by simp [checkNodeParameters, hw]⟩

def activationBody (spec : CodeSpec ds) (node : NodeInstance ds)
    (hp : spec.parameter = node.parameterCode) (ho : spec.output = c) :
    ReadM ds (Val ds c) :=
  ho ▸ spec.body (hp.symm ▸ node.parameter)

/-- Independent semantic activation relation. It names the exact selected static
    code, retained parameter, and owner/generation/epoch agreement. -/
def Activates (R : CheckedRegistry ds ep) (h : TypedHandle c)
    (node : NodeInstance ds) (body : ReadM ds (Val ds c)) : Prop :=
  node.moduleEpoch = ep ∧ h.val.moduleEpoch = ep ∧
  node.owner = h.val.owner ∧ node.generation = h.val.generation ∧
  ∃ spec ∈ R.specs, spec.id = node.codeId ∧
    ∃ hp : spec.parameter = node.parameterCode,
    ∃ ho : spec.output = c, body = activationBody spec node hp ho

/-- Error order: node epoch, handle epoch, owner, generation, missing ID,
    parameter code, output code. Registry validation precedes this operation. -/
def activate (R : CheckedRegistry ds ep) (h : TypedHandle c)
    (node : NodeInstance ds) : Except ActivationErr (ReadM ds (Val ds c)) :=
  if node.moduleEpoch = ep then
    if h.val.moduleEpoch = ep then
      if node.owner = h.val.owner then
        if node.generation = h.val.generation then
          match R.specs.find? (fun spec => spec.id == node.codeId) with
          | none => .error .missingCodeId
          | some spec =>
            if hp : spec.parameter = node.parameterCode then
              if ho : spec.output = c then .ok (activationBody spec node hp ho)
              else .error .outputCode
            else .error .parameterCode
        else .error .generation
      else .error .owner
    else .error .moduleEpoch
  else .error .moduleEpoch

theorem checked_lookup_unique (specs : Registry ds) (hu : Registry.valid specs)
    (spec : CodeSpec ds) (hm : spec ∈ specs) :
    specs.find? (fun s => s.id == spec.id) = some spec := by
  induction specs with
  | nil => cases hm
  | cons head tail ih =>
    simp only [Registry.valid, List.map_cons, List.nodup_cons] at hu
    rcases hu with ⟨hn, ht⟩
    rcases List.mem_cons.mp hm with he | hm
    · subst spec
      simp [List.find?]
    · have hne : head.id ≠ spec.id := by
        intro he
        apply hn
        exact List.mem_map.mpr ⟨spec, hm, he.symm⟩
      have hb : (head.id == spec.id) = false := by simpa using hne
      simp [List.find?, hb, ih ht hm]

theorem checked_lookup_sound (R : CheckedRegistry ds ep) (id : CodeId)
    (spec : CodeSpec ds)
    (found : R.specs.find? (fun s => s.id == id) = some spec) :
    spec ∈ R.specs ∧ spec.id = id := by
  constructor
  · exact List.mem_of_find?_eq_some found
  · simpa using List.find?_some found

theorem activate_sound (R : CheckedRegistry ds ep) (h : TypedHandle c)
    (node : NodeInstance ds) (body : ReadM ds (Val ds c))
    (ok : activate R h node = .ok body) : Activates R h node body := by
  unfold activate at ok
  split at ok <;> try contradiction
  rename_i he
  split at ok <;> try contradiction
  rename_i hh
  split at ok <;> try contradiction
  rename_i hw
  split at ok <;> try contradiction
  rename_i hg
  split at ok <;> try contradiction
  rename_i spec hf
  split at ok <;> try contradiction
  rename_i hp
  split at ok <;> try contradiction
  rename_i ho
  simp only [Except.ok.injEq] at ok
  refine ⟨he, hh, hw, hg, spec, List.mem_of_find?_eq_some hf, ?_, hp, ho, ok.symm⟩
  have hid := List.find?_some hf
  simpa using hid

theorem activate_complete (R : CheckedRegistry ds ep) (h : TypedHandle c)
    (node : NodeInstance ds) (body : ReadM ds (Val ds c))
    (ha : Activates R h node body) : activate R h node = .ok body := by
  rcases ha with ⟨he, hh, hw, hg, spec, hm, hid, hp, ho, hb⟩
  have hf : R.specs.find? (fun s => s.id == node.codeId) = some spec := by
    rw [← hid]
    exact checked_lookup_unique R.specs R.uniqueIds spec hm
  simp [activate, he, hh, hw, hg, hf, hp, ho, ← hb]

theorem activates_unique (R : CheckedRegistry ds ep) (h : TypedHandle c)
    (node : NodeInstance ds) (b₁ b₂ : ReadM ds (Val ds c))
    (a₁ : Activates R h node b₁) (a₂ : Activates R h node b₂) : b₁ = b₂ := by
  have h₁ := activate_complete R h node b₁ a₁
  have h₂ := activate_complete R h node b₂ a₂
  exact Except.ok.inj (h₁.symm.trans h₂)

private def exampleSpec : CodeSpec [] :=
  ⟨1, .nat, .nat, fun value => .pure value⟩

private def exampleRegistry : CheckedRegistry [] 0 :=
  ⟨by decide, [exampleSpec], by simp [Registry.valid], by decide⟩

private def exampleNode : NodeInstance [] :=
  ⟨1, .nat, ⟨.nat 3, .nat⟩, 7, 4, 0⟩

private def exampleHandle : TypedHandle .nat :=
  ⟨⟨0, 0, 0, 7, 2, 4, .nat⟩, rfl⟩

theorem activation_productive :
    ∃ body, activate exampleRegistry exampleHandle exampleNode = .ok body := by
  refine ⟨.pure ⟨.nat 3, .nat⟩, ?_⟩
  rfl

theorem activation_missing_code :
    activate exampleRegistry exampleHandle { exampleNode with codeId := 2 } =
      .error .missingCodeId := by rfl

end Lakeport.Signals
