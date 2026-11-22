import App
namespace AuthoringTrial
structure RowTicket where
  epoch : AppSlice.Epoch
  key : Nat
  serial : Nat
  deriving Repr, DecidableEq
structure State where
  base : AppSlice.State
  serial : Nat
  pending : List RowTicket
  answers : List (Nat × Nat)
  deriving Repr
inductive Action where
  | base (action : AppSlice.Action)
  | add (label : String)
  | remove (key : Nat)
  | request (key : Nat)
  | reply (ticket : RowTicket) (value : Nat)
  deriving Repr
structure Event where
  epoch : AppSlice.Epoch
  action : Action
  deriving Repr
inductive Error where
  | base (error : AppSlice.Error)
  | missingRow | staleReply | viewInvalid
  deriving Repr, DecidableEq
inductive Command where
  | base (command : AppSlice.Command)
  | fetch (ticket : RowTicket) (query : String)
  deriving Repr, DecidableEq
abbrev Output := Lakeport.Output State Command Error
end AuthoringTrial
