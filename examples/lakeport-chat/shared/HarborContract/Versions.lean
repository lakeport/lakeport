/-! Published protocol inventory. Pure Init-only definitions shared by every target. -/
namespace Harbor.Contract
inductive Version where
  | v1 | v2
  deriving DecidableEq, Repr

def Version.slug : Version → String
  | .v1 => "lp1"
  | .v2 => "lp1v2"

def Version.parse : String → Option Version
  | "lp1" => some .v1
  | "lp1v2" => some .v2
  | _ => none

inductive Capability where
  | threads | forum | reactions | pins | solved | typing
  deriving DecidableEq, Repr

def Capability.slug : Capability → String
  | .threads => "threads"
  | .forum => "forum"
  | .reactions => "reactions"
  | .pins => "pins"
  | .solved => "solved"
  | .typing => "typing"

def Capability.parse : String → Option Capability
  | "threads" => some .threads
  | "forum" => some .forum
  | "reactions" => some .reactions
  | "pins" => some .pins
  | "solved" => some .solved
  | "typing" => some .typing
  | _ => none

structure Advertisement where
  versions : List Version
  capabilities : List Capability
  deriving DecidableEq, Repr

/-- Frontend may ship this inventory before the backend enables any feature. -/
def published : Advertisement :=
  ⟨[.v1, .v2], [.threads, .forum, .reactions, .pins, .solved, .typing]⟩

def capabilitiesFields : List String :=
  ["CAPS", "1", "lp1,lp1v2", "threads,forum,reactions,pins,solved,typing"]

def parseList {α : Type} (parse : String → Option α) (s : String) : Option (List α) :=
  if s.isEmpty then some [] else (s.splitOn ",").mapM parse

/-- Unknown schema, names, missing fields and empty version inventories fail closed. -/
def parseAdvertisement : List String → Option Advertisement
  | ["CAPS", "1", versions, capabilities] => do
    let vs ← parseList Version.parse versions
    if vs.isEmpty then none else do
      let cs ← parseList Capability.parse capabilities
      pure ⟨vs, cs⟩
  | _ => none
end Harbor.Contract
