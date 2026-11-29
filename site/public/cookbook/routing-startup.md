# Routing and startup effects (`routing-startup`) — STUB

> **Status: stub — being changed by WS4: at `/` the web runtime currently skips the initial navigate.**
> The parent workstream will finish this page once WS4 lands initial navigation at `/`.

Route typed URLs with `LakeportRouter.UrlCodec`, `LakeportRouter.RouterState`, and `LakeportRouter.decodeRouterNamed?`, and reflect the active URL in `<RouterShell>`.

## API

- `LakeportRouter.UrlCodec` (`toSegments`, `ofSegments`, `formatPath`, `parseUrl`, `formatUrl`)
- `LakeportRouter.encodeNatSeg`, `LakeportRouter.decodeNatSeg`, `LakeportRouter.parsePathSegments`
- `LakeportRouter.RouterState` (`ofRoot`, `activeRoute`, `switchTab`, `push`, `popStack`, `openSheet`, `closeSheet`, `applyBack`, `canGoBack`, `navigateUrl`)
- `LakeportRouter.Presentation` (`.tab`, `.push`, `.sheet`)
- `LakeportRouter.Protocol`: `navigateId` (`3`), `backId` (`4`), `RouterMsg` (`.navigate url`, `.back`), `decodeRouterNamed?`
- `LakeportRouter.RouterShell`, `LakeportRouter.NavLink`, `LakeportRouter.NavTabs`, `LakeportRouter.StackHeader`

## Minimal example

Checked by: `docs/cookbook/fixtures/src/RoutingStartup.lean`

```lean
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
```

## Current startup behavior (being changed by WS4)

- **Being changed by WS4: at `/` the web runtime currently skips the initial navigate.** In `packages/lakeport-cli/web-runtime/boot.mjs:2558`, `mount()` only sends the initial `navigate` message (`named` ID `3`) when `initUrl && initUrl !== '/' && initUrl !== session.currentUrl()`.
- Until WS4 lands, startup effects attached only to `RouterMsg.navigate "/"` do not fire when loading `/`. Do not patch `index.html` manually; WS4 is fixing initial navigation and startup effect dispatch on web and native.

## See also

- `lakeport docs kv-storage`
- `lakeport docs http-json`
- `lakeport docs effect-limits` (`LakeportRouter.routerLimits = 2048` B)
