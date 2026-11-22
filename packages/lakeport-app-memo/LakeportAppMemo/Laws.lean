import LakeportAppMemo.Named
import Lakeport.App.Gates
namespace Lakeport.AppMemo
open App Signals Memo.Bounded
variable {s : Schema} {limits : Limits} {plan : RuntimePlan s}

theorem external_report_transfer (old : OptimizedState limits plan) (accept : Bool) (program : TxnM s Unit)
    (fuel : Nat) (property : Report plan → Prop)
    (reference : property (stepExternal s plan old.aggregate accept program fuel)) :
    property (eraseReport (ostepExternal limits s plan old accept program fuel)) := by
  rw [ostepExternal_exact]
  exact reference

theorem queued_report_transfer (old : OptimizedState limits plan) (accept : Bool) (fuel : Nat)
    (property : Report plan → Prop) (reference : property (runQueued s plan old.aggregate accept fuel)) :
    property (eraseReport (orunQueued limits s plan old accept fuel)) := by
  rw [orunQueued_exact]
  exact reference

theorem external_noninterference (old : Aggregate plan) (a b : VCache limits s old.staged.canonical)
    (accept : Bool) (program : TxnM s Unit) (fuel : Nat) :
    eraseReport (ostepExternal limits s plan ⟨old, a⟩ accept program fuel) =
      eraseReport (ostepExternal limits s plan ⟨old, b⟩ accept program fuel) :=
  (ostepExternal_exact limits s plan ⟨old, a⟩ accept program fuel).trans
    (ostepExternal_exact limits s plan ⟨old, b⟩ accept program fuel).symm

theorem queued_noninterference (old : Aggregate plan) (a b : VCache limits s old.staged.canonical)
    (accept : Bool) (fuel : Nat) :
    eraseReport (orunQueued limits s plan ⟨old, a⟩ accept fuel) =
      eraseReport (orunQueued limits s plan ⟨old, b⟩ accept fuel) :=
  (orunQueued_exact limits s plan ⟨old, a⟩ accept fuel).trans
    (orunQueued_exact limits s plan ⟨old, b⟩ accept fuel).symm

theorem external_drop_sound (old : OptimizedState limits plan) (accept : Bool) (program : TxnM s Unit) (fuel : Nat) :
    eraseReport (ostepExternal limits s plan ⟨old.aggregate, VCache.empty limits s old.aggregate.staged.canonical⟩ accept program fuel) =
      eraseReport (ostepExternal limits s plan old accept program fuel) :=
  external_noninterference old.aggregate _ _ accept program fuel

theorem queued_drop_sound (old : OptimizedState limits plan) (accept : Bool) (fuel : Nat) :
    eraseReport (orunQueued limits s plan ⟨old.aggregate, VCache.empty limits s old.aggregate.staged.canonical⟩ accept fuel) =
      eraseReport (orunQueued limits s plan old accept fuel) :=
  queued_noninterference old.aggregate _ _ accept fuel

theorem optimized_commit_once (old : OptimizedState limits plan) (proposal : OProposal limits s plan old.aggregate) (work : Work) :
    (oapplyHost old true ⟨.prepared proposal, work⟩).state.aggregate.commitId.value = old.aggregate.commitId.value + 1 := by
  have reference := accepted_commit_once old.aggregate proposal.proposal
  have eq := congrArg (fun report : Report plan => report.state.commitId.value)
    (oapplyHost_exact old true ⟨.prepared proposal, work⟩)
  exact eq.trans reference

theorem optimized_publication_phase (old : OptimizedState limits plan) (proposal : OProposal limits s plan old.aggregate) (work : Work) :
    (eraseReport (oapplyHost old true ⟨.prepared proposal, work⟩)).publicationTrace =
      [.snapshot proposal.proposal.prepared.state.commitId, .observationPhase proposal.proposal.prepared.state.commitId] := by
  rw [oapplyHost_exact]
  exact one_publication_phase s plan old.aggregate proposal.proposal

theorem optimized_host_reject_no_publication (old : OptimizedState limits plan) (proposal : OProposal limits s plan old.aggregate) (work : Work) :
    (eraseReport (oapplyHost old false ⟨.prepared proposal, work⟩)).publicationTrace = [] := by
  rw [oapplyHost_exact]
  exact host_reject_no_publication s plan old.aggregate proposal.proposal

theorem queued_admin_cache (old : OptimizedState limits plan) (accept : Bool) (fuel : Nat)
    (admin : (orunQueued limits s plan old accept fuel).disposition = .adminConsumed ∨
      (orunQueued limits s plan old accept fuel).disposition = .skipped) :
    (orunQueued limits s plan old accept fuel).state.cache.entries = old.cache.entries := by
  unfold orunQueued oprepareQueued oapplyHost at *
  dsimp only at *
  cases core : (oprepareQueuedCore limits s plan old fuel).decision with
  | idle notReady =>
    simp only [core]
    cases stopped : old.aggregate.terminal || !old.aggregate.enabled <;> rfl
  | prepared proposal queued retained =>
    simp only [core] at *
    cases accept with
    | false => simp_all
    | true =>
      simp only [Bool.true_eq, ↓reduceIte] at *
      apply retained
      cases kind : proposal.proposal.kind <;> simp_all [acceptedDisposition]
end Lakeport.AppMemo
