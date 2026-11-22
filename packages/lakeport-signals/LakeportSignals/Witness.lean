import LakeportSignals.Handles
namespace Lakeport.Signals.Witness
open Lakeport.Signals
inductive Tree where
  | leaf (n : Nat)
  | branch (left right : Tree)
  deriving Repr, DecidableEq

def treeDecls : DataDecls := [⟨7, [[.nat], [.named 7, .named 7]]⟩]
def treeCode : DataCode := .named 7

def Tree.toTerm : Tree → Term
  | .leaf n => .ctor 7 0 (.cons (.nat n) .nil)
  | .branch l r => .ctor 7 1 (.cons l.toTerm (.cons r.toTerm .nil))

def Tree.ofTerm : Term → Option Tree
  | .ctor 7 0 (.cons (.nat n) .nil) => some (.leaf n)
  | .ctor 7 1 (.cons l (.cons r .nil)) => do return .branch (← ofTerm l) (← ofTerm r)
  | _ => none
termination_by t => sizeOf t

theorem Tree.roundtrip (t : Tree) : ofTerm t.toTerm = some t := by
  induction t with
  | leaf n => simp [toTerm, ofTerm]
  | branch l r hl hr => simp [toTerm, ofTerm, hl, hr]

theorem Tree.wellTyped (t : Tree) : WT treeDecls treeCode t.toTerm := by
  induction t with
  | leaf n => exact .ctor (by decide) (.cons .nat .nil)
  | branch l r hl hr => exact .ctor (by decide) (.cons hl (.cons hr .nil))

def treeRepr : UserTypeRepr treeDecls Tree treeCode :=
  ⟨Tree.toTerm, Tree.ofTerm, Tree.roundtrip, Tree.wellTyped⟩
end Lakeport.Signals.Witness
