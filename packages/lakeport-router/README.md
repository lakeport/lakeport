# `lakeport-router`

Typed multi-layer URL routing, navigation state (`RouterState`), URL codecs (`UrlCodec`), Wire2 navigation protocol (`Protocol`), UI helpers (`UI.lp`), and kernel-proved back-navigation laws (`RouterLaws`).

## Modules

- `LakeportRouter.Url` — `Location Route` and `UrlCodec Route` (`parseUrl`, `formatUrl`).
- `LakeportRouter.State` — `RouterState Route` (`ofRoot`, `switchTab`, `push`, `popStack`, `openSheet`, `closeSheet`, `toggleDrawer`, `stepBack`, `navigateUrl`, `currentUrl`, `canGoBack`).
- `LakeportRouter.Protocol` — Wire2 named-message IDs and `DataCodec` codecs (`navigateId = 3`, `backId = 4`, `decodeRouterNamed?`).
- `LakeportRouter.UI` — `<RouterShell url={...} canBack={...}>` and `<RouteLink>` components.
- `LakeportRouter.RouterLaws` — proof-only navigation stack/back-priority laws.

## Startup and keyboard

### Initial navigation on fresh launch

Every Lakeport host delivers **exactly one** initial `LP_NAMED_NAVIGATE` (`id = 3`) for the launch URL whenever a routed session (one reflecting a typed `RouterShell` / router location after `initialize`) starts fresh — **including at `/`**:

- **Launch URL selection:**
  - **Web (`boot.mjs`):** browser location (or SSG route + query/hash) when managing history, or `cfg.initialUrl` / the initial router URL (defaulting to `/`) otherwise. Delivered before `attachRenderer` so SSG hydration stays in place, preserving split/deferred-route `ensureRouteReady` loading.
  - **Linux GTK & Windows:** `--url` / deep link if supplied, otherwise the initial router node's default route URL (falling back to `/`).
  - **Android (`LakeportActivity`):** `ACTION_VIEW` deep-link URL if launched via intent, otherwise the initial router URL (falling back to `/`).
  - **Apple (macOS & iOS):** launch `--url` / deep-link URL context if supplied, otherwise `session.currentUrl` (falling back to `/`).
- **HMR & remount preservation:** Sessions restored with preserved state (HMR checkpoint/restore and remount handoffs) do **not** re-deliver the initial navigate.
- **Same-URL safety:** Navigating to the URL the router state is already at (for example, initial state at `/` receiving `navigate "/"`) is safe and idempotent on `RouterState`. Use the `navigate` handler to emit initial startup effects (e.g., loading persisted KV state or starting sync).
- **Non-routed apps:** Hosts do not send `LP_NAMED_NAVIGATE` to apps without a router node. See `docs/implementation/startup-hook-design.md` for the non-routed startup hook design.

### Document- and window-level keyboard routing

When no control inside the app has keyboard focus, hosts route keydown/keyup events to the session's **root-most enabled node** that subscribes to `keyDown` / `keyUp` (selected deterministically by breadth-first search from the semantic roots):

- **Web (`dom-renderer.mjs`):**
  - If a `keydown`/`keyup` event's target is outside every mounted Lakeport root (for example `document.body`, `document.documentElement`, or an external non-editable element), it is delivered with the standard `{ key, code, repeat, modifiers }` payload to the primary session's root-most subscriber.
  - **Multi-session choice:** Among active non-staging renderers on the same `document`, the history-managing primary session takes precedence (priority 1 over secondary sessions at priority 0), with ties broken by mount order, picking the first renderer that has a root-most subscriber for that event kind.
  - **Guards:** Events already delivered inside a mounted Lakeport root are never double-delivered. Keys targeting external `<input>`, `<textarea>`, `<select>`, or `contenteditable` elements are never stolen. `isComposing` and `defaultPrevented` are respected. `preventDefault()` is called **only** when the app's handler accepts/commits the event (not when it returns `none` / `noCommit`).
- **Native hosts:**
  - **Linux GTK (`host_gestures.inc`), Windows (`host_events.inc`), macOS AppKit (`NativeAppKitSurface.swift`):** when no control has keyboard focus (`focus_id < 0` / `focusedNodeId < 0`), window-level `keyDown`/`keyUp` events route to the root-most enabled subscriber (BFS from semantic roots). Focused controls continue to bubble along their ancestor chain first without double delivery.
  - **Android (`LakeportActivity.dispatchKeyEvent` / `LakeportAndroidRenderer`):** unhandled hardware `ACTION_DOWN`/`ACTION_UP` key events (excluding system keys such as Back/Home/Volume and never stealing from focused `EditText`/editable `TextView` widgets) fall back to the root-most enabled subscriber without double-delivering events already handled by a focused view.
  - **iOS UIKit (`NativeUIKitSurface`):** does not currently implement a UIKit hardware keyboard (`pressesBegan`) element key event path.
