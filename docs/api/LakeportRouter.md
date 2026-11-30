# LakeportRouter API Reference

> Generated directly from Lean 4.35 `Lean.Environment` declarations by `tools/api-docs/generate.sh`.
> Do not edit by hand; update docstrings in the Lean sources and run `bash tools/api-docs/generate.sh`.

**Modules:** `LakeportRouter.Protocol`, `LakeportRouter.Url`, `LakeportRouter.State`, `LakeportRouter.UI`, `LakeportRouter.RouterLaws`
**Public declarations:** 62 API declarations, 32 theorems/proofs

## Namespaces

- `LakeportRouter` (36 API, 5 proofs)
- `LakeportRouter.Presentation` (0 API, 1 proofs)
- `LakeportRouter.RouterState` (23 API, 23 proofs)
- `LakeportRouter.UrlCodec` (3 API, 3 proofs)

## Namespace `LakeportRouter`

### `LakeportRouter.RouterState` (structure)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:18`

```lean
structure LakeportRouter.RouterState : Type → Type
```

Pure router state over typed `Route`.

**Fields:**

- `root` : `{Route : Type} → LakeportRouter.RouterState Route → LakeportRouter.Location Route` (`packages/lakeport-router/src/LakeportRouter/State.lean:20`)
- `pushed` : `{Route : Type} → LakeportRouter.RouterState Route → List (LakeportRouter.Location Route)` (`packages/lakeport-router/src/LakeportRouter/State.lean:21`)
- `sheet` : `{Route : Type} → LakeportRouter.RouterState Route → Option (LakeportRouter.Location Route)` (`packages/lakeport-router/src/LakeportRouter/State.lean:22`)
- `drawerOpen` : `{Route : Type} → LakeportRouter.RouterState Route → Bool` (`packages/lakeport-router/src/LakeportRouter/State.lean:23`)

### `LakeportRouter.TabItem` (structure)

- **Module:** `LakeportRouter.UI`
- **Source:** `packages/lakeport-router/src/LakeportRouter/UI.lp:11`

```lean
structure LakeportRouter.TabItem : Type → Type
```

One entry in `NavTabs` or `DrawerShell`.

**Fields:**

- `key` : `{E : Type} → LakeportRouter.TabItem E → Nat` (`packages/lakeport-router/src/LakeportRouter/UI.lp:13`)
- `label` : `{E : Type} → LakeportRouter.TabItem E → String` (`packages/lakeport-router/src/LakeportRouter/UI.lp:14`)
- `badge` : `{E : Type} → LakeportRouter.TabItem E → Option String` (`packages/lakeport-router/src/LakeportRouter/UI.lp:15`)
- `active` : `{E : Type} → LakeportRouter.TabItem E → Bool` (`packages/lakeport-router/src/LakeportRouter/UI.lp:16`)
- `onPress` : `{E : Type} → LakeportRouter.TabItem E → E` (`packages/lakeport-router/src/LakeportRouter/UI.lp:17`)

### `LakeportRouter.UrlCodec` (structure)

- **Module:** `LakeportRouter.Url`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Url.lean:145`

```lean
structure LakeportRouter.UrlCodec : Type → Type
```

Bidirectional segment codec for a typed route sum/inductive.

**Fields:**

- `toSegments` : `{Route : Type} → LakeportRouter.UrlCodec Route → Route → List String` (`packages/lakeport-router/src/LakeportRouter/Url.lean:147`)
- `ofSegments` : `{Route : Type} → LakeportRouter.UrlCodec Route → List String → Option Route` (`packages/lakeport-router/src/LakeportRouter/Url.lean:148`)

### `LakeportRouter.Location` (structure)

- **Module:** `LakeportRouter.Url`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Url.lean:158`

```lean
structure LakeportRouter.Location : Type → Type
```

A typed path with opaque, undecoded URL suffixes.

**Fields:**

- `route` : `{Route : Type} → LakeportRouter.Location Route → Route` (`packages/lakeport-router/src/LakeportRouter/Url.lean:160`)
- `query` : `{Route : Type} → LakeportRouter.Location Route → Option String` (`packages/lakeport-router/src/LakeportRouter/Url.lean:161`)
- `fragment` : `{Route : Type} → LakeportRouter.Location Route → Option String` (`packages/lakeport-router/src/LakeportRouter/Url.lean:162`)

### `LakeportRouter.LawfulUrlCodec` (class)

- **Module:** `LakeportRouter.Url`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Url.lean:150`

```lean
class LakeportRouter.LawfulUrlCodec : {Route : Type} → LakeportRouter.UrlCodec Route → Prop
```

Proof obligation that `ofSegments` is a left inverse to `toSegments`.

**Fields:**

- `ofSegments_toSegments` : `∀ {Route : Type} {c : LakeportRouter.UrlCodec Route} [self : LakeportRouter.LawfulUrlCodec c] (r : Route), c.ofSegments (c.toSegments r) = some r` (`packages/lakeport-router/src/LakeportRouter/Url.lean:152`)

### `LakeportRouter.RouterMsg` (inductive)

- **Module:** `LakeportRouter.Protocol`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Protocol.lean:22`

```lean
inductive LakeportRouter.RouterMsg : Type
```

Decoded inbound host navigation message.

**Constructors:**

- `navigate` : `String → LakeportRouter.RouterMsg` (`packages/lakeport-router/src/LakeportRouter/Protocol.lean:24`)
- `back` : `LakeportRouter.RouterMsg` (`packages/lakeport-router/src/LakeportRouter/Protocol.lean:25`)

### `LakeportRouter.Presentation` (inductive)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:11`

```lean
inductive LakeportRouter.Presentation : Type
```

How a route is presented when navigated to by URL or deep link.

**Constructors:**

- `tab` : `LakeportRouter.Presentation` (`packages/lakeport-router/src/LakeportRouter/State.lean:13`)
- `push` : `LakeportRouter.Presentation` (`packages/lakeport-router/src/LakeportRouter/State.lean:14`)
- `sheet` : `LakeportRouter.Presentation` (`packages/lakeport-router/src/LakeportRouter/State.lean:15`)

### `LakeportRouter.routerLimits` (def)

- **Module:** `LakeportRouter.Protocol`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Protocol.lean:13`

```lean
def LakeportRouter.routerLimits : Lakeport.DataCodec.Limits
```

Payload limits for router named messages (`⟨2048, 32, 16⟩`).

### `LakeportRouter.navigateId` (def)

- **Module:** `LakeportRouter.Protocol`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Protocol.lean:16`

```lean
def LakeportRouter.navigateId : Nat
```

Inbound named-message id for deep-link / URL navigation (`named` 3).

### `LakeportRouter.backId` (def)

- **Module:** `LakeportRouter.Protocol`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Protocol.lean:19`

```lean
def LakeportRouter.backId : Nat
```

Inbound named-message id for host back navigation (`named` 4).

### `LakeportRouter.encodeNavigate` (def)

- **Module:** `LakeportRouter.Protocol`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Protocol.lean:28`

```lean
def LakeportRouter.encodeNavigate : String → Except Lakeport.DataCodec.Error Lakeport.DataCodec.Bytes
```

Encode a `navigate` DataCodec payload (`moduleEpoch = 0`, `.string`).

### `LakeportRouter.decodeNavigate` (def)

- **Module:** `LakeportRouter.Protocol`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Protocol.lean:32`

```lean
def LakeportRouter.decodeNavigate : Lakeport.DataCodec.Bytes → Except LakeportStyle.InboundError String
```

Decode a `navigate` DataCodec payload (`named` 3).

### `LakeportRouter.encodeBack` (def)

- **Module:** `LakeportRouter.Protocol`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Protocol.lean:40`

```lean
def LakeportRouter.encodeBack : Except Lakeport.DataCodec.Error Lakeport.DataCodec.Bytes
```

Encode a `back` DataCodec payload (`moduleEpoch = 0`, `.unit`).

### `LakeportRouter.decodeBack` (def)

- **Module:** `LakeportRouter.Protocol`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Protocol.lean:44`

```lean
def LakeportRouter.decodeBack : Lakeport.DataCodec.Bytes → Except LakeportStyle.InboundError Unit
```

Decode a `back` DataCodec payload (`named` 4).

### `LakeportRouter.decodeRouterNamed?` (def)

- **Module:** `LakeportRouter.Protocol`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Protocol.lean:52`

```lean
def LakeportRouter.decodeRouterNamed? : Nat → Lakeport.DataCodec.Bytes → Option (Except LakeportStyle.InboundError LakeportRouter.RouterMsg)
```

Decode `navigateId` (3) or `backId` (4); returns `none` for application-specific message ids.

### `LakeportRouter.RouterShell` (def)

- **Module:** `LakeportRouter.UI`
- **Source:** `packages/lakeport-router/src/LakeportRouter/UI.lp:19`

```lean
def LakeportRouter.RouterShell : {E F : Type} →
  String →
    optParam Bool false →
      optParam (Option String) none →
        optParam (LakeportStyle.Slots E F) { slots := [] } → LakeportStyle.StyledView E F
```

Root router wrapper with typed URL and document/window title reflection. Back affordances belong to the application.

### `LakeportRouter.NavLink` (def)

- **Module:** `LakeportRouter.UI`
- **Source:** `packages/lakeport-router/src/LakeportRouter/UI.lp:26`

```lean
def LakeportRouter.NavLink : {E F : Type} →
  String →
    optParam (Option E) none →
      optParam ViewApi.LinkTarget ViewApi.LinkTarget.self →
        optParam (Option String) none →
          optParam Bool false →
            optParam Bool true →
              optParam LakeportStyle.Attrs { } →
                optParam (LakeportStyle.Slots E F) { slots := [] } → LakeportStyle.StyledView E F
```

Semantic navigation link emitting a real `<a href>` element with typed target/rel and optional SPA route interception.

### `LakeportRouter.NavTabs` (def)

- **Module:** `LakeportRouter.UI`
- **Source:** `packages/lakeport-router/src/LakeportRouter/UI.lp:41`

```lean
def LakeportRouter.NavTabs : {E F : Type} → List (LakeportRouter.TabItem E) → LakeportStyle.StyledView E F
```

Keyed segmented tab bar for root routes.

### `LakeportRouter.StackHeader` (def)

- **Module:** `LakeportRouter.UI`
- **Source:** `packages/lakeport-router/src/LakeportRouter/UI.lp:50`

```lean
def LakeportRouter.StackHeader : {E F : Type} →
  String →
    optParam String "" →
      optParam Bool false → optParam String "← Back" → E → LakeportStyle.StyledView E F
```

Header bar for pushed stack screens with an optional back button and subtitle.

### `LakeportRouter.ResponsiveSheet` (def)

- **Module:** `LakeportRouter.UI`
- **Source:** `packages/lakeport-router/src/LakeportRouter/UI.lp:63`

```lean
def LakeportRouter.ResponsiveSheet : {E F : Type} →
  String →
    optParam String "" →
      optParam String "neutral" →
        E →
          optParam (Option (LakeportStyle.StyledView E F)) none →
            optParam (LakeportStyle.Slots E F) { slots := [] } → LakeportStyle.StyledView E F
```

Adaptive sheet: bottom sheet with grabber pill below `768px`, right `400px` panel at `>= 768px`.

### `LakeportRouter.DrawerShell` (def)

- **Module:** `LakeportRouter.UI`
- **Source:** `packages/lakeport-router/src/LakeportRouter/UI.lp:85`

```lean
def LakeportRouter.DrawerShell : {E F : Type} →
  String →
    optParam String "" →
      E → List (LakeportRouter.TabItem E) → optParam String "" → LakeportStyle.StyledView E F
```

Slide-over left navigation drawer (`300px` panel + Escape-enabled backdrop).

### `LakeportRouter.stripHashRoute` (def)

- **Module:** `LakeportRouter.Url`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Url.lean:8`

```lean
def LakeportRouter.stripHashRoute : String → String
```

Strip a leading `'#'` when `raw` is a hash-route of the form `"#/..."`.

### `LakeportRouter.dropQueryAndHash` (def)

- **Module:** `LakeportRouter.Url`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Url.lean:14`

```lean
def LakeportRouter.dropQueryAndHash : String → String
```

Keep characters before any `'?'` query or `'#'` fragment.

### `LakeportRouter.splitSlashAux` (def)

- **Module:** `LakeportRouter.Url`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Url.lean:18`

```lean
def LakeportRouter.splitSlashAux : List Char → List Char → List (List Char)
```

Split a `List Char` on `'/'`, dropping empty segments and reversing accumulated chunks.

### `LakeportRouter.parsePathSegments` (def)

- **Module:** `LakeportRouter.Url`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Url.lean:26`

```lean
def LakeportRouter.parsePathSegments : String → List String
```

Parse a raw URL or path into non-empty path segments (handling `"/..."` and `"#/..."`).

### `LakeportRouter.formatSegments` (def)

- **Module:** `LakeportRouter.Url`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Url.lean:31`

```lean
def LakeportRouter.formatSegments : List String → String
```

Format path segments as a canonical `"/"`-prefixed URL path.

### `LakeportRouter.digitChar` (def)

- **Module:** `LakeportRouter.Url`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Url.lean:37`

```lean
def LakeportRouter.digitChar : Nat → Char
```

ASCII digit character `'0' .. '9'` for `d < 10`.

### `LakeportRouter.charDigit?` (def)

- **Module:** `LakeportRouter.Url`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Url.lean:41`

```lean
def LakeportRouter.charDigit? : Char → Option Nat
```

Parse a single ASCII digit character `'0' .. '9'`.

### `LakeportRouter.natToDigitsPos` (def)

- **Module:** `LakeportRouter.Url`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Url.lean:60`

```lean
def LakeportRouter.natToDigitsPos : Nat → List Char
```

Decimal digit list of `n` (always non-empty; `0` encodes as `['0']`).

### `LakeportRouter.natToDigitsAux` (def)

- **Module:** `LakeportRouter.Url`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Url.lean:69`

```lean
def LakeportRouter.natToDigitsAux : Nat → List Char → List Char
```

Tail-recursive helper accumulating trailing digits onto `acc`.

### `LakeportRouter.parseDigitsAcc` (def)

- **Module:** `LakeportRouter.Url`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Url.lean:78`

```lean
def LakeportRouter.parseDigitsAcc : List Char → Nat → Option Nat
```

Parse decimal digits with base-10 accumulator `acc`.

### `LakeportRouter.encodeNatSeg` (def)

- **Module:** `LakeportRouter.Url`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Url.lean:86`

```lean
def LakeportRouter.encodeNatSeg : Nat → String
```

Encode `n` as a decimal URL segment string.

### `LakeportRouter.decodeNatSeg` (def)

- **Module:** `LakeportRouter.Url`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Url.lean:90`

```lean
def LakeportRouter.decodeNatSeg : String → Option Nat
```

Decode a non-empty decimal URL segment string into a `Nat`.

### `LakeportRouter.splitComponent` (def)

- **Module:** `LakeportRouter.Url`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Url.lean:165`

```lean
def LakeportRouter.splitComponent : Char → String → String × Option String
```

Split only the first delimiter, preserving a present-empty component.

### `LakeportRouter.urlSuffixes` (def)

- **Module:** `LakeportRouter.Url`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Url.lean:173`

```lean
def LakeportRouter.urlSuffixes : String → Option String × Option String
```

Query is delimited before the fragment; a question mark inside a fragment is opaque.

### `LakeportRouter.formatSuffix` (def)

- **Module:** `LakeportRouter.Url`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Url.lean:189`

```lean
def LakeportRouter.formatSuffix : String → Option String → String
```

Format an optional URL suffix (such as query `"?"` or fragment `"#"`) when present.

<details>
<summary>Proofs / Theorems in `LakeportRouter` (5)</summary>

- **`LakeportRouter.charDigit?_digitChar`** (proof, `packages/lakeport-router/src/LakeportRouter/Url.lean:46`)
  ```lean
  theorem LakeportRouter.charDigit?_digitChar : ∀ {d : Nat}, d < 10 → LakeportRouter.charDigit? (LakeportRouter.digitChar d) = some d
  ```
- **`LakeportRouter.natToDigitsPos_ne_nil`** (proof, `packages/lakeport-router/src/LakeportRouter/Url.lean:96`)
  ```lean
  theorem LakeportRouter.natToDigitsPos_ne_nil : ∀ (n : Nat), LakeportRouter.natToDigitsPos n ≠ []
  ```
- **`LakeportRouter.parseDigitsAcc_append`** (proof, `packages/lakeport-router/src/LakeportRouter/Url.lean:100`)
  ```lean
  theorem LakeportRouter.parseDigitsAcc_append : ∀ (cs₁ cs₂ : List Char) (acc : Nat), LakeportRouter.parseDigitsAcc (cs₁ ++ cs₂) acc = match LakeportRouter.parseDigitsAcc cs₁ acc with | some a => LakeportRouter.parseDigitsAcc cs₂ a | none => none
  ```
- **`LakeportRouter.parseDigitsAcc_natToDigitsPos`** (proof, `packages/lakeport-router/src/LakeportRouter/Url.lean:113`)
  ```lean
  theorem LakeportRouter.parseDigitsAcc_natToDigitsPos : ∀ (n : Nat), LakeportRouter.parseDigitsAcc (LakeportRouter.natToDigitsPos n) 0 = some n
  ```
- **`LakeportRouter.decodeNatSeg_encodeNatSeg`** (proof, `packages/lakeport-router/src/LakeportRouter/Url.lean:133`)
  ```lean
  theorem LakeportRouter.decodeNatSeg_encodeNatSeg : ∀ (n : Nat), LakeportRouter.decodeNatSeg (LakeportRouter.encodeNatSeg n) = some n
  ```

</details>

## Namespace `LakeportRouter.Presentation`

<details>
<summary>Proofs / Theorems in `LakeportRouter.Presentation` (1)</summary>

- **`LakeportRouter.Presentation.ofNat_ctorIdx`** (proof, `packages/lakeport-router/src/LakeportRouter/State.lean:1`)
  ```lean
  theorem LakeportRouter.Presentation.ofNat_ctorIdx : ∀ (x : LakeportRouter.Presentation), LakeportRouter.Presentation.ofNat x.ctorIdx = x
  ```

</details>

## Namespace `LakeportRouter.RouterState`

### `LakeportRouter.RouterState.ofRoot` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:28`

```lean
def LakeportRouter.RouterState.ofRoot : {Route : Type} → Route → LakeportRouter.RouterState Route
```

Initial router state rooted at `r` with empty stack, no sheet, and closed drawer.

### `LakeportRouter.RouterState.stackTopLocation` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:32`

```lean
def LakeportRouter.RouterState.stackTopLocation : {Route : Type} → LakeportRouter.RouterState Route → LakeportRouter.Location Route
```

Top of the main stack (`pushed` head if non-empty, otherwise `root`).

### `LakeportRouter.RouterState.stackTop` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:38`

```lean
def LakeportRouter.RouterState.stackTop : {Route : Type} → LakeportRouter.RouterState Route → Route
```

Domain route at the top of the main stack.

### `LakeportRouter.RouterState.activeLocation` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:41`

```lean
def LakeportRouter.RouterState.activeLocation : {Route : Type} → LakeportRouter.RouterState Route → LakeportRouter.Location Route
```

Full visible location; sheets override the main stack.

### `LakeportRouter.RouterState.activeRoute` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:45`

```lean
def LakeportRouter.RouterState.activeRoute : {Route : Type} → LakeportRouter.RouterState Route → Route
```

Domain route of the visible location.

### `LakeportRouter.RouterState.stackDepth` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:48`

```lean
def LakeportRouter.RouterState.stackDepth : {Route : Type} → LakeportRouter.RouterState Route → Nat
```

Number of entries on the stack (`root` plus `pushed`).

### `LakeportRouter.RouterState.canPopStack` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:52`

```lean
def LakeportRouter.RouterState.canPopStack : {Route : Type} → LakeportRouter.RouterState Route → Bool
```

Whether `popStack` will remove a pushed route.

### `LakeportRouter.RouterState.switchTab` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:56`

```lean
def LakeportRouter.RouterState.switchTab : {Route : Type} → LakeportRouter.RouterState Route → Route → LakeportRouter.RouterState Route
```

Switch root tab, clearing pushed stack, active sheet, and drawer.

### `LakeportRouter.RouterState.push` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:61`

```lean
def LakeportRouter.RouterState.push : {Route : Type} → LakeportRouter.RouterState Route → Route → LakeportRouter.RouterState Route
```

Push a route onto the stack, closing any transient sheet or drawer.

### `LakeportRouter.RouterState.popStack` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:65`

```lean
def LakeportRouter.RouterState.popStack : {Route : Type} → LakeportRouter.RouterState Route → LakeportRouter.RouterState Route
```

Pop the top pushed route if present; no-op at root.

### `LakeportRouter.RouterState.openSheet` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:71`

```lean
def LakeportRouter.RouterState.openSheet : {Route : Type} → LakeportRouter.RouterState Route → Route → LakeportRouter.RouterState Route
```

Present `r` as a responsive sheet, closing the drawer if open.

### `LakeportRouter.RouterState.closeSheet` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:75`

```lean
def LakeportRouter.RouterState.closeSheet : {Route : Type} → LakeportRouter.RouterState Route → LakeportRouter.RouterState Route
```

Dismiss the active sheet if any.

### `LakeportRouter.RouterState.setDrawer` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:79`

```lean
def LakeportRouter.RouterState.setDrawer : {Route : Type} → LakeportRouter.RouterState Route → Bool → LakeportRouter.RouterState Route
```

Explicitly open or close the navigation drawer.

### `LakeportRouter.RouterState.toggleDrawer` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:83`

```lean
def LakeportRouter.RouterState.toggleDrawer : {Route : Type} → LakeportRouter.RouterState Route → LakeportRouter.RouterState Route
```

Toggle the navigation drawer.

### `LakeportRouter.RouterState.stepBack` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:87`

```lean
def LakeportRouter.RouterState.stepBack : {Route : Type} → LakeportRouter.RouterState Route → Option (LakeportRouter.RouterState Route)
```

One back-navigation step: dismiss sheet first, then close drawer, then pop stack.

### `LakeportRouter.RouterState.applyBack` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:99`

```lean
def LakeportRouter.RouterState.applyBack : {Route : Type} → LakeportRouter.RouterState Route → LakeportRouter.RouterState Route
```

Total back transition (returns `s` unchanged when at root with no overlays).

### `LakeportRouter.RouterState.canGoBack` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:103`

```lean
def LakeportRouter.RouterState.canGoBack : {Route : Type} → LakeportRouter.RouterState Route → Bool
```

True iff `stepBack` produces a transition.

### `LakeportRouter.RouterState.navMeasure` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:107`

```lean
def LakeportRouter.RouterState.navMeasure : {Route : Type} → LakeportRouter.RouterState Route → Nat
```

Well-founded termination measure strictly decreased by every `stepBack`.

### `LakeportRouter.RouterState.withLocation` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:111`

```lean
def LakeportRouter.RouterState.withLocation : {Route : Type} →
  LakeportRouter.RouterState Route →
    LakeportRouter.Location Route → LakeportRouter.RouterState Route
```

Replace the complete active entry.

### `LakeportRouter.RouterState.currentUrl` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:118`

```lean
def LakeportRouter.RouterState.currentUrl : {Route : Type} → LakeportRouter.UrlCodec Route → LakeportRouter.RouterState Route → String
```

Canonical URL path of `s.activeRoute` under `c`.

### `LakeportRouter.RouterState.navigateRoute` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:122`

```lean
def LakeportRouter.RouterState.navigateRoute : {Route : Type} →
  (Route → LakeportRouter.Presentation) →
    LakeportRouter.RouterState Route → Route → LakeportRouter.RouterState Route
```

Transition to `r` according to its `Presentation` class (`.tab`, `.push`, `.sheet`).

### `LakeportRouter.RouterState.navigateLocation` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:130`

```lean
def LakeportRouter.RouterState.navigateLocation : {Route : Type} →
  (Route → LakeportRouter.Presentation) →
    LakeportRouter.RouterState Route →
      LakeportRouter.Location Route → LakeportRouter.RouterState Route
```

Navigate a complete location while classifying only its domain route.

### `LakeportRouter.RouterState.navigateUrl` (def)

- **Module:** `LakeportRouter.State`
- **Source:** `packages/lakeport-router/src/LakeportRouter/State.lean:135`

```lean
def LakeportRouter.RouterState.navigateUrl : {Route : Type} →
  LakeportRouter.UrlCodec Route →
    (Route → LakeportRouter.Presentation) →
      Route → LakeportRouter.RouterState Route → String → LakeportRouter.RouterState Route
```

Parse `rawUrl` with `c` (defaulting to `fallback`) and apply `navigateRoute`.

<details>
<summary>Proofs / Theorems in `LakeportRouter.RouterState` (23)</summary>

- **`LakeportRouter.RouterState.ofRoot_activeRoute`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:9`)
  ```lean
  theorem LakeportRouter.RouterState.ofRoot_activeRoute : ∀ {Route : Type} (r : Route), (LakeportRouter.RouterState.ofRoot r).activeRoute = r
  ```
- **`LakeportRouter.RouterState.ofRoot_stackTop`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:12`)
  ```lean
  theorem LakeportRouter.RouterState.ofRoot_stackTop : ∀ {Route : Type} (r : Route), (LakeportRouter.RouterState.ofRoot r).stackTop = r
  ```
- **`LakeportRouter.RouterState.ofRoot_stackDepth`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:15`)
  ```lean
  theorem LakeportRouter.RouterState.ofRoot_stackDepth : ∀ {Route : Type} (r : Route), (LakeportRouter.RouterState.ofRoot r).stackDepth = 1
  ```
- **`LakeportRouter.RouterState.ofRoot_navMeasure`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:18`)
  ```lean
  theorem LakeportRouter.RouterState.ofRoot_navMeasure : ∀ {Route : Type} (r : Route), (LakeportRouter.RouterState.ofRoot r).navMeasure = 0
  ```
- **`LakeportRouter.RouterState.ofRoot_canGoBack`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:21`)
  ```lean
  theorem LakeportRouter.RouterState.ofRoot_canGoBack : ∀ {Route : Type} (r : Route), (LakeportRouter.RouterState.ofRoot r).canGoBack = false
  ```
- **`LakeportRouter.RouterState.ofRoot_stepBack`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:24`)
  ```lean
  theorem LakeportRouter.RouterState.ofRoot_stepBack : ∀ {Route : Type} (r : Route), (LakeportRouter.RouterState.ofRoot r).stepBack = none
  ```
- **`LakeportRouter.RouterState.applyBack_ofRoot`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:27`)
  ```lean
  theorem LakeportRouter.RouterState.applyBack_ofRoot : ∀ {Route : Type} (r : Route), (LakeportRouter.RouterState.ofRoot r).applyBack = LakeportRouter.RouterState.ofRoot r
  ```
- **`LakeportRouter.RouterState.switchTab_activeRoute`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:30`)
  ```lean
  theorem LakeportRouter.RouterState.switchTab_activeRoute : ∀ {Route : Type} (s : LakeportRouter.RouterState Route) (r : Route), (s.switchTab r).activeRoute = r
  ```
- **`LakeportRouter.RouterState.switchTab_navMeasure`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:33`)
  ```lean
  theorem LakeportRouter.RouterState.switchTab_navMeasure : ∀ {Route : Type} (s : LakeportRouter.RouterState Route) (r : Route), (s.switchTab r).navMeasure = 0
  ```
- **`LakeportRouter.RouterState.switchTab_canGoBack`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:36`)
  ```lean
  theorem LakeportRouter.RouterState.switchTab_canGoBack : ∀ {Route : Type} (s : LakeportRouter.RouterState Route) (r : Route), (s.switchTab r).canGoBack = false
  ```
- **`LakeportRouter.RouterState.switchTab_idempotent`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:39`)
  ```lean
  theorem LakeportRouter.RouterState.switchTab_idempotent : ∀ {Route : Type} (s : LakeportRouter.RouterState Route) (r : Route), (s.switchTab r).switchTab r = s.switchTab r
  ```
- **`LakeportRouter.RouterState.push_activeRoute`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:42`)
  ```lean
  theorem LakeportRouter.RouterState.push_activeRoute : ∀ {Route : Type} (s : LakeportRouter.RouterState Route) (r : Route), (s.push r).activeRoute = r
  ```
- **`LakeportRouter.RouterState.push_stackTop`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:45`)
  ```lean
  theorem LakeportRouter.RouterState.push_stackTop : ∀ {Route : Type} (s : LakeportRouter.RouterState Route) (r : Route), (s.push r).stackTop = r
  ```
- **`LakeportRouter.RouterState.push_stackDepth`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:48`)
  ```lean
  theorem LakeportRouter.RouterState.push_stackDepth : ∀ {Route : Type} (s : LakeportRouter.RouterState Route) (r : Route), (s.push r).stackDepth = s.stackDepth + 1
  ```
- **`LakeportRouter.RouterState.push_canGoBack`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:53`)
  ```lean
  theorem LakeportRouter.RouterState.push_canGoBack : ∀ {Route : Type} (s : LakeportRouter.RouterState Route) (r : Route), (s.push r).canGoBack = true
  ```
- **`LakeportRouter.RouterState.stepBack_push`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:56`)
  ```lean
  theorem LakeportRouter.RouterState.stepBack_push : ∀ {Route : Type} (s : LakeportRouter.RouterState Route) (r : Route), (s.push r).stepBack = some { root := s.root, pushed := s.pushed }
  ```
- **`LakeportRouter.RouterState.openSheet_activeRoute`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:59`)
  ```lean
  theorem LakeportRouter.RouterState.openSheet_activeRoute : ∀ {Route : Type} (s : LakeportRouter.RouterState Route) (r : Route), (s.openSheet r).activeRoute = r
  ```
- **`LakeportRouter.RouterState.openSheet_canGoBack`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:62`)
  ```lean
  theorem LakeportRouter.RouterState.openSheet_canGoBack : ∀ {Route : Type} (s : LakeportRouter.RouterState Route) (r : Route), (s.openSheet r).canGoBack = true
  ```
- **`LakeportRouter.RouterState.stepBack_openSheet`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:65`)
  ```lean
  theorem LakeportRouter.RouterState.stepBack_openSheet : ∀ {Route : Type} (s : LakeportRouter.RouterState Route) (r : Route), (s.openSheet r).stepBack = some { root := s.root, pushed := s.pushed }
  ```
- **`LakeportRouter.RouterState.closeSheet_idempotent`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:68`)
  ```lean
  theorem LakeportRouter.RouterState.closeSheet_idempotent : ∀ {Route : Type} (s : LakeportRouter.RouterState Route), s.closeSheet.closeSheet = s.closeSheet
  ```
- **`LakeportRouter.RouterState.activeLocation_navigateLocation`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:81`)
  ```lean
  theorem LakeportRouter.RouterState.activeLocation_navigateLocation : ∀ {Route : Type} (classify : Route → LakeportRouter.Presentation) (s : LakeportRouter.RouterState Route) (l : LakeportRouter.Location Route), (LakeportRouter.RouterState.navigateLocation classify s l).activeLocation = l
  ```
  Location navigation retains every component, for every presentation.
- **`LakeportRouter.RouterState.activeLocation_push`** (proof, `packages/lakeport-router/src/LakeportRouter/RouterLaws.lean:88`)
  ```lean
  theorem LakeportRouter.RouterState.activeLocation_push : ∀ {Route : Type} (s : LakeportRouter.RouterState Route) (r : Route), (s.push r).activeLocation = { route := r }
  ```
- **`LakeportRouter.RouterState.activeRoute_navigateRoute`** (proof, `packages/lakeport-router/src/LakeportRouter/State.lean:172`)
  ```lean
  theorem LakeportRouter.RouterState.activeRoute_navigateRoute : ∀ {Route : Type} (classify : Route → LakeportRouter.Presentation) (s : LakeportRouter.RouterState Route) (r : Route), (LakeportRouter.RouterState.navigateRoute classify s r).activeRoute = r
  ```

</details>

## Namespace `LakeportRouter.UrlCodec`

### `LakeportRouter.UrlCodec.formatPath` (def)

- **Module:** `LakeportRouter.Url`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Url.lean:154`

```lean
def LakeportRouter.UrlCodec.formatPath : {Route : Type} → LakeportRouter.UrlCodec Route → Route → String
```

Canonical `"/"`-prefixed URL string for route `r`.

### `LakeportRouter.UrlCodec.parseUrl` (def)

- **Module:** `LakeportRouter.Url`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Url.lean:178`

```lean
def LakeportRouter.UrlCodec.parseUrl : {Route : Type} → LakeportRouter.UrlCodec Route → String → Option (LakeportRouter.Location Route)
```

Parse a path or hash route, retaining every suffix byte without decoding.

### `LakeportRouter.UrlCodec.formatUrl` (def)

- **Module:** `LakeportRouter.Url`
- **Source:** `packages/lakeport-router/src/LakeportRouter/Url.lean:194`

```lean
def LakeportRouter.UrlCodec.formatUrl : {Route : Type} → LakeportRouter.UrlCodec Route → LakeportRouter.Location Route → String
```

Canonical path spelling, with suffix presence and contents preserved.

<details>
<summary>Proofs / Theorems in `LakeportRouter.UrlCodec` (3)</summary>

- **`LakeportRouter.UrlCodec.parseUrl_route`** (proof, `packages/lakeport-router/src/LakeportRouter/Url.lean:183`)
  ```lean
  theorem LakeportRouter.UrlCodec.parseUrl_route : ∀ {Route : Type} (c : LakeportRouter.UrlCodec Route) (raw : String), Option.map (fun x ↦ x.route) (c.parseUrl raw) = c.ofSegments (LakeportRouter.parsePathSegments raw)
  ```
  Explicit domain projection for applications and existing route-only proofs.
- **`LakeportRouter.UrlCodec.parseUrl_formatUrl`** (proof, `packages/lakeport-router/src/LakeportRouter/Url.lean:198`)
  ```lean
  theorem LakeportRouter.UrlCodec.parseUrl_formatUrl : ∀ {Route : Type} (c : LakeportRouter.UrlCodec Route) [LakeportRouter.LawfulUrlCodec c] (l : LakeportRouter.Location Route), LakeportRouter.parsePathSegments (c.formatUrl l) = c.toSegments l.route → LakeportRouter.urlSuffixes (c.formatUrl l) = (l.query, l.fragment) → c.parseUrl (c.formatUrl l) = some l
  ```
  Path round trip and raw component boundaries are explicit domain obligations. In particular a query must not contain a literal '#'; percent escapes stay opaque.
- **`LakeportRouter.UrlCodec.parseUrl_suffixes`** (proof, `packages/lakeport-router/src/LakeportRouter/Url.lean:207`)
  ```lean
  theorem LakeportRouter.UrlCodec.parseUrl_suffixes : ∀ {Route : Type} (c : LakeportRouter.UrlCodec Route) (raw : String) (l : LakeportRouter.Location Route), c.parseUrl raw = some l → (l.query, l.fragment) = LakeportRouter.urlSuffixes raw
  ```

</details>

