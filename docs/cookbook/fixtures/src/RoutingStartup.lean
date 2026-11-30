import LakeportRouter
import LakeportEffects
/-! Cookbook fixture for `docs/cookbook/routing-startup.md` . -/
namespace Cookbook.RoutingStartup
open LakeportRouter

inductive Route where
  | home
  | item (id : Nat)
  deriving DecidableEq, Repr, Inhabited

def routeCodec : UrlCodec Route where
  toSegments
    | .home => []
    | .item id => ["items", encodeNatSeg id]
  ofSegments
    | [] => some .home
    | ["items", raw] => (decodeNatSeg raw).map .item
    | _ => none

def classify : Route → Presentation
  | .home => .tab
  | .item _ => .push

def decodeNav (id : Nat) (bytes : Lakeport.DataCodec.Bytes) :
    Except LakeportStyle.InboundError RouterMsg :=
  match decodeRouterNamed? id bytes with
  | some res => res
  | none => .error (.codec .badTag)

/-- App state: the router plus a one-shot startup flag. -/
structure State where
  router : RouterState Route := RouterState.ofRoot .home
  started : Bool := false
  idGen : LakeportEffects.EffectIdGen := LakeportEffects.EffectIdGen.init

/-- Every host delivers exactly one initial `navigate` for the launch URL (including `/`) when a
    routed session starts fresh, and never on an HMR restore. Run startup effects on the first one. -/
def onNavigate (s : State) (url : String) : State × List Lakeport.Signals.Term :=
  let s := { s with router := s.router.navigateUrl routeCodec classify .home url }
  if s.started then (s, [])
  else
    let (load, idGen) := s.idGen.kvGet "app.state"
    ({ s with started := true, idGen }, [load.toTerm])

#guard (onNavigate {} "/").2.length == 1
#guard (onNavigate (onNavigate {} "/").1 "/items/7").2.length == 0
#guard (onNavigate {} "/items/7").1.router.activeRoute == .item 7
#guard routeCodec.formatPath (.item 42) == "/items/42"
#guard (routeCodec.parseUrl "/items/42").map (·.route) == some (.item 42)

end Cookbook.RoutingStartup
