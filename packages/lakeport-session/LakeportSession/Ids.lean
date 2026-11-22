import Init
namespace LakeportSession
structure SessionId where
  value : Nat
  deriving DecidableEq, Repr
structure RoutingEpoch where
  value : Nat
  deriving DecidableEq, Repr
structure PresentationCommitId where
  value : Nat
  deriving DecidableEq, Repr
structure AppCommitId where
  value : Nat
  deriving DecidableEq, Repr
structure OriginId where
  session : SessionId
  route : RoutingEpoch
  presentation : PresentationCommitId
  index : Nat
  deriving DecidableEq, Repr
/-- A caller-selected width, not a frozen wire format. -/
def fitsWord (bits value : Nat) : Bool := value < 2^bits
def incrementWord (bits value : Nat) : Option Nat :=
  if value + 1 < 2^bits then some (value + 1) else none
theorem incrementWord_bound {bits value next : Nat}
    (h : incrementWord bits value = some next) : next < 2^bits := by
  simp only [incrementWord] at h
  split at h
  next hb => cases h; exact hb
  next => contradiction
theorem incrementWord_no_wrap {bits value next : Nat}
    (h : incrementWord bits value = some next) : next = value + 1 := by
  simp only [incrementWord] at h
  split at h
  next => cases h; rfl
  next => contradiction
theorem origin_full_match {a b : OriginId} (h : a = b) :
    a.session = b.session ∧ a.route = b.route ∧
    a.presentation = b.presentation ∧ a.index = b.index := by cases h; simp
end LakeportSession
