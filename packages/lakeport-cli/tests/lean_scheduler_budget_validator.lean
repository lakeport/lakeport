import LakeportCli.Build.LeanScheduler

/-!
# Focused Proof Audit, Kernel Witnesses, and Executable Tests for `LeanScheduler`

Covers:
1. Axiom closure audit (`#print axioms`) for every public theorem in
   `LakeportCli.Build.LeanScheduler` (expecting no `sorryAx`, no `Lean.ofReduceBool`,
   no `Lean.trustCompiler`, and no custom axioms).
2. Pure kernel non-vacuity witnesses (`rfl`, no `native_decide`) showing concrete
   budgets and DAG plans are admitted and rejected as specified.
3. Executable regression suite (`main : IO Unit`) covering bad/valid budgets,
   `chunkArray` bounds, valid DAG topologies (empty, external/base deps, chain,
   non-topological input order, diamond, wide fan-out, disconnected components),
   cycles (self, 2-cycle, 3-cycle with prefix), missing dependencies, stale/unknown
   identities, external shadowing, duplicates, and adversarial malformed wave plans.
-/

open LakeportCli.Build.LeanScheduler

/-! ## 1. Axiom Closure Audit -/

#print axioms defaultWorkerBudgetPolicy_spec
#print axioms resolveWorkerBudget_bounds
#print axioms resolveWorkerBudget_default_bounds
#print axioms resolveWorkerBudget_defaultPolicy_safe
#print axioms resolveWorkerBudget_defaultPolicy_bounds
#print axioms resolveWorkerBudget_default_low_memory
#print axioms resolveWorkerBudget_explicit_exact
#print axioms resolveWorkerBudget_explicit_rejects_zero
#print axioms resolveWorkerBudget_explicit_rejects_above_max
#print axioms resolveWorkerBudget_explicit_rejects_unparseable
#print axioms chunkList_flatten
#print axioms chunkList_mem_bounds
#print axioms chunkArray_flatten
#print axioms chunkArray_mem_bounds
#print axioms resolved_batches_bounded
#print axioms resolveScopedWorkerBudget_bounds
#print axioms resolveScopedWorkerBudget_phase_overrides_common
#print axioms resolveScopedWorkerBudget_phase_valid
#print axioms resolveScopedWorkerBudget_phase_rejects_invalid
#print axioms resolveScopedWorkerBudget_common_valid
#print axioms resolveScopedWorkerBudget_common_rejects_zero
#print axioms resolveScopedWorkerBudget_common_rejects_above_hardMax
#print axioms resolveScopedWorkerBudget_common_rejects_non_numeric
#print axioms resolveScopedWorkerBudget_default_bounds
#print axioms resolveScopedWorkerBudget_default_low_memory
#print axioms resolveScopedWorkerBudget_explicit_ignores_low_memory
#print axioms validateWorkerCount_bounds
#print axioms validateWorkerCount_rejects_zero
#print axioms validateWorkerCount_rejects_above_hardMax
#print axioms validateWorkerCount_valid
#print axioms chunkList_nonempty_of_nonempty
#print axioms chunkArray_nonempty_of_nonempty
#print axioms partitionJobsChecked_sound
#print axioms partitionJobsChecked_rejects_zero
#print axioms scoped_batches_bounded
#print axioms validateWavePlan_sound
#print axioms validateCompilationPlan_sound
#print axioms ValidWavePlan.inventory_iff
#print axioms ValidWavePlan.inventory_perm
#print axioms ValidWavePlan.inventory_length
#print axioms ValidWavePlan.unique_wave_index
#print axioms ValidWavePlan.each_wave_nodup
#print axioms ValidWavePlan.scheduled_has_wave
#print axioms ValidWavePlan.internal_dep_strictly_earlier
#print axioms ValidWavePlan.no_intra_wave_dependency
#print axioms ValidWavePlan.no_self_dependency
#print axioms ValidWavePlan.path_wave_strict_lt
#print axioms ValidWavePlan.no_internal_cycle
#print axioms ValidCompilationPlan.all_plan_modules_known
#print axioms validateWavePlan_rejects_cycle
#print axioms validateWavePlan_rejects_missing_dep
#print axioms validateWavePlan_rejects_duplicate_in_plan
#print axioms validateWavePlan_rejects_empty_wave
#print axioms validateWavePlan_rejects_external_shadow
#print axioms validateCompilationPlan_rejects_unknown_module
#print axioms scheduleValidatedWaves_sound
#print axioms scheduleValidatedWaves_rejects_cycle
#print axioms scheduleValidatedWaves_rejects_missing_dep
#print axioms scheduleValidatedWaves_rejects_unknown_module

/-! ## 2. Pure Kernel Non-Vacuity Witnesses (`rfl`, no `native_decide`) -/

private def witnessDiamondDeps : String → Array String
  | "Base"  => #["Init", "LakeportStyle"]
  | "Left"  => #["Base"]
  | "Right" => #["Base", "Init"]
  | "Top"   => #["Left", "Right"]
  | _       => #[]

private def witnessCycleDeps : String → Array String
  | "A" => #["B"]
  | "B" => #["A"]
  | _   => #[]

theorem witness_budget_default_bounded :
    resolveWorkerBudget defaultWorkerBudgetPolicy
      { explicitRaw := none, memHeadroomMiB := some 20480 } =
    .ok { workers := 4, source := .defaultBounded } := rfl

theorem witness_budget_default_low_mem :
    resolveWorkerBudget defaultWorkerBudgetPolicy
      { explicitRaw := none, memHeadroomMiB := some 8192 } =
    .ok { workers := 1, source := .defaultLowMemoryHeadroom } := rfl

theorem witness_budget_explicit_valid :
    resolveWorkerBudget defaultWorkerBudgetPolicy
      { explicitRaw := some "3", memHeadroomMiB := some 1024 } =
    .ok { workers := 3, source := .explicitEnv } := rfl

theorem witness_budget_explicit_zero_rejected :
    resolveWorkerBudget defaultWorkerBudgetPolicy
      { explicitRaw := some "0", memHeadroomMiB := none } =
    .error (.explicitOutOfRange "0" 0 16) := rfl

theorem witness_scoped_phase_overrides_common :
    resolveScopedWorkerBudget defaultWorkerBudgetPolicy
      { phaseRaw := some "2", commonRaw := some "4", memHeadroomMiB := some 512 } =
    .ok { workers := 2, source := .explicitEnv } := rfl

theorem witness_scoped_common_overrides_low_mem :
    resolveScopedWorkerBudget defaultWorkerBudgetPolicy
      { phaseRaw := none, commonRaw := some "3", memHeadroomMiB := some 512 } =
    .ok { workers := 3, source := .explicitCommonEnv } := rfl

theorem witness_partition_zero_rejected :
    partitionJobsChecked defaultWorkerBudgetPolicy 0 #["a", "b"] "emcc-parallelism" =
    .error { varName := "emcc-parallelism", error := .explicitOutOfRange "0" 0 16 } := rfl

theorem witness_diamond_non_topo_admitted :
    scheduleValidatedWaves
      #["Top", "Right", "Left", "Base"]
      witnessDiamondDeps
      #["Init", "LakeportStyle"]
      (fun _ => true) =
    .ok #[#["Base"], #["Right", "Left"], #["Top"]] := rfl

theorem witness_cycle_rejected :
    scheduleValidatedWaves
      #["A", "B"]
      witnessCycleDeps
      #["Init"]
      (fun _ => true) =
    .error (.cycleDetected ["A", "B"]) := rfl

theorem witness_unknown_module_rejected :
    scheduleValidatedWaves
      #["Base"]
      witnessDiamondDeps
      #["Init", "LakeportStyle"]
      (fun m => m != "Base") =
    .error (.unknownScheduledModule "Base") := rfl

#print axioms witness_budget_default_bounded
#print axioms witness_scoped_phase_overrides_common
#print axioms witness_scoped_common_overrides_low_mem
#print axioms witness_partition_zero_rejected
#print axioms witness_diamond_non_topo_admitted
#print axioms witness_cycle_rejected
#print axioms witness_unknown_module_rejected

/-! ## 3. Executable Test Suite -/

private def check (label : String) (cond : Bool) : IO Unit := do
  if !cond then
    throw <| IO.userError s!"FAIL [{label}]"

private def checkContains (label haystack needle : String) : IO Unit := do
  if (haystack.splitOn needle).length <= 1 then
    throw <| IO.userError s!"FAIL [{label}]: expected '{needle}' in '{haystack}'"

private def expectBudgetOk (label : String) (policy : WorkerBudgetPolicy)
    (input : WorkerBudgetInput) (expWorkers : Nat) (expSource : WorkerBudgetSource) : IO Unit := do
  match resolveWorkerBudget policy input with
  | .ok dec =>
    check s!"{label} workers" (dec.workers == expWorkers)
    check s!"{label} source" (dec.source == expSource)
  | .error e =>
    throw <| IO.userError s!"FAIL [{label}]: unexpected error: {e.toMessage}"

private def expectBudgetErr (label : String) (policy : WorkerBudgetPolicy)
    (input : WorkerBudgetInput) (expectedSubstr : String) : IO Unit := do
  match resolveWorkerBudget policy input with
  | .ok dec =>
    throw <| IO.userError s!"FAIL [{label}]: expected error, got ok workers={dec.workers}"
  | .error e =>
    checkContains label e.toMessage expectedSubstr

private def expectScheduleOk (label : String)
    (scheduled : Array String)
    (depsOf : String → Array String)
    (externalBase : Array String)
    (isKnown : String → Bool := fun _ => true)
    (expectedWaves : Array (Array String)) : IO Unit := do
  match scheduleValidatedWaves scheduled depsOf externalBase isKnown with
  | .ok ws =>
    check s!"{label} waves" (ws == expectedWaves)
  | .error e =>
    throw <| IO.userError s!"FAIL [{label}]: unexpected error: {e.toMessage}"

private def expectScheduleErr (label : String)
    (scheduled : Array String)
    (depsOf : String → Array String)
    (externalBase : Array String)
    (isKnown : String → Bool := fun _ => true)
    (expectedSubstr : String) : IO Unit := do
  match scheduleValidatedWaves scheduled depsOf externalBase isKnown with
  | .ok ws =>
    throw <| IO.userError s!"FAIL [{label}]: expected error, got waves={repr ws}"
  | .error e =>
    checkContains label e.toMessage expectedSubstr

private def expectValidateErr (label : String)
    (scheduled : List String)
    (depsOf : String → List String)
    (externalBase : List String)
    (isKnown : String → Bool)
    (waves : List (List String))
    (expectedSubstr : String) : IO Unit := do
  match validateCompilationPlan scheduled depsOf externalBase isKnown waves with
  | .ok () =>
    throw <| IO.userError s!"FAIL [{label}]: validator unexpectedly admitted malformed plan"
  | .error e =>
    checkContains label e.toMessage expectedSubstr

def main : IO Unit := do
  -- A. Worker budget tests
  let p := defaultWorkerBudgetPolicy
  expectBudgetOk "default-none-headroom" p { explicitRaw := none, memHeadroomMiB := none } 4 .defaultBounded
  expectBudgetOk "default-exact-threshold" p { explicitRaw := none, memHeadroomMiB := some 16384 } 4 .defaultBounded
  expectBudgetOk "default-high-headroom" p { explicitRaw := none, memHeadroomMiB := some 28000 } 4 .defaultBounded
  expectBudgetOk "default-below-threshold" p { explicitRaw := none, memHeadroomMiB := some 16383 } 1 .defaultLowMemoryHeadroom
  expectBudgetOk "default-zero-headroom" p { explicitRaw := none, memHeadroomMiB := some 0 } 1 .defaultLowMemoryHeadroom

  expectBudgetOk "explicit-1" p { explicitRaw := some "1", memHeadroomMiB := some 0 } 1 .explicitEnv
  expectBudgetOk "explicit-4" p { explicitRaw := some "4", memHeadroomMiB := some 0 } 4 .explicitEnv
  expectBudgetOk "explicit-16" p { explicitRaw := some "16", memHeadroomMiB := none } 16 .explicitEnv
  expectBudgetOk "explicit-trimmed" p { explicitRaw := some "  2 \n", memHeadroomMiB := none } 2 .explicitEnv
  expectBudgetOk "explicit-leading-zeros" p { explicitRaw := some "0003", memHeadroomMiB := none } 3 .explicitEnv

  -- Custom policy clamping
  expectBudgetOk "policy-clamp-default-to-hard"
    { defaultMax := 10, hardMax := 3, minMultiWorkerHeadroomMiB := 16384 }
    { explicitRaw := none, memHeadroomMiB := some 32768 } 3 .defaultBounded
  expectBudgetOk "policy-clamp-default-zero-to-one"
    { defaultMax := 0, hardMax := 4, minMultiWorkerHeadroomMiB := 16384 }
    { explicitRaw := none, memHeadroomMiB := some 32768 } 1 .defaultBounded

  -- Invalid budgets
  expectBudgetErr "bad-empty" p { explicitRaw := some "", memHeadroomMiB := none } "LAKEPORT_LEAN_JOBS=''"
  expectBudgetErr "bad-spaces" p { explicitRaw := some "   \t ", memHeadroomMiB := none } "LAKEPORT_LEAN_JOBS=''"
  expectBudgetErr "bad-zero" p { explicitRaw := some "0", memHeadroomMiB := none } "must be in 1..16"
  expectBudgetErr "bad-above-max" p { explicitRaw := some "17", memHeadroomMiB := none } "must be in 1..16"
  expectBudgetErr "bad-huge" p { explicitRaw := some "999999999999999999999999", memHeadroomMiB := none } "must be in 1..16"
  expectBudgetErr "bad-negative" p { explicitRaw := some "-1", memHeadroomMiB := none } "expected base-10 positive integer"
  expectBudgetErr "bad-float" p { explicitRaw := some "1.5", memHeadroomMiB := none } "expected base-10 positive integer"
  expectBudgetErr "bad-alpha" p { explicitRaw := some "abc", memHeadroomMiB := none } "expected base-10 positive integer"
  expectBudgetErr "bad-suffix" p { explicitRaw := some "4x", memHeadroomMiB := none } "expected base-10 positive integer"
  expectBudgetErr "bad-policy-hardmax-0"
    { defaultMax := 4, hardMax := 0, minMultiWorkerHeadroomMiB := 16384 }
    { explicitRaw := none, memHeadroomMiB := none }
    "hardMax must be at least 1"

  -- B. chunkArray batching bounds & inventory preservation
  for n in #[0, 1, 2, 3, 4, 5, 9, 17] do
    let xs : Array Nat := (List.range n).toArray
    for w in #[1, 2, 4] do
      let batches := chunkArray xs w
      let flat := batches.foldl (fun acc b => acc ++ b) #[]
      check s!"chunk-flat n={n} w={w}" (flat == xs)
      for b in batches do
        check s!"chunk-bounds n={n} w={w}" (1 <= b.size && b.size <= w)

  -- C. Valid DAGs via scheduleValidatedWaves
  expectScheduleOk "dag-empty" #[] (fun _ => #[]) #["Init"] (fun _ => true) #[]

  expectScheduleOk "dag-single-with-external-deps"
    #["App"]
    (fun m => if m == "App" then #["Init", "LakeportStyle"] else #[])
    #["Init", "LakeportStyle"]
    (fun m => m == "App")
    #[#["App"]]

  expectScheduleOk "dag-chain-non-topo-input"
    #["D", "C", "B", "A"]
    (fun
      | "D" => #["C"]
      | "C" => #["B"]
      | "B" => #["A"]
      | "A" => #["Init"]
      | _   => #[])
    #["Init"]
    (fun _ => true)
    #[#["A"], #["B"], #["C"], #["D"]]

  expectScheduleOk "dag-diamond"
    #["Top", "Left", "Right", "Base"]
    witnessDiamondDeps
    #["Init", "LakeportStyle"]
    (fun _ => true)
    #[#["Base"], #["Left", "Right"], #["Top"]]

  expectScheduleOk "dag-wide-fanout"
    #["Root", "C1", "C2", "C3", "C4", "C5", "Leaf"]
    (fun
      | "Leaf" => #["C1", "C2", "C3", "C4", "C5"]
      | "C1" | "C2" | "C3" | "C4" | "C5" => #["Root"]
      | _ => #[])
    #[]
    (fun _ => true)
    #[#["Root"], #["C1", "C2", "C3", "C4", "C5"], #["Leaf"]]

  expectScheduleOk "dag-disconnected"
    #["A2", "Solo", "B2", "A1", "B1"]
    (fun
      | "A2" => #["A1"]
      | "B2" => #["B1"]
      | _    => #[])
    #["Init"]
    (fun _ => true)
    #[#["Solo", "A1", "B1"], #["A2", "B2"]]

  -- D. Rejections via scheduleValidatedWaves
  expectScheduleErr "reject-self-cycle"
    #["Self"]
    (fun m => if m == "Self" then #["Self"] else #[])
    #["Init"]
    (fun _ => true)
    "cyclic Lean module dependency graph"

  expectScheduleErr "reject-2-cycle"
    #["A", "B"]
    witnessCycleDeps
    #["Init"]
    (fun _ => true)
    "cyclic Lean module dependency graph"

  expectScheduleErr "reject-3-cycle-with-prefix"
    #["Base", "A", "B", "C"]
    (fun
      | "A" => #["Base", "C"]
      | "B" => #["A"]
      | "C" => #["B"]
      | _   => #[])
    #["Init"]
    (fun _ => true)
    "cyclic Lean module dependency graph"

  expectScheduleErr "reject-missing-dep"
    #["Base", "App"]
    (fun
      | "App" => #["Base", "Ghost"]
      | _     => #[])
    #["Init"]
    (fun _ => true)
    "module 'App' depends on 'Ghost'"

  expectScheduleErr "reject-stale-unknown-module"
    #["Base", "Stale"]
    (fun
      | "Stale" => #["Base"]
      | _       => #[])
    #["Init"]
    (fun m => m == "Base")
    "stale or missing module identity 'Stale'"

  expectScheduleErr "reject-external-shadow"
    #["LakeportStyle", "App"]
    (fun
      | "App" => #["LakeportStyle"]
      | _     => #[])
    #["Init", "LakeportStyle"]
    (fun _ => true)
    "collides with an authorized external/base module"

  expectScheduleErr "reject-duplicate-scheduled"
    #["Base", "Base"]
    (fun _ => #[])
    #["Init"]
    (fun _ => true)
    "duplicate scheduled module 'Base'"

  -- E. Direct adversarial tests on `validateCompilationPlan` (malformed hand-crafted plans)
  let simpleDeps : String → List String
    | "B" => ["A"]
    | _   => []

  expectValidateErr "malformed-empty-wave"
    ["A"] (fun _ => []) [] (fun _ => true)
    [["A"], []]
    "wave 1 is empty"

  expectValidateErr "malformed-dup-within-wave"
    ["A"] (fun _ => []) [] (fun _ => true)
    [["A", "A"]]
    "module 'A' appears more than once across waves"

  expectValidateErr "malformed-dup-across-waves"
    ["A"] (fun _ => []) [] (fun _ => true)
    [["A"], ["A"]]
    "module 'A' appears more than once across waves"

  expectValidateErr "malformed-dropped-scheduled"
    ["A", "B"] simpleDeps [] (fun _ => true)
    [["A"]]
    "scheduled module 'B' is omitted from wave plan"

  expectValidateErr "malformed-extra-unscheduled"
    ["A"] (fun _ => []) [] (fun _ => true)
    [["A", "Extra"]]
    "unscheduled module 'Extra' appears in wave plan"

  expectValidateErr "malformed-intra-wave-dep"
    ["A", "B"] simpleDeps [] (fun _ => true)
    [["A", "B"]]
    "module 'B' (wave 0) depends on 'A' scheduled in wave 0"

  expectValidateErr "malformed-reversed-waves"
    ["A", "B"] simpleDeps [] (fun _ => true)
    [["B"], ["A"]]
    "module 'B' (wave 0) depends on 'A' scheduled in wave 1"

  expectValidateErr "malformed-crafted-cycle-plan-ab"
    ["A", "B"] (fun | "A" => ["B"] | "B" => ["A"] | _ => []) [] (fun _ => true)
    [["A"], ["B"]]
    "module 'A' (wave 0) depends on 'B' scheduled in wave 1"

  expectValidateErr "malformed-crafted-cycle-plan-ba"
    ["A", "B"] (fun | "A" => ["B"] | "B" => ["A"] | _ => []) [] (fun _ => true)
    [["B"], ["A"]]
    "module 'B' (wave 0) depends on 'A' scheduled in wave 1"

  expectValidateErr "malformed-missing-dep-plan"
    ["A", "B"] (fun | "B" => ["A", "Ghost"] | _ => []) ["Init"] (fun _ => true)
    [["A"], ["B"]]
    "module 'B' depends on 'Ghost'"

  expectValidateErr "malformed-unknown-module-plan"
    ["A", "B"] simpleDeps [] (fun m => m == "A")
    [["A"], ["B"]]
    "stale or missing module identity 'B'"

  -- F. Scoped multi-knob worker budget & checked batching (`LAKEPORT_JOBS` / `LAKEPORT_LEAN_JOBS`)
  match resolveScopedWorkerBudget p { phaseRaw := some "2", commonRaw := some "4", memHeadroomMiB := some 0 } with
  | .ok d =>
    check "scoped-phase-overrides-common-workers" (d.workers == 2)
    check "scoped-phase-overrides-common-source" (d.source == .explicitEnv)
  | .error e => throw <| IO.userError s!"FAIL [scoped-phase-overrides-common]: {e.toMessage}"

  match resolveScopedWorkerBudget p { phaseRaw := none, commonRaw := some "3", memHeadroomMiB := some 0 } with
  | .ok d =>
    check "scoped-common-overrides-lowmem-workers" (d.workers == 3)
    check "scoped-common-overrides-lowmem-source" (d.source == .explicitCommonEnv)
    check "scoped-common-label" (d.source.toLabel == "env:LAKEPORT_JOBS")
  | .error e => throw <| IO.userError s!"FAIL [scoped-common-overrides-lowmem]: {e.toMessage}"

  match resolveScopedWorkerBudget p { phaseRaw := none, commonRaw := none, memHeadroomMiB := some 4096 } with
  | .ok d =>
    check "scoped-default-lowmem-workers" (d.workers == 1)
    check "scoped-default-lowmem-source" (d.source == .defaultLowMemoryHeadroom)
  | .error e => throw <| IO.userError s!"FAIL [scoped-default-lowmem]: {e.toMessage}"

  match resolveScopedWorkerBudget p { phaseRaw := some "0", commonRaw := some "2", memHeadroomMiB := none } with
  | .ok _ => throw <| IO.userError "FAIL [scoped-phase-zero-rejected]: expected error"
  | .error e =>
    checkContains "scoped-phase-zero-var" e.toMessage "LAKEPORT_LEAN_JOBS='0'"
    checkContains "scoped-phase-zero-range" e.toMessage "1..16"

  match resolveScopedWorkerBudget p { phaseRaw := none, commonRaw := some "0", memHeadroomMiB := none } with
  | .ok _ => throw <| IO.userError "FAIL [scoped-common-zero-rejected]: expected error"
  | .error e =>
    checkContains "scoped-common-zero-var" e.toMessage "LAKEPORT_JOBS='0'"
    checkContains "scoped-common-zero-range" e.toMessage "1..16"

  match resolveScopedWorkerBudget p { phaseRaw := none, commonRaw := some "bad", memHeadroomMiB := none } with
  | .ok _ => throw <| IO.userError "FAIL [scoped-common-bad-rejected]: expected error"
  | .error e =>
    checkContains "scoped-common-bad-var" e.toMessage "LAKEPORT_JOBS='bad'"

  match partitionJobsChecked p 0 #["a", "b"] "native-parallelism" with
  | .ok _ => throw <| IO.userError "FAIL [partition-zero]: expected error"
  | .error e => checkContains "partition-zero-msg" e.toMessage "native-parallelism='0'"

  match partitionJobsChecked p 17 #["a", "b"] "native-parallelism" with
  | .ok _ => throw <| IO.userError "FAIL [partition-above-hardmax]: expected error"
  | .error e => checkContains "partition-above-hardmax-msg" e.toMessage "1..16"

  match partitionJobsChecked p 2 #["a", "b", "c"] "native-parallelism" with
  | .ok bs => check "partition-valid-2" (bs == #[#["a", "b"], #["c"]])
  | .error e => throw <| IO.userError s!"FAIL [partition-valid-2]: {e.toMessage}"

  IO.println "PASS lean_scheduler_budget_validator: all budget, scoped-knob, checked-chunking, DAG, cycle, identity, and adversarial validator checks passed"
