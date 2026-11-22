import Lakeport.App.Identity
namespace Lakeport.App
open Signals
abbrev SubId := Nat
/-- Epoch-bound, nondurable key. Reload reconstructs it from a logical owner/slot. -/
structure SubKey where
  owner : RawHandle
  slot : Nat
  deriving Repr, DecidableEq
structure ReactionSig where
  parameter : DataCode
  target : DataCode
  deriving Repr, DecidableEq
structure SubDecl where
  key : SubKey
  target : RawHandle
  reaction : Nat
  parameter : Term
  deriving Repr, DecidableEq
structure SubRecord where
  id : SubId
  declaration : SubDecl
  deriving Repr, DecidableEq
structure SubTable where
  next : SubId := 0
  records : List SubRecord := []
  deriving Repr, DecidableEq

def Bound (table : IdentityTable ds) (h : RawHandle) : Prop := h ∈ table.bindings.map Binding.handle
instance (table : IdentityTable ds) (h : RawHandle) : Decidable (Bound table h) := inferInstanceAs (Decidable (_ ∈ _))

def DeclOK (table : IdentityTable ds) (signatures : Nat → Option ReactionSig) (decl : SubDecl) : Prop :=
  Live table decl.key.owner ∧ Bound table decl.key.owner ∧
  Live table decl.target ∧ Bound table decl.target ∧
  match signatures decl.reaction with
  | none => False
  | some signature => refsKnown ds signature.parameter = true ∧ refsKnown ds signature.target = true ∧
      decl.target.outputCode = signature.target ∧ WT ds signature.parameter decl.parameter
instance (table : IdentityTable ds) (signatures : Nat → Option ReactionSig) (decl : SubDecl) :
    Decidable (DeclOK table signatures decl) := by
  unfold DeclOK
  cases signatures decl.reaction <;> dsimp <;> infer_instance

def DeclFrame (a b : IdentityTable ds) (decl : SubDecl) : Prop :=
  (Live a decl.key.owner ↔ Live b decl.key.owner) ∧
  (Bound a decl.key.owner ↔ Bound b decl.key.owner) ∧
  (Live a decl.target ↔ Live b decl.target) ∧
  (Bound a decl.target ↔ Bound b decl.target)
theorem declaration_frame (a b : IdentityTable ds) (signatures : Nat → Option ReactionSig) (decl : SubDecl)
    (frame : DeclFrame a b decl) : DeclOK a signatures decl ↔ DeclOK b signatures decl := by
  simp only [DeclOK, frame.1, frame.2.1, frame.2.2.1, frame.2.2.2]

/-- Ascending nonreused incarnation IDs; logical keys and retained declarations are unique. -/
def SubsWF (table : IdentityTable ds) (signatures : Nat → Option ReactionSig) (maximum : Nat)
    (subs : SubTable) : Prop :=
  (∀ record ∈ subs.records, record.id < subs.next) ∧
  subs.records.Pairwise (fun a b => a.id < b.id) ∧
  (subs.records.map (fun record => record.declaration.key)).Nodup ∧
  (∀ record ∈ subs.records, DeclOK table signatures record.declaration) ∧
  subs.records.length ≤ maximum
instance (table : IdentityTable ds) (signatures : Nat → Option ReactionSig) (maximum : Nat) (subs : SubTable) :
    Decidable (SubsWF table signatures maximum subs) := by
  unfold SubsWF
  infer_instance

def SubsExtends (old next : SubTable) : Prop :=
  old.next ≤ next.next ∧ ∀ record ∈ next.records, record.id < old.next → record ∈ old.records
instance (old next : SubTable) : Decidable (SubsExtends old next) := by
  unfold SubsExtends
  infer_instance

theorem subs_extends_refl (subs : SubTable) : SubsExtends subs subs :=
  ⟨Nat.le_refl _, fun _ member _ => member⟩
theorem subs_extends_trans (a b c : SubTable) (ab : SubsExtends a b) (bc : SubsExtends b c) :
    SubsExtends a c := by
  refine ⟨Nat.le_trans ab.1 bc.1, ?_⟩
  intro record member old
  exact ab.2 record (bc.2 record member (Nat.lt_of_lt_of_le old ab.1)) old

def prune (table : IdentityTable ds) (signatures : Nat → Option ReactionSig) (subs : SubTable) : SubTable :=
  {subs with records := subs.records.filter (fun record => decide (DeclOK table signatures record.declaration))}
theorem prune_members (table : IdentityTable ds) (signatures : Nat → Option ReactionSig) (subs : SubTable)
    (record : SubRecord) : record ∈ (prune table signatures subs).records ↔
      record ∈ subs.records ∧ DeclOK table signatures record.declaration := by
  simp [prune]
theorem prune_extends (table : IdentityTable ds) (signatures : Nat → Option ReactionSig) (subs : SubTable) :
    SubsExtends subs (prune table signatures subs) :=
  ⟨Nat.le_refl _, fun _ member _ => (List.mem_filter.mp member).1⟩

theorem prune_dead_owner (table : IdentityTable ds) (signatures : Nat → Option ReactionSig)
    (subs : SubTable) (record : SubRecord) (dead : ¬ Live table record.declaration.key.owner) :
    record ∉ (prune table signatures subs).records := by
  intro member
  exact dead ((prune_members table signatures subs record).mp member).2.1

theorem prune_dead_target (table : IdentityTable ds) (signatures : Nat → Option ReactionSig)
    (subs : SubTable) (record : SubRecord) (dead : ¬ Live table record.declaration.target) :
    record ∉ (prune table signatures subs).records := by
  intro member
  exact dead ((prune_members table signatures subs record).mp member).2.2.2.1

def unsubscribe (subs : SubTable) (key : SubKey) : SubTable :=
  {subs with records := subs.records.filter (fun record => record.declaration.key != key)}
theorem unsubscribe_extends (subs : SubTable) (key : SubKey) : SubsExtends subs (unsubscribe subs key) :=
  ⟨Nat.le_refl _, fun _ member _ => (List.mem_filter.mp member).1⟩
theorem unsubscribe_members (subs : SubTable) (key : SubKey) (record : SubRecord) :
    record ∈ (unsubscribe subs key).records ↔ record ∈ subs.records ∧ record.declaration.key ≠ key := by
  simp [unsubscribe]

abbrev DeclarationError := DeclarationDiagnostic

def checkDecl (table : IdentityTable ds) (signatures : Nat → Option ReactionSig) (decl : SubDecl) :
    Except DeclarationError Unit :=
  if ¬ Live table decl.key.owner then .error .deadOwner
  else if ¬ Bound table decl.key.owner then .error .unboundOwner
  else if ¬ Live table decl.target then .error .deadTarget
  else if ¬ Bound table decl.target then .error .unboundTarget
  else match signatures decl.reaction with
    | none => .error .unknownReaction
    | some signature =>
      if refsKnown ds signature.parameter && refsKnown ds signature.target then
       if decl.target.outputCode ≠ signature.target then .error .targetCode
       else if WT ds signature.parameter decl.parameter then .ok () else .error .parameter
      else .error .unknownCode

theorem checkDecl_ok_iff (table : IdentityTable ds) (signatures : Nat → Option ReactionSig) (decl : SubDecl) :
    checkDecl table signatures decl = .ok () ↔ DeclOK table signatures decl := by
  unfold checkDecl DeclOK
  by_cases owner : Live table decl.key.owner
  · by_cases ownerBound : Bound table decl.key.owner
    · by_cases target : Live table decl.target
      · by_cases targetBound : Bound table decl.target
        · cases hs : signatures decl.reaction <;> simp_all
          repeat' split <;> simp_all
        · simp [owner, ownerBound, target, targetBound]
      · simp [owner, ownerBound, target]
    · simp [owner, ownerBound]
  · simp [owner]

def checkSubs (table : IdentityTable ds) (signatures : Nat → Option ReactionSig) (maximum : Nat)
    (old next : SubTable) : Except DeclarationError SubTable :=
  if SubsWF table signatures maximum next ∧ SubsExtends old next then .ok next else .error .invariant

theorem checkSubs_sound (table : IdentityTable ds) (signatures : Nat → Option ReactionSig) (maximum : Nat)
    (old candidate next : SubTable) (done : checkSubs table signatures maximum old candidate = .ok next) :
    SubsWF table signatures maximum next ∧ SubsExtends old next := by
  unfold checkSubs at done
  split at done
  · cases done; assumption
  · contradiction

/-- Identical registration is idempotent. Changed declarations replace at a fresh
    incarnation; removal followed by registration also allocates freshly. -/
def rawSubscribe (table : IdentityTable ds) (signatures : Nat → Option ReactionSig) (maximum : Nat)
    (subs : SubTable) (decl : SubDecl) : Except DeclarationError SubTable :=
  match checkDecl table signatures decl with
  | .ok _ =>
    if (subs.records.find? (fun record => record.declaration.key == decl.key)).map SubRecord.declaration = some decl then
      .ok subs
    else
      let removed := unsubscribe subs decl.key
      if removed.records.length < maximum then
        .ok ⟨subs.next + 1, removed.records ++ [⟨subs.next, decl⟩]⟩
      else .error .capacity
  | .error error => .error error

def subscribe (table : IdentityTable ds) (signatures : Nat → Option ReactionSig) (maximum : Nat)
    (subs : SubTable) (decl : SubDecl) : Except DeclarationError SubTable :=
  (rawSubscribe table signatures maximum subs decl).bind (checkSubs table signatures maximum subs)

theorem subscribe_preserves (table : IdentityTable ds) (signatures : Nat → Option ReactionSig) (maximum : Nat)
    (old next : SubTable) (decl : SubDecl) (done : subscribe table signatures maximum old decl = .ok next) :
    SubsWF table signatures maximum next ∧ SubsExtends old next := by
  unfold subscribe at done
  cases hs : rawSubscribe table signatures maximum old decl with
  | error error => simp [hs, Except.bind] at done
  | ok candidate => exact checkSubs_sound table signatures maximum old candidate next (by simpa [hs, Except.bind] using done)

theorem subscribe_idempotent (table : IdentityTable ds) (signatures : Nat → Option ReactionSig) (maximum : Nat)
    (subs : SubTable) (decl : SubDecl) (valid : SubsWF table signatures maximum subs)
    (admitted : DeclOK table signatures decl)
    (same : (subs.records.find? (fun record => record.declaration.key == decl.key)).map SubRecord.declaration = some decl) :
    subscribe table signatures maximum subs decl = .ok subs := by
  have checked := (checkDecl_ok_iff table signatures decl).mpr admitted
  simp only [subscribe, rawSubscribe, checked, same, ↓reduceIte, Except.bind]
  simp only [checkSubs, valid, subs_extends_refl, and_self, ↓reduceIte]

theorem subscribe_fresh_incarnation (table : IdentityTable ds) (signatures : Nat → Option ReactionSig) (maximum : Nat)
    (subs candidate : SubTable) (decl : SubDecl)
    (changed : (subs.records.find? (fun record => record.declaration.key == decl.key)).map SubRecord.declaration ≠ some decl)
    (done : rawSubscribe table signatures maximum subs decl = .ok candidate) :
    candidate.next = subs.next + 1 ∧ ⟨subs.next, decl⟩ ∈ candidate.records := by
  unfold rawSubscribe at done
  split at done
  · simp only [changed, ↓reduceIte] at done
    split at done
    · cases done; exact ⟨rfl, by simp⟩
    · contradiction
  · contradiction
end Lakeport.App
