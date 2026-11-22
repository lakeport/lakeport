import Lakeport.Core.View

namespace Lakeport

structure Epoch where
  owner : Nat
  lifetime : Nat
  reload : Nat
  deriving Repr, DecidableEq

structure Ticket where
  epoch : Epoch
  request : Nat
  deriving Repr, DecidableEq

def admitEpoch (current incoming : Epoch) : Bool := incoming == current
def admitTicket (current incoming : Ticket) (pending : Bool) : Bool :=
  incoming == current && pending

theorem admit_epoch_exact (current incoming : Epoch) :
    admitEpoch current incoming = true ↔ incoming = current := by
  simp [admitEpoch]

theorem admit_ticket_exact (current incoming : Ticket) (pending : Bool) :
    admitTicket current incoming pending = true ↔ incoming = current ∧ pending = true := by
  simp [admitTicket]

@[simp] theorem stale_epoch_denied (current incoming : Epoch)
    (h : incoming ≠ current) : admitEpoch current incoming = false := by
  simp [admitEpoch, h]

@[simp] theorem stale_ticket_denied (current incoming : Ticket) (pending : Bool)
    (h : incoming ≠ current) : admitTicket current incoming pending = false := by
  simp [admitTicket, h]

structure Prepared (S C : Type) where
  state : S
  commands : List C
  deriving Repr

structure Output (S C Error : Type) where
  state : S
  commands : List C
  rejected : Option Error
  deriving Repr

def commit (old : S) : Except Error (Prepared S C) → Output S C Error
  | .error err => ⟨old, [], some err⟩
  | .ok p => ⟨p.state, p.commands, none⟩

@[simp] theorem commit_rejected (old : S) (err : Error) :
    commit (C := C) old (.error err) = ⟨old, [], some err⟩ := rfl

theorem commit_rejected_atomic (old : S) (result : Except Error (Prepared S C))
    (h : (commit old result).rejected ≠ none) :
    (commit old result).state = old ∧ (commit old result).commands = [] := by
  cases result with
  | error err => simp [commit]
  | ok p => simp [commit] at h

/-- Admission and view validation occur before publication of state or commands. -/
def publishChecked (view : S → ViewApi.View E F) (invalid : Error)
    (old : S) : Except Error (Prepared S C) → Output S C Error
  | .error err => ⟨old, [], some err⟩
  | .ok p => if (view p.state).valid then ⟨p.state, p.commands, none⟩
             else ⟨old, [], some invalid⟩

theorem publish_checked_commit_equiv (view : S → ViewApi.View E F)
    (invalid : Error) (old : S) (result : Except Error (Prepared S C)) :
    publishChecked view invalid old result =
      (let out := commit old result
       match out.rejected with
       | some _ => out
       | none => if (view out.state).valid then out else ⟨old, [], some invalid⟩) := by
  cases result <;> rfl

theorem publish_preparation_rejected (view : S → ViewApi.View E F)
    (invalid err : Error) (old : S) :
    publishChecked (C := C) view invalid old (.error err) =
      ⟨old, [], some err⟩ := rfl

theorem publish_rejected_atomic (view : S → ViewApi.View E F)
    (invalid : Error) (old : S) (result : Except Error (Prepared S C))
    (h : (publishChecked view invalid old result).rejected ≠ none) :
    (publishChecked view invalid old result).state = old ∧
    (publishChecked view invalid old result).commands = [] := by
  cases result with
  | error err => simp [publishChecked]
  | ok p =>
    by_cases hv : (view p.state).valid = true
    · simp [publishChecked, hv] at h
    · simp [publishChecked, hv]

theorem publish_accepted_valid (view : S → ViewApi.View E F)
    (invalid : Error) (old : S) (result : Except Error (Prepared S C))
    (h : (publishChecked view invalid old result).rejected = none) :
    (view (publishChecked view invalid old result).state).valid = true := by
  cases result with
  | error err => simp [publishChecked] at h
  | ok p =>
    by_cases hv : (view p.state).valid = true
    · simp [publishChecked, hv]
    · simp [publishChecked, hv] at h

theorem publish_accepted_exact_tree (view : S → ViewApi.View E F)
    (invalid : Error) (old : S) (result : Except Error (Prepared S C))
    (h : (publishChecked view invalid old result).rejected = none) :
    ∃ c : ViewApi.CheckedView E F,
      ViewApi.checkView (view (publishChecked view invalid old result).state) = some c ∧
      c.tree = view (publishChecked view invalid old result).state := by
  let hv := publish_accepted_valid view invalid old result h
  refine ⟨⟨_, hv⟩, ?_, rfl⟩
  simp [ViewApi.checkView, hv]

/-- The supplied typed decoder determines success/error; this helper adds only atomic failure. -/
def receiveDecoded (decode : Wire → Except DecodeError Event)
    (handle : S → Event → Output S C Error) (old : S) (wire : Wire) :
    Output S C (Sum DecodeError Error) :=
  match decode wire with
  | .error err => ⟨old, [], some (.inl err)⟩
  | .ok e =>
    let out := handle old e
    ⟨out.state, out.commands, out.rejected.map Sum.inr⟩

theorem decode_rejection_atomic (decode : Wire → Except DecodeError Event)
    (handle : S → Event → Output S C Error) (old : S) (wire : Wire)
    (err : DecodeError) (h : decode wire = .error err) :
    receiveDecoded decode handle old wire = ⟨old, [], some (.inl err)⟩ := by
  simp [receiveDecoded, h]

end Lakeport
