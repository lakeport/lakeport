# 138 — AI-Native, Platform-Agnostic Algebraic Router & Verified Navigation Design

**Date:** 2026-11-12  
**Authority:** User architectural direction (`D15 U`)  
**Status:** Adopted architectural & implementation specification for `LakeportStyle.Router` across Web, Android, and iOS  
**Predecessors:** [134-cross-platform-css-cascade-and-native-styling-design.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/134-cross-platform-css-cascade-and-native-styling-design.md), [135-unified-project-layout-lp-tsx-and-package-model.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/135-unified-project-layout-lp-tsx-and-package-model.md), [136-lpcss-v1-and-styled-wire-contract.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/136-lpcss-v1-and-styled-wire-contract.md)

---

## 1. Why Existing Routers Fail AI-Native & Formal Guarantees (and What We Borrow & Improve from Expo Router / React Navigation v7)

Cross-platform UI frameworks divide into two dominant routing schools: **file-system convention routers** (Next.js App Router, Expo Router) and **imperative string/parameter-bag controllers** (React Navigation classic `navigation.navigate`, raw `history.pushState` + regex tables, Android Jetpack `NavController.navigate(String)`). Both fail when evaluated against **AI-native authoring ergonomics**, **responsive mobile-to-desktop layout orthogonality**, and **kernel-verified formal guarantees**.

### 1.1 Failure Modes of File-System Convention Routers

File-system routers (such as Next.js App Router and Expo Router's `app/(tabs)/[id].tsx`, `_layout.tsx`, `(group)` folders, and `+not-found.tsx`) encode the application's navigation state machine inside host OS directory paths and filename punctuation:

1. **Scattered, Implicit Route Graph:** The set of valid routes is not declared in any source module; it is an emergent artifact of scanning directories, stripping `(group)` parentheses, and ordering `[param]` vs `[...catchAll]` filenames. Both human reviewers and AI coding agents must inspect an entire directory tree before knowing what routes exist or which `_layout.tsx` wrappers intercept a screen.
2. **Refactoring Fragility:** Moving or renaming files to reorganize feature modules silently mutates public URL contracts, breaking saved bookmarks, Web links, and mobile deep links without a type error.
3. **Untyped String Parameter Bags:** Hooks such as `useLocalSearchParams()` yield untyped `Record<string, string | string[] | undefined>` maps. Every screen component must defensively re-parse numeric identifiers (`Nat`), tab slugs, and filter enums at runtime, scattering partial string parsers and fallback branches across the UI tree.
4. **Conflation of URL Hierarchy with Visual Container Nesting:** Tying URL path prefixes directly to nested `_layout.tsx` view hierarchies breaks responsive desktop-vs-mobile presentation. Showing `/board/task/42?tab=notes` as a pushed full-screen stack card on a `< 640px` phone viewport while rendering the exact same URL as a right slide-over sheet alongside `/board` on a `>= 1024px` desktop viewport requires awkward "intercepting route" punctuation (`(.)`, `(..)`, `@slot` parallel routes) and remounts component state across breakpoint transitions.
5. **Unprovable in a Theorem Prover:** Because routes arise from host filesystem directories rather than a closed algebraic type inside the language kernel, it is impossible to state—let alone prove—pattern-match exhaustiveness over all destinations, non-emptiness of the active screen stack, or round-trip bijectivity between typed routes and canonical URLs.

### 1.2 Failure Modes of Imperative String / Parameter-Bag Routers

Imperative routers (`navigation.navigate('TaskDetail', { id })`, `window.history.pushState` + regex dispatchers, `NavController.navigate("task/" + id)`) fail along complementary axes:

1. **Opaque Mutable Controller State Outside Pure Application State:** Navigation stacks live inside imperative host controllers (`UINavigationController`, `FragmentManager`, JS router singletons) outside pure domain state `D`. Application logic cannot inspect, snapshot, or deterministically replay navigation transitions alongside domain commits, violating the authority split of [`LakeportStyle.StyledApp`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-style/LakeportStyle/App.lean#L32-L52) and `Session2`.
2. **AI Hallucination Surface:** String route names and untyped parameter objects allow AI coding agents to hallucinate screen identifiers, omit required keys, or pass mismatched parameter types that compile cleanly and fail only when a user taps a button at runtime.
3. **Non-Deterministic `goBack()` Priority:** Sheets, drawers, and stack screens register competing imperative back listeners (`BackHandler.addEventListener`, `OnBackPressedCallback`, `popstate`). Listener registration timing—rather than a pure function—decides whether pressing Back dismisses an open sheet, closes a navigation drawer, pops a detail screen, or exits the app.

### 1.3 What Lakeport Borrows & Improves from Expo Router and React Navigation v7

Lakeport synthesizes the strongest architectural ideas from **Expo Router** and **React Navigation v7's static configuration API**, while elevating every dynamic convention into **pure Lean 4 algebraic types, CSS `@media` responsive containers, and kernel-checked theorems**:

| Architectural Dimension | Expo Router / Next.js App Router | React Navigation v7 (Static API) | Lakeport Algebraic Router (`LakeportStyle.Router`) |
| :--- | :--- | :--- | :--- |
| **Route Schema Source of Truth** | Implicit directory tree & magic filenames (`(tabs)`, `[id].tsx`, `_layout.tsx`) | Static JS object graph + TypeScript structural type inference | Single closed `inductive Route` (`deriving DecidableEq, Repr`) readable in one screen of Lean |
| **URL Addressability** | Universal URL-first (`/` paths across Web & native deep links) | Optional `linking` config table bolted onto screen names | **Universal URL-first** via pure `UrlCodec Route` (`toUrl` / `ofUrl`) shared identically across Web, Android, and iOS |
| **Parameter Typing** | `string \| string[] \| undefined` at runtime | TypeScript-checked params; unverified regex/path strings | Typed Lean domain values (`Nat`, closed `TaskTab` / `Filter` inductives) parsed once at codec boundary |
| **URL Bijectivity & Overlap Check** | Runtime heuristic ranking; overlapping `[slug]` routes silently shadow | Runtime first-match table; no round-trip check | Kernel-proved `LawfulUrlCodec` (`ofSegments (toSegments r) = some r`, `0` runtime bytes), entailing `toSegments` injectivity |
| **State Ownership** | Split across URL bar, React context, and native stack controllers | Imperative `NavigationContainer` ref outside pure domain model | **100% pure Lean state** (`RouterState Route` inside `D`), deterministic under `Session2` replay |
| **Responsive Layout vs URL** | Coupled to `_layout.tsx` directory nesting (`@slot` workarounds) | Separate `BottomTabNavigator` vs `DrawerNavigator` trees (remounts on resize) | **Orthogonal `.lp` TSX containers** (`<NavTabs>`, `<ResponsiveSheet>`, `<DrawerShell>`) styled in place via `.css` / `.lpcss` `@media` |
| **OS Back & Deep-Link Integration** | Platform-specific native stack listeners | Imperative `BackHandler` subscription chain | Pure `stepBack` with kernel-proved strict `depth` decrease; reflected via `data-lp-can-back` to Android API 33+ `OnBackInvokedCallback`, iOS swipe-back, and Web `popstate` |

Specifically, Lakeport adopts three core pillars:

1. **Universal URL-First Addressability (from Expo Router):** Every navigable state projects to a canonical URL (`/`, `/board/task/42?tab=notes`) shared identically across Web (`window.location` + `History`), Android (`Intent.ACTION_VIEW` `lakeport://` deep links and HTTPS App Links), and iOS (`CFBundleURLTypes` custom URL schemes and Universal Links).
2. **Single-Screen Static Declarative Configuration (from React Navigation v7, elevated to Lean 4):** An application's entire route vocabulary and URL grammar live in one concise `.lean` module (~30–50 lines). Humans and AI agents read and edit the complete navigation contract in a single context window, with Lean's kernel enforcing pattern-match exhaustiveness across every view and transition.
3. **Native OS Back & Deep-Link Ergonomics under Pure Lean Authority:** Host runtimes integrate natively with Android 13+ predictive back (`OnBackInvokedCallback`), legacy `onBackPressed()`, iOS interactive back gestures, and Web `History` / `popstate`—yet hosts remain completely stateless regarding application routing, forwarding `NAMED_NAVIGATE` (`3`) and `NAMED_BACK` (`4`) into compiled Lean and reading back `data-lp-url` and `data-lp-can-back` from `LPST` node attributes.

---

## 2. Algebraic `Route` Type, `UrlCodec Route`, and `LawfulUrlCodec` Round-Trip Bijection Proof

### 2.1 Closed Algebraic `Route` Inductive

Instead of string templates or untyped parameter maps, each Lakeport application defines its navigable destinations as a closed Lean 4 `inductive` type (`deriving DecidableEq, Repr`) in `src/Domain/` (per [Doc 135 §2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/135-unified-project-layout-lp-tsx-and-package-model.md#L30-L54)). Route constructors carry typed domain identifiers (`Nat` entity IDs, closed enum inductives for tabs and filters):

```lean
namespace MyApp.Domain

inductive TaskTab where
  | overview
  | notes
  | activity
  deriving DecidableEq, Repr, Inhabited

inductive BoardFilter where
  | all
  | active
  | archived
  deriving DecidableEq, Repr, Inhabited

/-- Complete, closed navigation vocabulary of the application. -/
inductive Route where
  | board (filter : BoardFilter := .all)
  | taskDetail (taskId : Nat) (tab : TaskTab := .overview)
  | metrics
  | settings
  deriving DecidableEq, Repr, Inhabited

end MyApp.Domain
```

Because `Route` is a closed inductive type:
- Adding a new constructor (e.g. `| memberProfile (userId : Nat)`) immediately produces **compile-time non-exhaustive match errors** in `UrlCodec`, `App.lp` screen dispatch, and `*Laws.lean` until every layer handles it.
- AI agents construct navigation actions with typed Lean constructors (`Event.openTask task.id .notes`)—eliminating string typos, missing parameter keys, and `NaN` coercion bugs by construction.
- `DecidableEq` enables exact active-tab highlighting (`state.router.root == .metrics`) and idempotent deep-link deduplication without string comparison pitfalls.

### 2.2 `UrlCodec Route` and Canonical URL Normalization (`toUrl` / `ofUrl`)

`LakeportStyle.Router` defines `UrlCodec (Route : Type)` over normalized segment tokens, paired with canonical URL string encoders/decoders handling root `/` normalization, RFC 3986 percent-encoding, and `?key=value` query parameters:

```lean
namespace LakeportStyle.Router

/-- Bidirectional codec between typed `Route` values and normalized URL segment tokens.
    Path segments are non-empty strings not beginning with `'?'` (e.g. `"board"`, `"42"`).
    Canonical query parameters are represented as trailing `"?key=value"` tokens
    (e.g. `"?tab=notes"`), allowing a single `List String` algebra to cover both path and query. -/
structure UrlCodec (Route : Type) where
  toSegments : Route → List String
  ofSegments : List String → Option Route

/-- RFC 3986 unreserved byte check (`ALPHA / DIGIT / "-" / "." / "_" / "~"`). -/
def isUnreservedByte (b : UInt8) : Bool :=
  (b ≥ 0x41 && b ≤ 0x5A) || (b ≥ 0x61 && b ≤ 0x7A) ||
  (b ≥ 0x30 && b ≤ 0x39) || b == 0x2D || b == 0x2E || b == 0x5F || b == 0x7E

def hexDigit (n : UInt8) : Char :=
  if n < 10 then Char.ofNat (0x30 + n.toNat) else Char.ofNat (0x41 + (n.toNat - 10))

/-- Percent-encode UTF-8 bytes outside RFC 3986 unreserved set using uppercase `%XX`. -/
def pctEncode (s : String) : String :=
  s.toUTF8.data.foldl (init := "") fun acc b =>
    if isUnreservedByte b then
      acc.push (Char.ofNat b.toNat)
    else
      ((acc.push '%').push (hexDigit (b >>> 4))).push (hexDigit (b &&& 0x0F))

def fromHexByte? (hi lo : Char) : Option UInt8 :=
  let nib (c : Char) : Option Nat :=
    if '0' ≤ c ∧ c ≤ '9' then some (c.toNat - '0'.toNat)
    else if 'A' ≤ c ∧ c ≤ 'F' then some (c.toNat - 'A'.toNat + 10)
    else if 'a' ≤ c ∧ c ≤ 'f' then some (c.toNat - 'a'.toNat + 10)
    else none
  match nib hi, nib lo with
  | some h, some l => some (UInt8.ofNat (h * 16 + l))
  | _, _ => none

/-- Decode `%XX` UTF-8 byte sequences; returns `none` on truncated `%` or invalid UTF-8. -/
def pctDecode (s : String) : Option String :=
  let rec loop : List Char → ByteArray → Option String
    | [], acc => String.fromUTF8? acc
    | '%' :: hi :: lo :: rest, acc =>
      match fromHexByte? hi lo with
      | some b => loop rest (acc.push b)
      | none => none
    | '%' :: _, _ => none
    | c :: rest, acc => loop rest (acc ++ c.toString.toUTF8)
  loop s.toList ByteArray.empty

namespace UrlCodec

private def splitFirst (sep : Char) (s : String) : String × Option String :=
  match s.splitOn sep.toString with
  | [] => ("", none)
  | [only] => (only, none)
  | head :: tail => (head, some (sep.toString.intercalate tail))

/-- Render `Route` to its canonical URL string (`"/"` for `[]`, `"/board/task/42?tab=notes"`). -/
def toUrl {Route : Type} (c : UrlCodec Route) (r : Route) : String :=
  let segs := c.toSegments r
  let (qSegs, pSegs) := segs.partition (·.startsWith "?")
  let pathStr :=
    match pSegs with
    | [] => "/"
    | ps => "/" ++ "/".intercalate (ps.map pctEncode)
  let queryPairs : List String :=
    qSegs.filterMap fun q =>
      let body := (q.drop 1).toString
      match splitFirst '=' body with
      | ("", _) => none
      | (k, none) => some (pctEncode k)
      | (k, some v) => some (pctEncode k ++ "=" ++ pctEncode v)
  if queryPairs.isEmpty then pathStr
  else pathStr ++ "?" ++ "&".intercalate queryPairs

/-- Parse a raw URL (`"/"`, `"/index.html"`, `"#/board/task/42?tab=notes"`, or `"/board/task/42?tab=notes"`)
    into normalized segments + canonical `"?k=v"` query tokens and decode via `c.ofSegments`. -/
def ofUrl {Route : Type} (c : UrlCodec Route) (raw : String) : Option Route := do
  let unhashed :=
    if raw.startsWith "#/" then (raw.drop 1).toString
    else (splitFirst '#' raw).1
  let (rawPath, rawQuery?) := splitFirst '?' unhashed
  let normPath := if rawPath.endsWith "/index.html" then (rawPath.dropRight 11).toString else rawPath
  let rawSegs := (normPath.splitOn "/").filter (· != "")
  let pathSegs ← rawSegs.mapM pctDecode
  if pathSegs.any (fun s => s.isEmpty || s.startsWith "?") then none
  let querySegs ← match rawQuery? with
    | none | some "" => some []
    | some q =>
      let items := (q.splitOn "&").filter (· != "")
      items.mapM fun item => do
        match splitFirst '=' item with
        | (rk, none) =>
          let k ← pctDecode rk
          if k.isEmpty then none else some ("?" ++ k ++ "=")
        | (rk, some rv) =>
          let k ← pctDecode rk
          let v ← pctDecode rv
          if k.isEmpty then none else some ("?" ++ k ++ "=" ++ v)
  c.ofSegments (pathSegs ++ querySegs)

end UrlCodec
end LakeportStyle.Router
```

For the `MyApp.Domain.Route` example above, the entire bidirectional URL codec fits in 28 lines of pure Lean:

```lean
namespace MyApp.Domain
open LakeportStyle.Router

def TaskTab.toSlug : TaskTab → String
  | .overview => "overview" | .notes => "notes" | .activity => "activity"

def TaskTab.ofSlug? : String → Option TaskTab
  | "overview" => some .overview | "notes" => some .notes | "activity" => some .activity
  | _ => none

def BoardFilter.toSlug : BoardFilter → String
  | .all => "all" | .active => "active" | .archived => "archived"

def BoardFilter.ofSlug? : String → Option BoardFilter
  | "all" => some .all | "active" => some .active | "archived" => some .archived
  | _ => none

def routeCodec : UrlCodec Route where
  toSegments
    | .board .all            => []
    | .board f               => ["board", f.toSlug]
    | .taskDetail id .overview => ["board", "task", toString id]
    | .taskDetail id tab     => ["board", "task", toString id, "?tab=" ++ tab.toSlug]
    | .metrics               => ["metrics"]
    | .settings              => ["settings"]
  ofSegments
    | []                                    => some (.board .all)
    | ["board", slug]                       => (slug |> BoardFilter.ofSlug?).filter (· != .all) |>.map .board
    | ["board", "task", rawId]              => rawId.toNat?.map (Route.taskDetail · .overview)
    | ["board", "task", rawId, q]           => do
        let id ← rawId.toNat?
        guard (q.startsWith "?tab=")
        let tab ← TaskTab.ofSlug? (q.drop 5).toString
        guard (tab != .overview)
        some (.taskDetail id tab)
    | ["metrics"]                           => some .metrics
    | ["settings"]                          => some .settings
    | _                                     => none

end MyApp.Domain
```

Notice how `routeCodec.toUrl` produces clean, idiomatic Web and deep-link URLs:
- `Route.board .all` → `"/"`
- `Route.board .active` → `"/board/active"`
- `Route.taskDetail 42 .overview` → `"/board/task/42"`
- `Route.taskDetail 42 .notes` → `"/board/task/42?tab=notes"`
- `Route.settings` → `"/settings"`

### 2.3 `LawfulUrlCodec` and Compile-Time Injectivity / Non-Ambiguity

To eliminate dead routes, shadowed wildcards, and asymmetric formatting/parsing bugs at compile time, `LakeportStyle.Router` defines the erased `Prop` typeclass `LawfulUrlCodec`:

```lean
namespace LakeportStyle.Router

/-- Kernel-verified round-trip law: every encoded `Route` decodes back to `some r`. -/
class LawfulUrlCodec (Route : Type) (c : UrlCodec Route) : Prop where
  ofSegments_toSegments : ∀ r : Route, c.ofSegments (c.toSegments r) = some r

/-- Immediate corollary: `c.toSegments` is injective, ruling out ambiguous or overlapping
    route encodings at compile time. -/
theorem UrlCodec.toSegments_injective {Route : Type} (c : UrlCodec Route)
    [LawfulUrlCodec Route c] {r₁ r₂ : Route}
    (h : c.toSegments r₁ = c.toSegments r₂) : r₁ = r₂ := by
  have h₁ := LawfulUrlCodec.ofSegments_toSegments (c := c) r₁
  rw [h, LawfulUrlCodec.ofSegments_toSegments (c := c) r₂] at h₁
  exact (Option.some.inj h₁).symm

/-- Distinct routes never collide onto the same segment list. -/
theorem UrlCodec.toSegments_ne_of_ne {Route : Type} (c : UrlCodec Route)
    [LawfulUrlCodec Route c] {r₁ r₂ : Route} (hne : r₁ ≠ r₂) :
    c.toSegments r₁ ≠ c.toSegments r₂ :=
  fun h => hne (c.toSegments_injective h)

end LakeportStyle.Router
```

> [!IMPORTANT]
> **Zero Runtime Overhead (`0` Bytes in Binary Artifacts):** Because `LawfulUrlCodec` is a `Prop` typeclass and application instances reside in proof-only `*Laws.lean` modules (`src/Domain/RouteLaws.lean`, per [Doc 135 §2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/135-unified-project-layout-lp-tsx-and-package-model.md#L40-L42)), Lean 4 erases all `LawfulUrlCodec` witnesses during code generation. Neither Web `.wasm`, Android `liblakeport_lp2.so`, nor iOS static archives carry a single byte of proof data.

`LawfulUrlCodec` delivers two critical guarantees that neither file-system routers nor TypeScript template-literal types can provide:

1. **Compile-Time Prevention of Overlapping / Shadowed Patterns:** Suppose an author or AI agent accidentally maps both `.board .all` and `.board .active`—or `.taskDetail id .overview` and `.taskDetail id .overview` via two redundant forms—in a way where two distinct values `r₁ ≠ r₂` produce identical `toSegments`, or forgets `guard (f != .all)` when `.board .all` maps to `[]` rather than `["board", "all"]`:
   - If `c.toSegments r₁ = c.toSegments r₂` for `r₁ ≠ r₂`, `c.ofSegments` (a pure mathematical function) can return at most one `Option Route`, making `LawfulUrlCodec Route c` **provably uninhabited** (`False`). `RouteLaws.lean` fails to elaborate at compile time.
2. **End-to-End Reflection Round-Trip (`data-lp-url` → `NAMED_NAVIGATE`):** Whenever `c.toSegments r` emits well-formed canonical segments (non-empty path segments without leading `'?'`, followed by `"?key=value"` query tokens with `key` non-empty and free of `'='`), `pctDecode (pctEncode s) = some s` implies `c.ofUrl (c.toUrl r) = c.ofSegments (c.toSegments r) = some r`:
   ```lean
   /-- Canonical segment list shape (path segments precede `?key=val` query tokens). -/
   def CanonicalSegments (segs : List String) : Prop :=
     let (qs, ps) := segs.partition (·.startsWith "?")
     segs = ps ++ qs ∧
     (∀ p ∈ ps, p ≠ "" ∧ ¬p.startsWith "?") ∧
     (∀ q ∈ qs, ∃ k v, k ≠ "" ∧ ¬k.contains '=' ∧ q = "?" ++ k ++ "=" ++ v)

   theorem UrlCodec.ofUrl_toUrl {Route : Type} (c : UrlCodec Route)
       [LawfulUrlCodec Route c] (r : Route)
       (hcan : CanonicalSegments (c.toSegments r)) :
       c.ofUrl (c.toUrl r) = some r
   ```
   Consequently, every canonical URL reflected onto `<RouterShell data-lp-url={...}>` is guaranteed to decode back to `some r` when bookmarked, shared as a `lakeport://` mobile deep link, or re-dispatched by Web `popstate` via `NAMED_NAVIGATE` (`3`).

---

## 3. `RouterState Route`, Orthogonal Responsive Containers, and Kernel-Proved `stepBack`

### 3.1 `RouterState Route` — Non-Empty Stack by Construction & Orthogonal Overlays

Rather than modeling navigation as an unstructured `List Route` (which permits an invalid empty `[]` screen state) or a rigid tree of nested navigators, `LakeportStyle.Router` models navigation state as a small, orthogonal product structure embedded directly inside the application's pure domain state `D`:

```lean
namespace LakeportStyle.Router

/-- Pure, platform-agnostic navigation state owned inside application domain `D`. -/
structure RouterState (Route : Type) where
  /-- Active top-level tab / root destination. Non-empty stack by construction:
      it is impossible to pop into an empty/blank screen. -/
  root : Route
  /-- Stack of pushed detail routes above `root` (`pushed.head?` is topmost). -/
  pushed : List Route := []
  /-- Orthogonal modal / bottom-sheet / right slide-over route. -/
  sheet : Option Route := none
  /-- Orthogonal navigation / utility drawer state on compact viewports. -/
  drawerOpen : Bool := false
  deriving DecidableEq, Repr

instance [Inhabited Route] : Inhabited (RouterState Route) where
  default := { root := default }

/-- Optional classification hints when hydrating an inbound URL (`NAMED_NAVIGATE`). -/
structure RoutePolicy (Route : Type) where
  /-- True when `r` is a top-level root/tab destination (resets `pushed` to `[]`). -/
  isRoot : Route → Bool := fun _ => false
  /-- True when `r` should open in the orthogonal `sheet` slot rather than pushing onto `pushed`. -/
  opensInSheet : Route → Bool := fun _ => false

namespace RouterState

/-- Initial router state anchored at `root`. -/
def init (root : Route) : RouterState Route := { root }

/-- Topmost stack route ignoring `sheet` (`pushed.head?` or `root`). -/
def stackTop (s : RouterState Route) : Route :=
  s.pushed.head?.getD s.root

/-- Active canonical route reflected to `data-lp-url` (`sheet` takes precedence over `stackTop`). -/
def activeRoute (s : RouterState Route) : Route :=
  match s.sheet with
  | some r => r
  | none   => s.stackTop

/-- True iff an in-app overlay or pushed screen can consume a Back action before OS handoff. -/
def canGoBack (s : RouterState Route) : Bool :=
  s.sheet.isSome || s.drawerOpen || !s.pushed.isEmpty

/-- Push a detail route onto the stack, dismissing transient sheet/drawer overlays. -/
def push (r : Route) (s : RouterState Route) : RouterState Route :=
  { s with pushed := r :: s.pushed, sheet := none, drawerOpen := false }

/-- Switch the top-level tab/root destination and clear transient overlays and stack depth. -/
def switchTab (root : Route) (_ : RouterState Route) : RouterState Route :=
  { root, pushed := [], sheet := none, drawerOpen := false }

/-- Present `r` in the responsive sheet/slide-over container, closing any transient drawer. -/
def openSheet (r : Route) (s : RouterState Route) : RouterState Route :=
  { s with sheet := some r, drawerOpen := false }

/-- Dismiss the active responsive sheet, returning focus to `stackTop`. -/
def closeSheet (s : RouterState Route) : RouterState Route :=
  { s with sheet := none }

/-- Explicitly open or close the navigation/utility drawer. -/
def setDrawer (open_ : Bool) (s : RouterState Route) : RouterState Route :=
  { s with drawerOpen := open_ }

/-- Pure inbound URL transition (`NAMED_NAVIGATE = 3` from deep link, initial load, or `popstate`).
    Unknown URLs (`c.ofUrl url = none`) leave `s` untouched (fail-safe no-op). -/
def navigateUrl [DecidableEq Route] (c : UrlCodec Route)
    (policy : RoutePolicy Route := {}) (url : String) (s : RouterState Route) : RouterState Route :=
  match c.ofUrl url with
  | none => s
  | some r =>
    if r == s.activeRoute then
      s
    else if s.sheet.isSome && r == s.stackTop then
      { s with sheet := none }
    else
      match s.pushed with
      | _ :: rest =>
        if r == rest.head?.getD s.root then
          { s with pushed := rest, sheet := none }
        else if policy.isRoot r then
          s.switchTab r
        else if policy.opensInSheet r then
          s.openSheet r
        else
          s.push r
      | [] =>
        if policy.isRoot r || r == s.root then
          s.switchTab r
        else if policy.opensInSheet r then
          s.openSheet r
        else
          s.push r

end RouterState
end LakeportStyle.Router
```

Observe how `navigateUrl` handles browser `popstate` and mobile deep links symmetrically:
- If the user opened a sheet (`/board/task/42` over `/board`) or pushed a detail screen and then clicks the browser's Back button (`popstate` to `/board`), `navigateUrl` recognizes `r == s.stackTop` (or `r == rest.head?.getD s.root`) and cleanly closes the sheet or pops one stack frame rather than pushing `/board` on top of `/board/task/42`.
- In **every** `some r` branch of `navigateUrl`, `(s.navigateUrl c policy url).activeRoute = r`, ensuring that any valid inbound URL immediately converges `data-lp-url` to `c.toUrl r`.

### 3.2 Deterministic `stepBack` Priority & Kernel-Proved Termination (`stepBack_decreases`)

All in-app Back buttons, Escape hotkeys, Android predictive back gestures, and iOS swipe-back gestures evaluate the single pure function `RouterState.stepBack`:

```mermaid
flowchart LR
  In["stepBack(s)"] --> C1{"s.sheet = some _ ?"}
  C1 -- "Yes (Priority 1)" --> R1["some { s with sheet := none }"]
  C1 -- "No" --> C2{"s.drawerOpen = true ?"}
  C2 -- "Yes (Priority 2)" --> R2["some { s with drawerOpen := false }"]
  C2 -- "No" --> C3{"s.pushed = _ :: rest ?"}
  C3 -- "Yes (Priority 3)" --> R3["some { s with pushed := rest }"]
  C3 -- "No (pushed = [])" --> R4["none (Clean Host OS Handoff)"]
```

`stepBack`, its termination measure `RouterState.depth`, and its kernel-checked termination and reflection-coherence proofs are defined in Lean 4 as follows:

```lean
namespace LakeportStyle.Router.RouterState

/-- Deterministic 4-tier back transition:
    1. Dismiss active `sheet` (`some _ → none`)
    2. Close open `drawerOpen` (`true → false`)
    3. Pop topmost `pushed` route (`_ :: rest → rest`)
    4. Hand off cleanly to the host OS (`none`) when at bare `root`. -/
def stepBack (s : RouterState Route) : Option (RouterState Route) :=
  match s.sheet with
  | some _ => some { s with sheet := none }
  | none =>
    if s.drawerOpen then
      some { s with drawerOpen := false }
    else
      match s.pushed with
      | _ :: rest => some { s with pushed := rest }
      | [] => none

/-- Apply `stepBack` for an in-app back action, keeping `s` if already at root. -/
def backOrStay (s : RouterState Route) : RouterState Route :=
  (s.stepBack).getD s

/-- Exact back-navigation depth measure: bounded above by `s.pushed.length + 2`. -/
def depth (s : RouterState Route) : Nat :=
  (if s.sheet.isSome then 1 else 0) +
  (if s.drawerOpen then 1 else 0) +
  s.pushed.length

theorem depth_le_pushed_add_two (s : RouterState Route) :
    s.depth ≤ s.pushed.length + 2 := by
  unfold depth
  split <;> split <;> omega

/-- Exact coherence between `stepBack` and the reflected `data-lp-can-back` boolean. -/
theorem stepBack_isSome_eq_canGoBack (s : RouterState Route) :
    s.stepBack.isSome = s.canGoBack := by
  obtain ⟨_, _ | _, _ | _, _ | _⟩ := s <;> rfl

theorem stepBack_isSome_iff_canGoBack (s : RouterState Route) :
    s.stepBack.isSome = true ↔ s.canGoBack = true := by
  rw [stepBack_isSome_eq_canGoBack]

theorem stepBack_eq_none_iff_depth_zero (s : RouterState Route) :
    s.stepBack = none ↔ s.depth = 0 := by
  obtain ⟨root, _ | ⟨_, rest⟩, _ | _, _ | _⟩ := s <;> simp [stepBack, depth]

/-- Kernel-proved termination law: every `stepBack` transition strictly decreases `depth`.
    Repeated back gestures cannot cycle and must reach OS handoff (`none`) in at most
    `s.pushed.length + 2` steps. -/
theorem stepBack_decreases {s s' : RouterState Route} (h : s.stepBack = some s') :
    s'.depth < s.depth := by
  obtain ⟨root, pushed, sheet, drawerOpen⟩ := s
  cases sheet with
  | some _ =>
    cases h
    simp [depth]
    omega
  | none =>
    cases drawerOpen with
    | true =>
      cases h
      simp [depth]
      omega
    | false =>
      cases pushed with
      | nil => cases h
      | cons _ rest =>
        cases h
        simp [depth]
        omega

/-- Root destination invariance: `stepBack` never mutates `s.root` or pops into an empty screen. -/
theorem stepBack_preserves_root {s s' : RouterState Route} (h : s.stepBack = some s') :
    s'.root = s.root := by
  obtain ⟨root, _ | _, _ | _, _ | _⟩ := s <;> cases h <;> rfl

end LakeportStyle.Router.RouterState
```

Together, `stepBack_decreases`, `depth_le_pushed_add_two`, and `stepBack_isSome_iff_canGoBack` prove in Lean's kernel that:
1. **Strict Termination without Cycles:** Every `NAMED_BACK` step strictly reduces `depth : Nat`, reaching `depth = 0` (`stepBack = none`, clean OS handoff) in at most `s.pushed.length + 2` presses.
2. **Zero Host/Root Desynchronization:** `renderer.canGoBack()` on Android/iOS/Web (which reads `data-lp-can-back == "true"`, i.e. `s.canGoBack = true`) returns `true` **if and only if** `s.stepBack` returns `some s'`. An Android `OnBackInvokedCallback` will never swallow a back gesture at `depth = 0`, nor prematurely background the activity while a sheet, drawer, or pushed route is still open.

### 3.3 Orthogonal Responsive `.lp` TSX Containers

Because `RouterState Route` stores semantic navigation intent (`root`, `pushed`, `sheet`, `drawerOpen`) rather than hardcoding phone-vs-desktop widget hierarchies, standard `.lp` TSX components ([Doc 135 §1.2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/135-unified-project-layout-lp-tsx-and-package-model.md#L16-L21)) paired with scoped `.css` / `.lpcss` `@media` rules ([Doc 134](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/134-cross-platform-css-cascade-and-native-styling-design.md), [Doc 136 §2](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/136-lpcss-v1-and-styled-wire-contract.md#L79-L161)) adapt layout geometry across phone, tablet, and desktop viewports **without remounting nodes, losing input focus, or altering the canonical URL**:

| `.lp` TSX Container | Underlying [`TagKind`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-style/LakeportStyle/StyledView.lean#L30-L41) & `LPST` Attributes | Compact Viewport (`< 640px` Phone) | Wide Viewport (`>= 640px` / `>= 1024px` Tablet & Desktop) |
| :--- | :--- | :--- | :--- |
| **`<RouterShell>`** | `<div data-lp-url={...} data-lp-can-back={...}>` (`tagKind = 0`) | Full-viewport flex column (`min-height: 100vh`) | Full-viewport flex row/grid shell; reflects identical URL & back capability |
| **`<NavTabs>`** | `<nav>` (`tagKind = 7`) + keyed `<button data-active={...}>` items | Fixed bottom tab bar (`position: fixed; bottom: 0; left: 0; right: 0`) | Persistent left navigation rail or top bar (`position: relative; flex-direction: column`) |
| **`<StackHeader>`** | `<header>` (`tagKind = 2`) + conditional back `<button>` (`!s.pushed.isEmpty`) + `<h1>` | Sticky top app bar with `← Back` action & single-line ellipsized title | Contextual breadcrumb / pane header with optional trailing action slot |
| **`<ResponsiveSheet>`** | Backdrop `<button>` + `<aside>` (`tagKind = 5`) rendered when `s.sheet = some r` | Bottom sheet anchored to `bottom: 0` with top-rounded `20px` corners | Right slide-over inspector (`top: 0; right: 0; bottom: 0; width: 420px`) or centered modal dialog |
| **`<DrawerShell>`** | `<aside data-open={s.drawerOpen}>` (`tagKind = 5`) + mobile scrim `<button>` | Modal off-canvas drawer (`position: fixed; left: 0`) shown only when `s.drawerOpen` | Persistent sidebar column (`display: flex; width: 260px`) at `@media (min-width: 1024px)` |

> [!NOTE]
> **Explicit `"true"` / `"false"` on `data-lp-can-back`:** In [`LakeportStyle.StyledView`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-style/LakeportStyle/StyledView.lean#L190-L196), the `ToAttr Bool` instance maps `false` to `none` (omitting optional boolean attributes like `data-active`). `<RouterShell>` intentionally passes a `String` expression `if state.canGoBack then "true" else "false"` (using `ToAttr String`) so `("lp-can-back", "false")` is explicitly present in `NodeStyle.dataAttrs` on every routed root node.

#### Authoring Example (`RouterComponents.lp` + `RouterComponents.css`)

```tsx
-- LakeportStyle/RouterComponents.lp (lowered to pure StyledView E F functions)
import LakeportStyle.StyledView
import LakeportStyle.Router
import_css RouterCss from "./RouterComponents.css"

structure TabItem (Route E : Type) where
  key   : Nat
  label : String
  route : Route
  onSelect : E

def RouterShell {Route E F : Type} (codec : Router.UrlCodec Route)
    (state : Router.RouterState Route) (children : Slots E F) : StyledView E F :=
  let url := codec.toUrl state.activeRoute
  let canBack := if state.canGoBack then "true" else "false"
  <div class={RouterCss.shell} data-lp-url={url} data-lp-can-back={canBack}>
    {children}
  </div>

def NavTabs {Route E F : Type} [DecidableEq Route]
    (state : Router.RouterState Route) (tabs : List (TabItem Route E)) : StyledView E F :=
  <nav class={RouterCss.navTabs}>
    {tabs.map fun t =>
      <button key={t.key}
              class={cx [RouterCss.tabBtn, ClassList.when (state.root == t.route) RouterCss.tabActive]}
              data-active={state.root == t.route}
              onClick={t.onSelect}>
        {t.label}
      </button>}
  </nav>

def StackHeader {Route E F : Type} (state : Router.RouterState Route)
    (title : String) (onBack : E) (actions : Option (StyledView E F) := none) : StyledView E F :=
  <header class={RouterCss.stackHeader}>
    {showIf (!state.pushed.isEmpty)
      <button class={RouterCss.backBtn} onClick={onBack}>"← Back"</button>}
    <h1 class={RouterCss.headerTitle}>{title}</h1>
    {actions}
  </header>

def ResponsiveSheet {Route E F : Type} (state : Router.RouterState Route)
    (onDismiss : E) (renderSheet : Route → StyledView E F) : Option (StyledView E F) :=
  state.sheet.map fun r =>
    <div class={RouterCss.sheetLayer}>
      <button class={RouterCss.scrim} data-hotkey="Escape" onClick={onDismiss}>"Close"</button>
      <aside class={RouterCss.sheetPanel}>
        {renderSheet r}
      </aside>
    </div>

def DrawerShell {Route E F : Type} (state : Router.RouterState Route)
    (onClose : E) (drawer : StyledView E F) (content : StyledView E F) : StyledView E F :=
  <div class={RouterCss.drawerLayout}>
    {showIf state.drawerOpen
      <button class={RouterCss.drawerScrim} data-hotkey="Escape" onClick={onClose}>"Close menu"</button>}
    <aside class={cx [RouterCss.drawerPanel, ClassList.when state.drawerOpen RouterCss.drawerOpen]}
           data-open={state.drawerOpen}>
      {drawer}
    </aside>
    <main class={RouterCss.drawerMain}>{content}</main>
  </div>
```

```css
/* RouterComponents.css — compiled to bundle.css (Web) and bundle.lpcss v1 (Android/iOS) */
.sheetLayer {
  position: fixed;
  inset: 0;
  z-index: 40;
  display: flex;
  flex-direction: column;
  justify-content: flex-end;
}
.sheetPanel {
  background-color: var(--lp-surface, #ffffff);
  border-top-left-radius: 20px;
  border-top-right-radius: 20px;
  max-height: 85vh;
  overflow-y: auto;
  padding: 20px;
  box-shadow: 0 -8px 24px rgba(15, 23, 42, 0.18);
}
@media (min-width: 640px) {
  .sheetLayer {
    flex-direction: row;
    justify-content: flex-end;
  }
  .sheetPanel {
    width: 420px;
    height: 100vh;
    max-height: 100vh;
    border-top-left-radius: 16px;
    border-bottom-left-radius: 16px;
    border-top-right-radius: 0px;
  }
}

.navTabs {
  position: fixed;
  left: 0;
  right: 0;
  bottom: 0;
  z-index: 20;
  display: flex;
  flex-direction: row;
  justify-content: space-around;
}
@media (min-width: 640px) {
  .navTabs {
    position: relative;
    flex-direction: column;
    justify-content: flex-start;
    width: 220px;
  }
}
```

On Android, rotating a tablet or resizing a split-screen window invokes [`LakeportActivity.onConfigurationChanged`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportActivity.java#L274-L278) and [`RootLayout.onMeasure`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java#L172-L182), which re-evaluates `.lpcss` `@media` rules (`minWidthPx = 640.0`) against the live `StyledDocument` without recreating the `Activity`, resetting `EditText` IME state, or dispatching to Lean.

---

## 4. Host Reflection & Wire2 Protocol Without Modifying Frozen Glue ABI 4

### 4.1 Zero Edits to Frozen Glue ABI 4, `Wire2`, or `LPST` v1 Framing

Router reflection and inbound navigation reuse the existing frozen transport and style envelopes **without modifying a single byte or C symbol** of the underlying runtime contract:

1. **Frozen C Glue ABI 4 Untouched:** [`lp2.h`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-web/host/lp2.h#L28-L112) and [`lp2_shim.c`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-web/host/lp2_shim.c#L187-L505) remain byte-identical (`LP2_GLUE_ABI = 4`, `LP2_WIRE_SCHEMA = 2`, `LP2_MIN_PUBLIC_CAP = 52`, 18 `lp2_*` exports, binding only `LP2_ROOT_INIT`, `lakeport_lp2_create`, and `lakeport_lp2_step`).
2. **Frozen `Wire2` Schema 2 Untouched:** [`wire2.mjs`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/web-runtime/wire2.mjs#L21-L37) and [`Wire2.java`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/Wire2.java#L30-L45) keep raw frame magic `LPRT` (`0x5452504C` LE), `FRAME_VERSION = 1`, `SCHEMA_VERSION = 2`, 52-byte `RejectX` (`0x2500`), `Reply2` op tags (`0x2600`, `0x2610..0x2619`, `0x2620`, `0x2630`, `0x2640`), and held `Snapshot` tags (`0x2700`, `0x2701`) unchanged.
3. **Frozen `LPST` v1 Trailer Untouched:** [`StyledRoot.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-style/LakeportStyle/StyledRoot.lean#L100-L109) and [`LpstWire.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-style/LakeportStyle/LpstWire.lean#L30-L95) emit the exact [Doc 136 §1](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/136-lpcss-v1-and-styled-wire-contract.md#L12-L68) trailer (`0x5453504C` `"LPST"` LE, `lpstVersion = 1`, 16-byte footer, `op = 1` `UPSERT_NODE_STYLE`, `op = 2` `REMOVE_NODE_STYLE`), preserving `RejectX` grow-and-retry capacity accounting (`needPublic = replyLen + styleLen + 16`).

```mermaid
sequenceDiagram
  participant OS as "Browser History / Android Activity / iOS Scene"
  participant Host as "LakeportSession + Renderer (Web / Android / iOS)"
  participant Shim as "Frozen lp2_shim.c (Glue ABI 4)"
  participant Lean as "StyledRoot + StyledApp (RouterState Route)"

  Note over OS,Lean: Inbound Deep Link / Initial URL / popstate (NAMED_NAVIGATE = 3)
  OS->>Host: URL "/board/task/42?tab=notes" (or lakeport://board/task/42?tab=notes)
  Host->>Shim: Request2.named (tag 0x2404, id=3, LPDT (.string, .string url))
  Shim->>Lean: lakeport_lp2_step(ctx, req, pubCap, heldCap)
  Lean->>Lean: RouterState.navigateUrl routeCodec policy url
  Lean-->>Shim: Installed LPRT Reply2 ++ LPST Patch (UPSERT lp-url, lp-can-back)
  Shim-->>Host: LP2_FRAME_INSTALLED (status 2)
  Host->>OS: Atomic DOM/View commit + syncHistory (pushState/replaceState)

  Note over OS,Lean: Hardware / Gesture Back (NAMED_BACK = 4)
  OS->>Host: OnBackInvokedCallback / onBackPressed / iOS swipe-back
  alt renderer.canGoBack() == true (data-lp-can-back == "true")
    Host->>Shim: Request2.named (tag 0x2404, id=4, LPDT (.unit, .unit))
    Shim->>Lean: lakeport_lp2_step(ctx, req, pubCap, heldCap)
    Lean->>Lean: RouterState.stepBack (strictly decreases depth)
    Lean-->>Shim: Installed LPRT Reply2 ++ LPST Patch (updated lp-url, lp-can-back)
    Shim-->>Host: LP2_FRAME_INSTALLED (status 2)
  else renderer.canGoBack() == false (depth == 0)
    Host->>OS: Clean OS handoff (moveTaskToBack(true) / finish() / system gesture)
  end
```

### 4.2 Outbound Reflection (`Lean → Host`) via `LPST` `UPSERT_NODE_STYLE` `dataAttrs`

`<RouterShell>` attaches two standard pairs to `NodeStyle.dataAttrs` ([`StyledView.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-style/LakeportStyle/StyledView.lean#L108-L117)):

| Wire `attrName` (no `"data-"` prefix) | Wire `attrValue` (`str16` UTF-8) | Rendered DOM / `StyledDocument` Attribute | Semantics |
| :--- | :--- | :--- | :--- |
| `"lp-url"` | Canonical URL from `codec.toUrl state.activeRoute` (e.g. `"/board/task/42?tab=notes"`) | `data-lp-url="/board/task/42?tab=notes"` | Presence opts the session into host URL synchronization; value is the canonical active route URL |
| `"lp-can-back"` | `"true"` when `state.canGoBack = true`, else `"false"` | `data-lp-can-back="true"` or `"false"` | Tells native hosts whether `NAMED_BACK` (`4`) will consume an in-app back action (`stepBack.isSome`) |

On the wire, [`Lpst.pushUpsert`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-style/LakeportStyle/LpstWire.lean#L70-L79) encodes `s.dataAttrs` into the `attrCount : u16 LE` array at the tail of `UPSERT_NODE_STYLE` (`op = 1`, [Doc 136 §1.1](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/136-lpcss-v1-and-styled-wire-contract.md#L62-L65)). Because [`Lpst.diff`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-style/LakeportStyle/LpstWire.lean#L113-L126) compares per-node `NodeStyle` values against the live `StyleShadow` (`upserts_self_nil`), domain commits that do not alter `activeRoute` or `canGoBack` emit **zero `LPST` patch bytes** for `<RouterShell>`.

#### Exact Host Readers & Browser History Synchronization

1. **Web Runtime** ([`boot.mjs`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/web-runtime/boot.mjs), [`dom-renderer.mjs`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/web-runtime/dom-renderer.mjs)):
   - **DOM Reflection:** [`DomRenderer.#style`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/web-runtime/dom-renderer.mjs#L281-L288) prefixes `"data-"` onto every non-reserved `LPST` attribute, writing `data-lp-url` and `data-lp-can-back` onto `<RouterShell>`'s DOM element in the same synchronous commit as `Reply2.ops`.
   - **Session Readers:**
     - [`LakeportSession.currentUrl()`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/web-runtime/boot.mjs#L92-L97) iterates `this.styles.styles` (`StyleTable`), returning the value `v` for `k === 'lp-url'`, or `null` if the mounted root does not render `<RouterShell>`.
     - [`LakeportSession.canGoBack()`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/web-runtime/boot.mjs#L98-L103) iterates `this.styles.styles`, returning `v === 'true' || v === '1'` for `k === 'lp-can-back'`, or `false`.
   - **Bootstrap Deep-Link & `History` / `popstate` Loop Prevention** ([`boot()`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/web-runtime/boot.mjs#L260-L305)):
     - `browserUrl()` (lines 263–269) extracts `location.hash.slice(1)` when `location.hash` begins with `'#/'` (supporting static file servers without SPA rewrite rules), otherwise normalizing trailing `/index.html` to `'/'` and returning `pathname + (location.search || '')`.
     - **Opt-in Guard** (line 291): `if (session.currentUrl() !== null)` activates router synchronization only for routed roots; unrouted apps never touch `window.history` or attach `popstate` listeners.
     - **Initial Hydration** (lines 292–297): If `initUrl && initUrl !== '/' && initUrl !== session.currentUrl()`, `boot()` sets `syncingPop = true`, dispatches `session.navigate(initUrl)` (`NAMED_NAVIGATE`), clears `syncingPop = false` in `finally`, and calls `syncHistory(session, true)` to align the address bar with Lean's canonical `currentUrl()` via `history.replaceState({ lpUrl: u }, '', u)`.
     - **Forward Navigation** (lines 270–278, 286): On every subsequent installed commit, `onChange` invokes `syncHistory(s, false)`, calling `history.pushState({ lpUrl: u }, '', u)` whenever `!syncingPop && u !== lastSyncedUrl` (catching exceptions silently on `file://` or sandboxed `iframe` origins).
     - **Browser Back/Forward (`'popstate'`)** (lines 298–304): On `window` `'popstate'`, the listener reads `nextUrl = browserUrl() || '/'`, assigns `lastSyncedUrl = nextUrl` and `syncingPop = true` **before** calling `session.navigate(nextUrl)`, and resets `syncingPop = false` in `finally`—preventing `onChange` from pushing a duplicate history entry in response to a `popstate` navigation.

2. **Android Native Runtime** ([`LakeportAndroidRenderer.java`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java), [`StyledDocument.java`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/StyledDocument.java)):
   - [`StyledDocument.Element.dataAttr(String)`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/StyledDocument.java#L110-L114) exposes `LpstDecoder.NodeStyle.attr(name)` ([`LpstDecoder.java`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LpstDecoder.java#L77-L81)) to both `.lpcss` `[data-*]` selectors and host readers.
   - [`LakeportAndroidRenderer.currentUrl()`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java#L1184-L1190) walks `doc.preorder()` and returns the first non-null `e.dataAttr("lp-url")` (or `null` if unrouted).
   - [`LakeportAndroidRenderer.canGoBack()`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java#L1193-L1199) walks `doc.preorder()` and returns `"true".equals(v)` for the first non-null `e.dataAttr("lp-can-back")` (or `false`).

3. **iOS Native Runtime** (`packages/lakeport-ios/`):
   - Reads the first preorder node carrying `"lp-url"` and `"lp-can-back"` in its `LPST` `NodeStyle` table after each atomic `Reply2` + `LPST` commit, updating `interactivePopGestureRecognizer.isEnabled = renderer.canGoBack()` so edge-swipe gestures match Lean's exact back state.

### 4.3 Inbound Protocol (`Host → Lean`) via `Request2.named` (`0x2404`) and `DataCodec` (`LPDT`)

All host-originated navigation events enter the compiled Lean root as standard **`Request2.named`** frames (`tag = 0x2404`, [`wire2.mjs` line 246](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/web-runtime/wire2.mjs#L243-L247), [`Wire2.java` line 362](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/Wire2.java#L359-L363)) carrying a canonical **`DataCodec`** (`LPDT` magic `0x5444504C`, `grammarVersion = 1`, `moduleEpoch = 0`, [`Payload.lean` lines 5–27](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-data-codec/LakeportDataCodec/Payload.lean#L5-L27)) byte payload under standard deployment limits `Named.limits = ⟨512, 32, 16, _⟩` ([`App.lean` line 115](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-style/LakeportStyle/App.lean#L114-L115)).

#### Standard `Request2.named` Message Registry

| `messageId` | Web Constant ([`lpst.mjs`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/web-runtime/lpst.mjs#L25-L27)) | Android Constant ([`LakeportSession.java`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/LakeportSession.java#L29)) | Lean Constant (`LakeportStyle.Named`) | `moduleEpoch` | `DataCode` ([`Code.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-data-codec/LakeportDataCodec/Code.lean#L34-L41)) | `Term` ([`Term.lean`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-data-codec/LakeportDataCodec/Term.lean#L5-L19)) | `LPDT` Payload Size |
| :---: | :--- | :--- | :--- | :---: | :--- | :--- | :--- |
| **`1`** | *(configurable `commandAck.messageId`)* | `NAMED_SAVE_ACK` | `saveAckId = 1` | `0` | `.nat` (`0x02`) | `.nat rev` (`0x03 ++ blob(mag(rev))`) | `18 + natWidth(rev)` B |
| **`2`** | `DRAG_DROP_ID` | `NAMED_DRAG_DROP` | `dragDropId = 2` | `0` | `.prod .nat .nat` (`0x06 0x02 0x02`) | `.pair (.nat payload) (.nat zone)` | `26 + natWidth(p) + natWidth(z)` B |
| **`3`** | `NAVIGATE_ID` | `NAMED_NAVIGATE` | `navigateId = 3` | `0` | `.string` (`0x04`) | `.string url` (`0x06 ++ blob(utf8(url))`) | `18 + utf8ByteSize(url)` B (max URL `494` UTF-8 B at `maxBytes = 512`) |
| **`4`** | `BACK_ID` | `NAMED_BACK` | `backId = 4` | `0` | `.unit` (`0x00`) | `.unit` (`0x00`) | Fixed **`14` B** (`Request2` frame = **`72` B**) |

#### Exact Binary Framing of `NAMED_NAVIGATE` (`3`) and `NAMED_BACK` (`4`)

Outer `Request2.named` raw frame (`56 + 4 * floor((byteLength + 3) / 4)` bytes total):

```text
Offset  Type                     Value / Description
------  -----------------------  -------------------------------------------------------------
0x00    u32 LE                   0x5452504C ("LPRT" raw frame magic)
0x04    u32 LE                   1          (FRAME_VERSION)
0x08    u32 LE                   2          (SCHEMA_VERSION)
0x0C    u32 LE                   1          (nRecords = 1)
0x10    u32 LE                   0x00002404 (TAG_NAMED)
0x14    u32 LE                   7 + W      (nNum, where W = floor((byteLength + 3) / 4))
0x18    u32 LE [5]               [epoch.owner, epoch.lifetime, epoch.reload, transportSeq, 0]
0x2C    u32 LE                   messageId  (3 = NAMED_NAVIGATE, 4 = NAMED_BACK)
0x30    u32 LE                   byteLength (exact length of LPDT payload below)
0x34    u32 LE [W]               zero-padded little-endian u32 words of LPDT payload
0x34+4W u32 LE                   0          (nText = 0)
```

Inner `DataCodec` (`LPDT`) payload bytes:

- **`NAMED_NAVIGATE = 3`** (`encodeNavigate(url)` / `decodeNavigate(bytes)` in [`lpst.mjs` lines 161–169](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/web-runtime/lpst.mjs#L161-L169) and [`LakeportSession.java` lines 190–199](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/LakeportSession.java#L190-L199)):
  ```text
  4c 50 44 54              // u32 LE 0x5444504C ("LPDT")
  01 00 00 00              // u32 LE 1 (DATA_GRAMMAR_VERSION)
  00 00 00 00              // moduleEpoch = 0 (canonical magnitude of 0 has byteLen 0)
  04                       // DataCode.string (tag 4)
  06                       // Term.string (tag 6)
  <len : u32 LE>           // UTF-8 byte length of `url` (defaults to "/" if null/undefined)
  <utf8Bytes : len bytes>  // UTF-8 bytes of `url`
  ```
- **`NAMED_BACK = 4`** (`encodeBack()` in [`lpst.mjs` lines 172–174](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/web-runtime/lpst.mjs#L172-L174) and [`LakeportSession.java` lines 202–204](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/LakeportSession.java#L202-L204)):
  ```text
  4c 50 44 54  01 00 00 00  00 00 00 00  00  00   // 14 constant bytes: LPDT v1, epoch 0, .unit, .unit
  ```

#### Host Trigger Contracts Across Platforms

1. **Android Deep Links & App Links (`NAMED_NAVIGATE = 3`):**
   - [`LakeportActivity.handleIntent(Intent)`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportActivity.java#L122-L142) runs on initial launch in [`onCreate`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportActivity.java#L106) (immediately after `renderer.hydrate()`) and on warm re-entry in [`onNewIntent`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportActivity.java#L115-L120).
   - When `Intent.ACTION_VIEW.equals(intent.getAction())` and `Uri u = intent.getData()` is non-null:
     - Custom scheme URLs such as `lakeport://board/task/42?tab=notes` parse in `android.net.Uri` with `host = "board"`, `encodedPath = "/task/42"`, and `encodedQuery = "tab=notes"`. `handleIntent` normalizes non-empty `host` + `path` to `"/" + host + (path != null ? path : "")` → `"/board/task/42"`, and hostless URIs (`lakeport:///board/task/42`) to `path` (defaulting to `"/"`).
     - If `encodedQuery` is non-empty, `"?" + encodedQuery` is appended (`"/board/task/42?tab=notes"`) and dispatched via [`session.navigate(url)`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/LakeportSession.java#L206-L208).
2. **Android 13+ Predictive Back & Legacy Back (`NAMED_BACK = 4`):**
   - [`LakeportActivity.registerBack()`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportActivity.java#L260-L266) registers an `OnBackInvokedCallback` with `OnBackInvokedDispatcher.PRIORITY_DEFAULT` on API 33+ (`Build.VERSION.SDK_INT >= 33`) and unregisters it cleanly in [`onDestroy()`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportActivity.java#L282-L283); API < 33 routes through [`onBackPressed()`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportActivity.java#L270-L272).
   - Both invoke [`LakeportActivity.handleBack()`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportActivity.java#L245-L258):
     - If `renderer != null && session != null && session.terminal == null && renderer.canGoBack()`, `handleBack()` calls [`session.back()`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-android/java/dev/lakeport/runtime/LakeportSession.java#L210-L212) (`NAMED_BACK = 4`).
     - Otherwise (`renderer.canGoBack() == false`), `handleBack()` hands control back to Android: `moveTaskToBack(true)` when `isTaskRoot()` (matching Android 12+ launcher-root behavior while preserving the live process session), or `finish()` otherwise.
3. **iOS URL Schemes, Universal Links & Back Gestures (`NAMED_NAVIGATE = 3`, `NAMED_BACK = 4`):**
   - Custom URL schemes (`CFBundleURLTypes`, e.g. `lakeport://board/task/42?tab=notes` via `UISceneDelegate.scene(_:openURLContexts:)`) normalize `host + path + query` with the exact rule of `LakeportActivity.handleIntent`; Universal Links (`NSUserActivityTypeBrowsingWeb` via `scene(_:continue:)`) forward `webpageURL.path + query` directly to `session.navigate(url)`.
   - Interactive edge-pan back gestures and navigation bar back buttons dispatch `session.back()` (`NAMED_BACK = 4`) when `renderer.canGoBack()` is `true`, and yield to system gestures when `false`.

#### Lean Codec & `StyledApp` Integration (`LakeportStyle.Named`)

Extending [`LakeportStyle.Named`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-style/LakeportStyle/App.lean#L112-L149) with `navigateId = 3` and `backId = 4` follows the exact `DataCodec` pattern of `decodeDragDrop` and inherits `DataCodec.encoded_payload_roundtrip` ([`Payload.lean` lines 162–165](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-data-codec/LakeportDataCodec/Payload.lean#L162-L165)):

```lean
namespace LakeportStyle.Named
open Lakeport Lakeport.Signals Lakeport.Web
open Lakeport.DataCodec (Limits Bytes)

/-- Standard inbound router deep-link / URL navigation message id (`NAMED_NAVIGATE`). -/
def navigateId : Nat := 3

def encodeNavigate (url : String) : Except DataCodec.Error Bytes :=
  DataCodec.encodePayload limits ⟨0, .string, .string url⟩

def decodeNavigate (bytes : Bytes) : Except InboundError String := do
  let p ← (DataCodec.decodePayload limits bytes).mapError .codec
  if p.moduleEpoch != 0 then throw .wrongModuleEpoch
  match p.code, p.term with
  | .string, .string url => pure url
  | _, _ => throw (.codec .badTag)

/-- Standard inbound router back message id (`NAMED_BACK`). -/
def backId : Nat := 4

def encodeBack : Except DataCodec.Error Bytes :=
  DataCodec.encodePayload limits ⟨0, .unit, .unit⟩

def decodeBack (bytes : Bytes) : Except InboundError Unit := do
  let p ← (DataCodec.decodePayload limits bytes).mapError .codec
  if p.moduleEpoch != 0 then throw .wrongModuleEpoch
  match p.code, p.term with
  | .unit, .unit => pure ()
  | _, _ => throw (.codec .badTag)

theorem decodeNavigate_encodeNavigate (url : String) (bytes : Bytes)
    (h : encodeNavigate url = .ok bytes) :
    decodeNavigate bytes = .ok url := by
  have hrt := DataCodec.encoded_payload_roundtrip limits ⟨0, .string, .string url⟩ bytes h
  simp [decodeNavigate, hrt, Except.mapError]

theorem decodeBack_encodeBack (bytes : Bytes)
    (h : encodeBack = .ok bytes) :
    decodeBack bytes = .ok () := by
  have hrt := DataCodec.encoded_payload_roundtrip limits ⟨0, .unit, .unit⟩ bytes h
  simp [decodeBack, hrt, Except.mapError]

end LakeportStyle.Named
```

Wiring `Named.navigateId` and `Named.backId` into [`StyledApp`](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-style/LakeportStyle/App.lean#L32-L52) requires only two constructors on the application's inbound `Msg` type:

```lean
inductive AppMsg where
  | saveAck (rev : Nat)
  | dragDrop (payload zone : Nat)
  | navigate (url : String)
  | back

def decodeAppNamed (id : Nat) (bytes : Lakeport.DataCodec.Bytes) :
    Except LakeportStyle.InboundError AppMsg :=
  if id == 1 then .saveAck <$> LakeportStyle.Named.decodeNat bytes
  else if id == LakeportStyle.Named.dragDropId then
    (fun (p, z) => .dragDrop p z) <$> LakeportStyle.Named.decodeDragDrop bytes
  else if id == LakeportStyle.Named.navigateId then
    .navigate <$> LakeportStyle.Named.decodeNavigate bytes
  else if id == LakeportStyle.Named.backId then
    (fun _ => .back) <$> LakeportStyle.Named.decodeBack bytes
  else
    .error .unknownMessage
```
