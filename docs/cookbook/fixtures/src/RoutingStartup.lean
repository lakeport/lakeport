import LakeportRouter
/-! Cookbook fixture for `docs/cookbook/routing-startup.md` (stub; WS4 is updating startup navigate). -/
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

#guard routeCodec.formatPath (.item 42) == "/items/42"
#guard (routeCodec.parseUrl "/items/42").map (·.route) == some (.item 42)

end Cookbook.RoutingStartup
