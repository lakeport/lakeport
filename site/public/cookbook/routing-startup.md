# Routing and startup effects (`routing-startup`)

Route typed URLs with `LakeportRouter.UrlCodec` and `LakeportRouter.RouterState`, and run startup work (load
persisted state, start sync) from the router's first `navigate`.

## Startup guarantee

Every host (web, Android, iOS, macOS, Linux, Windows) delivers **exactly one** initial `navigate` message
(`LakeportRouter.Protocol.navigateId = 3`) for the launch URL when a routed session starts fresh, **including at
`/`**:

- **web:** the browser location, or the SSG route. It is delivered before the renderer attaches.
- **native:** the deep link or `--url`, otherwise the router's default route.

Sessions restored with preserved state (HMR checkpoint/restore, remount handoff) do **not** receive it again.
Navigating to the URL the router is already at is safe. Apps without a router get no startup message yet; see
`docs/implementation/startup-hook-design.md`. The exact per-host rules are in `packages/lakeport-router/README.md`
("Startup and keyboard").

## API

- `LakeportRouter.UrlCodec` (`toSegments`, `ofSegments`, `formatPath`, `parseUrl`, `formatUrl`)
- `LakeportRouter.encodeNatSeg`, `LakeportRouter.decodeNatSeg`, `LakeportRouter.parsePathSegments`
- `LakeportRouter.RouterState` (`ofRoot`, `activeRoute`, `switchTab`, `push`, `popStack`, `openSheet`, `closeSheet`, `applyBack`, `canGoBack`, `navigateUrl`)
- `LakeportRouter.Presentation` (`.tab`, `.push`, `.sheet`)
- `LakeportRouter.Protocol`: `navigateId` (`3`), `backId` (`4`), `RouterMsg` (`.navigate url`, `.back`), `decodeRouterNamed?`
- `LakeportRouter.RouterShell`, `LakeportRouter.NavLink`, `LakeportRouter.NavTabs`, `LakeportRouter.StackHeader`

## Minimal example

Checked by: `docs/cookbook/fixtures/src/RoutingStartup.lean`

The `started` flag makes startup work one-shot. The first navigate emits the KV load; later navigations
only move the router.

```lean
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
```

Wire `onNavigate` into your app's `message` handler for `RouterMsg.navigate url`, with `decodeNav` as
`decodeNamed`. The KV response then arrives as an effect response; see `lakeport docs kv-storage`.

## See also

- `lakeport docs kv-storage`
- `lakeport docs http-json`
- `lakeport docs keyboard-focus` (document-level keys reach the root-most `onKeyDown` subscriber when nothing is focused)
- `lakeport docs command-limits` (commands per step)
- `lakeport docs effect-limits` (`LakeportRouter.routerLimits = 2048` B)
