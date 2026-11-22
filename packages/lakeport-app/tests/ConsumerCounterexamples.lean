import AppLifetime
import SignalConsumers
namespace ConsumerCounterexamples
open Lakeport Lakeport.App Lakeport.Signals ViewApi ReactiveApp

/-- Exact Live body after replacing full issued-membership with index-only
    membership. Other identity coordinates and disposal test stay unchanged. -/
def indexOnlyLive (table : IdentityTable []) (h : RawHandle) : Prop :=
  h.graphEpoch = table.authority.graphEpoch ∧
  h.moduleEpoch = table.authority.moduleEpoch ∧
  h.namespaceId = table.authority.namespaceId ∧
  table.authority.issued.any (fun candidate => candidate.index == h.index) = true ∧
  h ∉ table.authority.disposed

instance (table : IdentityTable []) (h : RawHandle) : Decidable (indexOnlyLive table h) := by
  unfold indexOnlyLive
  infer_instance

def sameIndexStale : RawHandle := {countHandle.val with generation := 1}
theorem index_only_false_identity : indexOnlyLive table sameIndexStale ∧ ¬ Live table sameIndexStale := by decide

def index_only_counterexample : Bool :=
  decide (indexOnlyLive table sameIndexStale) && !decide (Live table sameIndexStale)

def rowOne : RawHandle := ⟨0,0,7,9,12,0,.prod .nat .string⟩
def removed : AppSlice.State := (AppSlice.send AppSlice.initial (.rows (.remove 1))).state
/-- Exact stable-epoch reconcile RHS after the omitted-disposal mutation. -/
def omittedDisposalTable : IdentityTable [] := addRows removed.rows table
def correctDisposalTable : IdentityTable [] := addRows removed.rows (retireMissing removed table)
theorem omitted_disposal_keeps_removed_owner :
    Live omittedDisposalTable rowOne ∧ ¬ Live correctDisposalTable rowOne := by decide

def omitted_disposal_counterexample : Bool :=
  decide (Live omittedDisposalTable rowOne) && !decide (Live correctDisposalTable rowOne)

def omitted_projection_rejected : Bool :=
  (checkProjection schema (encoded schema removed omittedDisposalTable)).toOption.isNone

/-- Two distinct TxnM read bodies share the transaction budget. This challenges
    resetting the caller budget at each TxnM.read, in addition to the existing
    two-target-in-one-ReadM test. -/
def sequentialDiamond : TxnM SignalConsumers.schema (Nat × Nat) :=
  .read (SignalConsumers.readNat 22) (fun a =>
    .read (SignalConsumers.readNat 22) (fun b => .pure (a,b)))
def sequential_budget_fails : Bool :=
  (run SignalConsumers.schema 8 sequentialDiamond (SignalConsumers.scratch 15)).toOption.isNone

def zeroBudgetPureRead : TxnM SignalConsumers.schema Unit := .read (.pure ()) .pure
/-- Independent literal bound check for the actual production evaluator. -/
def zero_budget_no_mint : Bool :=
  (run SignalConsumers.schema 8 zeroBudgetPureRead (SignalConsumers.scratch 0)).toOption.any
    (fun result => result.2.remaining == 0)

/-- Exact changed runBody call of the depth-reset mutant, instantiated at a
    pure read body. No recursion or proof-removal transformation is used. -/
def resetDepthRhs : Res Unit 8 :=
  runBody (fun stack h budget => valAt (graphOf SignalConsumers.schema SignalConsumers.initial.canonical)
      SignalConsumers.registry 8 stack h budget) [] (.pure ()) 8

theorem reset_depth_mints_budget :
    resetDepthRhs = .done (.ok ()) [] [] 8 (Nat.le_refl 8) ∧ ¬ 8 ≤ 0 := by
  constructor
  · simp [resetDepthRhs,runBody]
  · decide

def reset_depth_counterexample : Bool :=
  match resetDepthRhs with
  | .done (.ok ()) [] [] remaining _ => remaining == 8 && !(remaining ≤ 0)
  | _ => false


/-- Full TxnM.read branch instantiated by zeroBudgetPureRead. The sole changed
    expression is the caller budget 8 (depth) instead of scratch.remaining=0.
    Its continuation is the original production run on TxnM.pure. -/
def resetReadStep : Except TxnFault (Unit × Scratch SignalConsumers.schema) :=
  let scratch := SignalConsumers.scratch 0
  match resetDepthRhs with
  | .outOfFuel => .error ⟨.fuel,scratch.step,none,[]⟩
  | .done (.fault error) _ _ _ _ =>
      .error ⟨.semantic,scratch.step,some (faultHandle error),scratch.state.canonical.table.authority.issued⟩
  | .done (.ok value) _ _ remaining _ =>
      run SignalConsumers.schema 8 (.pure value) {scratch with remaining := remaining,step := scratch.step+1}

theorem full_read_reset_counterexample :
    (run SignalConsumers.schema 8 zeroBudgetPureRead (SignalConsumers.scratch 0)).toOption.map
      (fun result => result.2.remaining) = some 0 ∧
    resetReadStep.toOption.map (fun result => result.2.remaining) = some 8 ∧ ¬8 ≤ 0 := by
  constructor
  · simp [run,zeroBudgetPureRead,runBody,Except.toOption,SignalConsumers.scratch]
  · constructor
    · simp [resetReadStep,resetDepthRhs,runBody,run,Except.toOption]
    · decide

def full_read_reset_counterexample_check : Bool :=
  zero_budget_no_mint && resetReadStep.toOption.any (fun result => result.2.remaining == 8)
end ConsumerCounterexamples
