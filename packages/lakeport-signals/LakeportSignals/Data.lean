import Std
namespace Lakeport.Signals
abbrev TypeId := Nat
inductive DataCode where
  | unit | bool | nat | int | string | bytes
  | prod (a b : DataCode) | sum (a b : DataCode)
  | list (a : DataCode) | option (a : DataCode) | handle (output : DataCode)
  | named (id : TypeId)
  deriving Repr, DecidableEq
structure DataDecl where
  id : TypeId
  constructors : List (List DataCode)
  deriving Repr, DecidableEq
abbrev DataDecls := List DataDecl

def fields? (ds : DataDecls) (id tag : Nat) : Option (List DataCode) :=
  (ds.find? (fun d => d.id == id)).bind (fun d => d.constructors[tag]?)

structure RawHandle where
  graphEpoch : Nat
  moduleEpoch : Nat
  namespaceId : Nat
  owner : Nat
  index : Nat
  generation : Nat
  outputCode : DataCode
  deriving Repr, DecidableEq

/-- Closed retained syntax. Recursive payloads are direct structural subterms, never List Term. -/
inductive Term where
  | unit | bool (value : Bool) | nat (value : Nat) | int (value : Int)
  | string (value : String) | bytes (value : List UInt8)
  | pair (a b : Term) | left (a : Term) | right (b : Term)
  | nil | cons (head tail : Term) | none | some (value : Term)
  | handle (data : RawHandle)
  | ctor (id tag : Nat) (payload : Term)
  deriving Repr, DecidableEq

mutual
inductive WT (ds : DataDecls) : DataCode → Term → Prop where
  | unit : WT ds .unit .unit
  | bool : WT ds .bool (.bool b)
  | nat : WT ds .nat (.nat n)
  | int : WT ds .int (.int n)
  | string : WT ds .string (.string s)
  | bytes : WT ds .bytes (.bytes bs)
  | pair : WT ds a x → WT ds b y → WT ds (.prod a b) (.pair x y)
  | left : WT ds a x → WT ds (.sum a b) (.left x)
  | right : WT ds b y → WT ds (.sum a b) (.right y)
  | nil : WT ds (.list a) .nil
  | cons : WT ds a x → WT ds (.list a) xs → WT ds (.list a) (.cons x xs)
  | none : WT ds (.option a) .none
  | some : WT ds a x → WT ds (.option a) (.some x)
  | handle : h.outputCode = a → WT ds (.handle a) (.handle h)
  | ctor {id tag : Nat} {cs : List DataCode} : fields? ds id tag = some cs → FieldsWT ds cs payload → WT ds (.named id) (.ctor id tag payload)
inductive FieldsWT (ds : DataDecls) : List DataCode → Term → Prop where
  | nil : FieldsWT ds [] .nil
  | cons : WT ds c x → FieldsWT ds cs xs → FieldsWT ds (c :: cs) (.cons x xs)
end

mutual
def decWT (ds : DataDecls) (c : DataCode) (t : Term) : Decidable (WT ds c t) := by
  cases t with
  | unit => cases c <;> first | exact isTrue .unit | exact isFalse (by intro h; cases h)
  | bool b => cases c <;> first | exact isTrue .bool | exact isFalse (by intro h; cases h)
  | nat n => cases c <;> first | exact isTrue .nat | exact isFalse (by intro h; cases h)
  | int n => cases c <;> first | exact isTrue .int | exact isFalse (by intro h; cases h)
  | string s => cases c <;> first | exact isTrue .string | exact isFalse (by intro h; cases h)
  | bytes bs => cases c <;> first | exact isTrue .bytes | exact isFalse (by intro h; cases h)
  | pair x y =>
    cases c <;> try (solve | apply isFalse; intro h; cases h)
    case prod a b =>
      cases decWT ds a x with
      | isFalse hn => exact isFalse (by intro h; cases h; contradiction)
      | isTrue hx =>
        cases decWT ds b y with
        | isFalse hn => exact isFalse (by intro h; cases h; contradiction)
        | isTrue hy => exact isTrue (.pair hx hy)
  | left x =>
    cases c <;> try (solve | apply isFalse; intro h; cases h)
    case sum a b =>
      cases decWT ds a x with
      | isFalse hn => exact isFalse (by intro h; cases h; contradiction)
      | isTrue hx => exact isTrue (.left hx)
  | right y =>
    cases c <;> try (solve | apply isFalse; intro h; cases h)
    case sum a b =>
      cases decWT ds b y with
      | isFalse hn => exact isFalse (by intro h; cases h; contradiction)
      | isTrue hy => exact isTrue (.right hy)
  | nil => cases c <;> first | exact isTrue .nil | exact isFalse (by intro h; cases h)
  | cons x xs =>
    cases c <;> try (solve | apply isFalse; intro h; cases h)
    case list a =>
      cases decWT ds a x with
      | isFalse hn => exact isFalse (by intro h; cases h; contradiction)
      | isTrue hx =>
        cases decWT ds (.list a) xs with
        | isFalse hn => exact isFalse (by intro h; cases h; contradiction)
        | isTrue hxs => exact isTrue (.cons hx hxs)
  | none => cases c <;> first | exact isTrue .none | exact isFalse (by intro h; cases h)
  | some x =>
    cases c <;> try (solve | apply isFalse; intro h; cases h)
    case option a =>
      cases decWT ds a x with
      | isFalse hn => exact isFalse (by intro h; cases h; contradiction)
      | isTrue hx => exact isTrue (.some hx)
  | handle h =>
    cases c <;> try (solve | apply isFalse; intro hw; cases hw)
    case handle a =>
      exact if he : h.outputCode = a then isTrue (.handle he)
        else isFalse (by intro hw; cases hw; contradiction)
  | ctor actual tag payload =>
    cases c <;> try (solve | apply isFalse; intro h; cases h)
    case named id =>
      if he : actual = id then
        subst id
        cases hf : fields? ds actual tag with
        | none => exact isFalse (by intro h; cases h; simp_all)
        | some cs =>
          cases decFieldsWT ds cs payload with
          | isTrue hw => exact isTrue (.ctor hf hw)
          | isFalse hn => exact isFalse (by intro h; cases h; simp_all)
      else exact isFalse (by intro h; cases h; exact he rfl)
termination_by t

def decFieldsWT (ds : DataDecls) (cs : List DataCode) (t : Term) : Decidable (FieldsWT ds cs t) := by
  cases t <;> cases cs <;> try (solve | apply isFalse; intro h; cases h)
  · exact isTrue .nil
  · rename_i x xs c cs
    cases decWT ds c x with
    | isFalse hn => exact isFalse (by intro h; cases h; contradiction)
    | isTrue hx =>
      cases decFieldsWT ds cs xs with
      | isFalse hn => exact isFalse (by intro h; cases h; contradiction)
      | isTrue hxs => exact isTrue (.cons hx hxs)
termination_by t
end

instance (ds : DataDecls) (c : DataCode) (t : Term) : Decidable (WT ds c t) := decWT ds c t
instance (ds : DataDecls) (cs : List DataCode) (t : Term) : Decidable (FieldsWT ds cs t) := decFieldsWT ds cs t

/-- This evidence-producing checker is sound and complete by construction, against the inductive WT relation. -/
def typed (ds : DataDecls) (c : DataCode) (t : Term) : Bool := decide (WT ds c t)
theorem typed_iff (ds : DataDecls) (c : DataCode) (t : Term) :
    typed ds c t = true ↔ WT ds c t := by simp [typed]
abbrev Val (ds : DataDecls) (c : DataCode) := {t : Term // WT ds c t}

structure UserTypeRepr (ds : DataDecls) (T : Type) (c : DataCode) where
  toTerm : T → Term
  ofTerm : Term → Option T
  roundtrip : ∀ x, ofTerm (toTerm x) = some x
  wellTyped : ∀ x, WT ds c (toTerm x)

end Lakeport.Signals
