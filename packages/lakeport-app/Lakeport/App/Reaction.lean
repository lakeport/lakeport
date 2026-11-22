import Lakeport.App.TxnM
namespace Lakeport.App
open Signals
/-- One authority: every signature declared by Schema has a static body here.
    This registry is executable code and is never retained in Staged. -/
structure ReactionRegistry (s : Schema) where
  body : (id : Nat) → (signature : ReactionSig) → s.reactions id = some signature →
    Val s.declarations signature.parameter → Val s.declarations signature.target →
    Val s.declarations signature.target → TxnM s Unit
inductive ReactionError where
  | unknown | unknownCode | parameter | attempted | seen
  deriving Repr, DecidableEq

def reactionTxn (s : Schema) (registry : ReactionRegistry s) (decl : SubDecl)
    (attempted seen : Term) : Except ReactionError (TxnM s Unit) :=
  match known : s.reactions decl.reaction with
  | none => .error .unknown
  | some signature =>
   if refsKnown s.declarations signature.parameter && refsKnown s.declarations signature.target then
    if parameter : WT s.declarations signature.parameter decl.parameter then
      if previous : WT s.declarations signature.target attempted then
        if current : WT s.declarations signature.target seen then
          .ok (registry.body decl.reaction signature known ⟨decl.parameter, parameter⟩
            ⟨attempted, previous⟩ ⟨seen, current⟩)
        else .error .seen
      else .error .attempted
    else .error .parameter
   else .error .unknownCode

def ReactionActivates (s : Schema) (registry : ReactionRegistry s) (decl : SubDecl)
    (attempted seen : Term) (program : TxnM s Unit) : Prop :=
  ∃ signature, ∃ known : s.reactions decl.reaction = some signature,
    refsKnown s.declarations signature.parameter = true ∧
    refsKnown s.declarations signature.target = true ∧
    ∃ parameter : WT s.declarations signature.parameter decl.parameter,
    ∃ previous : WT s.declarations signature.target attempted,
    ∃ current : WT s.declarations signature.target seen,
      program = registry.body decl.reaction signature known ⟨decl.parameter, parameter⟩
        ⟨attempted, previous⟩ ⟨seen, current⟩

theorem reactionTxn_sound (s : Schema) (registry : ReactionRegistry s) (decl : SubDecl)
    (attempted seen : Term) (program : TxnM s Unit)
    (done : reactionTxn s registry decl attempted seen = .ok program) :
    ReactionActivates s registry decl attempted seen program := by
  unfold reactionTxn at done
  split at done
  · contradiction
  · rename_i signature known
    split at done
    · rename_i schemaKnown
      have codes : refsKnown s.declarations signature.parameter = true ∧
          refsKnown s.declarations signature.target = true := by
        simpa only [Bool.and_eq_true] using schemaKnown
      split at done
      · rename_i parameter
        split at done
        · rename_i previous
          split at done
          · rename_i current
            cases done
            exact ⟨signature, known, codes.1, codes.2, parameter, previous, current, rfl⟩
          · contradiction
        · contradiction
      · contradiction
    · contradiction
end Lakeport.App
