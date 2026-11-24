/-!
# `LakeportCli.Build.LeanScheduler` — Proved Worker Budget & Checked Dependency-Wave Validator

Pure, total, dependency-free Lean 4 module providing:
1. Configurable bounded compiler worker concurrency (`resolveWorkerBudget`,
   `resolveScopedWorkerBudget`, `validateWorkerCount`) and exact batch slicing
   (`chunkList` / `chunkArray` / `partitionJobsChecked`), with kernel proofs of
   positivity, upper bounds, default policy bounds, common `LAKEPORT_JOBS` vs per-phase
   `LAKEPORT_LEAN_JOBS` precedence, explicit configuration admission/rejection,
   zero-worker rejection (no infinite batch or silent empty launch), and batch inventory
   preservation over the exact executed definitions.
2. Conservative untrusted Kahn-style DAG wave planner (`planDagWaves`) guarded by a
   kernel-proved executable dependency-wave validator (`validateWavePlan`,
   `validateCompilationPlan`, `scheduleValidatedWaves`) that enforces:
   - duplicate-free scheduled inventory and duplicate-free wave plans,
   - exact inventory correspondence (bijection / permutation between `scheduled` and `waves.flatten`),
   - non-empty waves,
   - explicit disjointness and admission contract for authorized `externalBase` dependencies,
   - strict earlier-wave ordering for all scheduled internal dependencies (implying
     intra-wave independence and internal acyclicity),
   - known-module identity check rejecting stale/missing identities before launching subprocesses.

Policy and trust boundary notes:
- Explicit env overrides (`LAKEPORT_LEAN_JOBS` for Lean, `LAKEPORT_JOBS` for all phases)
  override the default `memHeadroomMiB` hint while still enforcing `1..policy.hardMax`
  (default policy: `defaultMax = 4`, `hardMax = 16`, `minMultiWorkerHeadroomMiB = 16384`).
- `memHeadroomMiB : Option Nat` is an optional, unproved best-effort host/cgroup telemetry
  hint supplied by IO callers; it governs only the unconfigured default path, and all
  theorems quantify universally over every `Option Nat`.
- Kernel proofs establish properties of these pure Lean definitions under Lean's trusted
  kernel and standard axioms only; they do NOT prove IO task settling, lock release timing,
  C/OS process scheduling, or compiler/linker codegen.
-/

namespace LakeportCli.Build.LeanScheduler

/-! ## 1. Configurable Bounded Worker Concurrency -/

/-- Policy bounds governing parallel compiler worker launches within a single batch/wave. -/
structure WorkerBudgetPolicy where
  /-- Safe upper bound when neither per-phase nor common explicit env knob is configured. -/
  defaultMax : Nat := 4
  /-- Absolute upper bound enforced even when an explicit env knob is configured. -/
  hardMax : Nat := 16
  /-- Host/cgroup memory headroom threshold (MiB) below which default policy uses 1 worker. -/
  minMultiWorkerHeadroomMiB : Nat := 16384
  deriving Repr, Inhabited, BEq, DecidableEq

/-- Production default policy: at most 4 workers by default (1 worker below 16 GiB
    probed headroom), and at most 16 workers when explicitly requested. -/
def defaultWorkerBudgetPolicy : WorkerBudgetPolicy := {}

/-- Inputs to the pure single-knob worker-budget decision.
    `memHeadroomMiB` is an optional unproved host/cgroup telemetry hint used only when
    `explicitRaw = none`. -/
structure WorkerBudgetInput where
  explicitRaw : Option String := none
  memHeadroomMiB : Option Nat := none
  deriving Repr, Inhabited, BEq, DecidableEq

inductive WorkerBudgetSource where
  | explicitEnv
  | explicitCommonEnv
  | defaultBounded
  | defaultLowMemoryHeadroom
  deriving Repr, Inhabited, BEq, DecidableEq

namespace WorkerBudgetSource

def toLabel : WorkerBudgetSource → String
  | .explicitEnv => "env:LAKEPORT_LEAN_JOBS"
  | .explicitCommonEnv => "env:LAKEPORT_JOBS"
  | .defaultBounded => "default:safe-bounded"
  | .defaultLowMemoryHeadroom => "default:low-memory-headroom"

end WorkerBudgetSource

structure WorkerBudgetDecision where
  workers : Nat
  source : WorkerBudgetSource
  deriving Repr, Inhabited, BEq, DecidableEq

inductive WorkerBudgetError where
  | invalidPolicyHardMax
  | emptyExplicitValue
  | nonNumericExplicitValue (raw : String)
  | explicitOutOfRange (raw : String) (parsed : Nat) (hardMax : Nat)
  deriving Repr, Inhabited, BEq, DecidableEq

namespace WorkerBudgetError

/-- Format an error diagnostic naming a specific configuration knob (`varName`). -/
def toMessageFor (varName : String) : WorkerBudgetError → String
  | .invalidPolicyHardMax =>
    s!"invalid worker budget policy ({varName}): hardMax must be at least 1"
  | .emptyExplicitValue =>
    s!"invalid {varName}='': expected positive integer (unset the variable to use the default bounded policy)"
  | .nonNumericExplicitValue raw =>
    s!"invalid {varName}='{raw}': expected base-10 positive integer"
  | .explicitOutOfRange raw parsed hardMax =>
    s!"invalid {varName}='{raw}': value {parsed} must be in 1..{hardMax}"

def toMessage : WorkerBudgetError → String
  | .invalidPolicyHardMax =>
    "invalid Lean worker budget policy: hardMax must be at least 1"
  | .emptyExplicitValue =>
    "invalid LAKEPORT_LEAN_JOBS='': expected positive integer (unset the variable to use the default bounded policy)"
  | .nonNumericExplicitValue raw =>
    s!"invalid LAKEPORT_LEAN_JOBS='{raw}': expected base-10 positive integer"
  | .explicitOutOfRange raw parsed hardMax =>
    s!"invalid LAKEPORT_LEAN_JOBS='{raw}': value {parsed} must be in 1..{hardMax}"

end WorkerBudgetError

instance : ToString WorkerBudgetError := ⟨WorkerBudgetError.toMessage⟩

def isAsciiSpace (c : Char) : Bool :=
  c == ' ' || c == '\t' || c == '\r' || c == '\n'

def dropLeadingSpaces : List Char → List Char
  | [] => []
  | c :: cs => if isAsciiSpace c then dropLeadingSpaces cs else c :: cs

def trimAsciiChars (cs : List Char) : List Char :=
  (dropLeadingSpaces (dropLeadingSpaces cs).reverse).reverse

def parseAsciiDigitsAux : List Char → Nat → Option Nat
  | [], acc => some acc
  | c :: cs, acc =>
    if '0' ≤ c && c ≤ '9' then
      parseAsciiDigitsAux cs (acc * 10 + (c.toNat - '0'.toNat))
    else
      none

def parseAsciiNat (s : String) : Option Nat :=
  match trimAsciiChars s.toList with
  | [] => none
  | cs => parseAsciiDigitsAux cs 0

/-- Exact worker-budget decision function executed by `LakeportCli.Build.LeanCompile`. -/
def resolveWorkerBudget (policy : WorkerBudgetPolicy) (input : WorkerBudgetInput) :
    Except WorkerBudgetError WorkerBudgetDecision :=
  if policy.hardMax == 0 then
    .error .invalidPolicyHardMax
  else
    match input.explicitRaw with
    | some raw =>
      match trimAsciiChars raw.toList with
      | [] => .error .emptyExplicitValue
      | trimmed =>
        match parseAsciiDigitsAux trimmed 0 with
        | none => .error (.nonNumericExplicitValue raw)
        | some n =>
          if n == 0 || n > policy.hardMax then
            .error (.explicitOutOfRange raw n policy.hardMax)
          else
            .ok { workers := n, source := .explicitEnv }
    | none =>
      match input.memHeadroomMiB with
      | some m =>
        if m < policy.minMultiWorkerHeadroomMiB then
          .ok { workers := 1, source := .defaultLowMemoryHeadroom }
        else
          let bounded := Nat.max 1 (Nat.min policy.defaultMax policy.hardMax)
          .ok { workers := bounded, source := .defaultBounded }
      | none =>
        let bounded := Nat.max 1 (Nat.min policy.defaultMax policy.hardMax)
        .ok { workers := bounded, source := .defaultBounded }

theorem defaultWorkerBudgetPolicy_spec :
    defaultWorkerBudgetPolicy.defaultMax = 4 ∧
    defaultWorkerBudgetPolicy.hardMax = 16 ∧
    defaultWorkerBudgetPolicy.minMultiWorkerHeadroomMiB = 16384 := by
  exact ⟨rfl, rfl, rfl⟩

/-- Every admitted worker budget (explicit or default) is strictly positive and
    bounded above by `policy.hardMax`. -/
theorem resolveWorkerBudget_bounds
    (policy : WorkerBudgetPolicy) (input : WorkerBudgetInput) (d : WorkerBudgetDecision)
    (h : resolveWorkerBudget policy input = .ok d) :
    1 ≤ d.workers ∧ d.workers ≤ policy.hardMax := by
  unfold resolveWorkerBudget at h
  by_cases hmax : policy.hardMax == 0
  · simp [hmax] at h
  · have hmaxPos : 1 ≤ policy.hardMax := by
      have hne : policy.hardMax ≠ 0 := by simpa [beq_iff_eq] using hmax
      omega
    simp [hmax] at h
    cases hexp : input.explicitRaw with
    | some raw =>
      simp [hexp] at h
      cases htrim : trimAsciiChars raw.toList with
      | nil => simp [htrim] at h
      | cons c cs =>
        simp [htrim] at h
        cases hparse : parseAsciiDigitsAux (c :: cs) 0 with
        | none => simp [hparse] at h
        | some n =>
          simp [hparse] at h
          by_cases hbad : n = 0 ∨ policy.hardMax < n
          · rcases hbad with rfl | hgt
            · simp at h
            · simp [hgt] at h
          · have hn0 : n ≠ 0 := fun h0 => hbad (Or.inl h0)
            have hnle : n ≤ policy.hardMax := Nat.le_of_not_lt (fun hgt => hbad (Or.inr hgt))
            have hnotgt : ¬ (policy.hardMax < n) := Nat.not_lt.mpr hnle
            simp [hn0, hnotgt] at h
            cases h
            exact ⟨Nat.pos_of_ne_zero hn0, hnle⟩
    | none =>
      simp [hexp] at h
      cases hmem : input.memHeadroomMiB with
      | some m =>
        simp [hmem] at h
        by_cases hlt : m < policy.minMultiWorkerHeadroomMiB
        · simp [hlt] at h
          cases h
          exact ⟨Nat.le_refl 1, hmaxPos⟩
        · simp [hlt] at h
          cases h
          dsimp
          exact ⟨Nat.le_max_left _ _, Nat.max_le.mpr ⟨hmaxPos, Nat.min_le_right _ _⟩⟩
      | none =>
        simp [hmem] at h
        cases h
        dsimp
        exact ⟨Nat.le_max_left _ _, Nat.max_le.mpr ⟨hmaxPos, Nat.min_le_right _ _⟩⟩

/-- Under the default path (`explicitRaw = none`), admitted workers satisfy both `hardMax`
    and `defaultMax` (whenever `1 ≤ policy.defaultMax`). -/
theorem resolveWorkerBudget_default_bounds
    (policy : WorkerBudgetPolicy) (mem : Option Nat) (d : WorkerBudgetDecision)
    (h : resolveWorkerBudget policy { explicitRaw := none, memHeadroomMiB := mem } = .ok d) :
    1 ≤ d.workers ∧ d.workers ≤ policy.hardMax ∧
      (1 ≤ policy.defaultMax → d.workers ≤ policy.defaultMax) := by
  have hb := resolveWorkerBudget_bounds policy _ d h
  refine ⟨hb.1, hb.2, ?_⟩
  intro hdefPos
  unfold resolveWorkerBudget at h
  by_cases hmax : policy.hardMax == 0
  · simp [hmax] at h
  · simp [hmax] at h
    cases mem with
    | some m =>
      simp at h
      by_cases hlt : m < policy.minMultiWorkerHeadroomMiB
      · simp [hlt] at h
        cases h
        exact hdefPos
      · simp [hlt] at h
        cases h
        dsimp
        exact Nat.max_le.mpr ⟨hdefPos, Nat.min_le_left _ _⟩
    | none =>
      simp at h
      cases h
      dsimp
      exact Nat.max_le.mpr ⟨hdefPos, Nat.min_le_left _ _⟩

/-- Under `defaultWorkerBudgetPolicy` with no explicit override, workers are always in `1..4`. -/
theorem resolveWorkerBudget_defaultPolicy_safe
    (mem : Option Nat) (d : WorkerBudgetDecision)
    (h : resolveWorkerBudget defaultWorkerBudgetPolicy { explicitRaw := none, memHeadroomMiB := mem } = .ok d) :
    1 ≤ d.workers ∧ d.workers ≤ 4 := by
  have hb := resolveWorkerBudget_default_bounds defaultWorkerBudgetPolicy mem d h
  exact ⟨hb.1, hb.2.2 (by decide)⟩

/-- Under `defaultWorkerBudgetPolicy` for ANY input (including explicit env overrides),
    admitted workers are always in `1..16`. -/
theorem resolveWorkerBudget_defaultPolicy_bounds
    (input : WorkerBudgetInput) (d : WorkerBudgetDecision)
    (h : resolveWorkerBudget defaultWorkerBudgetPolicy input = .ok d) :
    1 ≤ d.workers ∧ d.workers ≤ 16 :=
  resolveWorkerBudget_bounds defaultWorkerBudgetPolicy input d h

/-- Under low probed memory headroom (`< minMultiWorkerHeadroomMiB`), default policy
    strictly selects 1 worker. -/
theorem resolveWorkerBudget_default_low_memory
    (policy : WorkerBudgetPolicy) (m : Nat) (d : WorkerBudgetDecision)
    (hlow : m < policy.minMultiWorkerHeadroomMiB)
    (h : resolveWorkerBudget policy { explicitRaw := none, memHeadroomMiB := some m } = .ok d) :
    d.workers = 1 ∧ d.source = .defaultLowMemoryHeadroom := by
  unfold resolveWorkerBudget at h
  by_cases hmax : policy.hardMax == 0
  · simp [hmax] at h
  · simp [hmax, hlow] at h
    cases h
    exact ⟨rfl, rfl⟩

/-- Explicit valid configuration is respected verbatim. -/
theorem resolveWorkerBudget_explicit_exact
    (policy : WorkerBudgetPolicy) (raw : String) (mem : Option Nat) (n : Nat)
    (hparse : parseAsciiNat raw = some n)
    (hlo : 1 ≤ n) (hhi : n ≤ policy.hardMax) :
    resolveWorkerBudget policy { explicitRaw := some raw, memHeadroomMiB := mem } =
      .ok { workers := n, source := .explicitEnv } := by
  have hmaxNe : policy.hardMax ≠ 0 := by omega
  have hmaxBeq : (policy.hardMax == 0) = false := by
    cases h : policy.hardMax == 0 with
    | false => rfl
    | true => exact absurd (beq_iff_eq.mp h) hmaxNe
  unfold resolveWorkerBudget
  simp only [hmaxBeq, Bool.false_eq_true, ↓reduceIte]
  unfold parseAsciiNat at hparse
  cases htrim : trimAsciiChars raw.toList with
  | nil => simp [htrim] at hparse
  | cons c cs =>
    simp [htrim] at hparse
    have hbad : (n == 0 || n > policy.hardMax) = false := by
      have hn0 : (n == 0) = false := by
        cases h : n == 0 with
        | false => rfl
        | true => have := beq_iff_eq.mp h; omega
      have hgt : decide (n > policy.hardMax) = false := by
        simp [Nat.not_lt.mpr hhi]
      simp [hn0, hgt]
    simp [hparse, hbad]

/-- Explicit zero is always rejected. -/
theorem resolveWorkerBudget_explicit_rejects_zero
    (policy : WorkerBudgetPolicy) (raw : String) (mem : Option Nat)
    (hparse : parseAsciiNat raw = some 0) :
    ∃ e, resolveWorkerBudget policy { explicitRaw := some raw, memHeadroomMiB := mem } = .error e := by
  unfold resolveWorkerBudget
  by_cases hmax : policy.hardMax == 0
  · exact ⟨.invalidPolicyHardMax, by simp [hmax]⟩
  · simp [hmax]
    unfold parseAsciiNat at hparse
    cases htrim : trimAsciiChars raw.toList with
    | nil => simp [htrim] at hparse
    | cons c cs =>
      simp [htrim] at hparse
      exact ⟨.explicitOutOfRange raw 0 policy.hardMax, by simp [hparse]⟩

/-- Explicit value exceeding `policy.hardMax` is always rejected. -/
theorem resolveWorkerBudget_explicit_rejects_above_max
    (policy : WorkerBudgetPolicy) (raw : String) (mem : Option Nat) (n : Nat)
    (hparse : parseAsciiNat raw = some n) (hgt : n > policy.hardMax) :
    ∃ e, resolveWorkerBudget policy { explicitRaw := some raw, memHeadroomMiB := mem } = .error e := by
  unfold resolveWorkerBudget
  by_cases hmax : policy.hardMax == 0
  · exact ⟨.invalidPolicyHardMax, by simp [hmax]⟩
  · simp [hmax]
    unfold parseAsciiNat at hparse
    cases htrim : trimAsciiChars raw.toList with
    | nil => simp [htrim] at hparse
    | cons c cs =>
      simp [htrim] at hparse
      exact ⟨.explicitOutOfRange raw n policy.hardMax, by simp [hparse, hgt]⟩

/-- Unparseable / empty explicit value is always rejected. -/
theorem resolveWorkerBudget_explicit_rejects_unparseable
    (policy : WorkerBudgetPolicy) (raw : String) (mem : Option Nat)
    (hparse : parseAsciiNat raw = none) :
    ∃ e, resolveWorkerBudget policy { explicitRaw := some raw, memHeadroomMiB := mem } = .error e := by
  unfold resolveWorkerBudget
  by_cases hmax : policy.hardMax == 0
  · exact ⟨.invalidPolicyHardMax, by simp [hmax]⟩
  · simp [hmax]
    unfold parseAsciiNat at hparse
    cases htrim : trimAsciiChars raw.toList with
    | nil => exact ⟨.emptyExplicitValue, by simp⟩
    | cons c cs =>
      simp [htrim] at hparse
      exact ⟨.nonNumericExplicitValue raw, by simp [hparse]⟩

/-! ## 2. Exact Batch Partitioning for Wave Execution -/

/-- Partition `xs` into contiguous batches of size at most `maxBatch`.
    Exact batching function executed by `LakeportCli.Build.LeanCompile`. -/
def chunkList {α : Type u} (xs : List α) (maxBatch : Nat) : List (List α) :=
  if _h : maxBatch = 0 then
    []
  else
    match _hxs : xs with
    | [] => []
    | _ :: _ =>
      xs.take maxBatch :: chunkList (xs.drop maxBatch) maxBatch
termination_by xs.length
decreasing_by
  simp_wf
  subst _hxs
  have hpos : 0 < maxBatch := Nat.pos_of_ne_zero _h
  simp
  omega

/-- Array wrapper around `chunkList` executed by the launcher. -/
def chunkArray {α : Type u} (xs : Array α) (maxBatch : Nat) : Array (Array α) :=
  ((chunkList xs.toList maxBatch).map List.toArray).toArray

theorem chunkList_flatten {α : Type u} (xs : List α) (k : Nat) (hk : 1 ≤ k) :
    (chunkList xs k).flatten = xs := by
  have hk0 : k ≠ 0 := by omega
  match hxs : xs with
  | [] =>
    rw [chunkList]
    simp [hk0]
  | a :: as =>
    rw [chunkList]
    simp only [hk0, ↓reduceDIte]
    have ih := chunkList_flatten ((a :: as).drop k) k hk
    simp [List.flatten_cons, ih, List.take_append_drop]
termination_by xs.length

theorem chunkList_mem_bounds {α : Type u} (xs : List α) (k : Nat) (hk : 1 ≤ k)
    (b : List α) (hb : b ∈ chunkList xs k) :
    1 ≤ b.length ∧ b.length ≤ k := by
  have hk0 : k ≠ 0 := by omega
  match hxs : xs with
  | [] =>
    rw [chunkList] at hb
    simp [hk0] at hb
  | a :: as =>
    rw [chunkList] at hb
    simp only [hk0, ↓reduceDIte, List.mem_cons] at hb
    rcases hb with rfl | hbTail
    · simp only [List.length_take, List.length_cons]
      exact ⟨Nat.le_min.mpr ⟨hk, Nat.succ_le_succ (Nat.zero_le _)⟩, Nat.min_le_left _ _⟩
    · exact chunkList_mem_bounds ((a :: as).drop k) k hk b hbTail
termination_by xs.length

theorem chunkArray_flatten {α : Type u} (xs : Array α) (k : Nat) (hk : 1 ≤ k) :
    ((chunkArray xs k).toList.map Array.toList).flatten = xs.toList := by
  unfold chunkArray
  have hmap : ((chunkList xs.toList k).map List.toArray).map Array.toList = chunkList xs.toList k := by
    induction (chunkList xs.toList k) with
    | nil => rfl
    | cons hd tl ih => simp [ih]
  simp [hmap, chunkList_flatten xs.toList k hk]

theorem chunkArray_mem_bounds {α : Type u} (xs : Array α) (k : Nat) (hk : 1 ≤ k)
    (b : Array α) (hb : b ∈ (chunkArray xs k).toList) :
    1 ≤ b.size ∧ b.size ≤ k := by
  unfold chunkArray at hb
  simp only [List.mem_map] at hb
  rcases hb with ⟨bl, hbl, rfl⟩
  have h := chunkList_mem_bounds xs.toList k hk bl hbl
  simpa using h

/-- End-to-end launcher batching theorem: any budget admitted by `resolveWorkerBudget`
    partitions wave misses into non-empty batches of size `≤ decision.workers ≤ policy.hardMax`
    while preserving the exact job list. -/
theorem resolved_batches_bounded {α : Type u}
    (policy : WorkerBudgetPolicy) (input : WorkerBudgetInput)
    (d : WorkerBudgetDecision) (misses : Array α)
    (hres : resolveWorkerBudget policy input = .ok d) :
    ((chunkArray misses d.workers).toList.map Array.toList).flatten = misses.toList ∧
    (∀ b ∈ (chunkArray misses d.workers).toList, 1 ≤ b.size ∧ b.size ≤ d.workers ∧ d.workers ≤ policy.hardMax) := by
  have hb := resolveWorkerBudget_bounds policy input d hres
  refine ⟨chunkArray_flatten misses d.workers hb.1, ?_⟩
  intro b hmem
  have hbb := chunkArray_mem_bounds misses d.workers hb.1 b hmem
  exact ⟨hbb.1, hbb.2, hb.2⟩

/-- Scoped multi-knob worker-budget input: per-phase override (e.g. `LAKEPORT_LEAN_JOBS`)
    takes precedence over the common CLI knob (`LAKEPORT_JOBS`), and either explicit knob
    overrides the default `memHeadroomMiB` hint while still enforcing `1..policy.hardMax`. -/
structure ScopedWorkerBudgetInput where
  phaseRaw : Option String := none
  commonRaw : Option String := none
  memHeadroomMiB : Option Nat := none
  phaseVarName : String := "LAKEPORT_LEAN_JOBS"
  commonVarName : String := "LAKEPORT_JOBS"
  deriving Repr, Inhabited, BEq, DecidableEq

/-- Worker-budget error tagged with the exact configuration knob that failed validation. -/
structure ScopedWorkerBudgetError where
  varName : String
  error : WorkerBudgetError
  deriving Repr, Inhabited, BEq, DecidableEq

namespace ScopedWorkerBudgetError

def toMessage (e : ScopedWorkerBudgetError) : String :=
  e.error.toMessageFor e.varName

end ScopedWorkerBudgetError

instance : ToString ScopedWorkerBudgetError := ⟨ScopedWorkerBudgetError.toMessage⟩

/-- Exact multi-knob worker-budget decision function shared across CLI compilation phases.
    Precedence:
    1. `phaseRaw` (e.g. `LAKEPORT_LEAN_JOBS` for Lean compilation), validated in `1..policy.hardMax`.
    2. `commonRaw` (`LAKEPORT_JOBS`), validated in `1..policy.hardMax`.
    3. Default bounded policy (`1..min(defaultMax, hardMax)` or `1` when probed `memHeadroomMiB`
       is below `policy.minMultiWorkerHeadroomMiB`). -/
def resolveScopedWorkerBudget (policy : WorkerBudgetPolicy) (input : ScopedWorkerBudgetInput) :
    Except ScopedWorkerBudgetError WorkerBudgetDecision :=
  match input.phaseRaw with
  | some raw =>
    match resolveWorkerBudget policy { explicitRaw := some raw, memHeadroomMiB := input.memHeadroomMiB } with
    | .ok d => .ok d
    | .error e => .error { varName := input.phaseVarName, error := e }
  | none =>
    match input.commonRaw with
    | some raw =>
      match resolveWorkerBudget policy { explicitRaw := some raw, memHeadroomMiB := input.memHeadroomMiB } with
      | .ok d => .ok { d with source := .explicitCommonEnv }
      | .error e => .error { varName := input.commonVarName, error := e }
    | none =>
      match resolveWorkerBudget policy { explicitRaw := none, memHeadroomMiB := input.memHeadroomMiB } with
      | .ok d => .ok d
      | .error e => .error { varName := input.commonVarName, error := e }

/-- Validate an explicit numeric worker count against `policy.hardMax`.
    Rejects `0` and any count exceeding `policy.hardMax` before any batch loop can execute. -/
def validateWorkerCount (policy : WorkerBudgetPolicy) (workers : Nat)
    (varName : String := "workers") : Except ScopedWorkerBudgetError Nat :=
  if policy.hardMax == 0 then
    .error { varName := varName, error := .invalidPolicyHardMax }
  else if workers == 0 || workers > policy.hardMax then
    .error { varName := varName, error := .explicitOutOfRange (toString workers) workers policy.hardMax }
  else
    .ok workers

/-- Checked batch partitioner executed by all parallel CLI launchers:
    rejects zero or out-of-range worker counts before slicing `jobs` via `chunkArray`. -/
def partitionJobsChecked {α : Type u} (policy : WorkerBudgetPolicy) (workers : Nat)
    (jobs : Array α) (varName : String := "workers") :
    Except ScopedWorkerBudgetError (Array (Array α)) :=
  match validateWorkerCount policy workers varName with
  | .error e => .error e
  | .ok w => .ok (chunkArray jobs w)

theorem resolveScopedWorkerBudget_bounds (policy : WorkerBudgetPolicy)
    (input : ScopedWorkerBudgetInput) (d : WorkerBudgetDecision)
    (h : resolveScopedWorkerBudget policy input = .ok d) :
    1 ≤ d.workers ∧ d.workers ≤ policy.hardMax := by
  unfold resolveScopedWorkerBudget at h
  cases hp : input.phaseRaw with
  | some raw =>
    simp [hp] at h
    cases hr : resolveWorkerBudget policy { explicitRaw := some raw, memHeadroomMiB := input.memHeadroomMiB } with
    | error e => simp [hr] at h
    | ok d0 =>
      simp [hr] at h
      subst h
      exact resolveWorkerBudget_bounds policy _ d0 hr
  | none =>
    simp [hp] at h
    cases hc : input.commonRaw with
    | some raw =>
      simp [hc] at h
      cases hr : resolveWorkerBudget policy { explicitRaw := some raw, memHeadroomMiB := input.memHeadroomMiB } with
      | error e => simp [hr] at h
      | ok d0 =>
        simp [hr] at h
        subst h
        simpa using resolveWorkerBudget_bounds policy _ d0 hr
    | none =>
      simp [hc] at h
      cases hr : resolveWorkerBudget policy { explicitRaw := none, memHeadroomMiB := input.memHeadroomMiB } with
      | error e => simp [hr] at h
      | ok d0 =>
        simp [hr] at h
        subst h
        exact resolveWorkerBudget_bounds policy _ d0 hr

theorem resolveScopedWorkerBudget_phase_overrides_common (policy : WorkerBudgetPolicy)
    (input : ScopedWorkerBudgetInput) (raw : String) (d : WorkerBudgetDecision)
    (hphase : input.phaseRaw = some raw)
    (h : resolveScopedWorkerBudget policy input = .ok d) :
    resolveWorkerBudget policy { explicitRaw := some raw, memHeadroomMiB := input.memHeadroomMiB } = .ok d := by
  unfold resolveScopedWorkerBudget at h
  simp [hphase] at h
  cases hr : resolveWorkerBudget policy { explicitRaw := some raw, memHeadroomMiB := input.memHeadroomMiB } with
  | error e => simp [hr] at h
  | ok d0 =>
    simp [hr] at h
    subst h
    rfl

theorem resolveScopedWorkerBudget_phase_valid (policy : WorkerBudgetPolicy)
    (input : ScopedWorkerBudgetInput) (raw : String) (n : Nat)
    (hphase : input.phaseRaw = some raw)
    (hparse : parseAsciiNat raw = some n)
    (hlo : 1 ≤ n) (hhi : n ≤ policy.hardMax) :
    resolveScopedWorkerBudget policy input = .ok { workers := n, source := .explicitEnv } := by
  unfold resolveScopedWorkerBudget
  rw [hphase]
  have hr := resolveWorkerBudget_explicit_exact policy raw input.memHeadroomMiB n hparse hlo hhi
  simp [hr]

theorem resolveScopedWorkerBudget_phase_rejects_invalid (policy : WorkerBudgetPolicy)
    (input : ScopedWorkerBudgetInput) (raw : String) (e : WorkerBudgetError)
    (hphase : input.phaseRaw = some raw)
    (herr : resolveWorkerBudget policy { explicitRaw := some raw, memHeadroomMiB := input.memHeadroomMiB } = .error e) :
    resolveScopedWorkerBudget policy input = .error { varName := input.phaseVarName, error := e } := by
  unfold resolveScopedWorkerBudget
  simp [hphase, herr]

theorem resolveScopedWorkerBudget_common_valid (policy : WorkerBudgetPolicy)
    (input : ScopedWorkerBudgetInput) (raw : String) (n : Nat)
    (hphase : input.phaseRaw = none)
    (hcommon : input.commonRaw = some raw)
    (hparse : parseAsciiNat raw = some n)
    (hlo : 1 ≤ n) (hhi : n ≤ policy.hardMax) :
    resolveScopedWorkerBudget policy input = .ok { workers := n, source := .explicitCommonEnv } := by
  unfold resolveScopedWorkerBudget
  rw [hphase, hcommon]
  have hr := resolveWorkerBudget_explicit_exact policy raw input.memHeadroomMiB n hparse hlo hhi
  simp [hr]

theorem resolveScopedWorkerBudget_common_rejects_zero (policy : WorkerBudgetPolicy)
    (input : ScopedWorkerBudgetInput) (raw : String)
    (hphase : input.phaseRaw = none)
    (hcommon : input.commonRaw = some raw)
    (hparse : parseAsciiNat raw = some 0) (d : WorkerBudgetDecision) :
    resolveScopedWorkerBudget policy input ≠ .ok d := by
  intro h
  unfold resolveScopedWorkerBudget at h
  simp [hphase, hcommon] at h
  rcases resolveWorkerBudget_explicit_rejects_zero policy raw input.memHeadroomMiB hparse with ⟨e, he⟩
  simp [he] at h

theorem resolveScopedWorkerBudget_common_rejects_above_hardMax (policy : WorkerBudgetPolicy)
    (input : ScopedWorkerBudgetInput) (raw : String) (n : Nat)
    (hphase : input.phaseRaw = none)
    (hcommon : input.commonRaw = some raw)
    (hparse : parseAsciiNat raw = some n) (hgt : policy.hardMax < n) (d : WorkerBudgetDecision) :
    resolveScopedWorkerBudget policy input ≠ .ok d := by
  intro h
  unfold resolveScopedWorkerBudget at h
  simp [hphase, hcommon] at h
  rcases resolveWorkerBudget_explicit_rejects_above_max policy raw input.memHeadroomMiB n hparse hgt with ⟨e, he⟩
  simp [he] at h

theorem resolveScopedWorkerBudget_common_rejects_non_numeric (policy : WorkerBudgetPolicy)
    (input : ScopedWorkerBudgetInput) (raw : String)
    (hphase : input.phaseRaw = none)
    (hcommon : input.commonRaw = some raw)
    (hparse : parseAsciiNat raw = none) (d : WorkerBudgetDecision) :
    resolveScopedWorkerBudget policy input ≠ .ok d := by
  intro h
  unfold resolveScopedWorkerBudget at h
  simp [hphase, hcommon] at h
  rcases resolveWorkerBudget_explicit_rejects_unparseable policy raw input.memHeadroomMiB hparse with ⟨e, he⟩
  simp [he] at h

theorem resolveScopedWorkerBudget_default_bounds (policy : WorkerBudgetPolicy)
    (input : ScopedWorkerBudgetInput) (d : WorkerBudgetDecision)
    (hphase : input.phaseRaw = none) (hcommon : input.commonRaw = none)
    (h : resolveScopedWorkerBudget policy input = .ok d) :
    1 ≤ d.workers ∧ d.workers ≤ policy.hardMax ∧
      (1 ≤ policy.defaultMax → d.workers ≤ policy.defaultMax) := by
  unfold resolveScopedWorkerBudget at h
  simp [hphase, hcommon] at h
  cases hr : resolveWorkerBudget policy { explicitRaw := none, memHeadroomMiB := input.memHeadroomMiB } with
  | error e => simp [hr] at h
  | ok d0 =>
    simp [hr] at h
    subst h
    exact resolveWorkerBudget_default_bounds policy input.memHeadroomMiB d0 hr

theorem resolveScopedWorkerBudget_default_low_memory (policy : WorkerBudgetPolicy)
    (input : ScopedWorkerBudgetInput) (m : Nat) (d : WorkerBudgetDecision)
    (hphase : input.phaseRaw = none) (hcommon : input.commonRaw = none)
    (hmem : input.memHeadroomMiB = some m)
    (hlow : m < policy.minMultiWorkerHeadroomMiB)
    (h : resolveScopedWorkerBudget policy input = .ok d) :
    d.workers = 1 ∧ d.source = .defaultLowMemoryHeadroom := by
  unfold resolveScopedWorkerBudget at h
  simp [hphase, hcommon, hmem] at h
  cases hr : resolveWorkerBudget policy { explicitRaw := none, memHeadroomMiB := some m } with
  | error e => simp [hr] at h
  | ok d0 =>
    simp [hr] at h
    subst h
    exact resolveWorkerBudget_default_low_memory policy m d0 hlow hr

theorem resolveScopedWorkerBudget_explicit_ignores_low_memory (policy : WorkerBudgetPolicy)
    (raw : String) (n : Nat) (mem1 mem2 : Option Nat) (phaseVar commonVar : String)
    (hparse : parseAsciiNat raw = some n)
    (hlo : 1 ≤ n) (hhi : n ≤ policy.hardMax) :
    resolveScopedWorkerBudget policy
      { phaseRaw := none, commonRaw := some raw, memHeadroomMiB := mem1, phaseVarName := phaseVar, commonVarName := commonVar } =
    resolveScopedWorkerBudget policy
      { phaseRaw := none, commonRaw := some raw, memHeadroomMiB := mem2, phaseVarName := phaseVar, commonVarName := commonVar } := by
  have h1 := resolveScopedWorkerBudget_common_valid policy
    { phaseRaw := none, commonRaw := some raw, memHeadroomMiB := mem1, phaseVarName := phaseVar, commonVarName := commonVar }
    raw n rfl rfl hparse hlo hhi
  have h2 := resolveScopedWorkerBudget_common_valid policy
    { phaseRaw := none, commonRaw := some raw, memHeadroomMiB := mem2, phaseVarName := phaseVar, commonVarName := commonVar }
    raw n rfl rfl hparse hlo hhi
  rw [h1, h2]

theorem validateWorkerCount_bounds (policy : WorkerBudgetPolicy) (w w' : Nat) (varName : String)
    (h : validateWorkerCount policy w varName = .ok w') :
    w' = w ∧ 1 ≤ w' ∧ w' ≤ policy.hardMax := by
  unfold validateWorkerCount at h
  by_cases hHard : policy.hardMax = 0
  · simp [hHard] at h
  · by_cases hBad : w = 0 ∨ w > policy.hardMax
    · rcases hBad with rfl | hgt
      · simp [hHard] at h
      · have hgt' : decide (policy.hardMax < w) = true := decide_eq_true hgt
        simp [hHard, hgt'] at h
    · have hw0 : w ≠ 0 := fun h0 => hBad (Or.inl h0)
      have hwle : ¬ (policy.hardMax < w) := fun hgt => hBad (Or.inr hgt)
      simp [hHard, hw0, hwle] at h
      subst h
      omega

theorem validateWorkerCount_rejects_zero (policy : WorkerBudgetPolicy) (varName : String) (w' : Nat) :
    validateWorkerCount policy 0 varName ≠ .ok w' := by
  intro h
  have hb := validateWorkerCount_bounds policy 0 w' varName h
  omega

theorem validateWorkerCount_rejects_above_hardMax (policy : WorkerBudgetPolicy)
    (w : Nat) (varName : String) (hgt : policy.hardMax < w) (w' : Nat) :
    validateWorkerCount policy w varName ≠ .ok w' := by
  intro h
  have hb := validateWorkerCount_bounds policy w w' varName h
  omega

theorem validateWorkerCount_valid (policy : WorkerBudgetPolicy) (w : Nat) (varName : String)
    (hHard : 1 ≤ policy.hardMax) (hlo : 1 ≤ w) (hhi : w ≤ policy.hardMax) :
    validateWorkerCount policy w varName = .ok w := by
  unfold validateWorkerCount
  have hHard0 : policy.hardMax ≠ 0 := by omega
  have hw0 : w ≠ 0 := by omega
  have hnotgt : ¬ (policy.hardMax < w) := by omega
  simp [hHard0, hw0, hnotgt]

theorem chunkList_nonempty_of_nonempty {α : Type u} (xs : List α) (k : Nat)
    (hk : 1 ≤ k) (hxs : xs ≠ []) :
    chunkList xs k ≠ [] := by
  have hk0 : k ≠ 0 := by omega
  cases xs with
  | nil => exact absurd rfl hxs
  | cons a as =>
    rw [chunkList]
    simp [hk0]

theorem chunkArray_nonempty_of_nonempty {α : Type u} (xs : Array α) (k : Nat)
    (hk : 1 ≤ k) (hxs : 0 < xs.size) :
    0 < (chunkArray xs k).size := by
  unfold chunkArray
  have hne : xs.toList ≠ [] := by
    intro hnil
    have hlen : xs.size = 0 := by
      have := congrArg List.length hnil
      simpa using this
    omega
  have hcne := chunkList_nonempty_of_nonempty xs.toList k hk hne
  cases hc : chunkList xs.toList k with
  | nil => exact absurd hc hcne
  | cons hd tl => simp

theorem partitionJobsChecked_sound {α : Type u} (policy : WorkerBudgetPolicy)
    (w : Nat) (jobs : Array α) (varName : String) (batches : Array (Array α))
    (h : partitionJobsChecked policy w jobs varName = .ok batches) :
    ((batches.toList.map Array.toList).flatten = jobs.toList) ∧
    (∀ b ∈ batches.toList, 1 ≤ b.size ∧ b.size ≤ w ∧ w ≤ policy.hardMax) ∧
    (0 < jobs.size → 0 < batches.size) := by
  unfold partitionJobsChecked at h
  cases hv : validateWorkerCount policy w varName with
  | error e => simp [hv] at h
  | ok w' =>
    simp [hv] at h
    subst h
    have ⟨heq, hlo, hhi⟩ := validateWorkerCount_bounds policy w w' varName hv
    subst heq
    refine ⟨chunkArray_flatten jobs w' hlo, ?_, ?_⟩
    · intro b hb
      have hbb := chunkArray_mem_bounds jobs w' hlo b hb
      exact ⟨hbb.1, hbb.2, hhi⟩
    · intro hpos
      exact chunkArray_nonempty_of_nonempty jobs w' hlo hpos

theorem partitionJobsChecked_rejects_zero {α : Type u} (policy : WorkerBudgetPolicy)
    (jobs : Array α) (varName : String) (batches : Array (Array α)) :
    partitionJobsChecked policy 0 jobs varName ≠ .ok batches := by
  intro h
  unfold partitionJobsChecked at h
  cases hv : validateWorkerCount policy 0 varName with
  | error e => simp [hv] at h
  | ok w' => exact validateWorkerCount_rejects_zero policy varName w' hv

/-- End-to-end scoped batching theorem: any budget admitted by `resolveScopedWorkerBudget`
    is admitted by `partitionJobsChecked` and slices jobs into non-empty bounded batches
    preserving the exact job inventory. -/
theorem scoped_batches_bounded {α : Type u}
    (policy : WorkerBudgetPolicy) (input : ScopedWorkerBudgetInput)
    (d : WorkerBudgetDecision) (jobs : Array α) (varName : String)
    (hres : resolveScopedWorkerBudget policy input = .ok d) :
    partitionJobsChecked policy d.workers jobs varName = .ok (chunkArray jobs d.workers) ∧
    ((chunkArray jobs d.workers).toList.map Array.toList).flatten = jobs.toList ∧
    (∀ b ∈ (chunkArray jobs d.workers).toList, 1 ≤ b.size ∧ b.size ≤ d.workers ∧ d.workers ≤ policy.hardMax) := by
  have hb := resolveScopedWorkerBudget_bounds policy input d hres
  have hHard : 1 ≤ policy.hardMax := Nat.le_trans hb.1 hb.2
  have hv := validateWorkerCount_valid policy d.workers varName hHard hb.1 hb.2
  refine ⟨by unfold partitionJobsChecked; simp [hv], chunkArray_flatten jobs d.workers hb.1, ?_⟩
  intro b hmem
  have hbb := chunkArray_mem_bounds jobs d.workers hb.1 b hmem
  exact ⟨hbb.1, hbb.2, hb.2⟩

/-! ## 3. Executable Checked Dependency-Wave Validator & Conservative Planner -/

inductive WavePlanError where
  | duplicateScheduled (module : String)
  | unknownScheduledModule (module : String)
  | scheduledShadowsExternal (module : String)
  | emptyWave (waveIndex : Nat)
  | duplicateInPlan (module : String)
  | unscheduledModuleInPlan (module : String)
  | missingScheduledModule (module : String)
  | missingDependency (module : String) (dependency : String)
  | dependencyOrderViolation (module : String) (moduleWave : Nat) (dependency : String) (dependencyWave : Nat)
  | cycleDetected (modules : List String)
  deriving Repr, Inhabited, BEq, DecidableEq

namespace WavePlanError

def toMessage : WavePlanError → String
  | .duplicateScheduled m =>
    s!"malformed Lean build schedule: duplicate scheduled module '{m}'"
  | .unknownScheduledModule m =>
    s!"malformed Lean build schedule: stale or missing module identity '{m}' is absent from discovered modules"
  | .scheduledShadowsExternal m =>
    s!"malformed Lean build schedule: scheduled module '{m}' collides with an authorized external/base module"
  | .emptyWave idx =>
    s!"malformed Lean wave plan: wave {idx} is empty"
  | .duplicateInPlan m =>
    s!"malformed Lean wave plan: module '{m}' appears more than once across waves"
  | .unscheduledModuleInPlan m =>
    s!"malformed Lean wave plan: unscheduled module '{m}' appears in wave plan"
  | .missingScheduledModule m =>
    s!"malformed Lean wave plan: scheduled module '{m}' is omitted from wave plan"
  | .missingDependency m d =>
    s!"invalid Lean dependency graph: module '{m}' depends on '{d}', which is neither scheduled nor an authorized external/base module"
  | .dependencyOrderViolation m mw d dw =>
    s!"invalid Lean wave plan: module '{m}' (wave {mw}) depends on '{d}' scheduled in wave {dw} (must be strictly earlier)"
  | .cycleDetected mods =>
    let listed := ", ".intercalate mods
    s!"cyclic Lean module dependency graph: cannot schedule modules [{listed}]"

end WavePlanError

instance : ToString WavePlanError := ⟨WavePlanError.toMessage⟩

/-- Return the first duplicated element in `xs`, if any. -/
def findDuplicate : List String → Option String
  | [] => none
  | x :: xs => if xs.contains x then some x else findDuplicate xs

/-- Return the first element of `xs` that also appears in `ys`, if any. -/
def findFirstIn : List String → List String → Option String
  | [], _ => none
  | x :: xs, ys => if ys.contains x then some x else findFirstIn xs ys

/-- Return the first element of `xs` that does NOT appear in `ys`, if any. -/
def findFirstNotIn : List String → List String → Option String
  | [], _ => none
  | x :: xs, ys => if ys.contains x then findFirstNotIn xs ys else some x

/-- Return the first element of `xs` for which `pred` returns `false`, if any. -/
def findFirstFailing (pred : String → Bool) : List String → Option String
  | [] => none
  | x :: xs => if pred x then findFirstFailing pred xs else some x

/-- Return the 0-based index of the first empty wave, if any. -/
def findEmptyWaveIdx : List (List String) → Nat → Option Nat
  | [], _ => none
  | w :: ws, idx => if w.isEmpty then some idx else findEmptyWaveIdx ws (idx + 1)

/-- Return the 0-based wave index of the first wave containing `name`, if any. -/
def waveIndexOfAux : List (List String) → Nat → String → Option Nat
  | [], _, _ => none
  | w :: ws, idx, name =>
    if w.contains name then some idx else waveIndexOfAux ws (idx + 1) name

def waveIndexOf (waves : List (List String)) (name : String) : Option Nat :=
  waveIndexOfAux waves 0 name

/-- Check all dependencies of `modName` scheduled at `modWaveIdx`. -/
def checkModuleDeps (scheduled externalBase : List String)
    (waves : List (List String)) (modWaveIdx : Nat) (modName : String) :
    List String → Except WavePlanError Unit
  | [] => .ok ()
  | d :: ds =>
    match waveIndexOf waves d with
    | some depWaveIdx =>
      if depWaveIdx < modWaveIdx then
        checkModuleDeps scheduled externalBase waves modWaveIdx modName ds
      else
        .error (.dependencyOrderViolation modName modWaveIdx d depWaveIdx)
    | none =>
      if externalBase.contains d && !scheduled.contains d then
        checkModuleDeps scheduled externalBase waves modWaveIdx modName ds
      else
        .error (.missingDependency modName d)

/-- Check all modules inside one wave at index `waveIdx`. -/
def checkWaveDeps (scheduled externalBase : List String) (depsOf : String → List String)
    (waves : List (List String)) (waveIdx : Nat) :
    List String → Except WavePlanError Unit
  | [] => .ok ()
  | m :: ms => do
    checkModuleDeps scheduled externalBase waves waveIdx m (depsOf m)
    checkWaveDeps scheduled externalBase depsOf waves waveIdx ms

/-- Check all waves starting from `idx`. -/
def checkAllWavesDeps (scheduled externalBase : List String) (depsOf : String → List String)
    (allWaves : List (List String)) : Nat → List (List String) → Except WavePlanError Unit
  | _, [] => .ok ()
  | idx, w :: ws => do
    checkWaveDeps scheduled externalBase depsOf allWaves idx w
    checkAllWavesDeps scheduled externalBase depsOf allWaves (idx + 1) ws

/-- Executable dependency-wave plan validator.
    Returns `.ok ()` ONLY when every structural, inventory, disjointness, external-base,
    and strict internal dependency-ordering invariant holds. -/
def validateWavePlan
    (scheduled : List String)
    (depsOf : String → List String)
    (externalBase : List String)
    (waves : List (List String)) : Except WavePlanError Unit :=
  match findDuplicate scheduled with
  | some dup => .error (.duplicateScheduled dup)
  | none =>
    match findFirstIn scheduled externalBase with
    | some shadow => .error (.scheduledShadowsExternal shadow)
    | none =>
      match findEmptyWaveIdx waves 0 with
      | some emptyIdx => .error (.emptyWave emptyIdx)
      | none =>
        let flat := waves.flatten
        match findDuplicate flat with
        | some dup => .error (.duplicateInPlan dup)
        | none =>
          match findFirstNotIn flat scheduled with
          | some extra => .error (.unscheduledModuleInPlan extra)
          | none =>
            match findFirstNotIn scheduled flat with
            | some missing => .error (.missingScheduledModule missing)
            | none =>
              checkAllWavesDeps scheduled externalBase depsOf waves 0 waves

/-- Executable compilation-plan validator adding the known-module identity preflight
    (`isKnownModule`) so stale/missing identities are rejected before subprocess launch. -/
def validateCompilationPlan
    (scheduled : List String)
    (depsOf : String → List String)
    (externalBase : List String)
    (isKnownModule : String → Bool)
    (waves : List (List String)) : Except WavePlanError Unit :=
  match findFirstFailing isKnownModule scheduled with
  | some unknown => .error (.unknownScheduledModule unknown)
  | none => validateWavePlan scheduled depsOf externalBase waves

/-! ### Formal Specification & Soundness Proofs for `validateWavePlan` -/

/-- Semantic soundness specification for an admitted wave plan. -/
structure ValidWavePlan
    (scheduled : List String)
    (depsOf : String → List String)
    (externalBase : List String)
    (waves : List (List String)) : Prop where
  scheduled_nodup : scheduled.Nodup
  scheduled_disjoint_external : ∀ m, m ∈ scheduled → m ∉ externalBase
  waves_nonempty : ∀ w, w ∈ waves → w ≠ []
  plan_nodup : waves.flatten.Nodup
  plan_subset_scheduled : ∀ m, m ∈ waves.flatten → m ∈ scheduled
  scheduled_subset_plan : ∀ m, m ∈ scheduled → m ∈ waves.flatten
  deps_ordered_or_external :
    ∀ (i : Nat) (hi : i < waves.length) (m : String),
      m ∈ waves[i] →
      ∀ (d : String), d ∈ depsOf m →
        (∃ (j : Nat) (hj : j < waves.length), j < i ∧ d ∈ waves[j]) ∨
        (d ∈ externalBase ∧ d ∉ scheduled)

/-- Extended semantic soundness specification including known-module identity check. -/
structure ValidCompilationPlan
    (scheduled : List String)
    (depsOf : String → List String)
    (externalBase : List String)
    (isKnownModule : String → Bool)
    (waves : List (List String)) : Prop where
  wavePlan : ValidWavePlan scheduled depsOf externalBase waves
  all_scheduled_known : ∀ m, m ∈ scheduled → isKnownModule m = true

private theorem findDuplicate_none_imp_nodup :
    ∀ (xs : List String), findDuplicate xs = none → xs.Nodup
  | [], _ => List.nodup_nil
  | x :: xs, h => by
    unfold findDuplicate at h
    by_cases hmem : x ∈ xs
    · simp [hmem] at h
    · simp [hmem] at h
      exact List.nodup_cons.mpr ⟨hmem, findDuplicate_none_imp_nodup xs h⟩

private theorem findFirstIn_none_imp_disjoint :
    ∀ (xs ys : List String), findFirstIn xs ys = none → ∀ x, x ∈ xs → x ∉ ys
  | [], _, _, _, hx => nomatch hx
  | x :: xs, ys, h, z, hz => by
    unfold findFirstIn at h
    by_cases hmem : x ∈ ys
    · simp [hmem] at h
    · simp [hmem] at h
      rcases List.mem_cons.mp hz with rfl | htl
      · exact hmem
      · exact findFirstIn_none_imp_disjoint xs ys h z htl

private theorem findFirstNotIn_none_imp_subset :
    ∀ (xs ys : List String), findFirstNotIn xs ys = none → ∀ x, x ∈ xs → x ∈ ys
  | [], _, _, _, hx => nomatch hx
  | x :: xs, ys, h, z, hz => by
    unfold findFirstNotIn at h
    by_cases hmem : x ∈ ys
    · simp [hmem] at h
      rcases List.mem_cons.mp hz with rfl | htl
      · exact hmem
      · exact findFirstNotIn_none_imp_subset xs ys h z htl
    · simp [hmem] at h

private theorem findFirstFailing_none_imp_all (pred : String → Bool) :
    ∀ (xs : List String), findFirstFailing pred xs = none → ∀ x, x ∈ xs → pred x = true
  | [], _, _, hx => nomatch hx
  | x :: xs, h, z, hz => by
    unfold findFirstFailing at h
    cases hp : pred x with
    | false => simp [hp] at h
    | true =>
      simp [hp] at h
      rcases List.mem_cons.mp hz with rfl | htl
      · exact hp
      · exact findFirstFailing_none_imp_all pred xs h z htl

private theorem findEmptyWaveIdx_none_imp_nonempty :
    ∀ (waves : List (List String)) (idx : Nat),
      findEmptyWaveIdx waves idx = none → ∀ w, w ∈ waves → w ≠ []
  | [], _, _, _, hw => nomatch hw
  | w :: ws, idx, h, u, hu => by
    unfold findEmptyWaveIdx at h
    by_cases hemp : w.isEmpty
    · simp [hemp] at h
    · simp [hemp] at h
      rcases List.mem_cons.mp hu with rfl | htl
      · intro hnil
        subst hnil
        simp at hemp
      · exact findEmptyWaveIdx_none_imp_nonempty ws (idx + 1) h u htl

private theorem waveIndexOfAux_eq_some :
    ∀ (waves : List (List String)) (k : Nat) (name : String) (i : Nat),
      waveIndexOfAux waves k name = some i →
      k ≤ i ∧ ∃ h : i - k < waves.length, name ∈ waves[i - k]
  | [], _, _, _, h => by simp [waveIndexOfAux] at h
  | w :: ws, k, name, i, h => by
    unfold waveIndexOfAux at h
    by_cases hmem : name ∈ w
    · simp [hmem] at h
      subst h
      refine ⟨Nat.le_refl k, ?_⟩
      refine ⟨by simp, ?_⟩
      simpa [Nat.sub_self] using hmem
    · simp [hmem] at h
      have ⟨hge, hlt, hin⟩ := waveIndexOfAux_eq_some ws (k + 1) name i h
      have hki : k ≤ i := by omega
      have hsub : i - k = (i - (k + 1)) + 1 := by omega
      refine ⟨hki, ?_⟩
      refine ⟨by simp; omega, ?_⟩
      simpa [hsub] using hin

private theorem waveIndexOf_eq_some (waves : List (List String)) (name : String) (i : Nat)
    (h : waveIndexOf waves name = some i) :
    ∃ hi : i < waves.length, name ∈ waves[i] := by
  have ⟨_, hlt, hin⟩ := waveIndexOfAux_eq_some waves 0 name i h
  simpa using ⟨hlt, hin⟩

private theorem checkModuleDeps_ok
    (scheduled externalBase : List String) (waves : List (List String))
    (modWaveIdx : Nat) (modName : String) :
    ∀ (ds : List String),
      checkModuleDeps scheduled externalBase waves modWaveIdx modName ds = .ok () →
      ∀ d, d ∈ ds →
        (∃ (j : Nat) (hj : j < waves.length), j < modWaveIdx ∧ d ∈ waves[j]) ∨
        (d ∈ externalBase ∧ d ∉ scheduled)
  | [], _, _, hd => nomatch hd
  | d0 :: ds, h, d, hd => by
    unfold checkModuleDeps at h
    cases hw : waveIndexOf waves d0 with
    | some depWaveIdx =>
      simp [hw] at h
      by_cases hlt : depWaveIdx < modWaveIdx
      · simp [hlt] at h
        rcases List.mem_cons.mp hd with rfl | htl
        · left
          have ⟨hj, hmem⟩ := waveIndexOf_eq_some waves d depWaveIdx hw
          exact ⟨depWaveIdx, hj, hlt, hmem⟩
        · exact checkModuleDeps_ok scheduled externalBase waves modWaveIdx modName ds h d htl
      · simp [hlt] at h
    | none =>
      simp [hw] at h
      by_cases hext : d0 ∈ externalBase ∧ d0 ∉ scheduled
      · simp [hext.1, hext.2] at h
        rcases List.mem_cons.mp hd with rfl | htl
        · right
          exact hext
        · exact checkModuleDeps_ok scheduled externalBase waves modWaveIdx modName ds h d htl
      · simp [hext] at h

private theorem checkWaveDeps_ok
    (scheduled externalBase : List String) (depsOf : String → List String)
    (waves : List (List String)) (waveIdx : Nat) :
    ∀ (ms : List String),
      checkWaveDeps scheduled externalBase depsOf waves waveIdx ms = .ok () →
      ∀ m, m ∈ ms → ∀ d, d ∈ depsOf m →
        (∃ (j : Nat) (hj : j < waves.length), j < waveIdx ∧ d ∈ waves[j]) ∨
        (d ∈ externalBase ∧ d ∉ scheduled)
  | [], _, _, hm, _, _ => nomatch hm
  | m0 :: ms, h, m, hm, d, hd => by
    unfold checkWaveDeps at h
    cases h1 : checkModuleDeps scheduled externalBase waves waveIdx m0 (depsOf m0) with
    | error e => simp [Bind.bind, Except.bind, h1] at h
    | ok u =>
      cases u
      simp [Bind.bind, Except.bind, h1] at h
      rcases List.mem_cons.mp hm with rfl | htl
      · exact checkModuleDeps_ok scheduled externalBase waves waveIdx m (depsOf m) h1 d hd
      · exact checkWaveDeps_ok scheduled externalBase depsOf waves waveIdx ms h m htl d hd

private theorem checkAllWavesDeps_ok
    (scheduled externalBase : List String) (depsOf : String → List String)
    (allWaves : List (List String)) :
    ∀ (ws : List (List String)) (base : Nat),
      checkAllWavesDeps scheduled externalBase depsOf allWaves base ws = .ok () →
      ∀ (k : Nat) (hk : k < ws.length) (m : String),
        m ∈ ws[k] →
        ∀ d, d ∈ depsOf m →
          (∃ (j : Nat) (hj : j < allWaves.length), j < base + k ∧ d ∈ allWaves[j]) ∨
          (d ∈ externalBase ∧ d ∉ scheduled)
  | [], _, _, k, hk, _, _, _, _ => nomatch hk
  | w :: ws, base, h, k, hk, m, hm, d, hd => by
    unfold checkAllWavesDeps at h
    cases h1 : checkWaveDeps scheduled externalBase depsOf allWaves base w with
    | error e => simp [Bind.bind, Except.bind, h1] at h
    | ok u =>
      cases u
      simp [Bind.bind, Except.bind, h1] at h
      cases k with
      | zero =>
        simpa using checkWaveDeps_ok scheduled externalBase depsOf allWaves base w h1 m hm d hd
      | succ k' =>
        have hk' : k' < ws.length := by simpa using hk
        have hres := checkAllWavesDeps_ok scheduled externalBase depsOf allWaves ws (base + 1) h k' hk' m (by simpa using hm) d hd
        have heq : base + 1 + k' = base + (k' + 1) := by omega
        simpa [heq] using hres

/-- Primary soundness theorem for the exact executable `validateWavePlan` function. -/
theorem validateWavePlan_sound
    (scheduled : List String)
    (depsOf : String → List String)
    (externalBase : List String)
    (waves : List (List String))
    (h : validateWavePlan scheduled depsOf externalBase waves = .ok ()) :
    ValidWavePlan scheduled depsOf externalBase waves := by
  unfold validateWavePlan at h
  cases h1 : findDuplicate scheduled with
  | some dup => simp [h1] at h
  | none =>
    simp [h1] at h
    cases h2 : findFirstIn scheduled externalBase with
    | some sh => simp [h2] at h
    | none =>
      simp [h2] at h
      cases h3 : findEmptyWaveIdx waves 0 with
      | some ei => simp [h3] at h
      | none =>
        simp [h3] at h
        cases h4 : findDuplicate waves.flatten with
        | some dup => simp [h4] at h
        | none =>
          simp [h4] at h
          cases h5 : findFirstNotIn waves.flatten scheduled with
          | some ex => simp [h5] at h
          | none =>
            simp [h5] at h
            cases h6 : findFirstNotIn scheduled waves.flatten with
            | some ms => simp [h6] at h
            | none =>
              simp [h6] at h
              refine {
                scheduled_nodup := findDuplicate_none_imp_nodup scheduled h1
                scheduled_disjoint_external := findFirstIn_none_imp_disjoint scheduled externalBase h2
                waves_nonempty := findEmptyWaveIdx_none_imp_nonempty waves 0 h3
                plan_nodup := findDuplicate_none_imp_nodup waves.flatten h4
                plan_subset_scheduled := findFirstNotIn_none_imp_subset waves.flatten scheduled h5
                scheduled_subset_plan := findFirstNotIn_none_imp_subset scheduled waves.flatten h6
                deps_ordered_or_external := fun i hi m hm d hd => by
                  have hres := checkAllWavesDeps_ok scheduled externalBase depsOf waves waves 0 h i hi m hm d hd
                  simpa using hres
              }

/-- Soundness theorem for `validateCompilationPlan` (including known-module identity check). -/
theorem validateCompilationPlan_sound
    (scheduled : List String)
    (depsOf : String → List String)
    (externalBase : List String)
    (isKnownModule : String → Bool)
    (waves : List (List String))
    (h : validateCompilationPlan scheduled depsOf externalBase isKnownModule waves = .ok ()) :
    ValidCompilationPlan scheduled depsOf externalBase isKnownModule waves := by
  unfold validateCompilationPlan at h
  cases hk : findFirstFailing isKnownModule scheduled with
  | some unk => simp [hk] at h
  | none =>
    simp [hk] at h
    exact {
      wavePlan := validateWavePlan_sound scheduled depsOf externalBase waves h
      all_scheduled_known := findFirstFailing_none_imp_all isKnownModule scheduled hk
    }

/-! ### Derived Corollaries of `ValidWavePlan` -/

theorem ValidWavePlan.inventory_iff
    {scheduled externalBase : List String} {depsOf : String → List String}
    {waves : List (List String)}
    (hv : ValidWavePlan scheduled depsOf externalBase waves) (m : String) :
    m ∈ waves.flatten ↔ m ∈ scheduled :=
  ⟨hv.plan_subset_scheduled m, hv.scheduled_subset_plan m⟩

theorem ValidWavePlan.inventory_perm
    {scheduled externalBase : List String} {depsOf : String → List String}
    {waves : List (List String)}
    (hv : ValidWavePlan scheduled depsOf externalBase waves) :
    waves.flatten.Perm scheduled :=
  (List.perm_ext_iff_of_nodup hv.plan_nodup hv.scheduled_nodup).mpr hv.inventory_iff

theorem ValidWavePlan.inventory_length
    {scheduled externalBase : List String} {depsOf : String → List String}
    {waves : List (List String)}
    (hv : ValidWavePlan scheduled depsOf externalBase waves) :
    waves.flatten.length = scheduled.length :=
  hv.inventory_perm.length_eq

private theorem nodup_flatten_unique_index :
    ∀ (waves : List (List String)),
      waves.flatten.Nodup →
      ∀ (i j : Nat) (hi : i < waves.length) (hj : j < waves.length) (m : String),
        m ∈ waves[i] → m ∈ waves[j] → i = j
  | [], _, _, _, hi, _, _, _, _ => nomatch hi
  | w :: ws, hnd, i, j, hi, hj, m, hmi, hmj => by
    rw [List.flatten_cons, List.nodup_append] at hnd
    rcases hnd with ⟨_, hwsNd, hdisj⟩
    cases i with
    | zero =>
      cases j with
      | zero => rfl
      | succ j' =>
        have hmw : m ∈ w := by simpa using hmi
        have hj' : j' < ws.length := by simpa using hj
        have hmj' : m ∈ ws[j']'hj' := by simpa using hmj
        have hmflat : m ∈ ws.flatten := List.mem_flatten.mpr ⟨ws[j']'hj', List.getElem_mem hj', hmj'⟩
        exact absurd rfl (hdisj m hmw m hmflat)
    | succ i' =>
      cases j with
      | zero =>
        have hmw : m ∈ w := by simpa using hmj
        have hi' : i' < ws.length := by simpa using hi
        have hmi' : m ∈ ws[i']'hi' := by simpa using hmi
        have hmflat : m ∈ ws.flatten := List.mem_flatten.mpr ⟨ws[i']'hi', List.getElem_mem hi', hmi'⟩
        exact absurd rfl (hdisj m hmw m hmflat)
      | succ j' =>
        have hi' : i' < ws.length := by simpa using hi
        have hj' : j' < ws.length := by simpa using hj
        have heq := nodup_flatten_unique_index ws hwsNd i' j' hi' hj' m (by simpa using hmi) (by simpa using hmj)
        exact congrArg Nat.succ heq

private theorem nodup_flatten_imp_each_nodup :
    ∀ (waves : List (List String)),
      waves.flatten.Nodup → ∀ w, w ∈ waves → w.Nodup
  | [], _, _, hw => nomatch hw
  | w :: ws, hnd, u, hu => by
    rw [List.flatten_cons, List.nodup_append] at hnd
    rcases List.mem_cons.mp hu with rfl | htl
    · exact hnd.1
    · exact nodup_flatten_imp_each_nodup ws hnd.2.1 u htl

/-- Every module appears in a unique wave index. -/
theorem ValidWavePlan.unique_wave_index
    {scheduled externalBase : List String} {depsOf : String → List String}
    {waves : List (List String)}
    (hv : ValidWavePlan scheduled depsOf externalBase waves)
    {i j : Nat} (hi : i < waves.length) (hj : j < waves.length)
    {m : String} (hmi : m ∈ waves[i]) (hmj : m ∈ waves[j]) :
    i = j :=
  nodup_flatten_unique_index waves hv.plan_nodup i j hi hj m hmi hmj

/-- Every individual wave is duplicate-free. -/
theorem ValidWavePlan.each_wave_nodup
    {scheduled externalBase : List String} {depsOf : String → List String}
    {waves : List (List String)}
    (hv : ValidWavePlan scheduled depsOf externalBase waves)
    {w : List String} (hw : w ∈ waves) :
    w.Nodup :=
  nodup_flatten_imp_each_nodup waves hv.plan_nodup w hw

/-- Every scheduled module resides in some wave index. -/
theorem ValidWavePlan.scheduled_has_wave
    {scheduled externalBase : List String} {depsOf : String → List String}
    {waves : List (List String)}
    (hv : ValidWavePlan scheduled depsOf externalBase waves)
    {m : String} (hm : m ∈ scheduled) :
    ∃ (i : Nat) (hi : i < waves.length), m ∈ waves[i] := by
  have hflat : m ∈ waves.flatten := hv.scheduled_subset_plan m hm
  rcases List.mem_flatten.mp hflat with ⟨w, hw, hmw⟩
  rcases List.getElem_of_mem hw with ⟨i, hi, rfl⟩
  exact ⟨i, hi, hmw⟩

/-- Any internal dependency of a module in wave `i` must reside in a strictly earlier wave `j < i`. -/
theorem ValidWavePlan.internal_dep_strictly_earlier
    {scheduled externalBase : List String} {depsOf : String → List String}
    {waves : List (List String)}
    (hv : ValidWavePlan scheduled depsOf externalBase waves)
    {i : Nat} (hi : i < waves.length) {m d : String}
    (hm : m ∈ waves[i]) (hd : d ∈ depsOf m) (hdSched : d ∈ scheduled) :
    ∃ (j : Nat) (hj : j < waves.length), j < i ∧ d ∈ waves[j] := by
  rcases hv.deps_ordered_or_external i hi m hm d hd with hInt | ⟨_, hNotSched⟩
  · exact hInt
  · exact absurd hdSched hNotSched

/-- Parallel wave independence: no module in wave `i` can depend on any module in the same wave `i`
    (including itself). -/
theorem ValidWavePlan.no_intra_wave_dependency
    {scheduled externalBase : List String} {depsOf : String → List String}
    {waves : List (List String)}
    (hv : ValidWavePlan scheduled depsOf externalBase waves)
    {i : Nat} (hi : i < waves.length) {m₁ m₂ : String}
    (hm₁ : m₁ ∈ waves[i]) (hm₂ : m₂ ∈ waves[i]) :
    m₂ ∉ depsOf m₁ := by
  intro hdep
  have hm₂Flat : m₂ ∈ waves.flatten := List.mem_flatten.mpr ⟨waves[i], List.getElem_mem hi, hm₂⟩
  have hm₂Sched : m₂ ∈ scheduled := hv.plan_subset_scheduled m₂ hm₂Flat
  rcases hv.internal_dep_strictly_earlier hi hm₁ hdep hm₂Sched with ⟨j, hj, hlt, hmj⟩
  have heq : j = i := hv.unique_wave_index hj hi hmj hm₂
  omega

/-- No scheduled module may depend on itself. -/
theorem ValidWavePlan.no_self_dependency
    {scheduled externalBase : List String} {depsOf : String → List String}
    {waves : List (List String)}
    (hv : ValidWavePlan scheduled depsOf externalBase waves)
    {m : String} (hm : m ∈ scheduled) :
    m ∉ depsOf m := by
  rcases hv.scheduled_has_wave hm with ⟨i, hi, hmi⟩
  exact hv.no_intra_wave_dependency hi hmi hmi

/-- Non-empty directed path (length ≥ 1) through scheduled internal dependencies. -/
inductive InternalDepPath (depsOf : String → List String) (scheduled : List String) :
    String → String → Prop where
  | single {a b : String} :
      a ∈ scheduled → b ∈ scheduled → b ∈ depsOf a →
      InternalDepPath depsOf scheduled a b
  | step {a b c : String} :
      a ∈ scheduled → b ∈ scheduled → b ∈ depsOf a →
      InternalDepPath depsOf scheduled b c →
      InternalDepPath depsOf scheduled a c

/-- Every internal dependency path strictly decreases the wave index. -/
theorem ValidWavePlan.path_wave_strict_lt
    {scheduled externalBase : List String} {depsOf : String → List String}
    {waves : List (List String)}
    (hv : ValidWavePlan scheduled depsOf externalBase waves)
    {a b : String} (hpath : InternalDepPath depsOf scheduled a b) :
    ∀ {i j : Nat} (hi : i < waves.length) (hj : j < waves.length),
      a ∈ waves[i] → b ∈ waves[j] → j < i := by
  induction hpath with
  | single _ hbSched hdep =>
    intro i j hi hj hai hbj
    rcases hv.internal_dep_strictly_earlier hi hai hdep hbSched with ⟨k, hk, hlt, hbk⟩
    have heq : k = j := hv.unique_wave_index hk hj hbk hbj
    omega
  | step _ hbSched hdep _ ih =>
    intro i j hi hj hai hcj
    rcases hv.internal_dep_strictly_earlier hi hai hdep hbSched with ⟨k, hk, hlt1, hbk⟩
    have hlt2 : j < k := ih hk hj hbk hcj
    omega

/-- Any admitted wave plan implies the internal dependency graph is strictly acyclic
    (no directed cycle of any length ≥ 1). -/
theorem ValidWavePlan.no_internal_cycle
    {scheduled externalBase : List String} {depsOf : String → List String}
    {waves : List (List String)}
    (hv : ValidWavePlan scheduled depsOf externalBase waves)
    (a : String) :
    ¬ InternalDepPath depsOf scheduled a a := by
  intro hcyc
  have haSched : a ∈ scheduled := by
    cases hcyc with
    | single ha _ _ => exact ha
    | step ha _ _ _ => exact ha
  rcases hv.scheduled_has_wave haSched with ⟨i, hi, hai⟩
  have hlt : i < i := hv.path_wave_strict_lt hcyc hi hi hai hai
  omega

/-- Every module placed in any wave of a valid compilation plan satisfies `isKnownModule`. -/
theorem ValidCompilationPlan.all_plan_modules_known
    {scheduled externalBase : List String} {depsOf : String → List String}
    {isKnownModule : String → Bool} {waves : List (List String)}
    (hc : ValidCompilationPlan scheduled depsOf externalBase isKnownModule waves)
    {m : String} (hm : m ∈ waves.flatten) :
    isKnownModule m = true :=
  hc.all_scheduled_known m (hc.wavePlan.plan_subset_scheduled m hm)

/-! ### Explicit Rejection Theorems (Contrapositives) -/

theorem validateWavePlan_rejects_cycle
    (scheduled externalBase : List String) (depsOf : String → List String)
    (waves : List (List String)) (a : String)
    (hcyc : InternalDepPath depsOf scheduled a a) :
    validateWavePlan scheduled depsOf externalBase waves ≠ .ok () := by
  intro hok
  exact (validateWavePlan_sound scheduled depsOf externalBase waves hok).no_internal_cycle a hcyc

theorem validateWavePlan_rejects_missing_dep
    (scheduled externalBase : List String) (depsOf : String → List String)
    (waves : List (List String)) (m d : String)
    (hm : m ∈ scheduled) (hd : d ∈ depsOf m)
    (hnotSched : d ∉ scheduled) (hnotExt : d ∉ externalBase) :
    validateWavePlan scheduled depsOf externalBase waves ≠ .ok () := by
  intro hok
  have hv := validateWavePlan_sound scheduled depsOf externalBase waves hok
  rcases hv.scheduled_has_wave hm with ⟨i, hi, hmi⟩
  rcases hv.deps_ordered_or_external i hi m hmi d hd with ⟨j, hj, _, hdj⟩ | ⟨hext, _⟩
  · have hflat : d ∈ waves.flatten := List.mem_flatten.mpr ⟨waves[j], List.getElem_mem hj, hdj⟩
    exact hnotSched (hv.plan_subset_scheduled d hflat)
  · exact hnotExt hext

theorem validateWavePlan_rejects_duplicate_in_plan
    (scheduled externalBase : List String) (depsOf : String → List String)
    (waves : List (List String)) (hdup : ¬ waves.flatten.Nodup) :
    validateWavePlan scheduled depsOf externalBase waves ≠ .ok () := by
  intro hok
  exact hdup (validateWavePlan_sound scheduled depsOf externalBase waves hok).plan_nodup

theorem validateWavePlan_rejects_empty_wave
    (scheduled externalBase : List String) (depsOf : String → List String)
    (waves : List (List String)) (hemp : [] ∈ waves) :
    validateWavePlan scheduled depsOf externalBase waves ≠ .ok () := by
  intro hok
  exact (validateWavePlan_sound scheduled depsOf externalBase waves hok).waves_nonempty [] hemp rfl

theorem validateWavePlan_rejects_external_shadow
    (scheduled externalBase : List String) (depsOf : String → List String)
    (waves : List (List String)) (m : String)
    (hm : m ∈ scheduled) (hext : m ∈ externalBase) :
    validateWavePlan scheduled depsOf externalBase waves ≠ .ok () := by
  intro hok
  exact (validateWavePlan_sound scheduled depsOf externalBase waves hok).scheduled_disjoint_external m hm hext

theorem validateCompilationPlan_rejects_unknown_module
    (scheduled externalBase : List String) (depsOf : String → List String)
    (isKnownModule : String → Bool) (waves : List (List String)) (m : String)
    (hm : m ∈ scheduled) (hunk : isKnownModule m = false) :
    validateCompilationPlan scheduled depsOf externalBase isKnownModule waves ≠ .ok () := by
  intro hok
  have hk := (validateCompilationPlan_sound scheduled depsOf externalBase isKnownModule waves hok).all_scheduled_known m hm
  rw [hunk] at hk
  exact Bool.noConfusion hk

/-! ## 4. Conservative Untrusted Kahn Wave Planner + Proved Validation Gate -/

/-- Untrusted conservative Kahn-style iterative wave peeling.
    Handles arbitrary input orders (does NOT assume `scheduled` is pre-sorted),
    disconnected graphs, diamonds, and external/base dependencies.
    Every output MUST pass `validateCompilationPlan` before subprocess launch. -/
def planDagWavesAux (scheduled externalBase : List String) (depsOf : String → List String) :
    Nat → List String → List String → List (List String) → List (List String)
  | 0, _, _, acc => acc.reverse
  | _ + 1, [], _, acc => acc.reverse
  | fuel + 1, remaining, placed, acc =>
    let isReady (m : String) : Bool :=
      (depsOf m).all fun d =>
        placed.contains d || (externalBase.contains d && !scheduled.contains d)
    let wave := remaining.filter isReady
    if wave.isEmpty then
      acc.reverse
    else
      let nextRemaining := remaining.filter fun m => !wave.contains m
      planDagWavesAux scheduled externalBase depsOf fuel nextRemaining (placed ++ wave) (wave :: acc)

def planDagWaves (scheduled : List String) (depsOf : String → List String)
    (externalBase : List String) : List (List String) :=
  planDagWavesAux scheduled externalBase depsOf scheduled.length scheduled [] []

/-- Diagnostic refinement called ONLY after `validateCompilationPlan` has already rejected
    the candidate plan. Never admits any plan. -/
private def findMissingDepInStalled
    (scheduled externalBase : List String) (depsOf : String → List String) :
    List String → Option (String × String)
  | [] => none
  | m :: ms =>
    match (depsOf m).find? (fun d => !scheduled.contains d && !externalBase.contains d) with
    | some d => some (m, d)
    | none => findMissingDepInStalled scheduled externalBase depsOf ms

private def diagnosePlannerFailure
    (scheduled externalBase : List String) (depsOf : String → List String)
    (candidate : List (List String)) (err : WavePlanError) : WavePlanError :=
  match err with
  | .missingScheduledModule _ =>
    let flat := candidate.flatten
    let stalled := scheduled.filter (fun m => !flat.contains m)
    match findMissingDepInStalled scheduled externalBase depsOf stalled with
    | some (m, d) => .missingDependency m d
    | none =>
      if stalled.isEmpty then err else .cycleDetected stalled
  | other => other

/-- Primary entry point called by `LakeportCli.Build.LeanCompile`:
    runs the untrusted planner `planDagWaves` and guards its output with the
    kernel-proved `validateCompilationPlan` before returning `.ok waves`. -/
def scheduleValidatedWaves
    (scheduled : Array String)
    (depsOf : String → Array String)
    (externalBase : Array String)
    (isKnownModule : String → Bool := fun _ => true) :
    Except WavePlanError (Array (Array String)) :=
  let schedList := scheduled.toList
  let extList := externalBase.toList
  let depsList : String → List String := fun m => (depsOf m).toList
  let candidate := planDagWaves schedList depsList extList
  match validateCompilationPlan schedList depsList extList isKnownModule candidate with
  | .ok () => .ok ((candidate.map List.toArray).toArray)
  | .error err => .error (diagnosePlannerFailure schedList extList depsList candidate err)

private theorem map_toArray_toList_id {α : Type u} :
    ∀ (xs : List (List α)), (xs.map List.toArray).map Array.toList = xs
  | [] => rfl
  | hd :: tl => by simp [map_toArray_toList_id tl]

/-- Soundness theorem directly over the exact `scheduleValidatedWaves` entry point
    called by `LeanCompile.stepCompileLean`. -/
theorem scheduleValidatedWaves_sound
    (scheduled : Array String)
    (depsOf : String → Array String)
    (externalBase : Array String)
    (isKnownModule : String → Bool)
    (waves : Array (Array String))
    (h : scheduleValidatedWaves scheduled depsOf externalBase isKnownModule = .ok waves) :
    ValidCompilationPlan
      scheduled.toList
      (fun m => (depsOf m).toList)
      externalBase.toList
      isKnownModule
      (waves.toList.map Array.toList) := by
  unfold scheduleValidatedWaves at h
  dsimp only at h
  generalize hcand : planDagWaves scheduled.toList (fun m => (depsOf m).toList) externalBase.toList = candidate at h
  cases hval : validateCompilationPlan scheduled.toList (fun m => (depsOf m).toList) externalBase.toList isKnownModule candidate with
  | error e =>
    simp [hval] at h
  | ok u =>
    cases u
    simp [hval] at h
    subst h
    have hmap : ((candidate.map List.toArray).toArray.toList.map Array.toList) = candidate := by
      rw [List.toList_toArray]
      exact map_toArray_toList_id candidate
    rw [hmap]
    exact validateCompilationPlan_sound scheduled.toList (fun m => (depsOf m).toList) externalBase.toList isKnownModule candidate hval

/-- Any internal dependency cycle is provably rejected by `scheduleValidatedWaves`. -/
theorem scheduleValidatedWaves_rejects_cycle
    (scheduled : Array String)
    (depsOf : String → Array String)
    (externalBase : Array String)
    (isKnownModule : String → Bool)
    (a : String)
    (hcyc : InternalDepPath (fun m => (depsOf m).toList) scheduled.toList a a)
    (waves : Array (Array String)) :
    scheduleValidatedWaves scheduled depsOf externalBase isKnownModule ≠ .ok waves := by
  intro hok
  exact (scheduleValidatedWaves_sound scheduled depsOf externalBase isKnownModule waves hok).wavePlan.no_internal_cycle a hcyc

/-- Any missing dependency (neither scheduled nor authorized external/base) is provably rejected
    by `scheduleValidatedWaves`. -/
theorem scheduleValidatedWaves_rejects_missing_dep
    (scheduled : Array String)
    (depsOf : String → Array String)
    (externalBase : Array String)
    (isKnownModule : String → Bool)
    (m d : String)
    (hm : m ∈ scheduled.toList) (hd : d ∈ (depsOf m).toList)
    (hnotSched : d ∉ scheduled.toList) (hnotExt : d ∉ externalBase.toList)
    (waves : Array (Array String)) :
    scheduleValidatedWaves scheduled depsOf externalBase isKnownModule ≠ .ok waves := by
  intro hok
  have hv := (scheduleValidatedWaves_sound scheduled depsOf externalBase isKnownModule waves hok).wavePlan
  rcases hv.scheduled_has_wave hm with ⟨i, hi, hmi⟩
  rcases hv.deps_ordered_or_external i hi m hmi d hd with ⟨j, hj, _, hdj⟩ | ⟨hext, _⟩
  · have hflat : d ∈ (waves.toList.map Array.toList).flatten :=
      List.mem_flatten.mpr ⟨(waves.toList.map Array.toList)[j], List.getElem_mem hj, hdj⟩
    exact hnotSched (hv.plan_subset_scheduled d hflat)
  · exact hnotExt hext

/-- Any stale/unknown module identity in `scheduled` is provably rejected by `scheduleValidatedWaves`. -/
theorem scheduleValidatedWaves_rejects_unknown_module
    (scheduled : Array String)
    (depsOf : String → Array String)
    (externalBase : Array String)
    (isKnownModule : String → Bool)
    (m : String) (hm : m ∈ scheduled.toList) (hunk : isKnownModule m = false)
    (waves : Array (Array String)) :
    scheduleValidatedWaves scheduled depsOf externalBase isKnownModule ≠ .ok waves := by
  intro hok
  have hk := (scheduleValidatedWaves_sound scheduled depsOf externalBase isKnownModule waves hok).all_scheduled_known m hm
  rw [hunk] at hk
  exact Bool.noConfusion hk

end LakeportCli.Build.LeanScheduler
