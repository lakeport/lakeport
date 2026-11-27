import Deferred.Surface
/-!
# `Domain.Overview` — Core `/` release-readiness domain and verified invariants

Executed inside `core.wasm` on initial boot without `chunk-deferred.wasm`.
-/
namespace Domain.Overview
open Deferred.Surface

structure ReleaseGate where
  id : Nat
  title : String
  owner : String
  critical : Bool
  verified : Bool
  deriving DecidableEq, Inhabited

structure OverviewState where
  gates : List ReleaseGate
  nextId : Nat
  filter : FilterKind
  searchQuery : String
  draftTitle : String
  draftError : Option String
  commitRev : Nat
  ackedRev : Nat
  deriving DecidableEq, Inhabited

def initialGates : List ReleaseGate := [
  { id := 1, title := "Verify Wire2 session replica framing", owner := "Runtime", critical := true, verified := true },
  { id := 2, title := "Audit SHA-256 split-chunk manifest pins", owner := "Security", critical := true, verified := true },
  { id := 3, title := "Confirm core boot skips deferred Wasm fetch", owner := "Web Perf", critical := true, verified := false },
  { id := 4, title := "Stage release rollout notes for frontend cutover", owner := "Release", critical := false, verified := false }
]

def initial : OverviewState where
  gates := initialGates
  nextId := 5
  filter := .all
  searchQuery := ""
  draftTitle := ""
  draftError := none
  commitRev := 0
  ackedRev := 0

def isBlankStr (s : String) : Bool :=
  s.toList.all Char.isWhitespace

def containsSubstrCi (haystack needle : String) : Bool :=
  let n := needle.trimAscii.toString.toLower
  if n.isEmpty then true
  else (haystack.toLower.splitOn n).length > 1

def matchesGate (q : String) (f : FilterKind) (g : ReleaseGate) : Bool :=
  let fOk := match f with
    | .all => true
    | .pendingOnly => !g.verified
    | .criticalOnly => g.critical
  fOk && (containsSubstrCi g.title q || containsSubstrCi g.owner q)

def visibleGates (s : OverviewState) : List ReleaseGate :=
  s.gates.filter (matchesGate s.searchQuery s.filter)

def countVerified : List ReleaseGate → Nat
  | [] => 0
  | g :: gs => countVerified gs + (if g.verified then 1 else 0)

def countPending (gs : List ReleaseGate) : Nat :=
  gs.filter (fun g => !g.verified) |>.length

def countCritical (gs : List ReleaseGate) : Nat :=
  gs.filter (fun g => g.critical) |>.length

def toggleGateInList (targetId : Nat) : List ReleaseGate → List ReleaseGate
  | [] => []
  | g :: gs =>
    let g' := if g.id == targetId then { g with verified := !g.verified } else g
    g' :: toggleGateInList targetId gs

theorem toggleGateInList_length (targetId : Nat) (gs : List ReleaseGate) :
    (toggleGateInList targetId gs).length = gs.length := by
  induction gs with
  | nil => rfl
  | cons g rest ih => simp [toggleGateInList, ih]

theorem countVerified_le_length (gs : List ReleaseGate) :
    countVerified gs ≤ gs.length := by
  induction gs with
  | nil => exact Nat.le_refl 0
  | cons g rest ih =>
    cases g with
    | mk _ _ _ _ ver =>
      cases ver with
      | false => exact Nat.le_succ_of_le ih
      | true => exact Nat.add_le_add_right ih 1

def applyEvent (s : OverviewState) (ev : OverviewEvent) : OverviewState × List Nat :=
  match ev with
  | .setFilter kind =>
    ({ s with filter := kind }, [])
  | .toggleGate gid =>
    let rev := s.commitRev + 1
    ({ s with gates := toggleGateInList gid s.gates, commitRev := rev }, [rev])
  | .addGate =>
    let trimmed := s.draftTitle.trimAscii.toString
    if isBlankStr trimmed then
      ({ s with draftError := some "Enter a non-empty release gate title." }, [])
    else
      let rev := s.commitRev + 1
      let newGate : ReleaseGate := {
        id := s.nextId
        title := trimmed
        owner := "App Team"
        critical := true
        verified := false
      }
      ({ s with
          gates := newGate :: s.gates
          nextId := s.nextId + 1
          draftTitle := ""
          draftError := none
          commitRev := rev }, [rev])
  | .clearVerified =>
    let remaining := s.gates.filter (fun g => !g.verified)
    if remaining.length == s.gates.length then
      (s, [])
    else
      let rev := s.commitRev + 1
      ({ s with gates := remaining, commitRev := rev }, [rev])

def applyEdit (s : OverviewState) (field : AppField) (text : String) : Option (OverviewState × List Nat) :=
  match field with
  | .newGateTitle =>
    some ({ s with draftTitle := text, draftError := none }, [])
  | .searchQuery =>
    some ({ s with searchQuery := text }, [])
  | .analystNote =>
    none

def applyAck (s : OverviewState) (rev : Nat) : OverviewState :=
  if rev > s.ackedRev then { s with ackedRev := min rev s.commitRev } else s

def isSaving (s : OverviewState) : Bool :=
  s.ackedRev < s.commitRev

end Domain.Overview
