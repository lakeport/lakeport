import LakeportSession.Supervisor.DriverRequestProofs
import LakeportSession.Supervisor.DriverPublication
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem call_mem_extracted (directives : List Directive) (token : Token) :
    token ∈ Calls.emittedCalls directives ↔ .call token ∈ directives := by
  induction directives with
  | nil => simp [Calls.emittedCalls]
  | cons directive rest ih =>
    unfold Calls.emittedCalls at ih ⊢
    cases directive <;> simp only [List.filterMap_cons,List.mem_cons,Directive.call.injEq,reduceCtorEq,ih,false_or]

theorem finish_call_normal (s : Supervisor.State) (proposal : Supervisor.Result) (nonce : Nat) (token : Token)
    (emitted : .call token ∈ (finishCore s proposal nonce).directives) :
    (proposal.error.isSome && proposal.error != some .appContractFault) ≠ true ∧
      admitProposal s proposal = withRetirements s proposal := by
  have extracted := (call_mem_extracted _ token).mpr emitted
  unfold finishCore at extracted
  dsimp only at extracted
  split at extracted
  · cases extracted
  · rename_i ordinary
    refine ⟨ordinary,?_⟩
    simp only [Calls.calls_append,Calls.ordinary_calls,Calls.journal_no_calls,List.append_nil] at extracted
    unfold admitProposal at extracted ⊢
    dsimp only at extracted ⊢
    split
    · rfl
    · rename_i denied
      simp only [ite_eq_right denied,Calls.finalized_calls,Calls.target_fault_no_calls] at extracted
      cases extracted

theorem finish_call_state (s : Supervisor.State) (proposal : Supervisor.Result) (nonce : Nat) (token : Token)
    (emitted : .call token ∈ (finishCore s proposal nonce).directives) :
    (finishCore s proposal nonce).state =
      {(withRetirements s proposal).state with broker := LakeportSession.run s.broker proposal.actions} := by
  have normal := finish_call_normal s proposal nonce token emitted
  simp only [finishCore,ite_eq_right normal.1,normal.2]
  rfl

end LakeportSession.Supervisor.Driver
