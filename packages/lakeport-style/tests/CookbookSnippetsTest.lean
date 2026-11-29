import LakeportStyle.App

/-!
Compile-checked fixture backing the Lean snippets in:
- `docs/cookbook/command-limits.md`
- `docs/cookbook/lp-elaboration-errors.md`
-/

namespace CookbookSnippetsTest
open LakeportStyle

/-! ## `docs/cookbook/command-limits.md` snippet -/

def myApp : StyledApp Nat Unit Unit Unit Nat where
  initial := fun _ => 0
  view := fun n => el .div {} [textChild s!"Count: {n}"]
  handleEvent := fun n _ _ => some (n + 1, List.range 10)
  edit := fun _ _ _ => none
  message := fun n _ => (n, [])
  decodeNamed := fun _ _ => .ok ()
  commandImage := fun _ k => (Named.encodeNat k).mapError .codec
  appCommit := fun n => n
  descriptor := "Custom profile example"
  profile := ⟨⟨128, 524288⟩, defaultProfile.drain⟩

#guard myApp.profile.input.maxCount == 128
#guard myApp.profile.input.maxTotalBytes == 524288
#guard myApp.profile.drain.maxCount == 64
#guard myApp.profile.drain.maxTotalBytes == 131072

/-! ## `docs/cookbook/lp-elaboration-errors.md` snippets -/

inductive Route where
  | inbox
  | settings
  deriving DecidableEq, Repr

def defaultRoute : Route := Route.inbox
def ascribedRoute := (.inbox : Route)

def parseRoute (path : String) : Route :=
  if path == "/settings" then .settings else .inbox

#guard defaultRoute == .inbox
#guard ascribedRoute == Route.inbox
#guard parseRoute "/settings" == Route.settings
#guard parseRoute "/" == Route.inbox

def keyedListView (items : List (Nat × String)) : StyledView Unit Unit :=
  el .ul {} [
    ToChildren.toChildren (items.map fun (id, label) =>
      keyed id (el .li {} [textChild label]))
  ]

#guard (keyedListView [(1, "Alpha"), (2, "Beta")]).textContent == "AlphaBeta"

end CookbookSnippetsTest
