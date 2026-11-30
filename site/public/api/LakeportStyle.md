# LakeportStyle API Reference

> Generated directly from Lean 4.35 `Lean.Environment` declarations by `tools/api-docs/generate.sh`.
> Do not edit by hand; update docstrings in the Lean sources and run `bash tools/api-docs/generate.sh`.

**Modules:** `LakeportStyle.App`, `LakeportStyle.Reactive`, `LakeportStyle.Memo`, `LakeportStyle.StyledView.Attrs`, `LakeportStyle.StyledView.Elements`, `LakeportStyle.StyledView.VirtualWindow`, `LakeportStyle.StyledView.KeyDedup`, `LakeportStyle.KeyIndex`, `LakeportStyle.AppLaws`, `LakeportStyle.StyleLaws`, `Lakeport.Core.Element`, `Lakeport.Core.A11y`, `Lakeport.Core.Presentation`
**Public declarations:** 332 API declarations, 198 theorems/proofs

## Namespaces

- `LakeportStyle` (97 API, 19 proofs)
- `LakeportStyle.Attrs` (5 API, 0 proofs)
- `LakeportStyle.ClassList` (4 API, 0 proofs)
- `LakeportStyle.ClassName` (1 API, 0 proofs)
- `LakeportStyle.ContainerTag` (1 API, 0 proofs)
- `LakeportStyle.IdIndex` (14 API, 26 proofs)
- `LakeportStyle.KeyIndex` (10 API, 20 proofs)
- `LakeportStyle.KeyedReactiveStyledApp` (2 API, 1 proofs)
- `LakeportStyle.KeyedReactiveViewState` (3 API, 2 proofs)
- `LakeportStyle.KeyedReactiveViewState.mk` (0 API, 1 proofs)
- `LakeportStyle.MemoCell` (3 API, 9 proofs)
- `LakeportStyle.MemoCell.mk` (0 API, 1 proofs)
- `LakeportStyle.MemoKeyedList` (8 API, 14 proofs)
- `LakeportStyle.MemoKeyedList.findByKeyEq` (0 API, 1 proofs)
- `LakeportStyle.MemoKeyedList.mk` (0 API, 1 proofs)
- `LakeportStyle.Named` (9 API, 0 proofs)
- `LakeportStyle.ReactiveStyledApp` (4 API, 3 proofs)
- `LakeportStyle.ReactiveViewState` (5 API, 6 proofs)
- `LakeportStyle.ReactiveViewState.mk` (0 API, 1 proofs)
- `LakeportStyle.SignalMemoEngine` (5 API, 4 proofs)
- `LakeportStyle.StyledApp` (9 API, 8 proofs)
- `LakeportStyle.StyledView` (6 API, 0 proofs)
- `LakeportStyle.VirtualWindow` (1 API, 4 proofs)
- `LakeportStyle.dedupKeys` (1 API, 3 proofs)
- `ViewApi` (76 API, 1 proofs)
- `ViewApi.A11yProps` (2 API, 0 proofs)
- `ViewApi.AnimationEasing` (0 API, 1 proofs)
- `ViewApi.AriaCurrent` (4 API, 3 proofs)
- `ViewApi.AriaLive` (4 API, 3 proofs)
- `ViewApi.AriaRole` (4 API, 4 proofs)
- `ViewApi.AriaTriState` (5 API, 3 proofs)
- `ViewApi.BeforeInputDelta` (1 API, 0 proofs)
- `ViewApi.BeforeInputKind` (0 API, 1 proofs)
- `ViewApi.CheckedChildren.mk` (0 API, 1 proofs)
- `ViewApi.ContainerTag` (0 API, 1 proofs)
- `ViewApi.ElementBindings` (5 API, 0 proofs)
- `ViewApi.ElementBindings.mk` (0 API, 1 proofs)
- `ViewApi.ElementContent` (3 API, 4 proofs)
- `ViewApi.ElementEvent` (1 API, 0 proofs)
- `ViewApi.ElementEventKind` (0 API, 1 proofs)
- `ViewApi.ElementProps` (3 API, 18 proofs)
- `ViewApi.EventPhase` (0 API, 1 proofs)
- `ViewApi.EventPropagationPolicy` (1 API, 3 proofs)
- `ViewApi.FocusModality` (0 API, 1 proofs)
- `ViewApi.FocusState` (1 API, 3 proofs)
- `ViewApi.FocusTrap` (6 API, 2 proofs)
- `ViewApi.ImageDecoding` (0 API, 1 proofs)
- `ViewApi.ImageFit` (0 API, 1 proofs)
- `ViewApi.ImageLoading` (0 API, 1 proofs)
- `ViewApi.InputMode` (0 API, 1 proofs)
- `ViewApi.InputType` (2 API, 2 proofs)
- `ViewApi.LinkTarget` (2 API, 1 proofs)
- `ViewApi.RovingTabIndex` (10 API, 1 proofs)
- `ViewApi.SelectionDirection` (2 API, 2 proofs)
- `ViewApi.SelectionRange` (2 API, 1 proofs)
- `ViewApi.SvgAttribute` (0 API, 1 proofs)
- `ViewApi.SvgKind` (0 API, 1 proofs)
- `ViewApi.TagKind` (3 API, 4 proofs)
- `ViewApi.TextHistory` (7 API, 4 proofs)
- `ViewApi.TextTag` (0 API, 1 proofs)

## Namespace `LakeportStyle`

### `LakeportStyle.StyledApp` (structure)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:176`

```lean
structure LakeportStyle.StyledApp : Type → Type → Type → Type → Type → Type
```

Top-level styled Lakeport application record wiring domain state `D`, inbound messages `Msg`,
element event handlers `E`, text input fields `F`, and outbound commands `C` into Entry2.

**Fields:**

- `initial` : `{D Msg E F C : Type} → LakeportStyle.StyledApp D Msg E F C → Unit → D` — Construct the initial application state `D`. (`packages/lakeport-style/LakeportStyle/App.lean:180`)
- `view` : `{D Msg E F C : Type} → LakeportStyle.StyledApp D Msg E F C → D → LakeportStyle.StyledView E F` — Pure view projection from state `D` to a checked `StyledView E F`. (`packages/lakeport-style/LakeportStyle/App.lean:182`)
- `handleEvent` : `{D Msg E F C : Type} → LakeportStyle.StyledApp D Msg E F C → D → E → ViewApi.ElementEvent → Option (D × List C)` — A subscribed element event, including its typed host payload. Commands are held until the host acknowledges the resulting presentation. (`packages/lakeport-style/LakeportStyle/App.lean:185`)
- `edit` : `{D Msg E F C : Type} → LakeportStyle.StyledApp D Msg E F C → D → F → String → Option (D × List C)` — Text edit; `none` ignores the edit (no commit). (`packages/lakeport-style/LakeportStyle/App.lean:187`)
- `message` : `{D Msg E F C : Type} → LakeportStyle.StyledApp D Msg E F C → D → Msg → D × List C` — Inbound named message (already decoded by `decodeNamed`). (`packages/lakeport-style/LakeportStyle/App.lean:189`)
- `decodeNamed` : `{D Msg E F C : Type} → LakeportStyle.StyledApp D Msg E F C → Nat → Lakeport.DataCodec.Bytes → Except LakeportStyle.InboundError Msg` — Decode an inbound named message `(messageId, payloadBytes)` into `Msg`. (`packages/lakeport-style/LakeportStyle/App.lean:191`)
- `commandImage` : `{D Msg E F C : Type} → LakeportStyle.StyledApp D Msg E F C → Lakeport.Host.Protocol.CommandId → C → Except LakeportStyle.CommandError Lakeport.DataCodec.Bytes` — The assigned delivery identity is available before command encoding. (`packages/lakeport-style/LakeportStyle/App.lean:193`)
- `appCommit` : `{D Msg E F C : Type} → LakeportStyle.StyledApp D Msg E F C → D → Nat` — Monotonic application commit counter derived from state `D`. (`packages/lakeport-style/LakeportStyle/App.lean:195`)
- `descriptor` : `{D Msg E F C : Type} → LakeportStyle.StyledApp D Msg E F C → String` — UTF-8 application descriptor string (e.g. `"my-app/1"`). (`packages/lakeport-style/LakeportStyle/App.lean:197`)
- `hostEpoch` : `{D Msg E F C : Type} → LakeportStyle.StyledApp D Msg E F C → Lakeport.Web.Wire.Request.HostEpoch Nat` — Host epoch `(owner, lifetime, reload)` expected on wire frames. (`packages/lakeport-style/LakeportStyle/App.lean:199`)
- `nodeCapacity` : `{D Msg E F C : Type} → LakeportStyle.StyledApp D Msg E F C → Nat` — Maximum view node count admitted in a rendered frame (default `65536`). (`packages/lakeport-style/LakeportStyle/App.lean:201`)
- `profile` : `{D Msg E F C : Type} → LakeportStyle.StyledApp D Msg E F C → Lakeport.Web.Session2.Profile` — Per-step command batch limits (`Session2.Profile`: `input` and `drain` `BatchBounds`). Exceeding `maxCount` rejects with `commandTooMany`; exceeding `maxTotalBytes` rejects with `commandTotalTooLarge`. Default `defaultProfile` (64 commands / 128 KiB per step; see its derivation). Override this field for larger batches. (`packages/lakeport-style/LakeportStyle/App.lean:205`)
- `fuel` : `{D Msg E F C : Type} → LakeportStyle.StyledApp D Msg E F C → Nat` — Maximum internal drain iterations per step (default `64`). (`packages/lakeport-style/LakeportStyle/App.lean:207`)

### `LakeportStyle.ReactiveStyledApp` (structure)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:325`

```lean
structure LakeportStyle.ReactiveStyledApp : Type → (S : Type) → Type → Type → Type → Type → Type → [DecidableEq S] → Type
```

Production reactive/memoized `StyledApp` builder.
Instead of recomputing the full `StyledView` tree on every tick, `ReactiveStyledApp`
projects a `DecidableEq` view slice `S`, caches the rendered `StyledView` in a
kernel-proved `MemoCell` alongside component-local slots (`ComponentStore`),
lifecycle hook reconciliation (`LifecycleIntent`), synchronous `LayoutChannel`,
and subtree `ErrorBoundary` states.

`toStyledApp` compiles directly into the standard Entry2 `StyledApp` runtime with
kernel-proved observational equivalence (`toStyledApp_render_eq_full`) to full re-render.

**Fields:**

- `initial` : `{D S LocalS Msg E F C : Type} → [inst : DecidableEq S] → LakeportStyle.ReactiveStyledApp D S LocalS Msg E F C → Unit → D` (`packages/lakeport-style/LakeportStyle/App.lean:335`)
- `project` : `{D S LocalS Msg E F C : Type} → [inst : DecidableEq S] → LakeportStyle.ReactiveStyledApp D S LocalS Msg E F C → D → S` (`packages/lakeport-style/LakeportStyle/App.lean:336`)
- `renderSlice` : `{D S LocalS Msg E F C : Type} → [inst : DecidableEq S] → LakeportStyle.ReactiveStyledApp D S LocalS Msg E F C → S → LakeportStyle.StyledView E F` (`packages/lakeport-style/LakeportStyle/App.lean:337`)
- `handleEvent` : `{D S LocalS Msg E F C : Type} → [inst : DecidableEq S] → LakeportStyle.ReactiveStyledApp D S LocalS Msg E F C → D → E → ViewApi.ElementEvent → Option (D × List C)` (`packages/lakeport-style/LakeportStyle/App.lean:338`)
- `edit` : `{D S LocalS Msg E F C : Type} → [inst : DecidableEq S] → LakeportStyle.ReactiveStyledApp D S LocalS Msg E F C → D → F → String → Option (D × List C)` (`packages/lakeport-style/LakeportStyle/App.lean:339`)
- `message` : `{D S LocalS Msg E F C : Type} → [inst : DecidableEq S] → LakeportStyle.ReactiveStyledApp D S LocalS Msg E F C → D → Msg → D × List C` (`packages/lakeport-style/LakeportStyle/App.lean:340`)
- `decodeNamed` : `{D S LocalS Msg E F C : Type} → [inst : DecidableEq S] → LakeportStyle.ReactiveStyledApp D S LocalS Msg E F C → Nat → Lakeport.DataCodec.Bytes → Except LakeportStyle.InboundError Msg` (`packages/lakeport-style/LakeportStyle/App.lean:341`)
- `commandImage` : `{D S LocalS Msg E F C : Type} → [inst : DecidableEq S] → LakeportStyle.ReactiveStyledApp D S LocalS Msg E F C → Lakeport.Host.Protocol.CommandId → C → Except LakeportStyle.CommandError Lakeport.DataCodec.Bytes` (`packages/lakeport-style/LakeportStyle/App.lean:342`)
- `appCommit` : `{D S LocalS Msg E F C : Type} → [inst : DecidableEq S] → LakeportStyle.ReactiveStyledApp D S LocalS Msg E F C → D → Nat` (`packages/lakeport-style/LakeportStyle/App.lean:343`)
- `descriptor` : `{D S LocalS Msg E F C : Type} → [inst : DecidableEq S] → LakeportStyle.ReactiveStyledApp D S LocalS Msg E F C → String` (`packages/lakeport-style/LakeportStyle/App.lean:344`)
- `hostEpoch` : `{D S LocalS Msg E F C : Type} → [inst : DecidableEq S] → LakeportStyle.ReactiveStyledApp D S LocalS Msg E F C → Lakeport.Web.Wire.Request.HostEpoch Nat` (`packages/lakeport-style/LakeportStyle/App.lean:345`)
- `nodeCapacity` : `{D S LocalS Msg E F C : Type} → [inst : DecidableEq S] → LakeportStyle.ReactiveStyledApp D S LocalS Msg E F C → Nat` (`packages/lakeport-style/LakeportStyle/App.lean:346`)
- `profile` : `{D S LocalS Msg E F C : Type} → [inst : DecidableEq S] → LakeportStyle.ReactiveStyledApp D S LocalS Msg E F C → Lakeport.Web.Session2.Profile` (`packages/lakeport-style/LakeportStyle/App.lean:347`)
- `fuel` : `{D S LocalS Msg E F C : Type} → [inst : DecidableEq S] → LakeportStyle.ReactiveStyledApp D S LocalS Msg E F C → Nat` (`packages/lakeport-style/LakeportStyle/App.lean:348`)

### `LakeportStyle.KeyedReactiveStyledApp` (structure)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:434`

```lean
structure LakeportStyle.KeyedReactiveStyledApp : Type →
  (Header Item : Type) →
    Type → Type → Type → Type → [DecidableEq Header] → [DecidableEq Item] → Type
```

Production two-level keyed-list incremental `StyledApp` backed by `MemoKeyedList`
so dynamic list updates reuse unchanged rows in `O(1)` lockstep while preserving
observational equivalence to full re-render.

**Fields:**

- `initial` : `{D Header Item Msg E F C : Type} → [inst : DecidableEq Header] → [inst_1 : DecidableEq Item] → LakeportStyle.KeyedReactiveStyledApp D Header Item Msg E F C → Unit → D` (`packages/lakeport-style/LakeportStyle/App.lean:439`)
- `projectHeader` : `{D Header Item Msg E F C : Type} → [inst : DecidableEq Header] → [inst_1 : DecidableEq Item] → LakeportStyle.KeyedReactiveStyledApp D Header Item Msg E F C → D → Header` (`packages/lakeport-style/LakeportStyle/App.lean:440`)
- `projectItems` : `{D Header Item Msg E F C : Type} → [inst : DecidableEq Header] → [inst_1 : DecidableEq Item] → LakeportStyle.KeyedReactiveStyledApp D Header Item Msg E F C → D → List Item` (`packages/lakeport-style/LakeportStyle/App.lean:441`)
- `keyOf` : `{D Header Item Msg E F C : Type} → [inst : DecidableEq Header] → [inst_1 : DecidableEq Item] → LakeportStyle.KeyedReactiveStyledApp D Header Item Msg E F C → Item → Nat` (`packages/lakeport-style/LakeportStyle/App.lean:442`)
- `renderRow` : `{D Header Item Msg E F C : Type} → [inst : DecidableEq Header] → [inst_1 : DecidableEq Item] → LakeportStyle.KeyedReactiveStyledApp D Header Item Msg E F C → Item → LakeportStyle.StyledView E F` (`packages/lakeport-style/LakeportStyle/App.lean:443`)
- `composeShell` : `{D Header Item Msg E F C : Type} → [inst : DecidableEq Header] → [inst_1 : DecidableEq Item] → LakeportStyle.KeyedReactiveStyledApp D Header Item Msg E F C → Header → List (LakeportStyle.KeyedView E F) → LakeportStyle.StyledView E F` (`packages/lakeport-style/LakeportStyle/App.lean:444`)
- `handleEvent` : `{D Header Item Msg E F C : Type} → [inst : DecidableEq Header] → [inst_1 : DecidableEq Item] → LakeportStyle.KeyedReactiveStyledApp D Header Item Msg E F C → D → E → ViewApi.ElementEvent → Option (D × List C)` (`packages/lakeport-style/LakeportStyle/App.lean:445`)
- `edit` : `{D Header Item Msg E F C : Type} → [inst : DecidableEq Header] → [inst_1 : DecidableEq Item] → LakeportStyle.KeyedReactiveStyledApp D Header Item Msg E F C → D → F → String → Option (D × List C)` (`packages/lakeport-style/LakeportStyle/App.lean:446`)
- `message` : `{D Header Item Msg E F C : Type} → [inst : DecidableEq Header] → [inst_1 : DecidableEq Item] → LakeportStyle.KeyedReactiveStyledApp D Header Item Msg E F C → D → Msg → D × List C` (`packages/lakeport-style/LakeportStyle/App.lean:447`)
- `decodeNamed` : `{D Header Item Msg E F C : Type} → [inst : DecidableEq Header] → [inst_1 : DecidableEq Item] → LakeportStyle.KeyedReactiveStyledApp D Header Item Msg E F C → Nat → Lakeport.DataCodec.Bytes → Except LakeportStyle.InboundError Msg` (`packages/lakeport-style/LakeportStyle/App.lean:448`)
- `commandImage` : `{D Header Item Msg E F C : Type} → [inst : DecidableEq Header] → [inst_1 : DecidableEq Item] → LakeportStyle.KeyedReactiveStyledApp D Header Item Msg E F C → Lakeport.Host.Protocol.CommandId → C → Except LakeportStyle.CommandError Lakeport.DataCodec.Bytes` (`packages/lakeport-style/LakeportStyle/App.lean:449`)
- `appCommit` : `{D Header Item Msg E F C : Type} → [inst : DecidableEq Header] → [inst_1 : DecidableEq Item] → LakeportStyle.KeyedReactiveStyledApp D Header Item Msg E F C → D → Nat` (`packages/lakeport-style/LakeportStyle/App.lean:450`)
- `descriptor` : `{D Header Item Msg E F C : Type} → [inst : DecidableEq Header] → [inst_1 : DecidableEq Item] → LakeportStyle.KeyedReactiveStyledApp D Header Item Msg E F C → String` (`packages/lakeport-style/LakeportStyle/App.lean:451`)
- `hostEpoch` : `{D Header Item Msg E F C : Type} → [inst : DecidableEq Header] → [inst_1 : DecidableEq Item] → LakeportStyle.KeyedReactiveStyledApp D Header Item Msg E F C → Lakeport.Web.Wire.Request.HostEpoch Nat` (`packages/lakeport-style/LakeportStyle/App.lean:452`)
- `nodeCapacity` : `{D Header Item Msg E F C : Type} → [inst : DecidableEq Header] → [inst_1 : DecidableEq Item] → LakeportStyle.KeyedReactiveStyledApp D Header Item Msg E F C → Nat` (`packages/lakeport-style/LakeportStyle/App.lean:453`)
- `profile` : `{D Header Item Msg E F C : Type} → [inst : DecidableEq Header] → [inst_1 : DecidableEq Item] → LakeportStyle.KeyedReactiveStyledApp D Header Item Msg E F C → Lakeport.Web.Session2.Profile` (`packages/lakeport-style/LakeportStyle/App.lean:454`)
- `fuel` : `{D Header Item Msg E F C : Type} → [inst : DecidableEq Header] → [inst_1 : DecidableEq Item] → LakeportStyle.KeyedReactiveStyledApp D Header Item Msg E F C → Nat` (`packages/lakeport-style/LakeportStyle/App.lean:455`)

### `LakeportStyle.MemoCell` (structure)

- **Module:** `LakeportStyle.Memo`
- **Source:** `packages/lakeport-style/LakeportStyle/Memo.lean:23`

```lean
structure LakeportStyle.MemoCell : (α β : Type) → (α → β) → Type
```

A pure memoization cell whose cached `output` is kernel-proved equal to `f input`.
The `coherent` witness lives in `Prop` and erases to `0` bytes at runtime.

**Fields:**

- `input` : `{α β : Type} → {f : α → β} → LakeportStyle.MemoCell α β f → α` (`packages/lakeport-style/LakeportStyle/Memo.lean:26`)
- `output` : `{α β : Type} → {f : α → β} → LakeportStyle.MemoCell α β f → β` (`packages/lakeport-style/LakeportStyle/Memo.lean:27`)
- `coherent` : `∀ {α β : Type} {f : α → β} (self : LakeportStyle.MemoCell α β f), self.output = f self.input` (`packages/lakeport-style/LakeportStyle/Memo.lean:28`)

### `LakeportStyle.MemoKeyedList` (structure)

- **Module:** `LakeportStyle.Memo`
- **Source:** `packages/lakeport-style/LakeportStyle/Memo.lean:89`

```lean
structure LakeportStyle.MemoKeyedList : (α E F : Type) → (α → Nat) → (α → LakeportStyle.StyledView E F) → Type
```

Keyed row memoizer for dynamic lists: reuses cached `KeyedView E F` entries whenever an item's
`DecidableEq` value matches its prior cached entry, with `coherent` erased at compile time.

**Fields:**

- `entries` : `{α E F : Type} → {keyOf : α → Nat} → {renderOne : α → LakeportStyle.StyledView E F} → LakeportStyle.MemoKeyedList α E F keyOf renderOne → List (α × LakeportStyle.KeyedView E F)` (`packages/lakeport-style/LakeportStyle/Memo.lean:92`)
- `coherent` : `∀ {α E F : Type} {keyOf : α → Nat} {renderOne : α → LakeportStyle.StyledView E F} (self : LakeportStyle.MemoKeyedList α E F keyOf renderOne), List.map Prod.snd self.entries = List.map (fun p ↦ LakeportStyle.keyed (keyOf p.fst) (renderOne p.fst)) self.entries` (`packages/lakeport-style/LakeportStyle/Memo.lean:93`)

### `LakeportStyle.ReactiveViewState` (structure)

- **Module:** `LakeportStyle.Reactive`
- **Source:** `packages/lakeport-style/LakeportStyle/Reactive.lean:29`

```lean
structure LakeportStyle.ReactiveViewState : (D S : Type) → Type → (E F : Type) → (D → S) → (S → LakeportStyle.StyledView E F) → Type
```

Pure incremental state backing a reactive `StyledApp`:
holds domain state `domain`, an erased-proof `MemoCell` for the rendered `StyledView`,
component-local slots (`ComponentStore`), reconciled lifecycle hooks/intents,
synchronous `LayoutChannel`, and subtree `ErrorBoundary` states.

**Fields:**

- `domain` : `{D S LocalS E F : Type} → {project : D → S} → {renderSlice : S → LakeportStyle.StyledView E F} → LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice → D` (`packages/lakeport-style/LakeportStyle/Reactive.lean:35`)
- `cachedView` : `{D S LocalS E F : Type} → {project : D → S} → {renderSlice : S → LakeportStyle.StyledView E F} → LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice → LakeportStyle.MemoCell S (LakeportStyle.StyledView E F) renderSlice` (`packages/lakeport-style/LakeportStyle/Reactive.lean:36`)
- `aligned` : `∀ {D S LocalS E F : Type} {project : D → S} {renderSlice : S → LakeportStyle.StyledView E F} (self : LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice), self.cachedView.input = project self.domain` (`packages/lakeport-style/LakeportStyle/Reactive.lean:37`)
- `components` : `{D S LocalS E F : Type} → {project : D → S} → {renderSlice : S → LakeportStyle.StyledView E F} → LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice → ViewApi.ComponentStore LocalS` (`packages/lakeport-style/LakeportStyle/Reactive.lean:38`)
- `mountedHooks` : `{D S LocalS E F : Type} → {project : D → S} → {renderSlice : S → LakeportStyle.StyledView E F} → LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice → List ViewApi.LifecycleHooks` (`packages/lakeport-style/LakeportStyle/Reactive.lean:39`)
- `pendingLifecycle` : `{D S LocalS E F : Type} → {project : D → S} → {renderSlice : S → LakeportStyle.StyledView E F} → LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice → List ViewApi.LifecycleIntent` (`packages/lakeport-style/LakeportStyle/Reactive.lean:40`)
- `layout` : `{D S LocalS E F : Type} → {project : D → S} → {renderSlice : S → LakeportStyle.StyledView E F} → LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice → ViewApi.LayoutChannel` (`packages/lakeport-style/LakeportStyle/Reactive.lean:41`)
- `boundaries` : `{D S LocalS E F : Type} → {project : D → S} → {renderSlice : S → LakeportStyle.StyledView E F} → LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice → List (String × ViewApi.ErrorBoundaryState)` (`packages/lakeport-style/LakeportStyle/Reactive.lean:42`)
- `recomputeCount` : `{D S LocalS E F : Type} → {project : D → S} → {renderSlice : S → LakeportStyle.StyledView E F} → LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice → Nat` (`packages/lakeport-style/LakeportStyle/Reactive.lean:43`)

### `LakeportStyle.KeyedReactiveViewState` (structure)

- **Module:** `LakeportStyle.Reactive`
- **Source:** `packages/lakeport-style/LakeportStyle/Reactive.lean:201`

```lean
structure LakeportStyle.KeyedReactiveViewState : (D Header Item E F : Type) →
  (D → Header) →
    (D → List Item) →
      (Item → Nat) →
        (Item → LakeportStyle.StyledView E F) →
          (Header → List (LakeportStyle.KeyedView E F) → LakeportStyle.StyledView E F) → Type
```

Two-level incremental reactive view:
* `rowCache : MemoKeyedList Item E F keyOf renderRow` reuses unchanged keyed rows
  in `O(1)` lockstep.
* `shellCache : MemoCell (Header × List Item) ...` avoids rebuilding the outer shell
  when neither `header` nor `items` changed.

**Fields:**

- `domain` : `{D Header Item E F : Type} → {projectHeader : D → Header} → {projectItems : D → List Item} → {keyOf : Item → Nat} → {renderRow : Item → LakeportStyle.StyledView E F} → {composeShell : Header → List (LakeportStyle.KeyedView E F) → LakeportStyle.StyledView E F} → LakeportStyle.KeyedReactiveViewState D Header Item E F projectHeader projectItems keyOf renderRow composeShell → D` (`packages/lakeport-style/LakeportStyle/Reactive.lean:210`)
- `header` : `{D Header Item E F : Type} → {projectHeader : D → Header} → {projectItems : D → List Item} → {keyOf : Item → Nat} → {renderRow : Item → LakeportStyle.StyledView E F} → {composeShell : Header → List (LakeportStyle.KeyedView E F) → LakeportStyle.StyledView E F} → LakeportStyle.KeyedReactiveViewState D Header Item E F projectHeader projectItems keyOf renderRow composeShell → Header` (`packages/lakeport-style/LakeportStyle/Reactive.lean:211`)
- `headerAligned` : `∀ {D Header Item E F : Type} {projectHeader : D → Header} {projectItems : D → List Item} {keyOf : Item → Nat} {renderRow : Item → LakeportStyle.StyledView E F} {composeShell : Header → List (LakeportStyle.KeyedView E F) → LakeportStyle.StyledView E F} (self : LakeportStyle.KeyedReactiveViewState D Header Item E F projectHeader projectItems keyOf renderRow composeShell), self.header = projectHeader self.domain` (`packages/lakeport-style/LakeportStyle/Reactive.lean:212`)
- `rowCache` : `{D Header Item E F : Type} → {projectHeader : D → Header} → {projectItems : D → List Item} → {keyOf : Item → Nat} → {renderRow : Item → LakeportStyle.StyledView E F} → {composeShell : Header → List (LakeportStyle.KeyedView E F) → LakeportStyle.StyledView E F} → LakeportStyle.KeyedReactiveViewState D Header Item E F projectHeader projectItems keyOf renderRow composeShell → LakeportStyle.MemoKeyedList Item E F keyOf renderRow` (`packages/lakeport-style/LakeportStyle/Reactive.lean:213`)
- `itemsAligned` : `∀ {D Header Item E F : Type} {projectHeader : D → Header} {projectItems : D → List Item} {keyOf : Item → Nat} {renderRow : Item → LakeportStyle.StyledView E F} {composeShell : Header → List (LakeportStyle.KeyedView E F) → LakeportStyle.StyledView E F} (self : LakeportStyle.KeyedReactiveViewState D Header Item E F projectHeader projectItems keyOf renderRow composeShell), List.map Prod.fst self.rowCache.entries = projectItems self.domain` (`packages/lakeport-style/LakeportStyle/Reactive.lean:214`)
- `cachedView` : `{D Header Item E F : Type} → {projectHeader : D → Header} → {projectItems : D → List Item} → {keyOf : Item → Nat} → {renderRow : Item → LakeportStyle.StyledView E F} → {composeShell : Header → List (LakeportStyle.KeyedView E F) → LakeportStyle.StyledView E F} → LakeportStyle.KeyedReactiveViewState D Header Item E F projectHeader projectItems keyOf renderRow composeShell → LakeportStyle.StyledView E F` (`packages/lakeport-style/LakeportStyle/Reactive.lean:215`)
- `viewCoherent` : `∀ {D Header Item E F : Type} {projectHeader : D → Header} {projectItems : D → List Item} {keyOf : Item → Nat} {renderRow : Item → LakeportStyle.StyledView E F} {composeShell : Header → List (LakeportStyle.KeyedView E F) → LakeportStyle.StyledView E F} (self : LakeportStyle.KeyedReactiveViewState D Header Item E F projectHeader projectItems keyOf renderRow composeShell), self.cachedView = composeShell self.header self.rowCache.views` (`packages/lakeport-style/LakeportStyle/Reactive.lean:216`)

### `LakeportStyle.SignalMemoEngine` (structure)

- **Module:** `LakeportStyle.Reactive`
- **Source:** `packages/lakeport-style/LakeportStyle/Reactive.lean:310`

```lean
structure LakeportStyle.SignalMemoEngine : Lakeport.Memo.Bounded.Limits → {s : Lakeport.App.Schema} → Lakeport.App.RuntimePlan s → Type
```

Direct production engine wrapping `Lakeport.AppMemo.OptimizedState` (`VCache` +
bounded dependency-tracked incremental recomputation over `Lakeport.App.Schema`
and `Lakeport.App.RuntimePlan`).

**Fields:**

- `state` : `{limits : Lakeport.Memo.Bounded.Limits} → {s : Lakeport.App.Schema} → {plan : Lakeport.App.RuntimePlan s} → LakeportStyle.SignalMemoEngine limits plan → Lakeport.AppMemo.OptimizedState limits plan` (`packages/lakeport-style/LakeportStyle/Reactive.lean:315`)

### `LakeportStyle.ClassName` (structure)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:5`

```lean
structure LakeportStyle.ClassName : Type
```

Single verified CSS class token (typically generated from scoped CSS modules or `.lp` class literals).

**Fields:**

- `token` : `LakeportStyle.ClassName → String` — Raw CSS class token string. (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:8`)

### `LakeportStyle.ClassList` (structure)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:14`

```lean
structure LakeportStyle.ClassList : Type
```

Ordered list of CSS class tokens rendered as a space-separated `class` attribute.

**Fields:**

- `tokens` : `LakeportStyle.ClassList → List String` — Individual CSS class token strings. (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:17`)

### `LakeportStyle.Attrs` (structure)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:47`

```lean
structure LakeportStyle.Attrs : Type
```

Authored element attributes (TSX `class`, `--var`, `data-*`, `draggable`, `dropZone`,
`a11y`, plus declarative event propagation policies, `nodeRef`, and `lifecycle` hooks).

**Fields:**

- `className` : `LakeportStyle.Attrs → LakeportStyle.ClassList` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:50`)
- `styleVars` : `LakeportStyle.Attrs → List (String × String)` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:51`)
- `dataAttrs` : `LakeportStyle.Attrs → List (String × String)` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:52`)
- `draggable` : `LakeportStyle.Attrs → Option Nat` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:53`)
- `dropZone` : `LakeportStyle.Attrs → Option Nat` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:54`)
- `a11y` : `LakeportStyle.Attrs → ViewApi.A11yProps` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:55`)
- `eventPolicies` : `LakeportStyle.Attrs → List ViewApi.EventBindingPolicy` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:56`)
- `nodeRef` : `LakeportStyle.Attrs → Option ViewApi.NodeRef` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:57`)
- `lifecycle` : `LakeportStyle.Attrs → Option ViewApi.LifecycleHooks` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:58`)

### `LakeportStyle.KeyedView` (structure)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:161`

```lean
structure LakeportStyle.KeyedView : Type → Type → Type
```

A view carrying the `key=` of its list position.

**Fields:**

- `key` : `{E F : Type} → LakeportStyle.KeyedView E F → Nat` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:163`)
- `view` : `{E F : Type} → LakeportStyle.KeyedView E F → LakeportStyle.StyledView E F` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:164`)

### `LakeportStyle.Slots` (structure)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:172`

```lean
structure LakeportStyle.Slots : Type → Type → Type
```

Children forwarded to a component (`children := …`), already grouped by template slot.

**Fields:**

- `slots` : `{E F : Type} → LakeportStyle.Slots E F → List (List (LakeportStyle.Child E F))` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:174`)

### `LakeportStyle.ToClassList` (class)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:36`

```lean
class LakeportStyle.ToClassList : Type → Type
```

Conversion typeclass for `.lp` `class={...}` attribute values into `ClassList`.

**Fields:**

- `toClassList` : `{α : Type} → [self : LakeportStyle.ToClassList α] → α → LakeportStyle.ClassList` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:38`)

### `LakeportStyle.ToOptString` (class)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:90`

```lean
class LakeportStyle.ToOptString : Type → Type
```

Conversion typeclass for optional string HTML/ARIA attributes in `.lp` views.

**Fields:**

- `toOptString` : `{α : Type} → [self : LakeportStyle.ToOptString α] → α → Option String` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:92`)

### `LakeportStyle.ToOptBool` (class)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:98`

```lean
class LakeportStyle.ToOptBool : Type → Type
```

Conversion typeclass for optional boolean ARIA attributes in `.lp` views.

**Fields:**

- `toOptBool` : `{α : Type} → [self : LakeportStyle.ToOptBool α] → α → Option Bool` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:100`)

### `LakeportStyle.ToTabIndex` (class)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:104`

```lean
class LakeportStyle.ToTabIndex : Type → Type
```

Conversion typeclass for `tabIndex` attributes (`Int`, `Nat`, or `Option Int`).

**Fields:**

- `toTabIndex` : `{α : Type} → [self : LakeportStyle.ToTabIndex α] → α → Option Int` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:106`)

### `LakeportStyle.ToAriaRole` (class)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:111`

```lean
class LakeportStyle.ToAriaRole : Type → Type
```

Conversion typeclass for `role` attributes into `Option ViewApi.AriaRole`.

**Fields:**

- `toAriaRole` : `{α : Type} → [self : LakeportStyle.ToAriaRole α] → α → Option ViewApi.AriaRole` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:113`)

### `LakeportStyle.ToAriaLive` (class)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:118`

```lean
class LakeportStyle.ToAriaLive : Type → Type
```

Conversion typeclass for `aria-live` attributes into `Option ViewApi.AriaLive`.

**Fields:**

- `toAriaLive` : `{α : Type} → [self : LakeportStyle.ToAriaLive α] → α → Option ViewApi.AriaLive` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:120`)

### `LakeportStyle.ToAriaCurrent` (class)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:125`

```lean
class LakeportStyle.ToAriaCurrent : Type → Type
```

Conversion typeclass for `aria-current` attributes into `Option ViewApi.AriaCurrent`.

**Fields:**

- `toAriaCurrent` : `{α : Type} → [self : LakeportStyle.ToAriaCurrent α] → α → Option ViewApi.AriaCurrent` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:127`)

### `LakeportStyle.ToAriaTriState` (class)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:133`

```lean
class LakeportStyle.ToAriaTriState : Type → Type
```

Conversion typeclass for `aria-checked` and `aria-pressed` attributes into `Option ViewApi.AriaTriState`.

**Fields:**

- `toAriaTriState` : `{α : Type} → [self : LakeportStyle.ToAriaTriState α] → α → Option ViewApi.AriaTriState` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:135`)

### `LakeportStyle.ToInputType` (class)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:142`

```lean
class LakeportStyle.ToInputType : Type → Type
```

Conversion typeclass for `<input type=...>` attributes into `ViewApi.InputType`.

**Fields:**

- `toInputType` : `{α : Type} → [self : LakeportStyle.ToInputType α] → α → ViewApi.InputType` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:144`)

### `LakeportStyle.ToLinkTarget` (class)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:148`

```lean
class LakeportStyle.ToLinkTarget : Type → Type
```

Conversion typeclass for `<a target=...>` attributes into `ViewApi.LinkTarget`.

**Fields:**

- `toLinkTarget` : `{α : Type} → [self : LakeportStyle.ToLinkTarget α] → α → ViewApi.LinkTarget` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:150`)

### `LakeportStyle.ToChildren` (class)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:176`

```lean
class LakeportStyle.ToChildren : Type → Type → Type → Type
```

Typeclass allowing `.lp` `{expr}` child splices for views, keyed view lists, options, strings, and `Slots`.

**Fields:**

- `toChildren` : `{α E F : Type} → [self : LakeportStyle.ToChildren α E F] → α → List (LakeportStyle.Child E F)` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:178`)

### `LakeportStyle.ToText` (class)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:201`

```lean
class LakeportStyle.ToText : Type → Type
```

Text content of buttons and labels.

**Fields:**

- `toText` : `{α : Type} → [self : LakeportStyle.ToText α] → α → String` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:203`)

### `LakeportStyle.ToAttr` (class)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:209`

```lean
class LakeportStyle.ToAttr : Type → Type
```

`data-*` / `--*` attribute values; `none` omits the attribute (Bool: present iff true).

**Fields:**

- `toAttr` : `{α : Type} → [self : LakeportStyle.ToAttr α] → α → Option String` (`packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:211`)

### `LakeportStyle.Meta` (abbrev)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:29`

```lean
abbrev LakeportStyle.Meta : Type
```

Transition metadata type alias for `StyledApp` (`Producer.AppAdapter.Metadata`).

### `LakeportStyle.Refusal` (abbrev)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:31`

```lean
abbrev LakeportStyle.Refusal : Type
```

Producer refusal type alias (`Producer.Refusal`).

### `LakeportStyle.CommandError` (abbrev)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:33`

```lean
abbrev LakeportStyle.CommandError : Type
```

Command encoding error type alias (`Producer.CommandBytes.EncodeError`).

### `LakeportStyle.InboundError` (abbrev)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:35`

```lean
abbrev LakeportStyle.InboundError : Type
```

Inbound named-message decode error type alias (`Session2.App.InboundError`).

### `LakeportStyle.Ctx` (abbrev)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:209`

```lean
abbrev LakeportStyle.Ctx : Type → Type → Type → Type → Type → Type
```

Runtime Entry2 context type alias for a `StyledApp`.

### `LakeportStyle.StyledView` (abbrev)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:154`

```lean
abbrev LakeportStyle.StyledView : Type → Type → Type
```

Checked semantic UI view parameterized by event handler type `E` and input field type `F` (alias of `ViewApi.CheckedView`).

### `LakeportStyle.Child` (abbrev)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:169`

```lean
abbrev LakeportStyle.Child : Type → Type → Type
```

One spliced child: its `key=` (if any) and its view.

### `LakeportStyle.defaultPublicCap` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:38`

```lean
def LakeportStyle.defaultPublicCap : Nat
```

Default initial host public reply buffer capacity (`[lakeport.web.caps].publicCap`
and Android/Apple/Linux/Windows initial public cap = 256 KiB).

### `LakeportStyle.defaultHeldCap` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:42`

```lean
def LakeportStyle.defaultHeldCap : Nat
```

Default initial host held snapshot buffer capacity (`[lakeport.web.caps].heldCap`
and Android/Apple/Linux/Windows initial held cap = 256 KiB).

### `LakeportStyle.defaultProfile` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:46`

```lean
def LakeportStyle.defaultProfile : Lakeport.Web.Session2.Profile
```

Default per-step command batch profile for `StyledApp`, `ReactiveStyledApp`, and
`KeyedReactiveStyledApp`: 64 commands and 131,072 bytes (128 KiB) total encoded
command bytes per `input` or `drain` step.

### Derivation against wire, codec, and host limits
- **Realistic step workload:** A routed startup or sync step commonly loads KV state,
  issues several HTTP requests, starts timers/WebSockets, or flushes queued writes
  (>4 commands), and a single HTTP POST JSON body or KV write easily exceeds 512 bytes.
  64 commands / 128 KiB covers startup fan-out and full 64 KiB single-effect bodies
  plus LPDT framing in one step.
- **Held Snapshot frame (`Wire2.Snapshot.frameSize` vs `defaultHeldCap = 262,144`):**
  `16` (raw frame header) + `52` (`0x2700` header record) + per command
  `packedRecordSize 1 len = 20 + 4 * ((len + 3) / 4) ≤ 23 + len`.
  Worst case: `68 + 23 * 64 + 131,072 = 132,612` bytes ≤ `262,144` bytes
  (**129,532 bytes / 49.4% headroom**, zero capacity-retry round trips).
- **Public ACK Reply2 frame (`Wire2.Reply2.Structural.frameSize` vs `defaultPublicCap = 262,144`):**
  `16` (raw frame header) + `88` (`0x2600` header record) + `76` (plain `0x2630`
  metadata record) + per released command
  `packedRecordSize 3 len = 28 + 4 * ((len + 3) / 4) ≤ 31 + len`.
  Worst case: `180 + 31 * 64 + 131,072 = 133,236` bytes ≤ `262,144` bytes
  (**128,908 bytes / 49.2% headroom**, zero capacity-retry round trips).
- **Effect codec (`LakeportEffects.effectLimits`):** `1,048,576` bytes (1 MiB) per
  single LPDT effect payload; `131,072 ≤ 1,048,576`.
- **Raw wire frame (`Wire.Raw.maxBytes`):** `2,147,483,647` bytes (`2^31 - 1`).
- Apps needing larger per-step batches can override `profile` on the app record; if a
  larger batch exceeds the initial 256 KiB host cap, hosts automatically grow-and-retry
  on RejectX `capacity` (kind 9), or `[lakeport.web.caps]` can be raised to match.

### `LakeportStyle.maxHeldSnapshotBytes` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:75`

```lean
def LakeportStyle.maxHeldSnapshotBytes : Lakeport.Producer.CommandBytes.BatchBounds → Nat
```

Worst-case `Wire2.Snapshot.frameSize` for a command batch admitted by `bounds`.

### `LakeportStyle.maxAckReplyBytes` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:79`

```lean
def LakeportStyle.maxAckReplyBytes : Lakeport.Producer.CommandBytes.BatchBounds → Nat
```

Worst-case ACK `Wire2.Reply2.Structural.frameSize` (empty ops + plain metadata +
released commands) for a command batch admitted by `bounds`.

### `LakeportStyle.cx` (def)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:33`

```lean
def LakeportStyle.cx : List LakeportStyle.ClassList → LakeportStyle.ClassList
```

Concatenate class lists (Doc 134 `cx [CardCss.card, …]`).

### `LakeportStyle.keyed` (def)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:166`

```lean
def LakeportStyle.keyed : {E F : Type} → Nat → LakeportStyle.StyledView E F → LakeportStyle.KeyedView E F
```

TSX `key={k}`.

### `LakeportStyle.child` (def)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:194`

```lean
def LakeportStyle.child : {E F : Type} → LakeportStyle.StyledView E F → List (LakeportStyle.Child E F)
```

A literal TSX element child (no typeclass search).

### `LakeportStyle.keyedChild` (def)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:196`

```lean
def LakeportStyle.keyedChild : {E F : Type} → LakeportStyle.KeyedView E F → List (LakeportStyle.Child E F)
```

A literal keyed TSX element child.

### `LakeportStyle.textChild` (def)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:198`

```lean
def LakeportStyle.textChild : {E F : Type} → String → List (LakeportStyle.Child E F)
```

A literal TSX text child.

### `LakeportStyle.attrList` (def)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:218`

```lean
def LakeportStyle.attrList : List (String × Option String) → List (String × String)
```

Present attributes, in order.

### `LakeportStyle.textOf` (def)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:222`

```lean
def LakeportStyle.textOf : List String → String
```

Concatenate text segments into one string.

### `LakeportStyle.showIf` (def)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:225`

```lean
def LakeportStyle.showIf : {E F : Type} → Bool → LakeportStyle.StyledView E F → Option (LakeportStyle.StyledView E F)
```

`Option` child helper for TSX: `{showIf open <Drawer/>}`.

### `LakeportStyle.slotted` (def)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:230`

```lean
def LakeportStyle.slotted : {E F : Type} →
  List (List (LakeportStyle.Child E F)) → List (ViewApi.Identity × LakeportStyle.StyledView E F)
```

Slot identities (see module doc).

### `LakeportStyle.treeText` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:5`

```lean
def LakeportStyle.treeText : {E F : Type} → ViewApi.View E F → String
```

Recursively extract concatenated plain text content from a `ViewApi.View` subtree.

### `LakeportStyle.childrenText` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:22`

```lean
def LakeportStyle.childrenText : {E F : Type} → List (ViewApi.Identity × LakeportStyle.StyledView E F) → String
```

Extract concatenated plain text content from a list of identified child views.

### `LakeportStyle.element` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:26`

```lean
def LakeportStyle.element : {E F : Type} →
  LakeportStyle.Attrs →
    (props : ViewApi.ElementProps E F) →
      (slots : List (List (LakeportStyle.Child E F))) →
        autoParam (props.valid = true) LakeportStyle.element._auto_1 →
          autoParam (props.content.allowsChildren = true ∨ LakeportStyle.slotted slots = [])
              LakeportStyle.element._auto_3 →
            LakeportStyle.StyledView E F
```

Construct a checked `StyledView` element combining `attrs`, semantic `props`, and child `slots`.

### `LakeportStyle.plainText?` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:41`

```lean
def LakeportStyle.plainText? : {E F : Type} → List (ViewApi.Identity × LakeportStyle.StyledView E F) → Option String
```

Return `some text` if every child in the list is a plain `.text` node, otherwise `none`.

### `LakeportStyle.styledText` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:56`

```lean
def LakeportStyle.styledText : {E F : Type} → ViewApi.TextTag → LakeportStyle.Attrs → String → LakeportStyle.StyledView E F
```

Construct a leaf styled text element (`ElementContent.text tag value`).

### `LakeportStyle.el` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:60`

```lean
def LakeportStyle.el : {E F : Type} →
  ViewApi.ContainerTag →
    LakeportStyle.Attrs → List (List (LakeportStyle.Child E F)) → LakeportStyle.StyledView E F
```

Construct a container element for `tag`, collapsing plain text-only text tags into an atomic text leaf.

### `LakeportStyle.elStatic` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:66`

```lean
def LakeportStyle.elStatic : {E F : Type} →
  ViewApi.ContainerTag →
    LakeportStyle.Attrs → List (List (LakeportStyle.Child E F)) → LakeportStyle.StyledView E F
```

Static-slot alias of `el` emitted by the `.lp` compiler when children are statically shaped.

### `LakeportStyle.fragment` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:72`

```lean
def LakeportStyle.fragment : {E F : Type} → List (List (LakeportStyle.Child E F)) → LakeportStyle.Slots E F
```

Fragment container that splices its child slots directly into an enclosing parent without emitting an extra wrapper node.

### `LakeportStyle.buttonWithChildren` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:75`

```lean
def LakeportStyle.buttonWithChildren : {E F : Type} →
  LakeportStyle.Attrs →
    List (List (LakeportStyle.Child E F)) →
      optParam (Option E) none →
        optParam (ViewApi.ElementProps E F) { } → LakeportStyle.StyledView E F
```

Construct a `<button>` element with arbitrary child `slots`, optional `onClick` handler `press`, and extra `props`.

### `LakeportStyle.button` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:81`

```lean
def LakeportStyle.button : {E F : Type} → LakeportStyle.Attrs → String → E → optParam Bool true → LakeportStyle.StyledView E F
```

Construct a `<button>` element with text `label`, `.click` handler `press`, and `enabled` flag.

### `LakeportStyle.input` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:85`

```lean
def LakeportStyle.input : {F E : Type} →
  LakeportStyle.Attrs →
    ViewApi.ElementInput F → optParam String "" → optParam Bool true → LakeportStyle.StyledView E F
```

Construct a controlled `<input>` / `<textarea>` leaf element from `ElementInput F`.

### `LakeportStyle.inputWithBindings` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:90`

```lean
def LakeportStyle.inputWithBindings : {F E : Type} →
  LakeportStyle.Attrs →
    ViewApi.ElementInput F →
      optParam (ViewApi.ElementBindings E) (ViewApi.ElementBindings.ofList [] ⋯) →
        optParam String "" → optParam Bool true → LakeportStyle.StyledView E F
```

Construct a controlled `<input>` / `<textarea>` leaf element with additional typed `ElementBindings`.

### `LakeportStyle.richInput` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:98`

```lean
def LakeportStyle.richInput : {F E : Type} →
  LakeportStyle.Attrs →
    F →
      String →
        optParam (Option ViewApi.SelectionRange) none →
          optParam (Option ViewApi.SelectionRange) none →
            optParam (Option ViewApi.CompositionState) none →
              optParam Bool true →
                optParam (ViewApi.ElementBindings E) (ViewApi.ElementBindings.ofList [] ⋯) →
                  optParam String "" →
                    optParam ViewApi.InputType ViewApi.InputType.text →
                      optParam String "" → optParam Bool true → LakeportStyle.StyledView E F
```

Construct a rich text input with explicit selection range, IME composition state,
undo/redo history toggle, and typed `beforeInput` / event bindings.

### `LakeportStyle.onPointerEnter` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:124`

```lean
def LakeportStyle.onPointerEnter : {E : Type} → E → ViewApi.ElementBinding E
```

Construct a `.pointerEnter` `ElementBinding` for `handler`.

### `LakeportStyle.onPointerLeave` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:126`

```lean
def LakeportStyle.onPointerLeave : {E : Type} → E → ViewApi.ElementBinding E
```

Construct a `.pointerLeave` `ElementBinding` for `handler`.

### `LakeportStyle.onWheel` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:128`

```lean
def LakeportStyle.onWheel : {E : Type} → E → ViewApi.ElementBinding E
```

Construct a `.wheel` `ElementBinding` for `handler`.

### `LakeportStyle.onDoubleClick` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:130`

```lean
def LakeportStyle.onDoubleClick : {E : Type} → E → ViewApi.ElementBinding E
```

Construct a `.doubleClick` `ElementBinding` for `handler`.

### `LakeportStyle.onContextMenu` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:132`

```lean
def LakeportStyle.onContextMenu : {E : Type} → E → ViewApi.ElementBinding E
```

Construct a `.contextMenu` `ElementBinding` for `handler`.

### `LakeportStyle.onLongPress` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:134`

```lean
def LakeportStyle.onLongPress : {E : Type} → E → ViewApi.ElementBinding E
```

Construct a `.longPress` `ElementBinding` for `handler`.

### `LakeportStyle.onBeforeInput` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:136`

```lean
def LakeportStyle.onBeforeInput : {E : Type} → E → ViewApi.ElementBinding E
```

Construct a `.beforeInput` `ElementBinding` for `handler`.

### `LakeportStyle.interactive` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:139`

```lean
def LakeportStyle.interactive : {E F : Type} →
  ViewApi.ContainerTag →
    LakeportStyle.Attrs →
      ViewApi.ElementBindings E →
        List (List (LakeportStyle.Child E F)) →
          optParam (List ViewApi.EventBindingPolicy) [] → LakeportStyle.StyledView E F
```

Interactive container element attaching typed event bindings, optional propagation policies,
imperative `NodeRef`, and `LifecycleHooks`.

### `LakeportStyle.errorBoundary` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:148`

```lean
def LakeportStyle.errorBoundary : {E F : Type} →
  String →
    (ViewApi.SubtreeError → LakeportStyle.StyledView E F) →
      ViewApi.ErrorBoundaryState →
        Except ViewApi.SubtreeError (LakeportStyle.StyledView E F) →
          ViewApi.ErrorBoundaryState × LakeportStyle.StyledView E F
```

Checked subtree `ErrorBoundary` wrapper: renders `body` when healthy, isolating
subtree errors into `fallback` without retiring the enclosing application.

### `LakeportStyle.errorBoundaryRecoverable` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:156`

```lean
def LakeportStyle.errorBoundaryRecoverable : {E F : Type} →
  String →
    (ViewApi.SubtreeError → LakeportStyle.StyledView E F) →
      ViewApi.ErrorBoundaryState →
        String →
          Except ViewApi.SubtreeError (LakeportStyle.StyledView E F) →
            ViewApi.ErrorBoundaryState × LakeportStyle.StyledView E F
```

Checked `ErrorBoundary` with automatic recovery when `resetKey` changes.

### `LakeportStyle.link` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:181`

```lean
def LakeportStyle.link : {E F : Type} →
  LakeportStyle.Attrs →
    ViewApi.LinkProps →
      List (List (LakeportStyle.Child E F)) →
        optParam (ViewApi.ElementBindings E) (ViewApi.ElementBindings.ofList [] ⋯) →
          optParam String "" → optParam Bool true → LakeportStyle.StyledView E F
```

Construct an `<a href>` anchor element with typed `LinkProps`, children, and optional event bindings.

### `LakeportStyle.select` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:187`

```lean
def LakeportStyle.select : {E F : Type} →
  LakeportStyle.Attrs →
    ViewApi.SelectProps →
      List (List (LakeportStyle.Child E F)) →
        optParam (ViewApi.ElementBindings E) (ViewApi.ElementBindings.ofList [] ⋯) →
          optParam String "" → optParam Bool true → LakeportStyle.StyledView E F
```

Construct a `<select>` dropdown element with typed `SelectProps`, option children, and event bindings.

### `LakeportStyle.option` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:193`

```lean
def LakeportStyle.option : {E F : Type} →
  LakeportStyle.Attrs →
    ViewApi.OptionProps →
      List (List (LakeportStyle.Child E F)) → optParam String "" → LakeportStyle.StyledView E F
```

Construct an `<option>` element inside a `<select>` or `<optgroup>`.

### `LakeportStyle.optgroup` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:198`

```lean
def LakeportStyle.optgroup : {E F : Type} →
  LakeportStyle.Attrs →
    ViewApi.OptGroupProps → List (List (LakeportStyle.Child E F)) → LakeportStyle.StyledView E F
```

Construct an `<optgroup>` grouping `<option>` elements inside a `<select>`.

### `LakeportStyle.labelEl` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:202`

```lean
def LakeportStyle.labelEl : {E F : Type} →
  LakeportStyle.Attrs →
    ViewApi.LabelProps → List (List (LakeportStyle.Child E F)) → LakeportStyle.StyledView E F
```

Construct a `<label>` element optionally associated with a control via `props.htmlFor`.

### `LakeportStyle.form` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:206`

```lean
def LakeportStyle.form : {E F : Type} →
  LakeportStyle.Attrs →
    ViewApi.FormProps →
      List (List (LakeportStyle.Child E F)) →
        optParam (ViewApi.ElementBindings E) (ViewApi.ElementBindings.ofList [] ⋯) →
          optParam String "" → LakeportStyle.StyledView E F
```

Construct a `<form>` element supporting `.submit` event bindings and `FormProps`.

### `LakeportStyle.dialog` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:211`

```lean
def LakeportStyle.dialog : {E F : Type} →
  LakeportStyle.Attrs →
    ViewApi.DialogProps →
      List (List (LakeportStyle.Child E F)) →
        optParam (ViewApi.ElementBindings E) (ViewApi.ElementBindings.ofList [] ⋯) →
          optParam String "" → LakeportStyle.StyledView E F
```

Construct a `<dialog>` element controlled by `props.isOpen` / `props.modal` and `.close` bindings.

### `LakeportStyle.hr` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:216`

```lean
def LakeportStyle.hr : {E F : Type} → optParam LakeportStyle.Attrs { } → LakeportStyle.StyledView E F
```

Construct an `<hr />` horizontal rule leaf element.

### `LakeportStyle.buttonStatic` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:220`

```lean
def LakeportStyle.buttonStatic : {E F : Type} → LakeportStyle.Attrs → String → E → optParam Bool true → LakeportStyle.StyledView E F
```

Static alias of `button` emitted by the `.lp` compiler.

### `LakeportStyle.inputStatic` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:222`

```lean
def LakeportStyle.inputStatic : {F E : Type} →
  LakeportStyle.Attrs →
    ViewApi.ElementInput F → optParam String "" → optParam Bool true → LakeportStyle.StyledView E F
```

Static alias of `input` emitted by the `.lp` compiler.

### `LakeportStyle.img` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:231`

```lean
def LakeportStyle.img : {E F : Type} →
  String →
    optParam LakeportStyle.Attrs { } →
      optParam String "" →
        optParam ViewApi.ImageFit ViewApi.ImageFit.contain →
          optParam (Option String) none →
            optParam (Option String) none →
              optParam ViewApi.ImageLoading ViewApi.ImageLoading.eager →
                LakeportStyle.StyledView E F
```

Raster and animated images have semantic properties, independently of CSS.

### `LakeportStyle.nativeView` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:237`

```lean
def LakeportStyle.nativeView : {E F : Type} →
  String →
    optParam LakeportStyle.Attrs { } →
      optParam (List (String × ViewApi.NativeValue)) [] →
        optParam (List (List (LakeportStyle.Child E F))) [] → LakeportStyle.StyledView E F
```

A registered native view receives portable typed properties and ordinary fallback children.

### `LakeportStyle.svgProperties` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:243`

```lean
def LakeportStyle.svgProperties : List (ViewApi.SvgAttribute × Option String) → List (ViewApi.SvgAttribute × String)
```

Only present typed SVG properties are serialized.

### `LakeportStyle.svgRootProperties` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:247`

```lean
def LakeportStyle.svgRootProperties : String → Option String → Option String → Option String → List (ViewApi.SvgAttribute × String)
```

Build typed SVG attributes for an `<svg>` root element.

### `LakeportStyle.svgPathProperties` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:251`

```lean
def LakeportStyle.svgPathProperties : String → Option String → Option String → Option String → List (ViewApi.SvgAttribute × String)
```

Build typed SVG attributes for a `<path>` element.

### `LakeportStyle.svgCircleProperties` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:255`

```lean
def LakeportStyle.svgCircleProperties : String →
  String →
    String → Option String → Option String → Option String → List (ViewApi.SvgAttribute × String)
```

Build typed SVG attributes for a `<circle>` element.

### `LakeportStyle.svgRectProperties` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:259`

```lean
def LakeportStyle.svgRectProperties : String →
  String →
    String →
      String →
        Option String →
          Option String → Option String → Option String → List (ViewApi.SvgAttribute × String)
```

Build typed SVG attributes for a `<rect>` element.

### `LakeportStyle.svg` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:264`

```lean
def LakeportStyle.svg : {E F : Type} →
  LakeportStyle.Attrs →
    List (List (LakeportStyle.Child E F)) →
      optParam String "0 0 24 24" →
        optParam (Option String) none →
          optParam (Option String) none →
            optParam (Option String) none → LakeportStyle.StyledView E F
```

SVG roots and shapes share the ordinary typed element and child model.

### `LakeportStyle.svgPath` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:269`

```lean
def LakeportStyle.svgPath : {E F : Type} →
  LakeportStyle.Attrs →
    String →
      optParam (Option String) none →
        optParam (Option String) none → optParam (Option String) none → LakeportStyle.StyledView E F
```

Construct an SVG `<path>` shape element.

### `LakeportStyle.svgCircle` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:273`

```lean
def LakeportStyle.svgCircle : {E F : Type} →
  LakeportStyle.Attrs →
    String →
      String →
        String →
          optParam (Option String) none →
            optParam (Option String) none →
              optParam (Option String) none → LakeportStyle.StyledView E F
```

Construct an SVG `<circle>` shape element.

### `LakeportStyle.svgRect` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:277`

```lean
def LakeportStyle.svgRect : {E F : Type} →
  LakeportStyle.Attrs →
    String →
      String →
        String →
          String →
            optParam (Option String) none →
              optParam (Option String) none →
                optParam (Option String) none →
                  optParam (Option String) none → LakeportStyle.StyledView E F
```

Construct an SVG `<rect>` shape element.

### `LakeportStyle.eraseView` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:317`

```lean
def LakeportStyle.eraseView : {E E' F F' : Type} → (E → E') → (F → F') → LakeportStyle.StyledView E F → ViewApi.View E' F'
```

Transitional accessor for downstream consumers; no lowering occurs.

### `LakeportStyle.check` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:321`

```lean
def LakeportStyle.check : {E E' F F' : Type} → (E → E') → (F → F') → LakeportStyle.StyledView E F → ViewApi.CheckedView E' F'
```

Map event handlers and field identifiers on a `StyledView`, preserving validity.

### `LakeportStyle.dedupKeys` (def)

- **Module:** `LakeportStyle.StyledView.KeyDedup`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:11`

```lean
def LakeportStyle.dedupKeys : {α : Type u_1} → List (ViewApi.Identity × α) → List (ViewApi.Identity × α)
```

Keep the first child of every identity.

### `LakeportStyle.dedupKeysFallback` (def)

- **Module:** `LakeportStyle.StyledView.KeyDedup`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:616`

```lean
def LakeportStyle.dedupKeysFallback : {α : Type} → List (ViewApi.Identity × α) → List (ViewApi.Identity × α)
```

`O(M log M)` tail-recursive fallback for out-of-order sibling identities.

### `LakeportStyle.dedupKeysFast` (def)

- **Module:** `LakeportStyle.StyledView.KeyDedup`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:622`

```lean
def LakeportStyle.dedupKeysFast : {α : Type} → List (ViewApi.Identity × α) → List (ViewApi.Identity × α)
```

Fast sibling-identity deduplicator: `O(M)` with `0` allocations on strictly increasing
identities, `O(M log M)` tail-recursive binary-search fallback otherwise.

### `LakeportStyle.checkedChildren` (def)

- **Module:** `LakeportStyle.StyledView.KeyDedup`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:643`

```lean
def LakeportStyle.checkedChildren : {E F : Type} → List (ViewApi.Identity × LakeportStyle.StyledView E F) → ViewApi.CheckedChildren E F
```

<details>
<summary>Proofs / Theorems in `LakeportStyle` (19)</summary>

- **`LakeportStyle.snapshot_frameSize_le_maxHeldSnapshotBytes`** (proof, `packages/lakeport-style/LakeportStyle/App.lean:100`)
  ```lean
  theorem LakeportStyle.snapshot_frameSize_le_maxHeldSnapshotBytes : ∀ (bounds : Lakeport.Producer.CommandBytes.BatchBounds) (msg : Lakeport.Web.Wire2.Snapshot.Message), msg.images.length ≤ bounds.maxCount → Lakeport.Web.Wire2.Snapshot.byteTotal msg.images ≤ bounds.maxTotalBytes → Lakeport.Web.Wire2.Snapshot.frameSize msg ≤ LakeportStyle.maxHeldSnapshotBytes bounds
  ```
  Any held command snapshot admitted by `bounds` has `Wire2.Snapshot.frameSize` at most `maxHeldSnapshotBytes bounds`.
- **`LakeportStyle.ack_reply_frameSize_le_maxAckReplyBytes`** (proof, `packages/lakeport-style/LakeportStyle/App.lean:117`)
  ```lean
  theorem LakeportStyle.ack_reply_frameSize_le_maxAckReplyBytes : ∀ (bounds : Lakeport.Producer.CommandBytes.BatchBounds) (msg : Lakeport.Web.Wire2.Reply2.Structural.Message), msg.ops = [] → msg.appInfo = none → (match msg.metadata with | none => True | some m => Lakeport.Web.Wire2.Reply2.Structural.metadataCodeSize m = 0) → msg.presented.length ≤ bounds.maxCount → (List.map (fun p ↦ List.length p.bytes) msg.presented).sum ≤ bounds.maxTotalBytes → Lakeport.Web.Wire2.Reply2.Structural.frameSize msg ≤ LakeportStyle.maxAckReplyBytes bounds
  ```
  Any ACK Reply2 message (no view ops, no appInfo, plain metadata) releasing commands admitted by `bounds` has `Wire2.Reply2.Structural.frameSize` at most `maxAckReplyBytes bounds`.
- **`LakeportStyle.defaultProfile_fits_defaultCaps`** (proof, `packages/lakeport-style/LakeportStyle/App.lean:156`)
  ```lean
  theorem LakeportStyle.defaultProfile_fits_defaultCaps : LakeportStyle.maxHeldSnapshotBytes LakeportStyle.defaultProfile.input ≤ LakeportStyle.defaultHeldCap ∧ LakeportStyle.maxHeldSnapshotBytes LakeportStyle.defaultProfile.drain ≤ LakeportStyle.defaultHeldCap ∧ LakeportStyle.maxAckReplyBytes LakeportStyle.defaultProfile.input ≤ LakeportStyle.defaultPublicCap ∧ LakeportStyle.maxAckReplyBytes LakeportStyle.defaultProfile.drain ≤ LakeportStyle.defaultPublicCap ∧ LakeportStyle.defaultProfile.input.maxTotalBytes ≤ 1048576 ∧ LakeportStyle.defaultProfile.drain.maxTotalBytes ≤ 1048576 ∧ LakeportStyle.maxAckReplyBytes LakeportStyle.defaultProfile.input ≤ Lakeport.Web.Wire.Raw.maxBytes
  ```
  `defaultProfile` provably fits inside the default 256 KiB host caps (`defaultPublicCap`, `defaultHeldCap`), the 1 MiB effect LPDT limit, and `Wire.Raw.maxBytes` for both `input` and `drain` call classes.
- **`LakeportStyle.elStatic_eq_el`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:69`)
  ```lean
  theorem LakeportStyle.elStatic_eq_el : ∀ {E F : Type} (tag : ViewApi.ContainerTag) (attrs : LakeportStyle.Attrs) (slots : List (List (LakeportStyle.Child E F))), LakeportStyle.elStatic tag attrs slots = LakeportStyle.el tag attrs slots
  ```
- **`LakeportStyle.errorBoundary_preserves_valid`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:174`)
  ```lean
  theorem LakeportStyle.errorBoundary_preserves_valid : ∀ {E F : Type} (key : String) (fallback : ViewApi.SubtreeError → LakeportStyle.StyledView E F) (state : ViewApi.ErrorBoundaryState) (body : Except ViewApi.SubtreeError (LakeportStyle.StyledView E F)), (LakeportStyle.errorBoundary key fallback state body).snd.tree.valid = true
  ```
- **`LakeportStyle.buttonStatic_eq_button`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:225`)
  ```lean
  theorem LakeportStyle.buttonStatic_eq_button : ∀ {E F : Type} (attrs : LakeportStyle.Attrs) (label : String) (press : E) (enabled : Bool), LakeportStyle.buttonStatic attrs label press enabled = LakeportStyle.button attrs label press enabled
  ```
- **`LakeportStyle.inputStatic_eq_input`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:228`)
  ```lean
  theorem LakeportStyle.inputStatic_eq_input : ∀ {F E : Type} (attrs : LakeportStyle.Attrs) (props : ViewApi.ElementInput F) (label : String) (enabled : Bool), LakeportStyle.inputStatic attrs props label enabled = LakeportStyle.input attrs props label enabled
  ```
- **`LakeportStyle.svg_eq`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:281`)
  ```lean
  theorem LakeportStyle.svg_eq : ∀ {E F : Type} (attrs : LakeportStyle.Attrs) (slots : List (List (LakeportStyle.Child E F))) (viewBox : String) (fill stroke strokeWidth : Option String), LakeportStyle.svg attrs slots viewBox fill stroke strokeWidth = LakeportStyle.element attrs { content := ViewApi.ElementContent.svg { kind := ViewApi.SvgKind.svg, attributes := LakeportStyle.svgRootProperties viewBox fill stroke strokeWidth } } slots ⋯ ⋯
  ```
  Exact semantic-property and child preservation, with no string-keyed presentation tunnel.
- **`LakeportStyle.svgPath_eq`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:287`)
  ```lean
  theorem LakeportStyle.svgPath_eq : ∀ {E F : Type} (attrs : LakeportStyle.Attrs) (d : String) (fill stroke strokeWidth : Option String), LakeportStyle.svgPath attrs d fill stroke strokeWidth = LakeportStyle.element attrs { content := ViewApi.ElementContent.svg { kind := ViewApi.SvgKind.path, attributes := LakeportStyle.svgPathProperties d fill stroke strokeWidth } } [] ⋯ ⋯
  ```
- **`LakeportStyle.svgCircle_eq`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:291`)
  ```lean
  theorem LakeportStyle.svgCircle_eq : ∀ {E F : Type} (attrs : LakeportStyle.Attrs) (cx cy r : String) (fill stroke strokeWidth : Option String), LakeportStyle.svgCircle attrs cx cy r fill stroke strokeWidth = LakeportStyle.element attrs { content := ViewApi.ElementContent.svg { kind := ViewApi.SvgKind.circle, attributes := LakeportStyle.svgCircleProperties cx cy r fill stroke strokeWidth } } [] ⋯ ⋯
  ```
- **`LakeportStyle.svgRect_eq`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:295`)
  ```lean
  theorem LakeportStyle.svgRect_eq : ∀ {E F : Type} (attrs : LakeportStyle.Attrs) (x y w h : String) (rx fill stroke strokeWidth : Option String), LakeportStyle.svgRect attrs x y w h rx fill stroke strokeWidth = LakeportStyle.element attrs { content := ViewApi.ElementContent.svg { kind := ViewApi.SvgKind.rect, attributes := LakeportStyle.svgRectProperties x y w h rx fill stroke strokeWidth } } [] ⋯ ⋯
  ```
- **`LakeportStyle.check_tree`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:323`)
  ```lean
  theorem LakeportStyle.check_tree : ∀ {E E' F F' : Type} (ev : E → E') (fv : F → F') (v : LakeportStyle.StyledView E F), (LakeportStyle.check ev fv v).tree = ViewApi.View.map ev fv v.tree
  ```
- **`LakeportStyle.eraseView_valid`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:326`)
  ```lean
  theorem LakeportStyle.eraseView_valid : ∀ {E E' F F' : Type} (ev : E → E') (fv : F → F') (v : LakeportStyle.StyledView E F), (LakeportStyle.eraseView ev fv v).valid = true
  ```
- **`LakeportStyle.dedupKeys_nodup`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:50`)
  ```lean
  theorem LakeportStyle.dedupKeys_nodup : ∀ {α : Type u_1} (cs : List (ViewApi.Identity × α)), (List.map Prod.fst (LakeportStyle.dedupKeys cs)).Nodup
  ```
- **`LakeportStyle.dedupKeys_mem`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:53`)
  ```lean
  theorem LakeportStyle.dedupKeys_mem : ∀ {α : Type u_1} (cs : List (ViewApi.Identity × α)) (x : ViewApi.Identity × α), x ∈ LakeportStyle.dedupKeys cs → x ∈ cs
  ```
- **`LakeportStyle.dedupKeys_map`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:67`)
  ```lean
  theorem LakeportStyle.dedupKeys_map : ∀ {α : Type u_1} {β : Type u_2} (f : α → β) (cs : List (ViewApi.Identity × α)), LakeportStyle.dedupKeys (List.map (fun p ↦ (p.fst, f p.snd)) cs) = List.map (fun p ↦ (p.fst, f p.snd)) (LakeportStyle.dedupKeys cs)
  ```
- **`LakeportStyle.dedupKeys_go_of_nodup_disjoint`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:594`)
  ```lean
  theorem LakeportStyle.dedupKeys_go_of_nodup_disjoint : ∀ {α : Type} (seen : List ViewApi.Identity) (cs : List (ViewApi.Identity × α)), (List.map Prod.fst cs).Nodup → (∀ (k : ViewApi.Identity), k ∈ List.map Prod.fst cs → ¬k ∈ seen) → LakeportStyle.dedupKeys.go seen cs = cs
  ```
- **`LakeportStyle.dedupKeysFast_eq_dedupKeys`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:630`)
  ```lean
  theorem LakeportStyle.dedupKeysFast_eq_dedupKeys : ∀ {α : Type} (cs : List (ViewApi.Identity × α)), LakeportStyle.dedupKeysFast cs = LakeportStyle.dedupKeys cs
  ```
  `dedupKeysFast` produces the exact same list as `dedupKeys` for all inputs.
- **`LakeportStyle.checkedChildren_trees`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:649`)
  ```lean
  theorem LakeportStyle.checkedChildren_trees : ∀ {E F : Type} (cs : List (ViewApi.Identity × LakeportStyle.StyledView E F)), (LakeportStyle.checkedChildren cs).trees = List.map (fun p ↦ (ViewApi.ChildAddress.keyed p.fst, p.snd.tree)) (LakeportStyle.dedupKeys cs)
  ```

</details>

## Namespace `LakeportStyle.Attrs`

### `LakeportStyle.Attrs.presentation` (def)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:61`

```lean
def LakeportStyle.Attrs.presentation : LakeportStyle.Attrs → ViewApi.Presentation
```

Convert `Attrs` into a `ViewApi.Presentation` (`className`, `styleVars`, `dataAttrs`).

### `LakeportStyle.Attrs.apply` (def)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:65`

```lean
def LakeportStyle.Attrs.apply : {E F : Type} → LakeportStyle.Attrs → ViewApi.ElementProps E F → ViewApi.ElementProps E F
```

Merge `Attrs` (`presentation`, `draggable`, `dropZone`, `a11y`, `eventPolicies`, `nodeRef`, `lifecycle`) onto `ElementProps`.

### `LakeportStyle.Attrs.withEventPolicy` (def)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:76`

```lean
def LakeportStyle.Attrs.withEventPolicy : LakeportStyle.Attrs →
  ViewApi.ElementEventKind → ViewApi.EventPropagationPolicy → LakeportStyle.Attrs
```

Attach a declarative propagation policy (`phase`, `preventDefault`, `stopPropagation`, `passive`)
for a given `ElementEventKind` on `Attrs`.

### `LakeportStyle.Attrs.withNodeRef` (def)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:82`

```lean
def LakeportStyle.Attrs.withNodeRef : LakeportStyle.Attrs → ViewApi.NodeRef → LakeportStyle.Attrs
```

Attach an imperative `NodeRef` handle to `Attrs`.

### `LakeportStyle.Attrs.withLifecycle` (def)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:86`

```lean
def LakeportStyle.Attrs.withLifecycle : LakeportStyle.Attrs → ViewApi.LifecycleHooks → LakeportStyle.Attrs
```

Attach declarative `onMount`/`onUnmount` lifecycle hooks to `Attrs`.

## Namespace `LakeportStyle.ClassList`

### `LakeportStyle.ClassList.empty` (def)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:21`

```lean
def LakeportStyle.ClassList.empty : LakeportStyle.ClassList
```

Empty class list (`""`).

### `LakeportStyle.ClassList.ofName` (def)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:23`

```lean
def LakeportStyle.ClassList.ofName : LakeportStyle.ClassName → LakeportStyle.ClassList
```

Wrap a single `ClassName` into a one-element `ClassList`.

### `LakeportStyle.ClassList.when` (def)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:25`

```lean
def LakeportStyle.ClassList.when : Bool → LakeportStyle.ClassList → LakeportStyle.ClassList
```

`when cond c` is `c` when `cond`, otherwise empty.

### `LakeportStyle.ClassList.render` (def)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:27`

```lean
def LakeportStyle.ClassList.render : LakeportStyle.ClassList → String
```

Space-separated class attribute value.

## Namespace `LakeportStyle.ClassName`

### `LakeportStyle.ClassName.ofCss` (def)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:11`

```lean
def LakeportStyle.ClassName.ofCss : String → LakeportStyle.ClassName
```

Generated-code constructor (the `.lp` compiler emits one per verified class token).

## Namespace `LakeportStyle.ContainerTag`

### `LakeportStyle.ContainerTag.textTag?` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:48`

```lean
def LakeportStyle.ContainerTag.textTag? : ViewApi.ContainerTag → Option ViewApi.TextTag
```

Map a `ContainerTag` to its corresponding atomic `TextTag` when text-only collapsing is supported.

## Namespace `LakeportStyle.IdIndex`

### `LakeportStyle.IdIndex.idLt` (def)

- **Module:** `LakeportStyle.StyledView.KeyDedup`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:85`

```lean
def LakeportStyle.IdIndex.idLt : ViewApi.Identity → ViewApi.Identity → Bool
```

Strict lexicographic order on `(lifetime, owner, key)` matching `slotted` template order.

### `LakeportStyle.IdIndex.idLe` (def)

- **Module:** `LakeportStyle.StyledView.KeyDedup`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:93`

```lean
def LakeportStyle.IdIndex.idLe : {β : Type} → ViewApi.Identity × β → ViewApi.Identity × β → Bool
```

### `LakeportStyle.IdIndex.dedupGo` (def)

- **Module:** `LakeportStyle.StyledView.KeyDedup`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:158`

```lean
def LakeportStyle.IdIndex.dedupGo : {β : Type} → Option ViewApi.Identity → List (ViewApi.Identity × β) → List (ViewApi.Identity × β)
```

### `LakeportStyle.IdIndex.dedupInto` (def)

- **Module:** `LakeportStyle.StyledView.KeyDedup`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:162`

```lean
def LakeportStyle.IdIndex.dedupInto : {β : Type} →
  Option ViewApi.Identity →
    List (ViewApi.Identity × β) → Array (ViewApi.Identity × β) → Array (ViewApi.Identity × β)
```

### `LakeportStyle.IdIndex.build` (def)

- **Module:** `LakeportStyle.StyledView.KeyDedup`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:168`

```lean
def LakeportStyle.IdIndex.build : {β : Type} → List (ViewApi.Identity × β) → Array (ViewApi.Identity × β)
```

### `LakeportStyle.IdIndex.findAux` (def)

- **Module:** `LakeportStyle.StyledView.KeyDedup`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:171`

```lean
def LakeportStyle.IdIndex.findAux : {β : Type} → Array (ViewApi.Identity × β) → ViewApi.Identity → Nat → Nat → Option β
```

### `LakeportStyle.IdIndex.find` (def)

- **Module:** `LakeportStyle.StyledView.KeyDedup`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:184`

```lean
def LakeportStyle.IdIndex.find : {β : Type} → Array (ViewApi.Identity × β) → ViewApi.Identity → Option β
```

### `LakeportStyle.IdIndex.Sorted` (def)

- **Module:** `LakeportStyle.StyledView.KeyDedup`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:309`

```lean
def LakeportStyle.IdIndex.Sorted : {β : Type} → Array (ViewApi.Identity × β) → Prop
```

### `LakeportStyle.IdIndex.strictlyIncFrom` (def)

- **Module:** `LakeportStyle.StyledView.KeyDedup`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:441`

```lean
def LakeportStyle.IdIndex.strictlyIncFrom : {α : Type} → ViewApi.Identity → List (ViewApi.Identity × α) → Bool
```

Tail-recursive strict-increase check starting from `prev`.

### `LakeportStyle.IdIndex.isStrictlyIncreasing` (def)

- **Module:** `LakeportStyle.StyledView.KeyDedup`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:446`

```lean
def LakeportStyle.IdIndex.isStrictlyIncreasing : {α : Type} → List (ViewApi.Identity × α) → Bool
```

Tail-recursive `O(M)` strict-monotonicity check across sibling identities.

### `LakeportStyle.IdIndex.indexKeysInto` (def)

- **Module:** `LakeportStyle.StyledView.KeyDedup`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:479`

```lean
def LakeportStyle.IdIndex.indexKeysInto : {α : Type} →
  List (ViewApi.Identity × α) →
    Nat → Array (ViewApi.Identity × Nat) → Array (ViewApi.Identity × Nat)
```

### `LakeportStyle.IdIndex.indexKeys` (def)

- **Module:** `LakeportStyle.StyledView.KeyDedup`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:484`

```lean
def LakeportStyle.IdIndex.indexKeys : {α : Type} → List (ViewApi.Identity × α) → Nat → List (ViewApi.Identity × Nat)
```

### `LakeportStyle.IdIndex.filterFirstInto` (def)

- **Module:** `LakeportStyle.StyledView.KeyDedup`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:497`

```lean
def LakeportStyle.IdIndex.filterFirstInto : {α : Type} →
  Array (ViewApi.Identity × Nat) →
    List (ViewApi.Identity × α) → Nat → Array (ViewApi.Identity × α) → Array (ViewApi.Identity × α)
```

### `LakeportStyle.IdIndex.filterFirstSpec` (def)

- **Module:** `LakeportStyle.StyledView.KeyDedup`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:506`

```lean
def LakeportStyle.IdIndex.filterFirstSpec : {α : Type} →
  List (ViewApi.Identity × Nat) → List (ViewApi.Identity × α) → Nat → List (ViewApi.Identity × α)
```

<details>
<summary>Proofs / Theorems in `LakeportStyle.IdIndex` (26)</summary>

- **`LakeportStyle.IdIndex.idLt_iff`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:96`)
  ```lean
  theorem LakeportStyle.IdIndex.idLt_iff : ∀ (a b : ViewApi.Identity), LakeportStyle.IdIndex.idLt a b = true ↔ a.lifetime < b.lifetime ∨ a.lifetime = b.lifetime ∧ (a.owner < b.owner ∨ a.owner = b.owner ∧ a.key < b.key)
  ```
- **`LakeportStyle.IdIndex.idLt_irrefl`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:113`)
  ```lean
  theorem LakeportStyle.IdIndex.idLt_irrefl : ∀ (a : ViewApi.Identity), LakeportStyle.IdIndex.idLt a a = false
  ```
- **`LakeportStyle.IdIndex.idLt_ne`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:118`)
  ```lean
  theorem LakeportStyle.IdIndex.idLt_ne : ∀ {a b : ViewApi.Identity}, LakeportStyle.IdIndex.idLt a b = true → a ≠ b
  ```
- **`LakeportStyle.IdIndex.idLt_trans`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:121`)
  ```lean
  theorem LakeportStyle.IdIndex.idLt_trans : ∀ {a b c : ViewApi.Identity}, LakeportStyle.IdIndex.idLt a b = true → LakeportStyle.IdIndex.idLt b c = true → LakeportStyle.IdIndex.idLt a c = true
  ```
- **`LakeportStyle.IdIndex.idLt_eq_of_not_lt`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:126`)
  ```lean
  theorem LakeportStyle.IdIndex.idLt_eq_of_not_lt : ∀ {a b : ViewApi.Identity}, LakeportStyle.IdIndex.idLt a b = false → LakeportStyle.IdIndex.idLt b a = false → a = b
  ```
- **`LakeportStyle.IdIndex.idLe_trans`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:139`)
  ```lean
  theorem LakeportStyle.IdIndex.idLe_trans : ∀ {β : Type} (a b c : ViewApi.Identity × β), LakeportStyle.IdIndex.idLe a b = true → LakeportStyle.IdIndex.idLe b c = true → LakeportStyle.IdIndex.idLe a c = true
  ```
- **`LakeportStyle.IdIndex.idLe_total`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:150`)
  ```lean
  theorem LakeportStyle.IdIndex.idLe_total : ∀ {β : Type} (a b : ViewApi.Identity × β), (LakeportStyle.IdIndex.idLe a b || LakeportStyle.IdIndex.idLe b a) = true
  ```
- **`LakeportStyle.IdIndex.lookup_eq_filter`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:187`)
  ```lean
  theorem LakeportStyle.IdIndex.lookup_eq_filter : ∀ {β : Type} (l : List (ViewApi.Identity × β)) (k : ViewApi.Identity), List.lookup k l = Option.map Prod.snd (List.filter (fun p ↦ k == p.fst) l).head?
  ```
- **`LakeportStyle.IdIndex.filter_mergeSort`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:196`)
  ```lean
  theorem LakeportStyle.IdIndex.filter_mergeSort : ∀ {β : Type} (l : List (ViewApi.Identity × β)) (k : ViewApi.Identity), List.filter (fun p ↦ k == p.fst) (l.mergeSort LakeportStyle.IdIndex.idLe) = List.filter (fun p ↦ k == p.fst) l
  ```
- **`LakeportStyle.IdIndex.lookup_mergeSort`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:218`)
  ```lean
  theorem LakeportStyle.IdIndex.lookup_mergeSort : ∀ {β : Type} (l : List (ViewApi.Identity × β)) (k : ViewApi.Identity), List.lookup k (l.mergeSort LakeportStyle.IdIndex.idLe) = List.lookup k l
  ```
- **`LakeportStyle.IdIndex.lookup_none_of_lt`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:222`)
  ```lean
  theorem LakeportStyle.IdIndex.lookup_none_of_lt : ∀ {β : Type} (l : List (ViewApi.Identity × β)) (k : ViewApi.Identity), (∀ (p : ViewApi.Identity × β), p ∈ l → LakeportStyle.IdIndex.idLt k p.fst = true) → List.lookup k l = none
  ```
- **`LakeportStyle.IdIndex.lookup_dedupGo`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:230`)
  ```lean
  theorem LakeportStyle.IdIndex.lookup_dedupGo : ∀ {β : Type} (s : List (ViewApi.Identity × β)) (p : Option ViewApi.Identity) (k : ViewApi.Identity), List.Pairwise (fun a b ↦ LakeportStyle.IdIndex.idLe a b = true) s → (∀ (q : ViewApi.Identity), p = some q → ∀ (x : ViewApi.Identity × β), x ∈ s → LakeportStyle.IdIndex.idLe (q, x.snd) x = true) → List.lookup k (LakeportStyle.IdIndex.dedupGo p s) = if p = some k then none else List.lookup k s
  ```
- **`LakeportStyle.IdIndex.dedupGo_sorted`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:278`)
  ```lean
  theorem LakeportStyle.IdIndex.dedupGo_sorted : ∀ {β : Type} (s : List (ViewApi.Identity × β)) (p : Option ViewApi.Identity), List.Pairwise (fun a b ↦ LakeportStyle.IdIndex.idLe a b = true) s → (∀ (q : ViewApi.Identity), p = some q → ∀ (x : ViewApi.Identity × β), x ∈ s → LakeportStyle.IdIndex.idLe (q, x.snd) x = true) → List.Pairwise (fun a b ↦ LakeportStyle.IdIndex.idLt a.fst b.fst = true) (LakeportStyle.IdIndex.dedupGo p s) ∧ ∀ (q : ViewApi.Identity), p = some q → ∀ (x : ViewApi.Identity × β), x ∈ LakeportStyle.IdIndex.dedupGo p s → LakeportStyle.IdIndex.idLt q x.fst = true
  ```
- **`LakeportStyle.IdIndex.findAux_sound`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:312`)
  ```lean
  theorem LakeportStyle.IdIndex.findAux_sound : ∀ {β : Type} (a : Array (ViewApi.Identity × β)) (k : ViewApi.Identity) (lo hi : Nat) (v : β), LakeportStyle.IdIndex.findAux a k lo hi = some v → ∃ i, a[i]? = some (k, v)
  ```
- **`LakeportStyle.IdIndex.findAux_complete`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:339`)
  ```lean
  theorem LakeportStyle.IdIndex.findAux_complete : ∀ {β : Type} (a : Array (ViewApi.Identity × β)) (k : ViewApi.Identity) (lo hi : Nat) (v : β), LakeportStyle.IdIndex.Sorted a → ∀ (i : Nat), lo ≤ i → i < hi → hi ≤ a.size → a[i]? = some (k, v) → LakeportStyle.IdIndex.findAux a k lo hi = some v
  ```
- **`LakeportStyle.IdIndex.find_eq_lookup`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:382`)
  ```lean
  theorem LakeportStyle.IdIndex.find_eq_lookup : ∀ {β : Type} (a : Array (ViewApi.Identity × β)) (k : ViewApi.Identity), LakeportStyle.IdIndex.Sorted a → LakeportStyle.IdIndex.find a k = List.lookup k a.toList
  ```
- **`LakeportStyle.IdIndex.sorted_toArray`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:406`)
  ```lean
  theorem LakeportStyle.IdIndex.sorted_toArray : ∀ {β : Type} (l : List (ViewApi.Identity × β)), List.Pairwise (fun a b ↦ LakeportStyle.IdIndex.idLt a.fst b.fst = true) l → LakeportStyle.IdIndex.Sorted l.toArray
  ```
- **`LakeportStyle.IdIndex.dedupInto_toList`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:416`)
  ```lean
  theorem LakeportStyle.IdIndex.dedupInto_toList : ∀ {β : Type} (p : Option ViewApi.Identity) (s : List (ViewApi.Identity × β)) (acc : Array (ViewApi.Identity × β)), (LakeportStyle.IdIndex.dedupInto p s acc).toList = acc.toList ++ LakeportStyle.IdIndex.dedupGo p s
  ```
- **`LakeportStyle.IdIndex.build_eq`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:425`)
  ```lean
  theorem LakeportStyle.IdIndex.build_eq : ∀ {β : Type} (xs : List (ViewApi.Identity × β)), LakeportStyle.IdIndex.build xs = (LakeportStyle.IdIndex.dedupGo none (xs.mergeSort LakeportStyle.IdIndex.idLe)).toArray
  ```
- **`LakeportStyle.IdIndex.build_sorted`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:430`)
  ```lean
  theorem LakeportStyle.IdIndex.build_sorted : ∀ {β : Type} (xs : List (ViewApi.Identity × β)), LakeportStyle.IdIndex.Sorted (LakeportStyle.IdIndex.build xs)
  ```
- **`LakeportStyle.IdIndex.find_build`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:435`)
  ```lean
  theorem LakeportStyle.IdIndex.find_build : ∀ {β : Type} (xs : List (ViewApi.Identity × β)) (k : ViewApi.Identity), LakeportStyle.IdIndex.find (LakeportStyle.IdIndex.build xs) k = List.lookup k xs
  ```
- **`LakeportStyle.IdIndex.strictlyIncFrom_spec`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:451`)
  ```lean
  theorem LakeportStyle.IdIndex.strictlyIncFrom_spec : ∀ {α : Type} (prev : ViewApi.Identity) (cs : List (ViewApi.Identity × α)), LakeportStyle.IdIndex.strictlyIncFrom prev cs = true → (∀ (p : ViewApi.Identity × α), p ∈ cs → LakeportStyle.IdIndex.idLt prev p.fst = true) ∧ List.Pairwise (fun a b ↦ LakeportStyle.IdIndex.idLt a.fst b.fst = true) cs
  ```
- **`LakeportStyle.IdIndex.isStrictlyIncreasing_nodup`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:468`)
  ```lean
  theorem LakeportStyle.IdIndex.isStrictlyIncreasing_nodup : ∀ {α : Type} (cs : List (ViewApi.Identity × α)), LakeportStyle.IdIndex.isStrictlyIncreasing cs = true → (List.map Prod.fst cs).Nodup
  ```
- **`LakeportStyle.IdIndex.indexKeysInto_toList`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:488`)
  ```lean
  theorem LakeportStyle.IdIndex.indexKeysInto_toList : ∀ {α : Type} (cs : List (ViewApi.Identity × α)) (i : Nat) (acc : Array (ViewApi.Identity × Nat)), (LakeportStyle.IdIndex.indexKeysInto cs i acc).toList = acc.toList ++ LakeportStyle.IdIndex.indexKeys cs i
  ```
- **`LakeportStyle.IdIndex.filterFirstInto_toList`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:515`)
  ```lean
  theorem LakeportStyle.IdIndex.filterFirstInto_toList : ∀ {α : Type} (pairs : List (ViewApi.Identity × Nat)) (cs : List (ViewApi.Identity × α)) (i : Nat) (acc : Array (ViewApi.Identity × α)), (LakeportStyle.IdIndex.filterFirstInto (LakeportStyle.IdIndex.build pairs) cs i acc).toList = acc.toList ++ LakeportStyle.IdIndex.filterFirstSpec pairs cs i
  ```
- **`LakeportStyle.IdIndex.filterFirstSpec_eq_dedupGo`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:540`)
  ```lean
  theorem LakeportStyle.IdIndex.filterFirstSpec_eq_dedupGo : ∀ {α : Type} (sfx : List (ViewApi.Identity × α)) (pfx : List (ViewApi.Identity × Nat)) (seen : List ViewApi.Identity) (off : Nat), (∀ (k : ViewApi.Identity), seen.contains k = (List.lookup k pfx).isSome) → (∀ (p : ViewApi.Identity × Nat), p ∈ pfx → p.snd < off) → LakeportStyle.IdIndex.filterFirstSpec (pfx ++ LakeportStyle.IdIndex.indexKeys sfx off) sfx off = LakeportStyle.dedupKeys.go seen sfx
  ```

</details>

## Namespace `LakeportStyle.KeyIndex`

### `LakeportStyle.KeyIndex.keyLe` (def)

- **Module:** `LakeportStyle.KeyIndex`
- **Source:** `packages/lakeport-style/LakeportStyle/KeyIndex.lean:7`

```lean
def LakeportStyle.KeyIndex.keyLe : {α : Type} → UInt32 × α → UInt32 × α → Bool
```

Key order used by the stable merge sort.

### `LakeportStyle.KeyIndex.dedupGo` (def)

- **Module:** `LakeportStyle.KeyIndex`
- **Source:** `packages/lakeport-style/LakeportStyle/KeyIndex.lean:10`

```lean
def LakeportStyle.KeyIndex.dedupGo : {α : Type} → Option UInt32 → List (UInt32 × α) → List (UInt32 × α)
```

Keep the first element of every run of equal keys (input sorted by key).

### `LakeportStyle.KeyIndex.dedupInto` (def)

- **Module:** `LakeportStyle.KeyIndex`
- **Source:** `packages/lakeport-style/LakeportStyle/KeyIndex.lean:15`

```lean
def LakeportStyle.KeyIndex.dedupInto : {α : Type} → Option UInt32 → List (UInt32 × α) → Array (UInt32 × α) → Array (UInt32 × α)
```

Tail-recursive `dedupGo` into an array accumulator (no stack growth on large shadows).

### `LakeportStyle.KeyIndex.build` (def)

- **Module:** `LakeportStyle.KeyIndex`
- **Source:** `packages/lakeport-style/LakeportStyle/KeyIndex.lean:20`

```lean
def LakeportStyle.KeyIndex.build : {α : Type} → List (UInt32 × α) → Array (UInt32 × α)
```

Key-sorted, first-occurrence-deduplicated array of `xs` (stable merge sort + run dedup).

### `LakeportStyle.KeyIndex.findAux` (def)

- **Module:** `LakeportStyle.KeyIndex`
- **Source:** `packages/lakeport-style/LakeportStyle/KeyIndex.lean:24`

```lean
def LakeportStyle.KeyIndex.findAux : {α : Type} → Array (UInt32 × α) → UInt32 → Nat → Nat → Option α
```

Binary search for `k` in `a[lo:hi]`; total (no `a[i]!`), terminates on `hi - lo`.

### `LakeportStyle.KeyIndex.find` (def)

- **Module:** `LakeportStyle.KeyIndex`
- **Source:** `packages/lakeport-style/LakeportStyle/KeyIndex.lean:38`

```lean
def LakeportStyle.KeyIndex.find : {α : Type} → Array (UInt32 × α) → UInt32 → Option α
```

Value stored under `k`, if any.

### `LakeportStyle.KeyIndex.Sorted` (def)

- **Module:** `LakeportStyle.KeyIndex`
- **Source:** `packages/lakeport-style/LakeportStyle/KeyIndex.lean:170`

```lean
def LakeportStyle.KeyIndex.Sorted : {α : Type} → Array (UInt32 × α) → Prop
```

Strictly sorted by key, in array-index form.

### `LakeportStyle.KeyIndex.strictlyIncFrom` (def)

- **Module:** `LakeportStyle.KeyIndex`
- **Source:** `packages/lakeport-style/LakeportStyle/KeyIndex.lean:301`

```lean
def LakeportStyle.KeyIndex.strictlyIncFrom : {α : Type} → UInt32 → List (UInt32 × α) → Bool
```

Tail-recursive strict `UInt32` key increase scan.

### `LakeportStyle.KeyIndex.isStrictlyIncreasing` (def)

- **Module:** `LakeportStyle.KeyIndex`
- **Source:** `packages/lakeport-style/LakeportStyle/KeyIndex.lean:306`

```lean
def LakeportStyle.KeyIndex.isStrictlyIncreasing : {α : Type} → List (UInt32 × α) → Bool
```

`O(N)` check whether `xs` is already strictly sorted by `UInt32` key (no duplicates).

### `LakeportStyle.KeyIndex.buildFast` (def)

- **Module:** `LakeportStyle.KeyIndex`
- **Source:** `packages/lakeport-style/LakeportStyle/KeyIndex.lean:345`

```lean
def LakeportStyle.KeyIndex.buildFast : {α : Type} → List (UInt32 × α) → Array (UInt32 × α)
```

Fast `KeyIndex` builder: `O(N)` `toArray` when keys are already strictly increasing (e.g.
preorder `NodeId` allocations), falling back to `O(N log N)` `build` otherwise.

<details>
<summary>Proofs / Theorems in `LakeportStyle.KeyIndex` (20)</summary>

- **`LakeportStyle.KeyIndex.keyLe_trans`** (proof, `packages/lakeport-style/LakeportStyle/KeyIndex.lean:43`)
  ```lean
  theorem LakeportStyle.KeyIndex.keyLe_trans : ∀ {α : Type} (a b c : UInt32 × α), LakeportStyle.KeyIndex.keyLe a b = true → LakeportStyle.KeyIndex.keyLe b c = true → LakeportStyle.KeyIndex.keyLe a c = true
  ```
- **`LakeportStyle.KeyIndex.keyLe_total`** (proof, `packages/lakeport-style/LakeportStyle/KeyIndex.lean:46`)
  ```lean
  theorem LakeportStyle.KeyIndex.keyLe_total : ∀ {α : Type} (a b : UInt32 × α), (LakeportStyle.KeyIndex.keyLe a b || LakeportStyle.KeyIndex.keyLe b a) = true
  ```
- **`LakeportStyle.KeyIndex.lookup_eq_filter`** (proof, `packages/lakeport-style/LakeportStyle/KeyIndex.lean:49`)
  ```lean
  theorem LakeportStyle.KeyIndex.lookup_eq_filter : ∀ {α : Type} (l : List (UInt32 × α)) (k : UInt32), List.lookup k l = Option.map Prod.snd (List.filter (fun p ↦ k == p.fst) l).head?
  ```
- **`LakeportStyle.KeyIndex.filter_mergeSort`** (proof, `packages/lakeport-style/LakeportStyle/KeyIndex.lean:58`)
  ```lean
  theorem LakeportStyle.KeyIndex.filter_mergeSort : ∀ {α : Type} (l : List (UInt32 × α)) (k : UInt32), List.filter (fun p ↦ k == p.fst) (l.mergeSort LakeportStyle.KeyIndex.keyLe) = List.filter (fun p ↦ k == p.fst) l
  ```
  Stability: merge sort by key keeps the relative order of equal-key entries.
- **`LakeportStyle.KeyIndex.lookup_mergeSort`** (proof, `packages/lakeport-style/LakeportStyle/KeyIndex.lean:81`)
  ```lean
  theorem LakeportStyle.KeyIndex.lookup_mergeSort : ∀ {α : Type} (l : List (UInt32 × α)) (k : UInt32), List.lookup k (l.mergeSort LakeportStyle.KeyIndex.keyLe) = List.lookup k l
  ```
- **`LakeportStyle.KeyIndex.lookup_none_of_lt`** (proof, `packages/lakeport-style/LakeportStyle/KeyIndex.lean:85`)
  ```lean
  theorem LakeportStyle.KeyIndex.lookup_none_of_lt : ∀ {α : Type} (l : List (UInt32 × α)) (k : UInt32), (∀ (p : UInt32 × α), p ∈ l → k < p.fst) → List.lookup k l = none
  ```
- **`LakeportStyle.KeyIndex.lookup_dedupGo`** (proof, `packages/lakeport-style/LakeportStyle/KeyIndex.lean:93`)
  ```lean
  theorem LakeportStyle.KeyIndex.lookup_dedupGo : ∀ {α : Type} (s : List (UInt32 × α)) (p : Option UInt32) (k : UInt32), List.Pairwise (fun a b ↦ LakeportStyle.KeyIndex.keyLe a b = true) s → (∀ (q : UInt32), p = some q → ∀ (x : UInt32 × α), x ∈ s → q ≤ x.fst) → List.lookup k (LakeportStyle.KeyIndex.dedupGo p s) = if p = some k then none else List.lookup k s
  ```
  Deduplication keeps first-occurrence lookups on a key-sorted list.
- **`LakeportStyle.KeyIndex.dedupGo_sorted`** (proof, `packages/lakeport-style/LakeportStyle/KeyIndex.lean:138`)
  ```lean
  theorem LakeportStyle.KeyIndex.dedupGo_sorted : ∀ {α : Type} (s : List (UInt32 × α)) (p : Option UInt32), List.Pairwise (fun a b ↦ LakeportStyle.KeyIndex.keyLe a b = true) s → (∀ (q : UInt32), p = some q → ∀ (x : UInt32 × α), x ∈ s → q ≤ x.fst) → List.Pairwise (fun a b ↦ a.fst < b.fst) (LakeportStyle.KeyIndex.dedupGo p s) ∧ ∀ (q : UInt32), p = some q → ∀ (x : UInt32 × α), x ∈ LakeportStyle.KeyIndex.dedupGo p s → q < x.fst
  ```
  Output keys are strictly increasing and above the previous key.
- **`LakeportStyle.KeyIndex.findAux_sound`** (proof, `packages/lakeport-style/LakeportStyle/KeyIndex.lean:174`)
  ```lean
  theorem LakeportStyle.KeyIndex.findAux_sound : ∀ {α : Type} (a : Array (UInt32 × α)) (k : UInt32) (lo hi : Nat) (v : α), LakeportStyle.KeyIndex.findAux a k lo hi = some v → ∃ i, a[i]? = some (k, v)
  ```
- **`LakeportStyle.KeyIndex.findAux_complete`** (proof, `packages/lakeport-style/LakeportStyle/KeyIndex.lean:201`)
  ```lean
  theorem LakeportStyle.KeyIndex.findAux_complete : ∀ {α : Type} (a : Array (UInt32 × α)) (k : UInt32) (lo hi : Nat) (v : α), LakeportStyle.KeyIndex.Sorted a → ∀ (i : Nat), lo ≤ i → i < hi → hi ≤ a.size → a[i]? = some (k, v) → LakeportStyle.KeyIndex.findAux a k lo hi = some v
  ```
- **`LakeportStyle.KeyIndex.find_eq_lookup`** (proof, `packages/lakeport-style/LakeportStyle/KeyIndex.lean:244`)
  ```lean
  theorem LakeportStyle.KeyIndex.find_eq_lookup : ∀ {α : Type} (a : Array (UInt32 × α)) (k : UInt32), LakeportStyle.KeyIndex.Sorted a → LakeportStyle.KeyIndex.find a k = List.lookup k a.toList
  ```
- **`LakeportStyle.KeyIndex.sorted_toArray`** (proof, `packages/lakeport-style/LakeportStyle/KeyIndex.lean:268`)
  ```lean
  theorem LakeportStyle.KeyIndex.sorted_toArray : ∀ {α : Type} (l : List (UInt32 × α)), List.Pairwise (fun a b ↦ a.fst < b.fst) l → LakeportStyle.KeyIndex.Sorted l.toArray
  ```
- **`LakeportStyle.KeyIndex.dedupInto_toList`** (proof, `packages/lakeport-style/LakeportStyle/KeyIndex.lean:278`)
  ```lean
  theorem LakeportStyle.KeyIndex.dedupInto_toList : ∀ {α : Type} (p : Option UInt32) (s : List (UInt32 × α)) (acc : Array (UInt32 × α)), (LakeportStyle.KeyIndex.dedupInto p s acc).toList = acc.toList ++ LakeportStyle.KeyIndex.dedupGo p s
  ```
- **`LakeportStyle.KeyIndex.build_eq`** (proof, `packages/lakeport-style/LakeportStyle/KeyIndex.lean:286`)
  ```lean
  theorem LakeportStyle.KeyIndex.build_eq : ∀ {α : Type} (xs : List (UInt32 × α)), LakeportStyle.KeyIndex.build xs = (LakeportStyle.KeyIndex.dedupGo none (xs.mergeSort LakeportStyle.KeyIndex.keyLe)).toArray
  ```
- **`LakeportStyle.KeyIndex.build_sorted`** (proof, `packages/lakeport-style/LakeportStyle/KeyIndex.lean:290`)
  ```lean
  theorem LakeportStyle.KeyIndex.build_sorted : ∀ {α : Type} (xs : List (UInt32 × α)), LakeportStyle.KeyIndex.Sorted (LakeportStyle.KeyIndex.build xs)
  ```
- **`LakeportStyle.KeyIndex.find_build`** (proof, `packages/lakeport-style/LakeportStyle/KeyIndex.lean:295`)
  ```lean
  theorem LakeportStyle.KeyIndex.find_build : ∀ {α : Type} (xs : List (UInt32 × α)) (k : UInt32), LakeportStyle.KeyIndex.find (LakeportStyle.KeyIndex.build xs) k = List.lookup k xs
  ```
  The headline index law: `find (build xs) = xs.lookup`, first occurrence wins.
- **`LakeportStyle.KeyIndex.strictlyIncFrom_pairwise`** (proof, `packages/lakeport-style/LakeportStyle/KeyIndex.lean:311`)
  ```lean
  theorem LakeportStyle.KeyIndex.strictlyIncFrom_pairwise : ∀ {α : Type} (prev : UInt32) (xs : List (UInt32 × α)), LakeportStyle.KeyIndex.strictlyIncFrom prev xs = true → (∀ (y : UInt32 × α), y ∈ xs → prev < y.fst) ∧ List.Pairwise (fun a b ↦ a.fst < b.fst) xs
  ```
- **`LakeportStyle.KeyIndex.dedupGo_of_strictly_sorted`** (proof, `packages/lakeport-style/LakeportStyle/KeyIndex.lean:329`)
  ```lean
  theorem LakeportStyle.KeyIndex.dedupGo_of_strictly_sorted : ∀ {α : Type} (s : List (UInt32 × α)) (p : Option UInt32), List.Pairwise (fun a b ↦ a.fst < b.fst) s → (∀ (q : UInt32), p = some q → ∀ (x : UInt32 × α), x ∈ s → q < x.fst) → LakeportStyle.KeyIndex.dedupGo p s = s
  ```
- **`LakeportStyle.KeyIndex.buildFast_eq_build`** (proof, `packages/lakeport-style/LakeportStyle/KeyIndex.lean:353`)
  ```lean
  theorem LakeportStyle.KeyIndex.buildFast_eq_build : ∀ {α : Type} (xs : List (UInt32 × α)), LakeportStyle.KeyIndex.buildFast xs = LakeportStyle.KeyIndex.build xs
  ```
- **`LakeportStyle.KeyIndex.contains_eq_lookup_isSome`** (proof, `packages/lakeport-style/LakeportStyle/KeyIndex.lean:373`)
  ```lean
  theorem LakeportStyle.KeyIndex.contains_eq_lookup_isSome : ∀ (live : List UInt32) (i : UInt32), live.contains i = (List.lookup i (List.map (fun j ↦ (j, ())) live)).isSome
  ```

</details>

## Namespace `LakeportStyle.KeyedReactiveStyledApp`

### `LakeportStyle.KeyedReactiveStyledApp.State` (abbrev)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:461`

```lean
abbrev LakeportStyle.KeyedReactiveStyledApp.State : {D Header Item Msg E F C : Type} →
  [inst : DecidableEq Header] →
    [inst_1 : DecidableEq Item] →
      LakeportStyle.KeyedReactiveStyledApp D Header Item Msg E F C → Type
```

State type of a `KeyedReactiveStyledApp` holding domain state `D`, cached header, and `MemoKeyedList`.

### `LakeportStyle.KeyedReactiveStyledApp.toStyledApp` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:466`

```lean
def LakeportStyle.KeyedReactiveStyledApp.toStyledApp : {D Header Item Msg E F C : Type} →
  [inst : DecidableEq Header] →
    [inst_1 : DecidableEq Item] →
      (app : LakeportStyle.KeyedReactiveStyledApp D Header Item Msg E F C) →
        LakeportStyle.StyledApp app.State Msg E F C
```

Lower a `KeyedReactiveStyledApp` into a standard Entry2 `StyledApp` reusing unchanged keyed rows.

<details>
<summary>Proofs / Theorems in `LakeportStyle.KeyedReactiveStyledApp` (1)</summary>

- **`LakeportStyle.KeyedReactiveStyledApp.toStyledApp_render_eq_full`** (proof, `packages/lakeport-style/LakeportStyle/App.lean:488`)
  ```lean
  theorem LakeportStyle.KeyedReactiveStyledApp.toStyledApp_render_eq_full : ∀ {D Header Item Msg E F C : Type} [inst : DecidableEq Header] [inst_1 : DecidableEq Item] (app : LakeportStyle.KeyedReactiveStyledApp D Header Item Msg E F C) (st : app.State), app.toStyledApp.render st = LakeportStyle.KeyedReactiveViewState.fullRender app.projectHeader app.projectItems app.keyOf app.renderRow app.composeShell st.domain
  ```

</details>

## Namespace `LakeportStyle.KeyedReactiveViewState`

### `LakeportStyle.KeyedReactiveViewState.fullRender` (def)

- **Module:** `LakeportStyle.Reactive`
- **Source:** `packages/lakeport-style/LakeportStyle/Reactive.lean:220`

```lean
def LakeportStyle.KeyedReactiveViewState.fullRender : {D Header Item E F : Type} →
  (D → Header) →
    (D → List Item) →
      (Item → Nat) →
        (Item → LakeportStyle.StyledView E F) →
          (Header → List (LakeportStyle.KeyedView E F) → LakeportStyle.StyledView E F) →
            D → LakeportStyle.StyledView E F
```

Unmemoized reference render of header and keyed rows for observational equivalence proofs.

### `LakeportStyle.KeyedReactiveViewState.init` (def)

- **Module:** `LakeportStyle.Reactive`
- **Source:** `packages/lakeport-style/LakeportStyle/Reactive.lean:227`

```lean
def LakeportStyle.KeyedReactiveViewState.init : {D Header Item E F : Type} →
  (projectHeader : D → Header) →
    (projectItems : D → List Item) →
      (keyOf : Item → Nat) →
        (renderRow : Item → LakeportStyle.StyledView E F) →
          (composeShell :
              Header → List (LakeportStyle.KeyedView E F) → LakeportStyle.StyledView E F) →
            D →
              LakeportStyle.KeyedReactiveViewState D Header Item E F projectHeader projectItems
                keyOf renderRow composeShell
```

Initialize a `KeyedReactiveViewState` from initial domain state `d`.

### `LakeportStyle.KeyedReactiveViewState.transition` (def)

- **Module:** `LakeportStyle.Reactive`
- **Source:** `packages/lakeport-style/LakeportStyle/Reactive.lean:243`

```lean
def LakeportStyle.KeyedReactiveViewState.transition : {D Header Item E F : Type} →
  [DecidableEq Header] →
    [DecidableEq Item] →
      {projectHeader : D → Header} →
        {projectItems : D → List Item} →
          {keyOf : Item → Nat} →
            {renderRow : Item → LakeportStyle.StyledView E F} →
              {composeShell :
                  Header → List (LakeportStyle.KeyedView E F) → LakeportStyle.StyledView E F} →
                LakeportStyle.KeyedReactiveViewState D Header Item E F projectHeader projectItems
                    keyOf renderRow composeShell →
                  D →
                    LakeportStyle.KeyedReactiveViewState D Header Item E F projectHeader
                      projectItems keyOf renderRow composeShell
```

Incremental refresh: reuses unchanged keyed rows in `O(1)` lockstep via `MemoKeyedList.refresh`
and skips rebuilding the shell completely when `(header, items)` are unchanged.

<details>
<summary>Proofs / Theorems in `LakeportStyle.KeyedReactiveViewState` (2)</summary>

- **`LakeportStyle.KeyedReactiveViewState.cachedView_eq_fullRender`** (proof, `packages/lakeport-style/LakeportStyle/Reactive.lean:282`)
  ```lean
  theorem LakeportStyle.KeyedReactiveViewState.cachedView_eq_fullRender : ∀ {D Header Item E F : Type} {projectHeader : D → Header} {projectItems : D → List Item} {keyOf : Item → Nat} {renderRow : Item → LakeportStyle.StyledView E F} {composeShell : Header → List (LakeportStyle.KeyedView E F) → LakeportStyle.StyledView E F} (st : LakeportStyle.KeyedReactiveViewState D Header Item E F projectHeader projectItems keyOf renderRow composeShell), st.cachedView = LakeportStyle.KeyedReactiveViewState.fullRender projectHeader projectItems keyOf renderRow composeShell st.domain
  ```
  Observational equivalence: `KeyedReactiveViewState.cachedView` ALWAYS equals `fullRender`!
- **`LakeportStyle.KeyedReactiveViewState.transition_cache_hit`** (proof, `packages/lakeport-style/LakeportStyle/Reactive.lean:292`)
  ```lean
  theorem LakeportStyle.KeyedReactiveViewState.transition_cache_hit : ∀ {D Header Item E F : Type} [inst : DecidableEq Header] [inst_1 : DecidableEq Item] {projectHeader : D → Header} {projectItems : D → List Item} {keyOf : Item → Nat} {renderRow : Item → LakeportStyle.StyledView E F} {composeShell : Header → List (LakeportStyle.KeyedView E F) → LakeportStyle.StyledView E F} (st : LakeportStyle.KeyedReactiveViewState D Header Item E F projectHeader projectItems keyOf renderRow composeShell) (nextDomain : D), projectHeader nextDomain = projectHeader st.domain → projectItems nextDomain = projectItems st.domain → (st.transition nextDomain).cachedView = st.cachedView ∧ (st.transition nextDomain).rowCache = st.rowCache
  ```

</details>

## Namespace `LakeportStyle.KeyedReactiveViewState.mk`

<details>
<summary>Proofs / Theorems in `LakeportStyle.KeyedReactiveViewState.mk` (1)</summary>

- **`LakeportStyle.KeyedReactiveViewState.mk.congr_simp`** (proof, `packages/lakeport-style/LakeportStyle/Reactive.lean:1`)
  ```lean
  theorem LakeportStyle.KeyedReactiveViewState.mk.congr_simp : ∀ {D Header Item E F : Type} {projectHeader : D → Header} {projectItems : D → List Item} {keyOf : Item → Nat} {renderRow : Item → LakeportStyle.StyledView E F} {composeShell : Header → List (LakeportStyle.KeyedView E F) → LakeportStyle.StyledView E F} (domain domain_1 : D) (e_domain : domain = domain_1) (header header_1 : Header) (e_header : header = header_1) (headerAligned : header = projectHeader domain) (rowCache rowCache_1 : LakeportStyle.MemoKeyedList Item E F keyOf renderRow) (e_rowCache : rowCache = rowCache_1) (itemsAligned : List.map Prod.fst rowCache.entries = projectItems domain) (cachedView cachedView_1 : LakeportStyle.StyledView E F) (e_cachedView : cachedView = cachedView_1) (viewCoherent : cachedView = composeShell header rowCache.views), { domain := domain, header := header, headerAligned := headerAligned, rowCache := rowCache, itemsAligned := itemsAligned, cachedView := cachedView, viewCoherent := viewCoherent } = { domain := domain_1, header := header_1, headerAligned := ⋯, rowCache := rowCache_1, itemsAligned := ⋯, cachedView := cachedView_1, viewCoherent := ⋯ }
  ```

</details>

## Namespace `LakeportStyle.MemoCell`

### `LakeportStyle.MemoCell.init` (def)

- **Module:** `LakeportStyle.Memo`
- **Source:** `packages/lakeport-style/LakeportStyle/Memo.lean:32`

```lean
def LakeportStyle.MemoCell.init : {α β : Type} → (f : α → β) → α → LakeportStyle.MemoCell α β f
```

Initialize a `MemoCell` by evaluating `f x` once.

### `LakeportStyle.MemoCell.get` (def)

- **Module:** `LakeportStyle.Memo`
- **Source:** `packages/lakeport-style/LakeportStyle/Memo.lean:36`

```lean
def LakeportStyle.MemoCell.get : {α β : Type} → {f : α → β} → LakeportStyle.MemoCell α β f → β
```

Read the memoized output (`O(1)` field projection).

### `LakeportStyle.MemoCell.refresh` (def)

- **Module:** `LakeportStyle.Memo`
- **Source:** `packages/lakeport-style/LakeportStyle/Memo.lean:43`

```lean
def LakeportStyle.MemoCell.refresh : {α β : Type} →
  {f : α → β} → [DecidableEq α] → LakeportStyle.MemoCell α β f → α → LakeportStyle.MemoCell α β f
```

Refresh `c` for input `x`: returns `c` unchanged (`0` allocations) when `c.input = x`,
otherwise evaluates `f x` once.

<details>
<summary>Proofs / Theorems in `LakeportStyle.MemoCell` (9)</summary>

- **`LakeportStyle.MemoCell.get_eq`** (proof, `packages/lakeport-style/LakeportStyle/Memo.lean:40`)
  ```lean
  theorem LakeportStyle.MemoCell.get_eq : ∀ {α β : Type} {f : α → β} (c : LakeportStyle.MemoCell α β f), c.get = f c.input
  ```
- **`LakeportStyle.MemoCell.refresh_hit`** (proof, `packages/lakeport-style/LakeportStyle/Memo.lean:51`)
  ```lean
  theorem LakeportStyle.MemoCell.refresh_hit : ∀ {α β : Type} {f : α → β} [inst : DecidableEq α] (c : LakeportStyle.MemoCell α β f) {x : α}, c.input = x → c.refresh x = c
  ```
  Cache hit returns the exact prior `MemoCell` value (`0` heap allocations).
- **`LakeportStyle.MemoCell.refresh_miss`** (proof, `packages/lakeport-style/LakeportStyle/Memo.lean:56`)
  ```lean
  theorem LakeportStyle.MemoCell.refresh_miss : ∀ {α β : Type} {f : α → β} [inst : DecidableEq α] (c : LakeportStyle.MemoCell α β f) {x : α}, c.input ≠ x → c.refresh x = { input := x, output := f x, coherent := ⋯ }
  ```
  Cache miss recomputes `f x`.
- **`LakeportStyle.MemoCell.refresh_input`** (proof, `packages/lakeport-style/LakeportStyle/Memo.lean:61`)
  ```lean
  theorem LakeportStyle.MemoCell.refresh_input : ∀ {α β : Type} {f : α → β} [inst : DecidableEq α] (c : LakeportStyle.MemoCell α β f) (x : α), (c.refresh x).input = x
  ```
- **`LakeportStyle.MemoCell.refresh_get`** (proof, `packages/lakeport-style/LakeportStyle/Memo.lean:68`)
  ```lean
  theorem LakeportStyle.MemoCell.refresh_get : ∀ {α β : Type} {f : α → β} [inst : DecidableEq α] (c : LakeportStyle.MemoCell α β f) (x : α), (c.refresh x).get = f x
  ```
- **`LakeportStyle.MemoCell.init_input`** (proof, `packages/lakeport-style/LakeportStyle/StyleLaws.lean:9`)
  ```lean
  theorem LakeportStyle.MemoCell.init_input : ∀ {α β : Type} (f : α → β) (x : α), (LakeportStyle.MemoCell.init f x).input = x
  ```
- **`LakeportStyle.MemoCell.init_get`** (proof, `packages/lakeport-style/LakeportStyle/StyleLaws.lean:12`)
  ```lean
  theorem LakeportStyle.MemoCell.init_get : ∀ {α β : Type} (f : α → β) (x : α), (LakeportStyle.MemoCell.init f x).get = f x
  ```
- **`LakeportStyle.MemoCell.refresh_idempotent`** (proof, `packages/lakeport-style/LakeportStyle/StyleLaws.lean:15`)
  ```lean
  theorem LakeportStyle.MemoCell.refresh_idempotent : ∀ {α β : Type} [inst : DecidableEq α] {f : α → β} (c : LakeportStyle.MemoCell α β f) (x : α), (c.refresh x).refresh x = c.refresh x
  ```
- **`LakeportStyle.MemoCell.refresh_overwrite_get`** (proof, `packages/lakeport-style/LakeportStyle/StyleLaws.lean:20`)
  ```lean
  theorem LakeportStyle.MemoCell.refresh_overwrite_get : ∀ {α β : Type} [inst : DecidableEq α] {f : α → β} (c : LakeportStyle.MemoCell α β f) (x y : α), ((c.refresh x).refresh y).get = f y
  ```

</details>

## Namespace `LakeportStyle.MemoCell.mk`

<details>
<summary>Proofs / Theorems in `LakeportStyle.MemoCell.mk` (1)</summary>

- **`LakeportStyle.MemoCell.mk.congr_simp`** (proof, `packages/lakeport-style/LakeportStyle/Memo.lean:1`)
  ```lean
  theorem LakeportStyle.MemoCell.mk.congr_simp : ∀ {α β : Type} {f : α → β} (input input_1 : α) (e_input : input = input_1) (output output_1 : β) (e_output : output = output_1) (coherent : output = f input), { input := input, output := output, coherent := coherent } = { input := input_1, output := output_1, coherent := ⋯ }
  ```

</details>

## Namespace `LakeportStyle.MemoKeyedList`

### `LakeportStyle.MemoKeyedList.empty` (def)

- **Module:** `LakeportStyle.Memo`
- **Source:** `packages/lakeport-style/LakeportStyle/Memo.lean:105`

```lean
def LakeportStyle.MemoKeyedList.empty : {α E F : Type} →
  (keyOf : α → Nat) →
    (renderOne : α → LakeportStyle.StyledView E F) →
      LakeportStyle.MemoKeyedList α E F keyOf renderOne
```

Empty memoized keyed list.

### `LakeportStyle.MemoKeyedList.init` (def)

- **Module:** `LakeportStyle.Memo`
- **Source:** `packages/lakeport-style/LakeportStyle/Memo.lean:110`

```lean
def LakeportStyle.MemoKeyedList.init : {α E F : Type} →
  (keyOf : α → Nat) →
    (renderOne : α → LakeportStyle.StyledView E F) →
      List α → LakeportStyle.MemoKeyedList α E F keyOf renderOne
```

Initialize a `MemoKeyedList` from `xs`.

### `LakeportStyle.MemoKeyedList.views` (def)

- **Module:** `LakeportStyle.Memo`
- **Source:** `packages/lakeport-style/LakeportStyle/Memo.lean:117`

```lean
def LakeportStyle.MemoKeyedList.views : {α E F : Type} →
  {keyOf : α → Nat} →
    {renderOne : α → LakeportStyle.StyledView E F} →
      LakeportStyle.MemoKeyedList α E F keyOf renderOne → List (LakeportStyle.KeyedView E F)
```

Project the cached `KeyedView` list.

### `LakeportStyle.MemoKeyedList.findByKeyEq` (def)

- **Module:** `LakeportStyle.Memo`
- **Source:** `packages/lakeport-style/LakeportStyle/Memo.lean:134`

```lean
def LakeportStyle.MemoKeyedList.findByKeyEq : {α E F : Type} →
  [DecidableEq α] →
    (α → Nat) →
      Nat → α → List (α × LakeportStyle.KeyedView E F) → Option (LakeportStyle.KeyedView E F)
```

Fallback scan matching both `keyOf` and full item equality `oldX = x`.

### `LakeportStyle.MemoKeyedList.refreshStep` (def)

- **Module:** `LakeportStyle.Memo`
- **Source:** `packages/lakeport-style/LakeportStyle/Memo.lean:164`

```lean
def LakeportStyle.MemoKeyedList.refreshStep : {α E F : Type} →
  [DecidableEq α] →
    (α → Nat) →
      (α → LakeportStyle.StyledView E F) →
        List (α × LakeportStyle.KeyedView E F) →
          List (α × LakeportStyle.KeyedView E F) →
            α → (α × LakeportStyle.KeyedView E F) × List (α × LakeportStyle.KeyedView E F)
```

Single-item refresh step: checks lockstep `cursor` head in `O(1)`, falling back to `findByKeyEq`
on reorder/insert, and advancing `cursor` to `tail` on in-place edits so subsequent items stay aligned.

### `LakeportStyle.MemoKeyedList.refreshGo` (def)

- **Module:** `LakeportStyle.Memo`
- **Source:** `packages/lakeport-style/LakeportStyle/Memo.lean:226`

```lean
def LakeportStyle.MemoKeyedList.refreshGo : {α E F : Type} →
  [DecidableEq α] →
    (α → Nat) →
      (α → LakeportStyle.StyledView E F) →
        List (α × LakeportStyle.KeyedView E F) →
          List (α × LakeportStyle.KeyedView E F) →
            List α →
              Array (α × LakeportStyle.KeyedView E F) → Array (α × LakeportStyle.KeyedView E F)
```

Tail-recursive list refresh loop into an `Array`.

### `LakeportStyle.MemoKeyedList.refreshList` (def)

- **Module:** `LakeportStyle.Memo`
- **Source:** `packages/lakeport-style/LakeportStyle/Memo.lean:235`

```lean
def LakeportStyle.MemoKeyedList.refreshList : {α E F : Type} →
  [DecidableEq α] →
    (α → Nat) →
      (α → LakeportStyle.StyledView E F) →
        List (α × LakeportStyle.KeyedView E F) →
          List (α × LakeportStyle.KeyedView E F) → List α → List (α × LakeportStyle.KeyedView E F)
```

Pure non-accumulating specification of `refreshGo`.

### `LakeportStyle.MemoKeyedList.refresh` (def)

- **Module:** `LakeportStyle.Memo`
- **Source:** `packages/lakeport-style/LakeportStyle/Memo.lean:276`

```lean
def LakeportStyle.MemoKeyedList.refresh : {α E F : Type} →
  [DecidableEq α] →
    {keyOf : α → Nat} →
      {renderOne : α → LakeportStyle.StyledView E F} →
        LakeportStyle.MemoKeyedList α E F keyOf renderOne →
          List α → LakeportStyle.MemoKeyedList α E F keyOf renderOne
```

Refresh a `MemoKeyedList` for `xs`, reusing unchanged `KeyedView` subtrees in `O(1)` lockstep.

<details>
<summary>Proofs / Theorems in `LakeportStyle.MemoKeyedList` (14)</summary>

- **`LakeportStyle.MemoKeyedList.views_eq`** (proof, `packages/lakeport-style/LakeportStyle/Memo.lean:122`)
  ```lean
  theorem LakeportStyle.MemoKeyedList.views_eq : ∀ {α E F : Type} {keyOf : α → Nat} {renderOne : α → LakeportStyle.StyledView E F} (m : LakeportStyle.MemoKeyedList α E F keyOf renderOne), m.views = List.map (fun x ↦ LakeportStyle.keyed (keyOf x) (renderOne x)) (List.map Prod.fst m.entries)
  ```
- **`LakeportStyle.MemoKeyedList.entry_coherent`** (proof, `packages/lakeport-style/LakeportStyle/Memo.lean:129`)
  ```lean
  theorem LakeportStyle.MemoKeyedList.entry_coherent : ∀ {α E F : Type} {keyOf : α → Nat} {renderOne : α → LakeportStyle.StyledView E F} (m : LakeportStyle.MemoKeyedList α E F keyOf renderOne) {p : α × LakeportStyle.KeyedView E F}, p ∈ m.entries → p.snd = LakeportStyle.keyed (keyOf p.fst) (renderOne p.fst)
  ```
- **`LakeportStyle.MemoKeyedList.findByKeyEq_mem`** (proof, `packages/lakeport-style/LakeportStyle/Memo.lean:144`)
  ```lean
  theorem LakeportStyle.MemoKeyedList.findByKeyEq_mem : ∀ {α E F : Type} [inst : DecidableEq α] (keyOf : α → Nat) (targetKey : Nat) (x : α) (entries : List (α × LakeportStyle.KeyedView E F)) {kv : LakeportStyle.KeyedView E F}, LakeportStyle.MemoKeyedList.findByKeyEq keyOf targetKey x entries = some kv → (x, kv) ∈ entries
  ```
- **`LakeportStyle.MemoKeyedList.refreshStep_fst`** (proof, `packages/lakeport-style/LakeportStyle/Memo.lean:182`)
  ```lean
  theorem LakeportStyle.MemoKeyedList.refreshStep_fst : ∀ {α E F : Type} [inst : DecidableEq α] (keyOf : α → Nat) (renderOne : α → LakeportStyle.StyledView E F) (all cursor : List (α × LakeportStyle.KeyedView E F)) (x : α), (LakeportStyle.MemoKeyedList.refreshStep keyOf renderOne all cursor x).fst.fst = x
  ```
- **`LakeportStyle.MemoKeyedList.refreshStep_spec`** (proof, `packages/lakeport-style/LakeportStyle/Memo.lean:196`)
  ```lean
  theorem LakeportStyle.MemoKeyedList.refreshStep_spec : ∀ {α E F : Type} [inst : DecidableEq α] (keyOf : α → Nat) (renderOne : α → LakeportStyle.StyledView E F) (all cursor : List (α × LakeportStyle.KeyedView E F)) (x : α), (∀ (p : α × LakeportStyle.KeyedView E F), p ∈ all → p.snd = LakeportStyle.keyed (keyOf p.fst) (renderOne p.fst)) → (∀ (p : α × LakeportStyle.KeyedView E F), p ∈ cursor → p ∈ all) → (LakeportStyle.MemoKeyedList.refreshStep keyOf renderOne all cursor x).fst.snd = LakeportStyle.keyed (keyOf x) (renderOne x) ∧ ∀ (p : α × LakeportStyle.KeyedView E F), p ∈ (LakeportStyle.MemoKeyedList.refreshStep keyOf renderOne all cursor x).snd → p ∈ all
  ```
- **`LakeportStyle.MemoKeyedList.refreshGo_toList`** (proof, `packages/lakeport-style/LakeportStyle/Memo.lean:243`)
  ```lean
  theorem LakeportStyle.MemoKeyedList.refreshGo_toList : ∀ {α E F : Type} [inst : DecidableEq α] (keyOf : α → Nat) (renderOne : α → LakeportStyle.StyledView E F) (all cursor : List (α × LakeportStyle.KeyedView E F)) (xs : List α) (acc : Array (α × LakeportStyle.KeyedView E F)), (LakeportStyle.MemoKeyedList.refreshGo keyOf renderOne all cursor xs acc).toList = acc.toList ++ LakeportStyle.MemoKeyedList.refreshList keyOf renderOne all cursor xs
  ```
- **`LakeportStyle.MemoKeyedList.refreshList_fst`** (proof, `packages/lakeport-style/LakeportStyle/Memo.lean:252`)
  ```lean
  theorem LakeportStyle.MemoKeyedList.refreshList_fst : ∀ {α E F : Type} [inst : DecidableEq α] (keyOf : α → Nat) (renderOne : α → LakeportStyle.StyledView E F) (all cursor : List (α × LakeportStyle.KeyedView E F)) (xs : List α), List.map Prod.fst (LakeportStyle.MemoKeyedList.refreshList keyOf renderOne all cursor xs) = xs
  ```
- **`LakeportStyle.MemoKeyedList.refreshList_coherent`** (proof, `packages/lakeport-style/LakeportStyle/Memo.lean:260`)
  ```lean
  theorem LakeportStyle.MemoKeyedList.refreshList_coherent : ∀ {α E F : Type} [inst : DecidableEq α] (keyOf : α → Nat) (renderOne : α → LakeportStyle.StyledView E F) (all cursor : List (α × LakeportStyle.KeyedView E F)) (xs : List α), (∀ (p : α × LakeportStyle.KeyedView E F), p ∈ all → p.snd = LakeportStyle.keyed (keyOf p.fst) (renderOne p.fst)) → (∀ (p : α × LakeportStyle.KeyedView E F), p ∈ cursor → p ∈ all) → List.map Prod.snd (LakeportStyle.MemoKeyedList.refreshList keyOf renderOne all cursor xs) = List.map (fun p ↦ LakeportStyle.keyed (keyOf p.fst) (renderOne p.fst)) (LakeportStyle.MemoKeyedList.refreshList keyOf renderOne all cursor xs)
  ```
- **`LakeportStyle.MemoKeyedList.refresh_items`** (proof, `packages/lakeport-style/LakeportStyle/Memo.lean:287`)
  ```lean
  theorem LakeportStyle.MemoKeyedList.refresh_items : ∀ {α E F : Type} [inst : DecidableEq α] {keyOf : α → Nat} {renderOne : α → LakeportStyle.StyledView E F} (m : LakeportStyle.MemoKeyedList α E F keyOf renderOne) (xs : List α), List.map Prod.fst (m.refresh xs).entries = xs
  ```
- **`LakeportStyle.MemoKeyedList.refresh_views`** (proof, `packages/lakeport-style/LakeportStyle/Memo.lean:292`)
  ```lean
  theorem LakeportStyle.MemoKeyedList.refresh_views : ∀ {α E F : Type} [inst : DecidableEq α] {keyOf : α → Nat} {renderOne : α → LakeportStyle.StyledView E F} (m : LakeportStyle.MemoKeyedList α E F keyOf renderOne) (xs : List α), (m.refresh xs).views = List.map (fun x ↦ LakeportStyle.keyed (keyOf x) (renderOne x)) xs
  ```
- **`LakeportStyle.MemoKeyedList.empty_views`** (proof, `packages/lakeport-style/LakeportStyle/StyleLaws.lean:25`)
  ```lean
  theorem LakeportStyle.MemoKeyedList.empty_views : ∀ {α E F : Type} (keyOf : α → Nat) (renderOne : α → LakeportStyle.StyledView E F), (LakeportStyle.MemoKeyedList.empty keyOf renderOne).views = []
  ```
- **`LakeportStyle.MemoKeyedList.init_views`** (proof, `packages/lakeport-style/LakeportStyle/StyleLaws.lean:29`)
  ```lean
  theorem LakeportStyle.MemoKeyedList.init_views : ∀ {α E F : Type} (keyOf : α → Nat) (renderOne : α → LakeportStyle.StyledView E F) (xs : List α), (LakeportStyle.MemoKeyedList.init keyOf renderOne xs).views = List.map (fun x ↦ LakeportStyle.keyed (keyOf x) (renderOne x)) xs
  ```
- **`LakeportStyle.MemoKeyedList.refresh_views_length`** (proof, `packages/lakeport-style/LakeportStyle/StyleLaws.lean:35`)
  ```lean
  theorem LakeportStyle.MemoKeyedList.refresh_views_length : ∀ {α E F : Type} [inst : DecidableEq α] {keyOf : α → Nat} {renderOne : α → LakeportStyle.StyledView E F} (m : LakeportStyle.MemoKeyedList α E F keyOf renderOne) (xs : List α), (m.refresh xs).views.length = xs.length
  ```
- **`LakeportStyle.MemoKeyedList.refresh_twice_views`** (proof, `packages/lakeport-style/LakeportStyle/StyleLaws.lean:41`)
  ```lean
  theorem LakeportStyle.MemoKeyedList.refresh_twice_views : ∀ {α E F : Type} [inst : DecidableEq α] {keyOf : α → Nat} {renderOne : α → LakeportStyle.StyledView E F} (m : LakeportStyle.MemoKeyedList α E F keyOf renderOne) (xs ys : List α), ((m.refresh xs).refresh ys).views = (m.refresh ys).views
  ```

</details>

## Namespace `LakeportStyle.MemoKeyedList.findByKeyEq`

<details>
<summary>Proofs / Theorems in `LakeportStyle.MemoKeyedList.findByKeyEq` (1)</summary>

- **`LakeportStyle.MemoKeyedList.findByKeyEq.congr_simp`** (proof, `packages/lakeport-style/LakeportStyle/Memo.lean:1`)
  ```lean
  theorem LakeportStyle.MemoKeyedList.findByKeyEq.congr_simp : ∀ {α E F : Type} {inst : DecidableEq α} [inst_1 : DecidableEq α] (keyOf keyOf_1 : α → Nat), keyOf = keyOf_1 → ∀ (targetKey targetKey_1 : Nat), targetKey = targetKey_1 → ∀ (x x_1 : α), x = x_1 → ∀ (a a_1 : List (α × LakeportStyle.KeyedView E F)), a = a_1 → LakeportStyle.MemoKeyedList.findByKeyEq keyOf targetKey x a = LakeportStyle.MemoKeyedList.findByKeyEq keyOf_1 targetKey_1 x_1 a_1
  ```

</details>

## Namespace `LakeportStyle.MemoKeyedList.mk`

<details>
<summary>Proofs / Theorems in `LakeportStyle.MemoKeyedList.mk` (1)</summary>

- **`LakeportStyle.MemoKeyedList.mk.congr_simp`** (proof, `packages/lakeport-style/LakeportStyle/Memo.lean:1`)
  ```lean
  theorem LakeportStyle.MemoKeyedList.mk.congr_simp : ∀ {α E F : Type} {keyOf : α → Nat} {renderOne : α → LakeportStyle.StyledView E F} (entries entries_1 : List (α × LakeportStyle.KeyedView E F)) (e_entries : entries = entries_1) (coherent : List.map Prod.snd entries = List.map (fun p ↦ LakeportStyle.keyed (keyOf p.fst) (renderOne p.fst)) entries), { entries := entries, coherent := coherent } = { entries := entries_1, coherent := ⋯ }
  ```

</details>

## Namespace `LakeportStyle.Named`

### `LakeportStyle.Named.limits` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:281`

```lean
def LakeportStyle.Named.limits : Lakeport.DataCodec.Limits
```

Payload limits ⟨maxBytes, maxDepth, maxNatBytes⟩ (as the accepted Workspace Board root).

### `LakeportStyle.Named.dragDropId` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:284`

```lean
def LakeportStyle.Named.dragDropId : Nat
```

Doc 136 §1.2 drag-and-drop message id.

### `LakeportStyle.Named.dragDropCode` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:287`

```lean
def LakeportStyle.Named.dragDropCode : Lakeport.Signals.DataCode
```

LPDT `DataCode` for drag-and-drop named messages (`.prod .nat .nat`).

### `LakeportStyle.Named.dragDropTerm` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:290`

```lean
def LakeportStyle.Named.dragDropTerm : Nat → Nat → Lakeport.Signals.Term
```

Build a drag-and-drop `Signals.Term` pairing `payload` and `zone`.

### `LakeportStyle.Named.encodeDragDrop` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:293`

```lean
def LakeportStyle.Named.encodeDragDrop : Nat → Nat → Except Lakeport.DataCodec.Error Lakeport.DataCodec.Bytes
```

Encode a drag-and-drop payload `(payload, zone)` into LPDT wire bytes (`moduleEpoch = 0`).

### `LakeportStyle.Named.decodeDragDrop` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:297`

```lean
def LakeportStyle.Named.decodeDragDrop : Lakeport.DataCodec.Bytes → Except LakeportStyle.InboundError (Nat × Nat)
```

`(dragPayloadId, dropZoneId)` of a drag-and-drop message body.

### `LakeportStyle.Named.encodeNat` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:305`

```lean
def LakeportStyle.Named.encodeNat : Nat → Except Lakeport.DataCodec.Error Lakeport.DataCodec.Bytes
```

Encode a single `Nat` into LPDT wire bytes (`moduleEpoch = 0`, `Named.limits`).

### `LakeportStyle.Named.decodeNat` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:308`

```lean
def LakeportStyle.Named.decodeNat : Lakeport.DataCodec.Bytes → Except LakeportStyle.InboundError Nat
```

Decode a single `Nat` from LPDT wire bytes (`moduleEpoch = 0`, `Named.limits`).

### `LakeportStyle.Named.natCommandImage` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:316`

```lean
def LakeportStyle.Named.natCommandImage : Lakeport.Signals.Term → Except LakeportStyle.CommandError Lakeport.DataCodec.Bytes
```

Command image for `.nat n` commands (DataCodec payload, module epoch 0).

## Namespace `LakeportStyle.ReactiveStyledApp`

### `LakeportStyle.ReactiveStyledApp.State` (abbrev)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:354`

```lean
abbrev LakeportStyle.ReactiveStyledApp.State : {D S LocalS Msg E F C : Type} →
  [inst : DecidableEq S] → LakeportStyle.ReactiveStyledApp D S LocalS Msg E F C → Type
```

State type of a `ReactiveStyledApp` wrapping domain state `D` and memoized view cache.

### `LakeportStyle.ReactiveStyledApp.toStyledApp` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:358`

```lean
def LakeportStyle.ReactiveStyledApp.toStyledApp : {D S LocalS Msg E F C : Type} →
  [inst : DecidableEq S] →
    (app : LakeportStyle.ReactiveStyledApp D S LocalS Msg E F C) →
      LakeportStyle.StyledApp app.State Msg E F C
```

Lower a `ReactiveStyledApp` into a production Entry2 `StyledApp` whose `view`
is an `O(1)` cached `MemoCell` projection and whose transitions reuse cached
views whenever `project d` is unchanged.

### `LakeportStyle.ReactiveStyledApp.fullStyledApp` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:381`

```lean
def LakeportStyle.ReactiveStyledApp.fullStyledApp : {D S LocalS Msg E F C : Type} →
  [inst : DecidableEq S] →
    LakeportStyle.ReactiveStyledApp D S LocalS Msg E F C → LakeportStyle.StyledApp D Msg E F C
```

Unmemoized reference full-re-render `StyledApp` for observational equivalence proofs.

### `LakeportStyle.ReactiveStyledApp.create` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:397`

```lean
def LakeportStyle.ReactiveStyledApp.create : {D S LocalS Msg E F C : Type} →
  [inst : DecidableEq S] →
    (app : LakeportStyle.ReactiveStyledApp D S LocalS Msg E F C) →
      Unit → Except Lakeport.Web.Entry2.InitStage (LakeportStyle.Ctx app.State Msg E F C)
```

Initial Entry2 context for the memoized reactive app.

<details>
<summary>Proofs / Theorems in `LakeportStyle.ReactiveStyledApp` (3)</summary>

- **`LakeportStyle.ReactiveStyledApp.toStyledApp_render_eq_full`** (proof, `packages/lakeport-style/LakeportStyle/App.lean:402`)
  ```lean
  theorem LakeportStyle.ReactiveStyledApp.toStyledApp_render_eq_full : ∀ {D S LocalS Msg E F C : Type} [inst : DecidableEq S] (app : LakeportStyle.ReactiveStyledApp D S LocalS Msg E F C) (st : app.State), app.toStyledApp.render st = app.fullStyledApp.render st.domain
  ```
  Observational equivalence: rendering from the memoized `ReactiveStyledApp` is identical (`=`) to full re-render on every reachable state.
- **`LakeportStyle.ReactiveStyledApp.toStyledApp_init_render_eq_full`** (proof, `packages/lakeport-style/LakeportStyle/App.lean:409`)
  ```lean
  theorem LakeportStyle.ReactiveStyledApp.toStyledApp_init_render_eq_full : ∀ {D S LocalS Msg E F C : Type} [inst : DecidableEq S] (app : LakeportStyle.ReactiveStyledApp D S LocalS Msg E F C) (u : Unit), app.toStyledApp.render (app.toStyledApp.initial u) = app.fullStyledApp.render (app.fullStyledApp.initial u)
  ```
- **`LakeportStyle.ReactiveStyledApp.toStyledApp_handleEvent_hit_reuses_view`** (proof, `packages/lakeport-style/LakeportStyle/App.lean:414`)
  ```lean
  theorem LakeportStyle.ReactiveStyledApp.toStyledApp_handleEvent_hit_reuses_view : ∀ {D S LocalS Msg E F C : Type} [inst : DecidableEq S] (app : LakeportStyle.ReactiveStyledApp D S LocalS Msg E F C) (st : app.State) (ev : E) (payload : ViewApi.ElementEvent) (d' : D) (cmds : List C), app.handleEvent st.domain ev payload = some (d', cmds) → app.project d' = app.project st.domain → ∃ st', app.toStyledApp.handleEvent st ev payload = some (st', cmds) ∧ st'.domain = d' ∧ st'.cachedView = st.cachedView ∧ st'.recomputeCount = st.recomputeCount ∧ st'.pendingLifecycle = []
  ```
  On an event transition whose projected view slice is unchanged, the memoized `StyledApp` reuses `st.cachedView` pointer-identically with zero re-renders and zero lifecycle churn.

</details>

## Namespace `LakeportStyle.ReactiveViewState`

### `LakeportStyle.ReactiveViewState.init` (def)

- **Module:** `LakeportStyle.Reactive`
- **Source:** `packages/lakeport-style/LakeportStyle/Reactive.lean:47`

```lean
def LakeportStyle.ReactiveViewState.init : {D S LocalS E F : Type} →
  (project : D → S) →
    (renderSlice : S → LakeportStyle.StyledView E F) →
      D →
        optParam (ViewApi.ComponentStore LocalS) ViewApi.ComponentStore.empty →
          LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice
```

Initialize incremental reactive state from initial domain `d` and optional local slots.

### `LakeportStyle.ReactiveViewState.view` (def)

- **Module:** `LakeportStyle.Reactive`
- **Source:** `packages/lakeport-style/LakeportStyle/Reactive.lean:63`

```lean
def LakeportStyle.ReactiveViewState.view : {D S LocalS E F : Type} →
  {project : D → S} →
    {renderSlice : S → LakeportStyle.StyledView E F} →
      LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice →
        LakeportStyle.StyledView E F
```

`O(1)` cached view projection — does not recompute the view tree.

### `LakeportStyle.ReactiveViewState.transition` (def)

- **Module:** `LakeportStyle.Reactive`
- **Source:** `packages/lakeport-style/LakeportStyle/Reactive.lean:76`

```lean
def LakeportStyle.ReactiveViewState.transition : {D S LocalS E F : Type} →
  [DecidableEq S] →
    {project : D → S} →
      {renderSlice : S → LakeportStyle.StyledView E F} →
        (st : LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice) →
          D →
            optParam (ViewApi.ComponentStore LocalS) st.components →
              optParam ViewApi.LayoutChannel st.layout →
                optParam (List (String × ViewApi.ErrorBoundaryState)) st.boundaries →
                  LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice
```

Incremental transition to `nextDomain`:
* Cache hit (`st.cachedView.input = project nextDomain`): reuses `st.cachedView`
  directly (`0` recomputations, `0` lifecycle churn).
* Cache miss: refreshes the `MemoCell`, collects new `LifecycleHooks`, and emits
  exact unmount/mount `LifecycleIntent`s.

### `LakeportStyle.ReactiveViewState.boundaryState` (def)

- **Module:** `LakeportStyle.Reactive`
- **Source:** `packages/lakeport-style/LakeportStyle/Reactive.lean:175`

```lean
def LakeportStyle.ReactiveViewState.boundaryState : {D S LocalS E F : Type} →
  {project : D → S} →
    {renderSlice : S → LakeportStyle.StyledView E F} →
      LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice →
        String → ViewApi.ErrorBoundaryState
```

Lookup an `ErrorBoundaryState` by boundary key (defaults to `.healthy`).

### `LakeportStyle.ReactiveViewState.applyLayoutResponse` (def)

- **Module:** `LakeportStyle.Reactive`
- **Source:** `packages/lakeport-style/LakeportStyle/Reactive.lean:183`

```lean
def LakeportStyle.ReactiveViewState.applyLayoutResponse : {D S LocalS E F : Type} →
  {project : D → S} →
    {renderSlice : S → LakeportStyle.StyledView E F} →
      LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice →
        ViewApi.LayoutMeasurementResponse →
          LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice
```

Record a synchronous layout measurement response into the state's `LayoutChannel`.

<details>
<summary>Proofs / Theorems in `LakeportStyle.ReactiveViewState` (6)</summary>

- **`LakeportStyle.ReactiveViewState.view_eq_fullRender`** (proof, `packages/lakeport-style/LakeportStyle/Reactive.lean:68`)
  ```lean
  theorem LakeportStyle.ReactiveViewState.view_eq_fullRender : ∀ {D S LocalS E F : Type} {project : D → S} {renderSlice : S → LakeportStyle.StyledView E F} (st : LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice), st.view = renderSlice (project st.domain)
  ```
  Observational equivalence: the cached `O(1)` view ALWAYS equals full re-render!
- **`LakeportStyle.ReactiveViewState.transition_domain`** (proof, `packages/lakeport-style/LakeportStyle/Reactive.lean:114`)
  ```lean
  theorem LakeportStyle.ReactiveViewState.transition_domain : ∀ {D S LocalS E F : Type} [inst : DecidableEq S] {project : D → S} {renderSlice : S → LakeportStyle.StyledView E F} (st : LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice) (nextDomain : D) (nextComponents : ViewApi.ComponentStore LocalS) (nextLayout : ViewApi.LayoutChannel) (nextBoundaries : List (String × ViewApi.ErrorBoundaryState)), (st.transition nextDomain nextComponents nextLayout nextBoundaries).domain = nextDomain
  ```
- **`LakeportStyle.ReactiveViewState.transition_view_eq_fullRender`** (proof, `packages/lakeport-style/LakeportStyle/Reactive.lean:126`)
  ```lean
  theorem LakeportStyle.ReactiveViewState.transition_view_eq_fullRender : ∀ {D S LocalS E F : Type} [inst : DecidableEq S] {project : D → S} {renderSlice : S → LakeportStyle.StyledView E F} (st : LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice) (nextDomain : D) (nextComponents : optParam (ViewApi.ComponentStore LocalS) st.components) (nextLayout : optParam ViewApi.LayoutChannel st.layout) (nextBoundaries : optParam (List (String × ViewApi.ErrorBoundaryState)) st.boundaries), (st.transition nextDomain nextComponents nextLayout nextBoundaries).view = renderSlice (project nextDomain)
  ```
  Incremental transition preserves observational equivalence to full re-render on every tick.
- **`LakeportStyle.ReactiveViewState.transition_cache_hit`** (proof, `packages/lakeport-style/LakeportStyle/Reactive.lean:138`)
  ```lean
  theorem LakeportStyle.ReactiveViewState.transition_cache_hit : ∀ {D S LocalS E F : Type} [inst : DecidableEq S] {project : D → S} {renderSlice : S → LakeportStyle.StyledView E F} (st : LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice) (nextDomain : D), project nextDomain = project st.domain → ∀ (nextComponents : optParam (ViewApi.ComponentStore LocalS) st.components) (nextLayout : optParam ViewApi.LayoutChannel st.layout) (nextBoundaries : optParam (List (String × ViewApi.ErrorBoundaryState)) st.boundaries), have st' := st.transition nextDomain nextComponents nextLayout nextBoundaries; st'.cachedView = st.cachedView ∧ st'.recomputeCount = st.recomputeCount ∧ st'.pendingLifecycle = []
  ```
  Cache hit reuses the exact prior `MemoCell` without incrementing `recomputeCount` and emits zero lifecycle intents.
- **`LakeportStyle.ReactiveViewState.transition_cache_miss_lifecycle`** (proof, `packages/lakeport-style/LakeportStyle/Reactive.lean:155`)
  ```lean
  theorem LakeportStyle.ReactiveViewState.transition_cache_miss_lifecycle : ∀ {D S LocalS E F : Type} [inst : DecidableEq S] {project : D → S} {renderSlice : S → LakeportStyle.StyledView E F} (st : LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice) (nextDomain : D), project nextDomain ≠ project st.domain → ∀ (nextComponents : optParam (ViewApi.ComponentStore LocalS) st.components) (nextLayout : optParam ViewApi.LayoutChannel st.layout) (nextBoundaries : optParam (List (String × ViewApi.ErrorBoundaryState)) st.boundaries), have st' := st.transition nextDomain nextComponents nextLayout nextBoundaries; st'.recomputeCount = st.recomputeCount + 1 ∧ st'.pendingLifecycle = ViewApi.reconcileLifecycle st.mountedHooks (ViewApi.collectLifecycleHooks (renderSlice (project nextDomain)).tree)
  ```
  Cache miss recomputes exactly once and reconciles lifecycle intents against the new rendered tree's hooks.
- **`LakeportStyle.ReactiveViewState.applyLayoutResponse_stores_rect`** (proof, `packages/lakeport-style/LakeportStyle/Reactive.lean:190`)
  ```lean
  theorem LakeportStyle.ReactiveViewState.applyLayoutResponse_stores_rect : ∀ {D S LocalS E F : Type} {project : D → S} {renderSlice : S → LakeportStyle.StyledView E F} (st : LakeportStyle.ReactiveViewState D S LocalS E F project renderSlice) (resp : ViewApi.LayoutMeasurementResponse), (st.applyLayoutResponse resp).layout.latestRect? resp.ref = some resp.rect
  ```

</details>

## Namespace `LakeportStyle.ReactiveViewState.mk`

<details>
<summary>Proofs / Theorems in `LakeportStyle.ReactiveViewState.mk` (1)</summary>

- **`LakeportStyle.ReactiveViewState.mk.congr_simp`** (proof, `packages/lakeport-style/LakeportStyle/Reactive.lean:1`)
  ```lean
  theorem LakeportStyle.ReactiveViewState.mk.congr_simp : ∀ {D S LocalS E F : Type} {project : D → S} {renderSlice : S → LakeportStyle.StyledView E F} (domain domain_1 : D) (e_domain : domain = domain_1) (cachedView cachedView_1 : LakeportStyle.MemoCell S (LakeportStyle.StyledView E F) renderSlice) (e_cachedView : cachedView = cachedView_1) (aligned : cachedView.input = project domain) (components components_1 : ViewApi.ComponentStore LocalS), components = components_1 → ∀ (mountedHooks mountedHooks_1 : List ViewApi.LifecycleHooks), mountedHooks = mountedHooks_1 → ∀ (pendingLifecycle pendingLifecycle_1 : List ViewApi.LifecycleIntent), pendingLifecycle = pendingLifecycle_1 → ∀ (layout layout_1 : ViewApi.LayoutChannel), layout = layout_1 → ∀ (boundaries boundaries_1 : List (String × ViewApi.ErrorBoundaryState)), boundaries = boundaries_1 → ∀ (recomputeCount recomputeCount_1 : Nat), recomputeCount = recomputeCount_1 → { domain := domain, cachedView := cachedView, aligned := aligned, components := components, mountedHooks := mountedHooks, pendingLifecycle := pendingLifecycle, layout := layout, boundaries := boundaries, recomputeCount := recomputeCount } = { domain := domain_1, cachedView := cachedView_1, aligned := ⋯, components := components_1, mountedHooks := mountedHooks_1, pendingLifecycle := pendingLifecycle_1, layout := layout_1, boundaries := boundaries_1, recomputeCount := recomputeCount_1 }
  ```

</details>

## Namespace `LakeportStyle.SignalMemoEngine`

### `LakeportStyle.SignalMemoEngine.init` (def)

- **Module:** `LakeportStyle.Reactive`
- **Source:** `packages/lakeport-style/LakeportStyle/Reactive.lean:321`

```lean
def LakeportStyle.SignalMemoEngine.init : (limits : Lakeport.Memo.Bounded.Limits) →
  {s : Lakeport.App.Schema} →
    (plan : Lakeport.App.RuntimePlan s) →
      Lakeport.Signals.Term →
        Lakeport.App.IdentityTable s.declarations →
          Lakeport.App.SubTable →
            Nat → Except Lakeport.App.ExternalAbort (LakeportStyle.SignalMemoEngine limits plan)
```

Initialize a `SignalMemoEngine` with bounded cache `limits`, runtime `plan`, and initial state `term`.

### `LakeportStyle.SignalMemoEngine.view` (def)

- **Module:** `LakeportStyle.Reactive`
- **Source:** `packages/lakeport-style/LakeportStyle/Reactive.lean:327`

```lean
def LakeportStyle.SignalMemoEngine.view : {limits : Lakeport.Memo.Bounded.Limits} →
  {s : Lakeport.App.Schema} →
    {plan : Lakeport.App.RuntimePlan s} →
      LakeportStyle.SignalMemoEngine limits plan →
        ViewApi.CheckedView Lakeport.Signals.Term Lakeport.Signals.Term
```

`O(1)` access to the verified checked semantic view from the memoized signal aggregate.

### `LakeportStyle.SignalMemoEngine.stepExternal` (def)

- **Module:** `LakeportStyle.Reactive`
- **Source:** `packages/lakeport-style/LakeportStyle/Reactive.lean:332`

```lean
def LakeportStyle.SignalMemoEngine.stepExternal : {limits : Lakeport.Memo.Bounded.Limits} →
  {s : Lakeport.App.Schema} →
    {plan : Lakeport.App.RuntimePlan s} →
      LakeportStyle.SignalMemoEngine limits plan →
        Bool → Lakeport.App.TxnM s Unit → Nat → Lakeport.AppMemo.OReport limits plan
```

Execute an external transaction `program` against the memoized signal engine.

### `LakeportStyle.SignalMemoEngine.drainQueued` (def)

- **Module:** `LakeportStyle.Reactive`
- **Source:** `packages/lakeport-style/LakeportStyle/Reactive.lean:338`

```lean
def LakeportStyle.SignalMemoEngine.drainQueued : {limits : Lakeport.Memo.Bounded.Limits} →
  {s : Lakeport.App.Schema} →
    {plan : Lakeport.App.RuntimePlan s} →
      LakeportStyle.SignalMemoEngine limits plan → Bool → Nat → Lakeport.AppMemo.OReport limits plan
```

Drain queued reactive reactions up to `fuel` iterations.

### `LakeportStyle.SignalMemoEngine.dropCache` (def)

- **Module:** `LakeportStyle.Reactive`
- **Source:** `packages/lakeport-style/LakeportStyle/Reactive.lean:344`

```lean
def LakeportStyle.SignalMemoEngine.dropCache : {limits : Lakeport.Memo.Bounded.Limits} →
  {s : Lakeport.App.Schema} →
    {plan : Lakeport.App.RuntimePlan s} →
      LakeportStyle.SignalMemoEngine limits plan → LakeportStyle.SignalMemoEngine limits plan
```

Safely clear the bounded `VCache` without changing observable behavior.

<details>
<summary>Proofs / Theorems in `LakeportStyle.SignalMemoEngine` (4)</summary>

- **`LakeportStyle.SignalMemoEngine.init_eq_reference`** (proof, `packages/lakeport-style/LakeportStyle/Reactive.lean:349`)
  ```lean
  theorem LakeportStyle.SignalMemoEngine.init_eq_reference : ∀ (limits : Lakeport.Memo.Bounded.Limits) {s : Lakeport.App.Schema} (plan : Lakeport.App.RuntimePlan s) (term : Lakeport.Signals.Term) (table : Lakeport.App.IdentityTable s.declarations) (subscriptions : Lakeport.App.SubTable) (fuel : Nat), Except.map (fun e ↦ e.state.aggregate) (LakeportStyle.SignalMemoEngine.init limits plan term table subscriptions fuel) = Lakeport.App.initializeApp plan term table subscriptions fuel
  ```
- **`LakeportStyle.SignalMemoEngine.stepExternal_eq_reference`** (proof, `packages/lakeport-style/LakeportStyle/Reactive.lean:360`)
  ```lean
  theorem LakeportStyle.SignalMemoEngine.stepExternal_eq_reference : ∀ {limits : Lakeport.Memo.Bounded.Limits} {s : Lakeport.App.Schema} {plan : Lakeport.App.RuntimePlan s} (eng : LakeportStyle.SignalMemoEngine limits plan) (accept : Bool) (program : Lakeport.App.TxnM s Unit) (fuel : Nat), Lakeport.AppMemo.eraseReport (eng.stepExternal accept program fuel) = Lakeport.App.stepExternal s plan eng.state.aggregate accept program fuel
  ```
- **`LakeportStyle.SignalMemoEngine.drainQueued_eq_reference`** (proof, `packages/lakeport-style/LakeportStyle/Reactive.lean:366`)
  ```lean
  theorem LakeportStyle.SignalMemoEngine.drainQueued_eq_reference : ∀ {limits : Lakeport.Memo.Bounded.Limits} {s : Lakeport.App.Schema} {plan : Lakeport.App.RuntimePlan s} (eng : LakeportStyle.SignalMemoEngine limits plan) (accept : Bool) (fuel : Nat), Lakeport.AppMemo.eraseReport (eng.drainQueued accept fuel) = Lakeport.App.runQueued s plan eng.state.aggregate accept fuel
  ```
- **`LakeportStyle.SignalMemoEngine.cache_drop_noninterference`** (proof, `packages/lakeport-style/LakeportStyle/Reactive.lean:372`)
  ```lean
  theorem LakeportStyle.SignalMemoEngine.cache_drop_noninterference : ∀ {limits : Lakeport.Memo.Bounded.Limits} {s : Lakeport.App.Schema} {plan : Lakeport.App.RuntimePlan s} (eng : LakeportStyle.SignalMemoEngine limits plan) (accept : Bool) (program : Lakeport.App.TxnM s Unit) (fuel : Nat), Lakeport.AppMemo.eraseReport (eng.dropCache.stepExternal accept program fuel) = Lakeport.AppMemo.eraseReport (eng.stepExternal accept program fuel)
  ```

</details>

## Namespace `LakeportStyle.StyledApp`

### `LakeportStyle.StyledApp.Context` (abbrev)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:215`

```lean
abbrev LakeportStyle.StyledApp.Context : {D Msg E F C : Type} → LakeportStyle.StyledApp D Msg E F C → Type
```

The application fixes the domain and message types of its runtime context.
This type projection adds no runtime application argument to `step`.

### `LakeportStyle.StyledApp.render` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:219`

```lean
def LakeportStyle.StyledApp.render : {D Msg E F C : Type} → LakeportStyle.StyledApp D Msg E F C → D → ViewApi.CheckedView E F
```

Private handler and field values stay typed inside the checked semantic tree.

### `LakeportStyle.StyledApp.accepted` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:222`

```lean
def LakeportStyle.StyledApp.accepted : {D C : Type} →
  D × List C → Lakeport.ProducerNeutral.Decision D C LakeportStyle.Meta LakeportStyle.Refusal
```

Build an accepted `ProducerNeutral.Decision` committing `(nextState, cmds)`.

### `LakeportStyle.StyledApp.ignored` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:226`

```lean
def LakeportStyle.StyledApp.ignored : {D C : Type} → Lakeport.ProducerNeutral.Decision D C LakeportStyle.Meta LakeportStyle.Refusal
```

Build a no-commit `ProducerNeutral.Decision` indicating an ignored event or edit.

### `LakeportStyle.StyledApp.prepare` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:229`

```lean
def LakeportStyle.StyledApp.prepare : {D Msg E F C : Type} →
  LakeportStyle.StyledApp D Msg E F C →
    D →
      Lakeport.ProducerNeutral.Input E F Msg →
        Nat → Lakeport.ProducerNeutral.Decision D C LakeportStyle.Meta LakeportStyle.Refusal
```

Dispatch one `ProducerNeutral.Input` (`event`, `edit`, or `message`) through `app`.

### `LakeportStyle.StyledApp.producer` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:241`

```lean
def LakeportStyle.StyledApp.producer : {D Msg E F C : Type} →
  LakeportStyle.StyledApp D Msg E F C →
    Lakeport.ProducerNeutral.Interface D E F C Msg LakeportStyle.Meta LakeportStyle.Refusal
```

Construct the `ProducerNeutral.Interface` backing `app.spec`.

### `LakeportStyle.StyledApp.spec` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:248`

```lean
def LakeportStyle.StyledApp.spec : {D Msg E F C : Type} →
  LakeportStyle.StyledApp D Msg E F C →
    Lakeport.Web.Session2.Spec D Msg LakeportStyle.Meta LakeportStyle.Refusal
      LakeportStyle.CommandError LakeportStyle.InboundError E F C
```

Lower `app` into the concrete `Session2.Spec` executed by the Entry2 runtime.

### `LakeportStyle.StyledApp.create` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:262`

```lean
def LakeportStyle.StyledApp.create : {D Msg E F C : Type} →
  LakeportStyle.StyledApp D Msg E F C →
    Unit → Except Lakeport.Web.Entry2.InitStage (LakeportStyle.Ctx D Msg E F C)
```

Initial context for the generated `lakeport_create` export.

### `LakeportStyle.StyledApp.step` (def)

- **Module:** `LakeportStyle.App`
- **Source:** `packages/lakeport-style/LakeportStyle/App.lean:268`

```lean
def LakeportStyle.StyledApp.step : {D Msg E F C : Type} →
  LakeportStyle.Ctx D Msg E F C →
    ByteArray → UInt32 → UInt32 → Lakeport.Web.Entry2.Stepped (LakeportStyle.Ctx D Msg E F C)
```

One Entry2 admission of the complete semantic frame.

<details>
<summary>Proofs / Theorems in `LakeportStyle.StyledApp` (8)</summary>

- **`LakeportStyle.StyledApp.render_tree`** (proof, `packages/lakeport-style/LakeportStyle/App.lean:272`)
  ```lean
  theorem LakeportStyle.StyledApp.render_tree : ∀ {D Msg E F C : Type} (app : LakeportStyle.StyledApp D Msg E F C) (d : D), (app.render d).tree = (app.view d).tree
  ```
- **`LakeportStyle.StyledApp.step_preflight`** (proof, `packages/lakeport-style/LakeportStyle/AppLaws.lean:11`)
  ```lean
  theorem LakeportStyle.StyledApp.step_preflight : ∀ {D Msg E F C : Type} (ctx : LakeportStyle.Ctx D Msg E F C) (request : ByteArray) (publicCap heldCap : UInt32), Lakeport.Web.Entry2.allowed { publicCap := publicCap, heldCap := heldCap } = false → (LakeportStyle.StyledApp.step ctx request publicCap heldCap).kind = Lakeport.Web.Entry2.ResultClass.preflight ∧ (LakeportStyle.StyledApp.step ctx request publicCap heldCap).next = ctx ∧ (LakeportStyle.StyledApp.step ctx request publicCap heldCap).pub = ByteArray.empty ∧ (LakeportStyle.StyledApp.step ctx request publicCap heldCap).held = ByteArray.empty
  ```
- **`LakeportStyle.StyledApp.step_next_of_not_installed`** (proof, `packages/lakeport-style/LakeportStyle/AppLaws.lean:18`)
  ```lean
  theorem LakeportStyle.StyledApp.step_next_of_not_installed : ∀ {D Msg E F C : Type} (ctx : LakeportStyle.Ctx D Msg E F C) (request : ByteArray) (publicCap heldCap : UInt32), (LakeportStyle.StyledApp.step ctx request publicCap heldCap).kind ≠ Lakeport.Web.Entry2.ResultClass.installed → (LakeportStyle.StyledApp.step ctx request publicCap heldCap).next = ctx
  ```
- **`LakeportStyle.StyledApp.step_refused_sizes`** (proof, `packages/lakeport-style/LakeportStyle/AppLaws.lean:23`)
  ```lean
  theorem LakeportStyle.StyledApp.step_refused_sizes : ∀ {D Msg E F C : Type} (ctx : LakeportStyle.Ctx D Msg E F C) (request : ByteArray) (publicCap heldCap : UInt32), (LakeportStyle.StyledApp.step ctx request publicCap heldCap).kind = Lakeport.Web.Entry2.ResultClass.refused → (LakeportStyle.StyledApp.step ctx request publicCap heldCap).pub.size = 56 ∧ (LakeportStyle.StyledApp.step ctx request publicCap heldCap).held.size = 0
  ```
- **`LakeportStyle.StyledApp.step_undecoded_sizes`** (proof, `packages/lakeport-style/LakeportStyle/AppLaws.lean:28`)
  ```lean
  theorem LakeportStyle.StyledApp.step_undecoded_sizes : ∀ {D Msg E F C : Type} (ctx : LakeportStyle.Ctx D Msg E F C) (request : ByteArray) (publicCap heldCap : UInt32), (LakeportStyle.StyledApp.step ctx request publicCap heldCap).kind = Lakeport.Web.Entry2.ResultClass.undecoded → (LakeportStyle.StyledApp.step ctx request publicCap heldCap).pub.size = 56 ∧ (LakeportStyle.StyledApp.step ctx request publicCap heldCap).held.size = 0
  ```
- **`LakeportStyle.StyledApp.step_terminal_sizes`** (proof, `packages/lakeport-style/LakeportStyle/AppLaws.lean:33`)
  ```lean
  theorem LakeportStyle.StyledApp.step_terminal_sizes : ∀ {D Msg E F C : Type} (ctx : LakeportStyle.Ctx D Msg E F C) (request : ByteArray) (publicCap heldCap : UInt32), (LakeportStyle.StyledApp.step ctx request publicCap heldCap).kind = Lakeport.Web.Entry2.ResultClass.terminal → (LakeportStyle.StyledApp.step ctx request publicCap heldCap).pub.size = 0 ∧ (LakeportStyle.StyledApp.step ctx request publicCap heldCap).held.size = 0
  ```
- **`LakeportStyle.StyledApp.step_installed_fit`** (proof, `packages/lakeport-style/LakeportStyle/AppLaws.lean:40`)
  ```lean
  theorem LakeportStyle.StyledApp.step_installed_fit : ∀ {D Msg E F C : Type} (ctx : LakeportStyle.Ctx D Msg E F C) (request : ByteArray) (publicCap heldCap : UInt32), (LakeportStyle.StyledApp.step ctx request publicCap heldCap).kind = Lakeport.Web.Entry2.ResultClass.installed → 1 ≤ (LakeportStyle.StyledApp.step ctx request publicCap heldCap).pub.size ∧ (LakeportStyle.StyledApp.step ctx request publicCap heldCap).pub.size ≤ publicCap.toNat ∧ (LakeportStyle.StyledApp.step ctx request publicCap heldCap).held.size ≤ heldCap.toNat
  ```
- **`LakeportStyle.StyledApp.step_nonpreflight`** (proof, `packages/lakeport-style/LakeportStyle/AppLaws.lean:53`)
  ```lean
  theorem LakeportStyle.StyledApp.step_nonpreflight : ∀ {D Msg E F C : Type} (ctx : LakeportStyle.Ctx D Msg E F C) (request : ByteArray) (publicCap heldCap : UInt32), Lakeport.Web.Entry2.allowed { publicCap := publicCap, heldCap := heldCap } = true → (LakeportStyle.StyledApp.step ctx request publicCap heldCap).kind ≠ Lakeport.Web.Entry2.ResultClass.preflight
  ```

</details>

## Namespace `LakeportStyle.StyledView`

### `LakeportStyle.StyledView.svg` (abbrev)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:300`

```lean
abbrev LakeportStyle.StyledView.svg : {E F : Type} →
  LakeportStyle.Attrs →
    List (List (LakeportStyle.Child E F)) →
      optParam String "0 0 24 24" →
        optParam (Option String) none →
          optParam (Option String) none →
            optParam (Option String) none → LakeportStyle.StyledView E F
```

Alias of `LakeportStyle.svg`.

### `LakeportStyle.StyledView.svgPath` (abbrev)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:304`

```lean
abbrev LakeportStyle.StyledView.svgPath : {E F : Type} →
  LakeportStyle.Attrs →
    String →
      optParam (Option String) none →
        optParam (Option String) none → optParam (Option String) none → LakeportStyle.StyledView E F
```

Alias of `LakeportStyle.svgPath`.

### `LakeportStyle.StyledView.svgCircle` (abbrev)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:307`

```lean
abbrev LakeportStyle.StyledView.svgCircle : {E F : Type} →
  LakeportStyle.Attrs →
    String →
      String →
        String →
          optParam (Option String) none →
            optParam (Option String) none →
              optParam (Option String) none → LakeportStyle.StyledView E F
```

Alias of `LakeportStyle.svgCircle`.

### `LakeportStyle.StyledView.svgRect` (abbrev)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:311`

```lean
abbrev LakeportStyle.StyledView.svgRect : {E F : Type} →
  LakeportStyle.Attrs →
    String →
      String →
        String →
          String →
            optParam (Option String) none →
              optParam (Option String) none →
                optParam (Option String) none →
                  optParam (Option String) none → LakeportStyle.StyledView E F
```

Alias of `LakeportStyle.svgRect`.

### `LakeportStyle.StyledView.map` (def)

- **Module:** `LakeportStyle.StyledView.Attrs`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:157`

```lean
def LakeportStyle.StyledView.map : {E E' F F' : Type} →
  (E → E') → (F → F') → LakeportStyle.StyledView E F → LakeportStyle.StyledView E' F'
```

Map event handlers and input field identifiers across a `StyledView`.

### `LakeportStyle.StyledView.textContent` (def)

- **Module:** `LakeportStyle.StyledView.Elements`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/Elements.lean:20`

```lean
def LakeportStyle.StyledView.textContent : {E F : Type} → LakeportStyle.StyledView E F → String
```

Extract concatenated plain text content from a `StyledView`.

## Namespace `LakeportStyle.VirtualWindow`

### `LakeportStyle.VirtualWindow.virtualSlice` (def)

- **Module:** `LakeportStyle.StyledView.VirtualWindow`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/VirtualWindow.lean:23`

```lean
def LakeportStyle.VirtualWindow.virtualSlice : Nat → Nat → Nat → Nat → Nat → Nat × Nat × Nat × Nat
```

Compute the visible row slice `(startIdx, endIdx, topSpacerPx, bottomSpacerPx)` for a
fixed-height virtualized list. All pixel arguments (`rowHeightPx`, `scrollTopPx`,
`viewportHeightPx`) and returned spacer heights are in **logical pixels** (`Nat`), NOT
milli-pixels: when reading from `ViewApi.ScrollData`, convert `scroll.y` via
`(max 0 scroll.y).toNat / 1000`. Returns `(0, total, 0, 0)` when `rowHeightPx = 0`.

<details>
<summary>Proofs / Theorems in `LakeportStyle.VirtualWindow` (4)</summary>

- **`LakeportStyle.VirtualWindow.virtualSlice_bounds`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/VirtualWindow.lean:35`)
  ```lean
  theorem LakeportStyle.VirtualWindow.virtualSlice_bounds : ∀ (total rowHeightPx scrollTopPx viewportHeightPx overscan : Nat), (LakeportStyle.VirtualWindow.virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).fst ≤ (LakeportStyle.VirtualWindow.virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).snd.fst ∧ (LakeportStyle.VirtualWindow.virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).snd.fst ≤ total
  ```
- **`LakeportStyle.VirtualWindow.virtualSlice_conservation`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/VirtualWindow.lean:48`)
  ```lean
  theorem LakeportStyle.VirtualWindow.virtualSlice_conservation : ∀ (total rowHeightPx scrollTopPx viewportHeightPx overscan : Nat), (LakeportStyle.VirtualWindow.virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).snd.snd.fst + ((LakeportStyle.VirtualWindow.virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).snd.fst - (LakeportStyle.VirtualWindow.virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).fst) * rowHeightPx + (LakeportStyle.VirtualWindow.virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).snd.snd.snd = total * rowHeightPx
  ```
  Spacers plus rendered rows always account for the full list height.
- **`LakeportStyle.VirtualWindow.virtualSlice_spec`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/VirtualWindow.lean:65`)
  ```lean
  theorem LakeportStyle.VirtualWindow.virtualSlice_spec : ∀ (total rowHeightPx scrollTopPx viewportHeightPx overscan : Nat), rowHeightPx > 0 → (LakeportStyle.VirtualWindow.virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).snd.snd.fst + ((LakeportStyle.VirtualWindow.virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).snd.fst - (LakeportStyle.VirtualWindow.virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).fst) * rowHeightPx + (LakeportStyle.VirtualWindow.virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).snd.snd.snd = total * rowHeightPx ∧ (LakeportStyle.VirtualWindow.virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).fst ≤ (LakeportStyle.VirtualWindow.virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).snd.fst ∧ (LakeportStyle.VirtualWindow.virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).snd.fst ≤ total
  ```
  The task statement's form: for `rowHeightPx > 0`, bounds plus conservation.
- **`LakeportStyle.VirtualWindow.virtualSlice_covers`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/VirtualWindow.lean:77`)
  ```lean
  theorem LakeportStyle.VirtualWindow.virtualSlice_covers : ∀ (total rowHeightPx scrollTopPx viewportHeightPx overscan : Nat), 0 < rowHeightPx → (LakeportStyle.VirtualWindow.virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).fst * rowHeightPx ≤ scrollTopPx ∧ ((LakeportStyle.VirtualWindow.virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).snd.fst = total ∨ scrollTopPx + viewportHeightPx ≤ (LakeportStyle.VirtualWindow.virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).snd.fst * rowHeightPx)
  ```
  The first rendered row starts at or above the viewport top, and the rendered rows reach the viewport bottom unless the list ends first.

</details>

## Namespace `LakeportStyle.dedupKeys`

### `LakeportStyle.dedupKeys.go` (def)

- **Module:** `LakeportStyle.StyledView.KeyDedup`
- **Source:** `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:7`

```lean
def LakeportStyle.dedupKeys.go : {α : Type u_1} → List ViewApi.Identity → List (ViewApi.Identity × α) → List (ViewApi.Identity × α)
```

<details>
<summary>Proofs / Theorems in `LakeportStyle.dedupKeys` (3)</summary>

- **`LakeportStyle.dedupKeys.go_mem`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:14`)
  ```lean
  theorem LakeportStyle.dedupKeys.go_mem : ∀ {α : Type u_1} (seen : List ViewApi.Identity) (cs : List (ViewApi.Identity × α)) (x : ViewApi.Identity × α), x ∈ LakeportStyle.dedupKeys.go seen cs → x ∈ cs
  ```
- **`LakeportStyle.dedupKeys.go_keys`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:27`)
  ```lean
  theorem LakeportStyle.dedupKeys.go_keys : ∀ {α : Type u_1} (seen : List ViewApi.Identity) (cs : List (ViewApi.Identity × α)), (List.map Prod.fst (LakeportStyle.dedupKeys.go seen cs)).Nodup ∧ ∀ (k : ViewApi.Identity), k ∈ List.map Prod.fst (LakeportStyle.dedupKeys.go seen cs) → ¬k ∈ seen
  ```
- **`LakeportStyle.dedupKeys.go_map`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:57`)
  ```lean
  theorem LakeportStyle.dedupKeys.go_map : ∀ {α : Type u_1} {β : Type u_2} (f : α → β) (seen : List ViewApi.Identity) (cs : List (ViewApi.Identity × α)), LakeportStyle.dedupKeys.go seen (List.map (fun p ↦ (p.fst, f p.snd)) cs) = List.map (fun p ↦ (p.fst, f p.snd)) (LakeportStyle.dedupKeys.go seen cs)
  ```
  Deduplication looks only at identities, so it commutes with mapping the values.

</details>

## Namespace `ViewApi`

### `ViewApi.A11yProps` (structure)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:234`

```lean
structure ViewApi.A11yProps : Type
```

First-class 6-target accessibility properties encoded directly in Wire2/ABI5.

**Fields:**

- `id` : `ViewApi.A11yProps → Option String` (`packages/lakeport-core/Lakeport/Core/A11y.lean:236`)
- `role` : `ViewApi.A11yProps → Option ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:237`)
- `tabIndex` : `ViewApi.A11yProps → Option Int` (`packages/lakeport-core/Lakeport/Core/A11y.lean:238`)
- `ariaLabel` : `ViewApi.A11yProps → Option String` (`packages/lakeport-core/Lakeport/Core/A11y.lean:239`)
- `ariaLabelledBy` : `ViewApi.A11yProps → Option String` (`packages/lakeport-core/Lakeport/Core/A11y.lean:240`)
- `ariaDescribedBy` : `ViewApi.A11yProps → Option String` (`packages/lakeport-core/Lakeport/Core/A11y.lean:241`)
- `ariaExpanded` : `ViewApi.A11yProps → Option Bool` (`packages/lakeport-core/Lakeport/Core/A11y.lean:242`)
- `ariaSelected` : `ViewApi.A11yProps → Option Bool` (`packages/lakeport-core/Lakeport/Core/A11y.lean:243`)
- `ariaChecked` : `ViewApi.A11yProps → Option ViewApi.AriaTriState` (`packages/lakeport-core/Lakeport/Core/A11y.lean:244`)
- `ariaPressed` : `ViewApi.A11yProps → Option ViewApi.AriaTriState` (`packages/lakeport-core/Lakeport/Core/A11y.lean:245`)
- `ariaDisabled` : `ViewApi.A11yProps → Option Bool` (`packages/lakeport-core/Lakeport/Core/A11y.lean:246`)
- `ariaHidden` : `ViewApi.A11yProps → Option Bool` (`packages/lakeport-core/Lakeport/Core/A11y.lean:247`)
- `ariaLive` : `ViewApi.A11yProps → Option ViewApi.AriaLive` (`packages/lakeport-core/Lakeport/Core/A11y.lean:248`)
- `ariaModal` : `ViewApi.A11yProps → Option Bool` (`packages/lakeport-core/Lakeport/Core/A11y.lean:249`)
- `ariaControls` : `ViewApi.A11yProps → Option String` (`packages/lakeport-core/Lakeport/Core/A11y.lean:250`)
- `ariaCurrent` : `ViewApi.A11yProps → Option ViewApi.AriaCurrent` (`packages/lakeport-core/Lakeport/Core/A11y.lean:251`)
- `focusCommand` : `ViewApi.A11yProps → Option ViewApi.FocusCommand` (`packages/lakeport-core/Lakeport/Core/A11y.lean:252`)

### `ViewApi.FocusState` (structure)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:291`

```lean
structure ViewApi.FocusState : Type
```

Pure focus tracking state for `focus-visible` rings and pending declarative `FocusCommand`s.

**Fields:**

- `focusedId` : `ViewApi.FocusState → Option String` — Currently focused element's `a11y.id`, if any. (`packages/lakeport-core/Lakeport/Core/A11y.lean:294`)
- `focusVisible` : `ViewApi.FocusState → Bool` — True when focus should render a keyboard focus indicator (`data-focus-visible`). (`packages/lakeport-core/Lakeport/Core/A11y.lean:296`)
- `lastModality` : `ViewApi.FocusState → ViewApi.FocusModality` — Most recent interaction modality. (`packages/lakeport-core/Lakeport/Core/A11y.lean:298`)
- `pendingCommand` : `ViewApi.FocusState → Option ViewApi.FocusCommand` — Pending declarative focus/blur command to attach to `A11yProps.focusCommand`. (`packages/lakeport-core/Lakeport/Core/A11y.lean:300`)

### `ViewApi.FocusHandle` (structure)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:359`

```lean
structure ViewApi.FocusHandle : Type
```

Hook-style projection returned by `useFocus` for binding a focusable element.

**Fields:**

- `id` : `ViewApi.FocusHandle → String` (`packages/lakeport-core/Lakeport/Core/A11y.lean:361`)
- `isFocused` : `ViewApi.FocusHandle → Bool` (`packages/lakeport-core/Lakeport/Core/A11y.lean:362`)
- `isFocusVisible` : `ViewApi.FocusHandle → Bool` (`packages/lakeport-core/Lakeport/Core/A11y.lean:363`)
- `tabIndex` : `ViewApi.FocusHandle → Int` (`packages/lakeport-core/Lakeport/Core/A11y.lean:364`)
- `focusCmd` : `ViewApi.FocusHandle → ViewApi.FocusCommand` (`packages/lakeport-core/Lakeport/Core/A11y.lean:365`)
- `blurCmd` : `ViewApi.FocusHandle → ViewApi.FocusCommand` (`packages/lakeport-core/Lakeport/Core/A11y.lean:366`)

### `ViewApi.FocusTrap` (structure)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:385`

```lean
structure ViewApi.FocusTrap : Type
```

Pure cyclic Tab/Shift-Tab focus trap state for modals, drawers, and popovers.

**Fields:**

- `active` : `ViewApi.FocusTrap → Bool` — Whether the trap is active. (`packages/lakeport-core/Lakeport/Core/A11y.lean:388`)
- `itemIds` : `ViewApi.FocusTrap → List String` — Ordered list of focusable `a11y.id` targets inside the trap. (`packages/lakeport-core/Lakeport/Core/A11y.lean:390`)
- `currentId` : `ViewApi.FocusTrap → Option String` — Currently active target `a11y.id` inside the trap. (`packages/lakeport-core/Lakeport/Core/A11y.lean:392`)
- `restoreFocusId` : `ViewApi.FocusTrap → Option String` — Optional element `a11y.id` to restore focus to on `deactivate`. (`packages/lakeport-core/Lakeport/Core/A11y.lean:394`)

### `ViewApi.RovingTabIndex` (structure)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:495`

```lean
structure ViewApi.RovingTabIndex : Type
```

Pure roving `tabIndex` state for composite widgets (tabs, menus, listboxes, toolbars).

**Fields:**

- `itemIds` : `ViewApi.RovingTabIndex → List String` — Ordered list of focusable item `a11y.id`s in the group. (`packages/lakeport-core/Lakeport/Core/A11y.lean:498`)
- `activeIndex` : `ViewApi.RovingTabIndex → Nat` — Currently active index (`tabIndex = 0`; all others receive `tabIndex = -1`). (`packages/lakeport-core/Lakeport/Core/A11y.lean:500`)
- `loop` : `ViewApi.RovingTabIndex → Bool` — Whether `moveNext`/`movePrev` wrap around at the ends. (`packages/lakeport-core/Lakeport/Core/A11y.lean:502`)

### `ViewApi.Modifiers` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:15`

```lean
structure ViewApi.Modifiers : Type
```

Keyboard modifier key state carried on pointer, wheel, and keyboard events.

**Fields:**

- `shift` : `ViewApi.Modifiers → Bool` — True when Shift is held. (`packages/lakeport-core/Lakeport/Core/Element.lean:18`)
- `control` : `ViewApi.Modifiers → Bool` — True when Control is held. (`packages/lakeport-core/Lakeport/Core/Element.lean:20`)
- `alt` : `ViewApi.Modifiers → Bool` — True when Alt (Option on macOS) is held. (`packages/lakeport-core/Lakeport/Core/Element.lean:22`)
- `meta` : `ViewApi.Modifiers → Bool` — True when Meta (Command on macOS, Windows key on Windows) is held. (`packages/lakeport-core/Lakeport/Core/Element.lean:24`)

### `ViewApi.PointerData` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:27`

```lean
structure ViewApi.PointerData : Type
```

Pointer or touch contact payload. Coordinates `x`/`y` are signed **milli-pixels**
(thousandths of a logical CSS pixel, rounded nearest with ties toward `+∞`, e.g. `12500` = `12.5px`);
`pressure` is thousandths in `0 .. 1000`. No NaN or infinity crosses the host boundary.

**Fields:**

- `pointerId` : `ViewApi.PointerData → Nat` — Host pointer or touch contact identifier (`PointerEvent.pointerId` / `Touch.identifier`). (`packages/lakeport-core/Lakeport/Core/Element.lean:32`)
- `x` : `ViewApi.PointerData → Int` — Horizontal client coordinate in signed milli-pixels (`clientX * 1000`). (`packages/lakeport-core/Lakeport/Core/Element.lean:34`)
- `y` : `ViewApi.PointerData → Int` — Vertical client coordinate in signed milli-pixels (`clientY * 1000`). (`packages/lakeport-core/Lakeport/Core/Element.lean:36`)
- `buttons` : `ViewApi.PointerData → Nat` — Active pointer button bitmask (`1` primary, `2` secondary, `4` auxiliary). (`packages/lakeport-core/Lakeport/Core/Element.lean:38`)
- `pressure` : `ViewApi.PointerData → Nat` — Normalized contact pressure in thousandths (`0 .. 1000`, from `pressure * 1000`). (`packages/lakeport-core/Lakeport/Core/Element.lean:40`)
- `modifiers` : `ViewApi.PointerData → ViewApi.Modifiers` — Active keyboard modifiers at the time of the pointer event. (`packages/lakeport-core/Lakeport/Core/Element.lean:42`)

### `ViewApi.WheelData` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:45`

```lean
structure ViewApi.WheelData : Type
```

Mouse wheel / trackpad scroll-wheel payload. Coordinates and deltas are signed **milli-pixels**
(thousandths of a logical unit via `fixed(v) = round(v * 1000)`).

**Fields:**

- `x` : `ViewApi.WheelData → Int` — Pointer client X coordinate in signed milli-pixels (`clientX * 1000`). (`packages/lakeport-core/Lakeport/Core/Element.lean:49`)
- `y` : `ViewApi.WheelData → Int` — Pointer client Y coordinate in signed milli-pixels (`clientY * 1000`). (`packages/lakeport-core/Lakeport/Core/Element.lean:51`)
- `deltaX` : `ViewApi.WheelData → Int` — Horizontal wheel delta in signed milli-units (`deltaX * 1000`). (`packages/lakeport-core/Lakeport/Core/Element.lean:53`)
- `deltaY` : `ViewApi.WheelData → Int` — Vertical wheel delta in signed milli-units (`deltaY * 1000`). (`packages/lakeport-core/Lakeport/Core/Element.lean:55`)
- `deltaZ` : `ViewApi.WheelData → Int` — Z-axis wheel delta in signed milli-units (`deltaZ * 1000`). (`packages/lakeport-core/Lakeport/Core/Element.lean:57`)
- `deltaMode` : `ViewApi.WheelData → Nat` — DOM `WheelEvent.deltaMode` (`0` = pixels, `1` = lines, `2` = pages). (`packages/lakeport-core/Lakeport/Core/Element.lean:59`)
- `modifiers` : `ViewApi.WheelData → ViewApi.Modifiers` — Active keyboard modifiers at the time of the wheel event. (`packages/lakeport-core/Lakeport/Core/Element.lean:61`)

### `ViewApi.KeyData` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:64`

```lean
structure ViewApi.KeyData : Type
```

Keyboard event payload delivered on `.keyDown` and `.keyUp` events.

**Fields:**

- `key` : `ViewApi.KeyData → String` — Logical key value (`KeyboardEvent.key`, e.g. `"Enter"`, `"Escape"`, `"/"`, `"j"`, `"ArrowDown"`). (`packages/lakeport-core/Lakeport/Core/Element.lean:67`)
- `code` : `ViewApi.KeyData → String` — Physical key code (`KeyboardEvent.code`, e.g. `"Enter"`, `"Slash"`, `"KeyJ"`). (`packages/lakeport-core/Lakeport/Core/Element.lean:69`)
- `repeat` : `ViewApi.KeyData → Bool` — True when the event is an auto-repeat generated while the key is held down. (`packages/lakeport-core/Lakeport/Core/Element.lean:71`)
- `modifiers` : `ViewApi.KeyData → ViewApi.Modifiers` — Active keyboard modifier flags (`shift`, `control`, `alt`, `«meta»`). (`packages/lakeport-core/Lakeport/Core/Element.lean:73`)

### `ViewApi.ScrollData` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:76`

```lean
structure ViewApi.ScrollData : Type
```

Scroll position and delta payload delivered on `.scroll` events.
All four fields are in signed **milli-pixels** (thousandths of a logical pixel, from
`lp_event_milli` / `dom-renderer.mjs` `fixed(v) = round(v * 1000)`).
Divide `y` by `1000` to obtain logical pixels for `LakeportStyle.VirtualWindow.virtualSlice`.

**Fields:**

- `x` : `ViewApi.ScrollData → Int` — Horizontal scroll offset (`scrollLeft`) in signed milli-pixels (`px * 1000`). (`packages/lakeport-core/Lakeport/Core/Element.lean:82`)
- `y` : `ViewApi.ScrollData → Int` — Vertical scroll offset (`scrollTop`) in signed milli-pixels (`px * 1000`). Divide by `1000` for logical pixels. (`packages/lakeport-core/Lakeport/Core/Element.lean:84`)
- `deltaX` : `ViewApi.ScrollData → Int` — Change in horizontal scroll offset since the previous scroll event, in signed milli-pixels. (`packages/lakeport-core/Lakeport/Core/Element.lean:86`)
- `deltaY` : `ViewApi.ScrollData → Int` — Change in vertical scroll offset since the previous scroll event, in signed milli-pixels. (`packages/lakeport-core/Lakeport/Core/Element.lean:88`)

### `ViewApi.GestureData` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:91`

```lean
structure ViewApi.GestureData : Type
```

Multi-touch / pointer gesture payload delivered on `.pan`, `.pinch`, and `.swipe` events.
Coordinates and deltas are signed **milli-pixels**; `scale` is thousandths (`1000` = `1.0x`).

**Fields:**

- `x` : `ViewApi.GestureData → Int` — Current gesture client X coordinate in signed milli-pixels (`px * 1000`). (`packages/lakeport-core/Lakeport/Core/Element.lean:95`)
- `y` : `ViewApi.GestureData → Int` — Current gesture client Y coordinate in signed milli-pixels (`px * 1000`). (`packages/lakeport-core/Lakeport/Core/Element.lean:97`)
- `deltaX` : `ViewApi.GestureData → Int` — Cumulative horizontal displacement from gesture start in signed milli-pixels. (`packages/lakeport-core/Lakeport/Core/Element.lean:99`)
- `deltaY` : `ViewApi.GestureData → Int` — Cumulative vertical displacement from gesture start in signed milli-pixels. (`packages/lakeport-core/Lakeport/Core/Element.lean:101`)
- `scale` : `ViewApi.GestureData → Nat` — Pinch scale factor in thousandths (`1000` = `1.0x` scale). (`packages/lakeport-core/Lakeport/Core/Element.lean:103`)

### `ViewApi.SelectionRange` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:128`

```lean
structure ViewApi.SelectionRange : Type
```

Structured text selection range (`[start, end)` in code units) with direction.

**Fields:**

- `start` : `ViewApi.SelectionRange → Nat` (`packages/lakeport-core/Lakeport/Core/Element.lean:130`)
- `end` : `ViewApi.SelectionRange → Nat` (`packages/lakeport-core/Lakeport/Core/Element.lean:131`)
- `direction` : `ViewApi.SelectionRange → ViewApi.SelectionDirection` (`packages/lakeport-core/Lakeport/Core/Element.lean:132`)

### `ViewApi.CompositionState` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:153`

```lean
structure ViewApi.CompositionState : Type
```

Active IME composition range and pre-edit text.

**Fields:**

- `active` : `ViewApi.CompositionState → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:155`)
- `text` : `ViewApi.CompositionState → String` (`packages/lakeport-core/Lakeport/Core/Element.lean:156`)
- `rangeStart` : `ViewApi.CompositionState → Nat` (`packages/lakeport-core/Lakeport/Core/Element.lean:157`)
- `rangeEnd` : `ViewApi.CompositionState → Nat` (`packages/lakeport-core/Lakeport/Core/Element.lean:158`)

### `ViewApi.BeforeInputDelta` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:173`

```lean
structure ViewApi.BeforeInputDelta : Type
```

Typed delta payload delivered on `.beforeInput` events, including IME composition state.

**Fields:**

- `kind` : `ViewApi.BeforeInputDelta → ViewApi.BeforeInputKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:175`)
- `text` : `ViewApi.BeforeInputDelta → String` (`packages/lakeport-core/Lakeport/Core/Element.lean:176`)
- `rangeStart` : `ViewApi.BeforeInputDelta → Option Nat` (`packages/lakeport-core/Lakeport/Core/Element.lean:177`)
- `rangeEnd` : `ViewApi.BeforeInputDelta → Option Nat` (`packages/lakeport-core/Lakeport/Core/Element.lean:178`)
- `composition` : `ViewApi.BeforeInputDelta → Option ViewApi.CompositionState` (`packages/lakeport-core/Lakeport/Core/Element.lean:179`)
- `isComposing` : `ViewApi.BeforeInputDelta → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:180`)

### `ViewApi.TextHistoryEntry` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:208`

```lean
structure ViewApi.TextHistoryEntry : Type
```

Snapshot entry in a pure undo/redo text history stack.

**Fields:**

- `value` : `ViewApi.TextHistoryEntry → String` (`packages/lakeport-core/Lakeport/Core/Element.lean:210`)
- `selection` : `ViewApi.TextHistoryEntry → Option ViewApi.SelectionRange` (`packages/lakeport-core/Lakeport/Core/Element.lean:211`)

### `ViewApi.TextHistory` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:214`

```lean
structure ViewApi.TextHistory : Type
```

Pure undo/redo history hook state for controlled rich-text inputs.

**Fields:**

- `past` : `ViewApi.TextHistory → List ViewApi.TextHistoryEntry` (`packages/lakeport-core/Lakeport/Core/Element.lean:216`)
- `present` : `ViewApi.TextHistory → ViewApi.TextHistoryEntry` (`packages/lakeport-core/Lakeport/Core/Element.lean:217`)
- `future` : `ViewApi.TextHistory → List ViewApi.TextHistoryEntry` (`packages/lakeport-core/Lakeport/Core/Element.lean:218`)
- `maxDepth` : `ViewApi.TextHistory → Nat` (`packages/lakeport-core/Lakeport/Core/Element.lean:219`)

### `ViewApi.EventPropagationPolicy` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:293`

```lean
structure ViewApi.EventPropagationPolicy : Type
```

Declarative per-binding propagation and default-action policy.

**Fields:**

- `phase` : `ViewApi.EventPropagationPolicy → ViewApi.EventPhase` (`packages/lakeport-core/Lakeport/Core/Element.lean:295`)
- `preventDefault` : `ViewApi.EventPropagationPolicy → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:296`)
- `stopPropagation` : `ViewApi.EventPropagationPolicy → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:297`)
- `passive` : `ViewApi.EventPropagationPolicy → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:298`)

### `ViewApi.EventBindingPolicy` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:301`

```lean
structure ViewApi.EventBindingPolicy : Type
```

Associates a propagation policy with a subscribed `ElementEventKind`.

**Fields:**

- `kind` : `ViewApi.EventBindingPolicy → ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:303`)
- `policy` : `ViewApi.EventBindingPolicy → ViewApi.EventPropagationPolicy` (`packages/lakeport-core/Lakeport/Core/Element.lean:304`)

### `ViewApi.EventDispatchMeta` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:307`

```lean
structure ViewApi.EventDispatchMeta : Type
```

Runtime metadata describing event dispatch phase and propagation flags.

**Fields:**

- `phase` : `ViewApi.EventDispatchMeta → ViewApi.EventPhase` (`packages/lakeport-core/Lakeport/Core/Element.lean:309`)
- `defaultPrevented` : `ViewApi.EventDispatchMeta → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:310`)
- `propagationStopped` : `ViewApi.EventDispatchMeta → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:311`)
- `trusted` : `ViewApi.EventDispatchMeta → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:312`)
- `timestampMs` : `ViewApi.EventDispatchMeta → Nat` (`packages/lakeport-core/Lakeport/Core/Element.lean:313`)

### `ViewApi.NodeRef` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:337`

```lean
structure ViewApi.NodeRef : Type
```

Imperative reference handle attached to an element node for focus/blur/measure/scroll/selection commands.

**Fields:**

- `id` : `ViewApi.NodeRef → Nat` (`packages/lakeport-core/Lakeport/Core/Element.lean:339`)
- `tag` : `ViewApi.NodeRef → String` (`packages/lakeport-core/Lakeport/Core/Element.lean:340`)

### `ViewApi.LifecycleHooks` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:343`

```lean
structure ViewApi.LifecycleHooks : Type
```

Declarative mount/unmount lifecycle hooks attached to an element node.

**Fields:**

- `key` : `ViewApi.LifecycleHooks → String` (`packages/lakeport-core/Lakeport/Core/Element.lean:345`)
- `onMount` : `ViewApi.LifecycleHooks → Option Nat` (`packages/lakeport-core/Lakeport/Core/Element.lean:346`)
- `onUnmount` : `ViewApi.LifecycleHooks → Option Nat` (`packages/lakeport-core/Lakeport/Core/Element.lean:347`)

### `ViewApi.ElementEvent` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:363`

```lean
structure ViewApi.ElementEvent : Type
```

Dependent pair of an `ElementEventKind` and its typed `ElementEventData kind` payload,
passed to `StyledApp.handleEvent`. Match as `⟨.click, ()⟩`, `⟨.keyDown, kd⟩`, `⟨.scroll, sd⟩`, etc.

**Fields:**

- `kind` : `ViewApi.ElementEvent → ViewApi.ElementEventKind` — Event subscription kind determining the type of `data`. (`packages/lakeport-core/Lakeport/Core/Element.lean:367`)
- `data` : `(self : ViewApi.ElementEvent) → ViewApi.ElementEventData self.kind` — Typed event payload determined by `ElementEventData kind`. (`packages/lakeport-core/Lakeport/Core/Element.lean:369`)

### `ViewApi.PropagatedElementEvent` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:371`

```lean
structure ViewApi.PropagatedElementEvent : Type
```

An `ElementEvent` paired with its typed propagation and phase metadata.

**Fields:**

- `event` : `ViewApi.PropagatedElementEvent → ViewApi.ElementEvent` (`packages/lakeport-core/Lakeport/Core/Element.lean:373`)
- `dispatch` : `ViewApi.PropagatedElementEvent → ViewApi.EventDispatchMeta` (`packages/lakeport-core/Lakeport/Core/Element.lean:374`)

### `ViewApi.ElementBinding` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:402`

```lean
structure ViewApi.ElementBinding : Type → Type
```

A first-order application handler identity, never a host callback or retained platform value.

**Fields:**

- `kind` : `{E : Type} → ViewApi.ElementBinding E → ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:404`)
- `handler` : `{E : Type} → ViewApi.ElementBinding E → E` (`packages/lakeport-core/Lakeport/Core/Element.lean:405`)

### `ViewApi.ElementBindings` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:408`

```lean
structure ViewApi.ElementBindings : Type → Type
```

A subscription set cannot contain two handlers for the same event kind.

**Fields:**

- `values` : `{E : Type} → ViewApi.ElementBindings E → List (ViewApi.ElementBinding E)` (`packages/lakeport-core/Lakeport/Core/Element.lean:410`)
- `unique` : `∀ {E : Type} (self : ViewApi.ElementBindings E), (List.map (fun x ↦ x.kind) self.values).Nodup` (`packages/lakeport-core/Lakeport/Core/Element.lean:411`)

### `ViewApi.ImageProps` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:457`

```lean
structure ViewApi.ImageProps : Type
```

Semantic properties for an image element (`ElementContent.image`).

**Fields:**

- `src` : `ViewApi.ImageProps → String` (`packages/lakeport-core/Lakeport/Core/Element.lean:459`)
- `alt` : `ViewApi.ImageProps → String` (`packages/lakeport-core/Lakeport/Core/Element.lean:460`)
- `fit` : `ViewApi.ImageProps → ViewApi.ImageFit` (`packages/lakeport-core/Lakeport/Core/Element.lean:461`)
- `width` : `ViewApi.ImageProps → Option String` (`packages/lakeport-core/Lakeport/Core/Element.lean:462`)
- `height` : `ViewApi.ImageProps → Option String` (`packages/lakeport-core/Lakeport/Core/Element.lean:463`)
- `loading` : `ViewApi.ImageProps → ViewApi.ImageLoading` (`packages/lakeport-core/Lakeport/Core/Element.lean:464`)
- `decoding` : `ViewApi.ImageProps → ViewApi.ImageDecoding` (`packages/lakeport-core/Lakeport/Core/Element.lean:465`)

### `ViewApi.SvgProps` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:483`

```lean
structure ViewApi.SvgProps : Type
```

Semantic properties for an SVG element (`ElementContent.svg`).

**Fields:**

- `kind` : `ViewApi.SvgProps → ViewApi.SvgKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:485`)
- `attributes` : `ViewApi.SvgProps → List (ViewApi.SvgAttribute × String)` (`packages/lakeport-core/Lakeport/Core/Element.lean:486`)

### `ViewApi.NativeViewProps` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:506`

```lean
structure ViewApi.NativeViewProps : Type
```

Properties for embedding a host-registered native view (`ElementContent.nativeView`).

**Fields:**

- `viewType` : `ViewApi.NativeViewProps → String` (`packages/lakeport-core/Lakeport/Core/Element.lean:508`)
- `properties` : `ViewApi.NativeViewProps → List (String × ViewApi.NativeValue)` (`packages/lakeport-core/Lakeport/Core/Element.lean:509`)

### `ViewApi.RouterProps` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:512`

```lean
structure ViewApi.RouterProps : Type
```

Router reflection properties attached to a root element (`RouterShell`) for URL, back state, and document title sync.

**Fields:**

- `url` : `ViewApi.RouterProps → String` (`packages/lakeport-core/Lakeport/Core/Element.lean:514`)
- `canGoBack` : `ViewApi.RouterProps → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:515`)
- `title` : `ViewApi.RouterProps → Option String` (`packages/lakeport-core/Lakeport/Core/Element.lean:516`)

### `ViewApi.FlipProps` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:524`

```lean
structure ViewApi.FlipProps : Type
```

Declarative FLIP layout animation properties keyed by `identity`.

**Fields:**

- `identity` : `ViewApi.FlipProps → String` (`packages/lakeport-core/Lakeport/Core/Element.lean:526`)
- `durationMs` : `ViewApi.FlipProps → Nat` (`packages/lakeport-core/Lakeport/Core/Element.lean:527`)
- `easing` : `ViewApi.FlipProps → ViewApi.AnimationEasing` (`packages/lakeport-core/Lakeport/Core/Element.lean:528`)

### `ViewApi.ElementInput` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:573`

```lean
structure ViewApi.ElementInput : Type → Type
```

Controlled input element properties (`ElementContent.input`), binding edits to typed field `F`.

**Fields:**

- `value` : `{F : Type} → ViewApi.ElementInput F → String` (`packages/lakeport-core/Lakeport/Core/Element.lean:575`)
- `field` : `{F : Type} → ViewApi.ElementInput F → F` (`packages/lakeport-core/Lakeport/Core/Element.lean:576`)
- `error` : `{F : Type} → ViewApi.ElementInput F → Option String` (`packages/lakeport-core/Lakeport/Core/Element.lean:577`)
- `placeholder` : `{F : Type} → ViewApi.ElementInput F → String` (`packages/lakeport-core/Lakeport/Core/Element.lean:578`)
- `mode` : `{F : Type} → ViewApi.ElementInput F → ViewApi.InputMode` (`packages/lakeport-core/Lakeport/Core/Element.lean:579`)
- `inputType` : `{F : Type} → ViewApi.ElementInput F → ViewApi.InputType` (`packages/lakeport-core/Lakeport/Core/Element.lean:580`)
- `checked` : `{F : Type} → ViewApi.ElementInput F → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:581`)
- `indeterminate` : `{F : Type} → ViewApi.ElementInput F → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:582`)
- `min` : `{F : Type} → ViewApi.ElementInput F → Option String` (`packages/lakeport-core/Lakeport/Core/Element.lean:583`)
- `max` : `{F : Type} → ViewApi.ElementInput F → Option String` (`packages/lakeport-core/Lakeport/Core/Element.lean:584`)
- `step` : `{F : Type} → ViewApi.ElementInput F → Option String` (`packages/lakeport-core/Lakeport/Core/Element.lean:585`)
- `required` : `{F : Type} → ViewApi.ElementInput F → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:586`)
- `readOnly` : `{F : Type} → ViewApi.ElementInput F → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:587`)
- `autoComplete` : `{F : Type} → ViewApi.ElementInput F → Option String` (`packages/lakeport-core/Lakeport/Core/Element.lean:588`)
- `name` : `{F : Type} → ViewApi.ElementInput F → Option String` (`packages/lakeport-core/Lakeport/Core/Element.lean:589`)
- `form` : `{F : Type} → ViewApi.ElementInput F → Option String` (`packages/lakeport-core/Lakeport/Core/Element.lean:590`)
- `selectionStart` : `{F : Type} → ViewApi.ElementInput F → Option Nat` — Optional controlled selection start offset (code units). (`packages/lakeport-core/Lakeport/Core/Element.lean:592`)
- `selectionEnd` : `{F : Type} → ViewApi.ElementInput F → Option Nat` — Optional controlled selection end offset (code units). (`packages/lakeport-core/Lakeport/Core/Element.lean:594`)
- `selectionDirection` : `{F : Type} → ViewApi.ElementInput F → ViewApi.SelectionDirection` — Selection direction (`.forward`, `.backward`, `.none`). (`packages/lakeport-core/Lakeport/Core/Element.lean:596`)
- `setSelectionRange` : `{F : Type} → ViewApi.ElementInput F → Option ViewApi.SelectionRange` — Declarative/imperative selection range command applied on reconciliation. (`packages/lakeport-core/Lakeport/Core/Element.lean:598`)
- `composition` : `{F : Type} → ViewApi.ElementInput F → Option ViewApi.CompositionState` — Active IME composition state if currently composing. (`packages/lakeport-core/Lakeport/Core/Element.lean:600`)
- `historyEnabled` : `{F : Type} → ViewApi.ElementInput F → Bool` — Enables typed undo/redo history hook tracking on this input. (`packages/lakeport-core/Lakeport/Core/Element.lean:602`)

### `ViewApi.LinkProps` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:625`

```lean
structure ViewApi.LinkProps : Type
```

Semantic properties for an anchor `<a href>` element (`ElementContent.link`).

**Fields:**

- `href` : `ViewApi.LinkProps → String` (`packages/lakeport-core/Lakeport/Core/Element.lean:627`)
- `target` : `ViewApi.LinkProps → ViewApi.LinkTarget` (`packages/lakeport-core/Lakeport/Core/Element.lean:628`)
- `rel` : `ViewApi.LinkProps → Option String` (`packages/lakeport-core/Lakeport/Core/Element.lean:629`)

### `ViewApi.SelectProps` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:632`

```lean
structure ViewApi.SelectProps : Type
```

Semantic properties for a `<select>` element (`ElementContent.select`).

**Fields:**

- `value` : `ViewApi.SelectProps → String` (`packages/lakeport-core/Lakeport/Core/Element.lean:634`)
- `name` : `ViewApi.SelectProps → Option String` (`packages/lakeport-core/Lakeport/Core/Element.lean:635`)
- `multiple` : `ViewApi.SelectProps → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:636`)
- `required` : `ViewApi.SelectProps → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:637`)
- `form` : `ViewApi.SelectProps → Option String` (`packages/lakeport-core/Lakeport/Core/Element.lean:638`)
- `error` : `ViewApi.SelectProps → Option String` (`packages/lakeport-core/Lakeport/Core/Element.lean:639`)

### `ViewApi.OptionProps` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:642`

```lean
structure ViewApi.OptionProps : Type
```

Semantic properties for an `<option>` element (`ElementContent.option`).

**Fields:**

- `value` : `ViewApi.OptionProps → String` (`packages/lakeport-core/Lakeport/Core/Element.lean:644`)
- `selected` : `ViewApi.OptionProps → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:645`)
- `disabled` : `ViewApi.OptionProps → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:646`)

### `ViewApi.OptGroupProps` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:649`

```lean
structure ViewApi.OptGroupProps : Type
```

Semantic properties for an `<optgroup>` element (`ElementContent.optgroup`).

**Fields:**

- `label` : `ViewApi.OptGroupProps → String` (`packages/lakeport-core/Lakeport/Core/Element.lean:651`)
- `disabled` : `ViewApi.OptGroupProps → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:652`)

### `ViewApi.LabelProps` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:655`

```lean
structure ViewApi.LabelProps : Type
```

Semantic properties for a `<label>` element (`ElementContent.label`).

**Fields:**

- `htmlFor` : `ViewApi.LabelProps → Option String` (`packages/lakeport-core/Lakeport/Core/Element.lean:657`)

### `ViewApi.FormProps` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:660`

```lean
structure ViewApi.FormProps : Type
```

Semantic properties for a `<form>` element (`ElementContent.form`).

**Fields:**

- `noValidate` : `ViewApi.FormProps → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:662`)
- `valid` : `ViewApi.FormProps → Option Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:663`)

### `ViewApi.DialogProps` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:666`

```lean
structure ViewApi.DialogProps : Type
```

Semantic properties for a `<dialog>` element (`ElementContent.dialog`).

**Fields:**

- `isOpen` : `ViewApi.DialogProps → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:668`)
- `modal` : `ViewApi.DialogProps → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:669`)

### `ViewApi.ElementProps` (structure)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:693`

```lean
structure ViewApi.ElementProps : Type → Type → Type
```

Complete semantic, event, accessibility, and presentation properties of one rendered element node.

**Fields:**

- `content` : `{E F : Type} → ViewApi.ElementProps E F → ViewApi.ElementContent F` (`packages/lakeport-core/Lakeport/Core/Element.lean:695`)
- `label` : `{E F : Type} → ViewApi.ElementProps E F → String` (`packages/lakeport-core/Lakeport/Core/Element.lean:696`)
- `enabled` : `{E F : Type} → ViewApi.ElementProps E F → Bool` (`packages/lakeport-core/Lakeport/Core/Element.lean:697`)
- `bindings` : `{E F : Type} → ViewApi.ElementProps E F → ViewApi.ElementBindings E` (`packages/lakeport-core/Lakeport/Core/Element.lean:698`)
- `router` : `{E F : Type} → ViewApi.ElementProps E F → Option ViewApi.RouterProps` (`packages/lakeport-core/Lakeport/Core/Element.lean:699`)
- `flip` : `{E F : Type} → ViewApi.ElementProps E F → Option ViewApi.FlipProps` (`packages/lakeport-core/Lakeport/Core/Element.lean:700`)
- `presentation` : `{E F : Type} → ViewApi.ElementProps E F → ViewApi.Presentation` (`packages/lakeport-core/Lakeport/Core/Element.lean:701`)
- `draggable` : `{E F : Type} → ViewApi.ElementProps E F → Option ViewApi.DragSourceId` (`packages/lakeport-core/Lakeport/Core/Element.lean:702`)
- `dropZone` : `{E F : Type} → ViewApi.ElementProps E F → Option ViewApi.DropZoneId` (`packages/lakeport-core/Lakeport/Core/Element.lean:703`)
- `a11y` : `{E F : Type} → ViewApi.ElementProps E F → ViewApi.A11yProps` (`packages/lakeport-core/Lakeport/Core/Element.lean:704`)
- `eventPolicies` : `{E F : Type} → ViewApi.ElementProps E F → List ViewApi.EventBindingPolicy` — Declarative propagation policies (`EventPhase`, `preventDefault`, `stopPropagation`, `passive`). (`packages/lakeport-core/Lakeport/Core/Element.lean:706`)
- `nodeRef` : `{E F : Type} → ViewApi.ElementProps E F → Option ViewApi.NodeRef` — Optional imperative node reference handle (`focus`/`blur`/`measure`/`scrollTo`/`setSelectionRange`). (`packages/lakeport-core/Lakeport/Core/Element.lean:708`)
- `lifecycle` : `{E F : Type} → ViewApi.ElementProps E F → Option ViewApi.LifecycleHooks` — Optional mount/unmount lifecycle hooks for this element. (`packages/lakeport-core/Lakeport/Core/Element.lean:710`)

### `ViewApi.Presentation` (structure)

- **Module:** `Lakeport.Core.Presentation`
- **Source:** `packages/lakeport-core/Lakeport/Core/Presentation.lean:7`

```lean
structure ViewApi.Presentation : Type
```

First-order presentation attributes (`className`, CSS custom properties, `data-*` attributes) attached to a node.

**Fields:**

- `className` : `ViewApi.Presentation → String` — Space-separated CSS class list. (`packages/lakeport-core/Lakeport/Core/Presentation.lean:10`)
- `styleVars` : `ViewApi.Presentation → List (String × String)` — CSS custom properties (`--name`, value) applied to the node. (`packages/lakeport-core/Lakeport/Core/Presentation.lean:12`)
- `dataAttrs` : `ViewApi.Presentation → List (String × String)` — HTML `data-*` attributes (`name` without `data-` prefix, value). (`packages/lakeport-core/Lakeport/Core/Presentation.lean:14`)

### `ViewApi.DragSourceId` (structure)

- **Module:** `Lakeport.Core.Presentation`
- **Source:** `packages/lakeport-core/Lakeport/Core/Presentation.lean:17`

```lean
structure ViewApi.DragSourceId : Type
```

Application-defined drag payload identifier attached to a draggable node.

**Fields:**

- `value` : `ViewApi.DragSourceId → Nat` — Numeric drag source payload ID delivered in drag-and-drop named messages. (`packages/lakeport-core/Lakeport/Core/Presentation.lean:20`)

### `ViewApi.DropZoneId` (structure)

- **Module:** `Lakeport.Core.Presentation`
- **Source:** `packages/lakeport-core/Lakeport/Core/Presentation.lean:23`

```lean
structure ViewApi.DropZoneId : Type
```

Application-defined drop target identifier attached to a drop-zone node.

**Fields:**

- `value` : `ViewApi.DropZoneId → Nat` — Numeric drop zone ID delivered in drag-and-drop named messages. (`packages/lakeport-core/Lakeport/Core/Presentation.lean:26`)

### `ViewApi.NodeStyle` (structure)

- **Module:** `Lakeport.Core.Presentation`
- **Source:** `packages/lakeport-core/Lakeport/Core/Presentation.lean:66`

```lean
structure ViewApi.NodeStyle : Type
```

Authored presentation. Resource and platform admission must preserve or explicitly refuse each value.

**Fields:**

- `tag` : `ViewApi.NodeStyle → ViewApi.TagKind` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:68`)
- `className` : `ViewApi.NodeStyle → String` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:69`)
- `placeholder` : `ViewApi.NodeStyle → String` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:70`)
- `styleVars` : `ViewApi.NodeStyle → List (String × String)` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:71`)
- `dataAttrs` : `ViewApi.NodeStyle → List (String × String)` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:72`)
- `draggable` : `ViewApi.NodeStyle → Option Nat` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:73`)
- `dropZone` : `ViewApi.NodeStyle → Option Nat` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:74`)
- `multiline` : `ViewApi.NodeStyle → Bool` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:75`)

### `ViewApi.AriaRole` (inductive)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:3`

```lean
inductive ViewApi.AriaRole : Type
```

Closed set of WAI-ARIA 1.2 roles mapped consistently across web DOM/ARIA
and native accessibility APIs (VoiceOver, TalkBack, AT-SPI, UIA).

**Constructors:**

- `banner` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:7`)
- `complementary` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:7`)
- `contentinfo` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:7`)
- `form` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:7`)
- `main` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:7`)
- `navigation` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:7`)
- `region` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:7`)
- `search` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:7`)
- `alert` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:9`)
- `alertdialog` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:9`)
- `button` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:9`)
- `checkbox` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:9`)
- `combobox` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:9`)
- `dialog` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:9`)
- `gridcell` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:9`)
- `link` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:9`)
- `listbox` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:10`)
- `menu` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:10`)
- `menubar` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:10`)
- `menuitem` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:10`)
- `menuitemcheckbox` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:10`)
- `menuitemradio` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:10`)
- `option` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:10`)
- `progressbar` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:11`)
- `radio` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:11`)
- `radiogroup` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:11`)
- `scrollbar` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:11`)
- `searchbox` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:11`)
- `separator` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:11`)
- `slider` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:11`)
- `spinbutton` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:12`)
- `status` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:12`)
- `switch` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:12`)
- `tab` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:12`)
- `tablist` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:12`)
- `tabpanel` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:12`)
- `textbox` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:12`)
- `timer` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:12`)
- `tooltip` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:13`)
- `tree` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:13`)
- `treegrid` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:13`)
- `treeitem` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:13`)
- `article` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:15`)
- `cell` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:15`)
- `columnheader` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:15`)
- `definition` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:15`)
- `directory` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:15`)
- `document` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:15`)
- `feed` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:15`)
- `figure` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:15`)
- `group` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:16`)
- `heading` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:16`)
- `img` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:16`)
- `list` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:16`)
- `listitem` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:16`)
- `math` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:16`)
- `none` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:16`)
- `note` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:16`)
- `presentation` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:16`)
- `row` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:17`)
- `rowgroup` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:17`)
- `rowheader` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:17`)
- `table` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:17`)
- `term` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:17`)
- `toolbar` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:17`)
- `log` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:19`)
- `marquee` : `ViewApi.AriaRole` (`packages/lakeport-core/Lakeport/Core/A11y.lean:19`)

### `ViewApi.AriaLive` (inductive)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:127`

```lean
inductive ViewApi.AriaLive : Type
```

WAI-ARIA `aria-live` announcement politeness level.

**Constructors:**

- `off` : `ViewApi.AriaLive` (`packages/lakeport-core/Lakeport/Core/A11y.lean:129`)
- `polite` : `ViewApi.AriaLive` (`packages/lakeport-core/Lakeport/Core/A11y.lean:129`)
- `assertive` : `ViewApi.AriaLive` (`packages/lakeport-core/Lakeport/Core/A11y.lean:129`)

### `ViewApi.AriaCurrent` (inductive)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:155`

```lean
inductive ViewApi.AriaCurrent : Type
```

WAI-ARIA `aria-current` indicator for navigation and step indicators.

**Constructors:**

- `false` : `ViewApi.AriaCurrent` (`packages/lakeport-core/Lakeport/Core/A11y.lean:157`)
- `true` : `ViewApi.AriaCurrent` (`packages/lakeport-core/Lakeport/Core/A11y.lean:157`)
- `page` : `ViewApi.AriaCurrent` (`packages/lakeport-core/Lakeport/Core/A11y.lean:157`)
- `step` : `ViewApi.AriaCurrent` (`packages/lakeport-core/Lakeport/Core/A11y.lean:157`)
- `location` : `ViewApi.AriaCurrent` (`packages/lakeport-core/Lakeport/Core/A11y.lean:157`)
- `date` : `ViewApi.AriaCurrent` (`packages/lakeport-core/Lakeport/Core/A11y.lean:157`)
- `time` : `ViewApi.AriaCurrent` (`packages/lakeport-core/Lakeport/Core/A11y.lean:157`)

### `ViewApi.AriaTriState` (inductive)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:189`

```lean
inductive ViewApi.AriaTriState : Type
```

Tri-state ARIA boolean used by `aria-checked` and `aria-pressed`.

**Constructors:**

- `false` : `ViewApi.AriaTriState` (`packages/lakeport-core/Lakeport/Core/A11y.lean:191`)
- `true` : `ViewApi.AriaTriState` (`packages/lakeport-core/Lakeport/Core/A11y.lean:191`)
- `mixed` : `ViewApi.AriaTriState` (`packages/lakeport-core/Lakeport/Core/A11y.lean:191`)

### `ViewApi.FocusCommand` (inductive)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:223`

```lean
inductive ViewApi.FocusCommand : Type
```

Declarative focus command targeting an element by its `a11y.id`.

**Constructors:**

- `focus` : `String → ViewApi.FocusCommand` (`packages/lakeport-core/Lakeport/Core/A11y.lean:225`)
- `blur` : `String → ViewApi.FocusCommand` (`packages/lakeport-core/Lakeport/Core/A11y.lean:226`)

### `ViewApi.FocusModality` (inductive)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:286`

```lean
inductive ViewApi.FocusModality : Type
```

Input modality that most recently interacted with focus (`keyboard`, `pointer`, or `programmatic`).

**Constructors:**

- `keyboard` : `ViewApi.FocusModality` (`packages/lakeport-core/Lakeport/Core/A11y.lean:288`)
- `pointer` : `ViewApi.FocusModality` (`packages/lakeport-core/Lakeport/Core/A11y.lean:288`)
- `programmatic` : `ViewApi.FocusModality` (`packages/lakeport-core/Lakeport/Core/A11y.lean:288`)

### `ViewApi.FocusEvent` (inductive)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:303`

```lean
inductive ViewApi.FocusEvent : Type
```

Input events updating `FocusState` via `FocusState.step`.

**Constructors:**

- `onKeyDown` : `ViewApi.FocusEvent` (`packages/lakeport-core/Lakeport/Core/A11y.lean:305`)
- `onPointerDown` : `ViewApi.FocusEvent` (`packages/lakeport-core/Lakeport/Core/A11y.lean:306`)
- `onFocus` : `String → ViewApi.FocusEvent` (`packages/lakeport-core/Lakeport/Core/A11y.lean:307`)
- `onBlur` : `String → ViewApi.FocusEvent` (`packages/lakeport-core/Lakeport/Core/A11y.lean:308`)
- `requestFocus` : `String → ViewApi.FocusEvent` (`packages/lakeport-core/Lakeport/Core/A11y.lean:309`)
- `requestBlur` : `String → ViewApi.FocusEvent` (`packages/lakeport-core/Lakeport/Core/A11y.lean:310`)
- `commandHandled` : `ViewApi.FocusEvent` (`packages/lakeport-core/Lakeport/Core/A11y.lean:311`)

### `ViewApi.ElementEventKind` (inductive)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:6`

```lean
inductive ViewApi.ElementEventKind : Type
```

Event subscriptions describe semantic input, independently of the platform control.

**Constructors:**

- `click` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:8`)
- `pointerDown` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:8`)
- `pointerMove` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:8`)
- `pointerUp` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:8`)
- `pointerCancel` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:8`)
- `pointerEnter` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:9`)
- `pointerLeave` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:9`)
- `wheel` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:9`)
- `doubleClick` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:9`)
- `contextMenu` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:9`)
- `longPress` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:9`)
- `beforeInput` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:9`)
- `keyDown` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:10`)
- `keyUp` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:10`)
- `focus` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:10`)
- `blur` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:10`)
- `scroll` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:10`)
- `touchStart` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:11`)
- `touchMove` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:11`)
- `touchEnd` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:11`)
- `touchCancel` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:11`)
- `pan` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:11`)
- `pinch` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:11`)
- `swipe` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:11`)
- `change` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:12`)
- `submit` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:12`)
- `close` : `ViewApi.ElementEventKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:12`)

### `ViewApi.SelectionDirection` (inductive)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:106`

```lean
inductive ViewApi.SelectionDirection : Type
```

Direction of an active text selection range.

**Constructors:**

- `forward` : `ViewApi.SelectionDirection` (`packages/lakeport-core/Lakeport/Core/Element.lean:108`)
- `backward` : `ViewApi.SelectionDirection` (`packages/lakeport-core/Lakeport/Core/Element.lean:108`)
- `none` : `ViewApi.SelectionDirection` (`packages/lakeport-core/Lakeport/Core/Element.lean:108`)

### `ViewApi.BeforeInputKind` (inductive)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:161`

```lean
inductive ViewApi.BeforeInputKind : Type
```

Semantic classification of a `beforeInput` edit intent.

**Constructors:**

- `replaceRange` : `ViewApi.BeforeInputKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:163`)
- `insertText` : `ViewApi.BeforeInputKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:164`)
- `deleteBackward` : `ViewApi.BeforeInputKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:165`)
- `deleteForward` : `ViewApi.BeforeInputKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:166`)
- `undo` : `ViewApi.BeforeInputKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:167`)
- `redo` : `ViewApi.BeforeInputKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:168`)
- `insertCompositionText` : `ViewApi.BeforeInputKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:169`)
- `deleteByComposition` : `ViewApi.BeforeInputKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:170`)

### `ViewApi.EventPhase` (inductive)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:288`

```lean
inductive ViewApi.EventPhase : Type
```

Event dispatch phase in the DOM/host tree.

**Constructors:**

- `capture` : `ViewApi.EventPhase` (`packages/lakeport-core/Lakeport/Core/Element.lean:290`)
- `atTarget` : `ViewApi.EventPhase` (`packages/lakeport-core/Lakeport/Core/Element.lean:290`)
- `bubble` : `ViewApi.EventPhase` (`packages/lakeport-core/Lakeport/Core/Element.lean:290`)

### `ViewApi.ImageFit` (inductive)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:442`

```lean
inductive ViewApi.ImageFit : Type
```

CSS `object-fit` scaling mode for `ImageProps`.

**Constructors:**

- `contain` : `ViewApi.ImageFit` (`packages/lakeport-core/Lakeport/Core/Element.lean:444`)
- `cover` : `ViewApi.ImageFit` (`packages/lakeport-core/Lakeport/Core/Element.lean:444`)
- `fill` : `ViewApi.ImageFit` (`packages/lakeport-core/Lakeport/Core/Element.lean:444`)
- `none` : `ViewApi.ImageFit` (`packages/lakeport-core/Lakeport/Core/Element.lean:444`)
- `scaleDown` : `ViewApi.ImageFit` (`packages/lakeport-core/Lakeport/Core/Element.lean:444`)

### `ViewApi.ImageLoading` (inductive)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:447`

```lean
inductive ViewApi.ImageLoading : Type
```

Browser/host image loading hint (`eager` or `lazy`).

**Constructors:**

- `eager` : `ViewApi.ImageLoading` (`packages/lakeport-core/Lakeport/Core/Element.lean:449`)
- `lazy` : `ViewApi.ImageLoading` (`packages/lakeport-core/Lakeport/Core/Element.lean:449`)

### `ViewApi.ImageDecoding` (inductive)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:452`

```lean
inductive ViewApi.ImageDecoding : Type
```

Browser/host image decoding hint (`auto`, `sync`, or `async`).

**Constructors:**

- `auto` : `ViewApi.ImageDecoding` (`packages/lakeport-core/Lakeport/Core/Element.lean:454`)
- `sync` : `ViewApi.ImageDecoding` (`packages/lakeport-core/Lakeport/Core/Element.lean:454`)
- `async` : `ViewApi.ImageDecoding` (`packages/lakeport-core/Lakeport/Core/Element.lean:454`)

### `ViewApi.SvgKind` (inductive)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:468`

```lean
inductive ViewApi.SvgKind : Type
```

Supported SVG element tags (`svg`, `path`, `circle`, `rect`, gradients, clip paths, etc.).

**Constructors:**

- `svg` : `ViewApi.SvgKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:470`)
- `path` : `ViewApi.SvgKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:470`)
- `circle` : `ViewApi.SvgKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:470`)
- `rect` : `ViewApi.SvgKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:470`)
- `line` : `ViewApi.SvgKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:470`)
- `polyline` : `ViewApi.SvgKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:470`)
- `polygon` : `ViewApi.SvgKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:470`)
- `ellipse` : `ViewApi.SvgKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:470`)
- `group` : `ViewApi.SvgKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:470`)
- `defs` : `ViewApi.SvgKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:471`)
- `linearGradient` : `ViewApi.SvgKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:471`)
- `radialGradient` : `ViewApi.SvgKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:471`)
- `clipPath` : `ViewApi.SvgKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:471`)
- `stop` : `ViewApi.SvgKind` (`packages/lakeport-core/Lakeport/Core/Element.lean:471`)

### `ViewApi.SvgAttribute` (inductive)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:474`

```lean
inductive ViewApi.SvgAttribute : Type
```

Typed SVG attribute keys serialized on `SvgProps`.

**Constructors:**

- `viewBox` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:476`)
- `d` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:476`)
- `cx` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:476`)
- `cy` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:476`)
- `r` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:476`)
- `x` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:476`)
- `y` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:476`)
- `width` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:476`)
- `height` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:476`)
- `rx` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:476`)
- `ry` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:476`)
- `x1` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:477`)
- `y1` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:477`)
- `x2` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:477`)
- `y2` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:477`)
- `points` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:477`)
- `fill` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:477`)
- `stroke` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:477`)
- `strokeWidth` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:477`)
- `strokeLinecap` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:478`)
- `strokeLinejoin` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:478`)
- `fillRule` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:478`)
- `clipRule` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:478`)
- `opacity` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:478`)
- `transform` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:478`)
- `fillOpacity` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:479`)
- `strokeOpacity` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:479`)
- `clipPath` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:479`)
- `id` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:479`)
- `offset` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:479`)
- `stopColor` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:479`)
- `stopOpacity` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:479`)
- `gradientUnits` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:480`)
- `gradientTransform` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:480`)
- `fx` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:480`)
- `fy` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:480`)
- `clipPathUnits` : `ViewApi.SvgAttribute` (`packages/lakeport-core/Lakeport/Core/Element.lean:480`)

### `ViewApi.NativeValue` (inductive)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:491`

```lean
inductive ViewApi.NativeValue : Type
```

Portable typed property value passed to a registered native view (`NativeViewProps`).

**Constructors:**

- `null` : `ViewApi.NativeValue` (`packages/lakeport-core/Lakeport/Core/Element.lean:493`)
- `boolean` : `Bool → ViewApi.NativeValue` (`packages/lakeport-core/Lakeport/Core/Element.lean:493`)
- `integer` : `Int → ViewApi.NativeValue` (`packages/lakeport-core/Lakeport/Core/Element.lean:493`)
- `string` : `String → ViewApi.NativeValue` (`packages/lakeport-core/Lakeport/Core/Element.lean:493`)
- `array` : `ViewApi.NativeArray → ViewApi.NativeValue` (`packages/lakeport-core/Lakeport/Core/Element.lean:494`)
- `object` : `ViewApi.NativeObject → ViewApi.NativeValue` (`packages/lakeport-core/Lakeport/Core/Element.lean:494`)

### `ViewApi.NativeArray` (inductive)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:496`

```lean
inductive ViewApi.NativeArray : Type
```

Linked list of `NativeValue` items representing a native-view array property.

**Constructors:**

- `nil` : `ViewApi.NativeArray` (`packages/lakeport-core/Lakeport/Core/Element.lean:498`)
- `cons` : `ViewApi.NativeValue → ViewApi.NativeArray → ViewApi.NativeArray` (`packages/lakeport-core/Lakeport/Core/Element.lean:498`)

### `ViewApi.NativeObject` (inductive)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:500`

```lean
inductive ViewApi.NativeObject : Type
```

Linked list of `(key, NativeValue)` entries representing a native-view object property.

**Constructors:**

- `nil` : `ViewApi.NativeObject` (`packages/lakeport-core/Lakeport/Core/Element.lean:502`)
- `cons` : `String → ViewApi.NativeValue → ViewApi.NativeObject → ViewApi.NativeObject` (`packages/lakeport-core/Lakeport/Core/Element.lean:502`)

### `ViewApi.AnimationEasing` (inductive)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:519`

```lean
inductive ViewApi.AnimationEasing : Type
```

Timing easing curve for FLIP layout transitions (`FlipProps`).

**Constructors:**

- `linear` : `ViewApi.AnimationEasing` (`packages/lakeport-core/Lakeport/Core/Element.lean:521`)
- `ease` : `ViewApi.AnimationEasing` (`packages/lakeport-core/Lakeport/Core/Element.lean:521`)
- `easeIn` : `ViewApi.AnimationEasing` (`packages/lakeport-core/Lakeport/Core/Element.lean:521`)
- `easeOut` : `ViewApi.AnimationEasing` (`packages/lakeport-core/Lakeport/Core/Element.lean:521`)
- `easeInOut` : `ViewApi.AnimationEasing` (`packages/lakeport-core/Lakeport/Core/Element.lean:521`)

### `ViewApi.ContainerTag` (inductive)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:531`

```lean
inductive ViewApi.ContainerTag : Type
```

Semantic HTML container element tags supported by `ElementContent.container` and `LakeportStyle.el`.

**Constructors:**

- `div` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:533`)
- `span` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:533`)
- `header` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:533`)
- `section` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:533`)
- `main` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:533`)
- `aside` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:533`)
- `footer` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:533`)
- `nav` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:533`)
- `h1` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:533`)
- `h2` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:533`)
- `h3` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:533`)
- `p` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:533`)
- `article` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:534`)
- `ul` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:534`)
- `ol` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:534`)
- `li` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:534`)
- `table` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:534`)
- `thead` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:534`)
- `tbody` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:534`)
- `tfoot` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:534`)
- `tr` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:534`)
- `th` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:534`)
- `td` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:534`)
- `h4` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:535`)
- `h5` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:535`)
- `h6` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:535`)
- `code` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:535`)
- `pre` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:535`)
- `fieldset` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:535`)
- `legend` : `ViewApi.ContainerTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:535`)

### `ViewApi.TextTag` (inductive)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:538`

```lean
inductive ViewApi.TextTag : Type
```

Semantic text element tags that collapse plain text content into a single leaf (`ElementContent.text`).

**Constructors:**

- `span` : `ViewApi.TextTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:540`)
- `h1` : `ViewApi.TextTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:540`)
- `h2` : `ViewApi.TextTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:540`)
- `h3` : `ViewApi.TextTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:540`)
- `p` : `ViewApi.TextTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:540`)
- `h4` : `ViewApi.TextTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:541`)
- `h5` : `ViewApi.TextTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:541`)
- `h6` : `ViewApi.TextTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:541`)
- `code` : `ViewApi.TextTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:541`)
- `pre` : `ViewApi.TextTag` (`packages/lakeport-core/Lakeport/Core/Element.lean:541`)

### `ViewApi.InputMode` (inductive)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:544`

```lean
inductive ViewApi.InputMode : Type
```

Text input line mode (`singleLine` `<input>` vs `multiline` `<textarea>`).

**Constructors:**

- `singleLine` : `ViewApi.InputMode` (`packages/lakeport-core/Lakeport/Core/Element.lean:546`)
- `multiline` : `ViewApi.InputMode` (`packages/lakeport-core/Lakeport/Core/Element.lean:546`)

### `ViewApi.InputType` (inductive)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:549`

```lean
inductive ViewApi.InputType : Type
```

HTML `<input type="...">` semantic control type.

**Constructors:**

- `text` : `ViewApi.InputType` (`packages/lakeport-core/Lakeport/Core/Element.lean:551`)
- `password` : `ViewApi.InputType` (`packages/lakeport-core/Lakeport/Core/Element.lean:551`)
- `email` : `ViewApi.InputType` (`packages/lakeport-core/Lakeport/Core/Element.lean:551`)
- `number` : `ViewApi.InputType` (`packages/lakeport-core/Lakeport/Core/Element.lean:551`)
- `search` : `ViewApi.InputType` (`packages/lakeport-core/Lakeport/Core/Element.lean:551`)
- `tel` : `ViewApi.InputType` (`packages/lakeport-core/Lakeport/Core/Element.lean:551`)
- `url` : `ViewApi.InputType` (`packages/lakeport-core/Lakeport/Core/Element.lean:551`)
- `date` : `ViewApi.InputType` (`packages/lakeport-core/Lakeport/Core/Element.lean:551`)
- `checkbox` : `ViewApi.InputType` (`packages/lakeport-core/Lakeport/Core/Element.lean:552`)
- `radio` : `ViewApi.InputType` (`packages/lakeport-core/Lakeport/Core/Element.lean:552`)
- `range` : `ViewApi.InputType` (`packages/lakeport-core/Lakeport/Core/Element.lean:552`)
- `file` : `ViewApi.InputType` (`packages/lakeport-core/Lakeport/Core/Element.lean:552`)

### `ViewApi.LinkTarget` (inductive)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:605`

```lean
inductive ViewApi.LinkTarget : Type
```

Target browsing context for an anchor link (`LinkProps.target`).

**Constructors:**

- `self` : `ViewApi.LinkTarget` (`packages/lakeport-core/Lakeport/Core/Element.lean:607`)
- `blank` : `ViewApi.LinkTarget` (`packages/lakeport-core/Lakeport/Core/Element.lean:607`)
- `parent` : `ViewApi.LinkTarget` (`packages/lakeport-core/Lakeport/Core/Element.lean:607`)
- `top` : `ViewApi.LinkTarget` (`packages/lakeport-core/Lakeport/Core/Element.lean:607`)

### `ViewApi.ValueWrite` (inductive)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:672`

```lean
inductive ViewApi.ValueWrite : Type
```

Reconciliation instruction for controlled input values (preserve host draft vs write explicit value).

**Constructors:**

- `preserve` : `ViewApi.ValueWrite` (`packages/lakeport-core/Lakeport/Core/Element.lean:674`)
- `write` : `String → ViewApi.ValueWrite` (`packages/lakeport-core/Lakeport/Core/Element.lean:674`)

### `ViewApi.ElementContent` (inductive)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:677`

```lean
inductive ViewApi.ElementContent : Type → Type
```

Semantic content is independent of CSS tag/class presentation and event subscription.

**Constructors:**

- `container` : `{F : Type} → ViewApi.ContainerTag → ViewApi.ElementContent F` (`packages/lakeport-core/Lakeport/Core/Element.lean:679`)
- `button` : `{F : Type} → ViewApi.ElementContent F` (`packages/lakeport-core/Lakeport/Core/Element.lean:679`)
- `input` : `{F : Type} → ViewApi.ElementInput F → ViewApi.ElementContent F` (`packages/lakeport-core/Lakeport/Core/Element.lean:680`)
- `text` : `{F : Type} → ViewApi.TextTag → String → ViewApi.ElementContent F` (`packages/lakeport-core/Lakeport/Core/Element.lean:681`)
- `image` : `{F : Type} → ViewApi.ImageProps → ViewApi.ElementContent F` (`packages/lakeport-core/Lakeport/Core/Element.lean:682`)
- `svg` : `{F : Type} → ViewApi.SvgProps → ViewApi.ElementContent F` (`packages/lakeport-core/Lakeport/Core/Element.lean:682`)
- `nativeView` : `{F : Type} → ViewApi.NativeViewProps → ViewApi.ElementContent F` (`packages/lakeport-core/Lakeport/Core/Element.lean:682`)
- `link` : `{F : Type} → ViewApi.LinkProps → ViewApi.ElementContent F` (`packages/lakeport-core/Lakeport/Core/Element.lean:683`)
- `select` : `{F : Type} → ViewApi.SelectProps → ViewApi.ElementContent F` (`packages/lakeport-core/Lakeport/Core/Element.lean:684`)
- `option` : `{F : Type} → ViewApi.OptionProps → ViewApi.ElementContent F` (`packages/lakeport-core/Lakeport/Core/Element.lean:685`)
- `optgroup` : `{F : Type} → ViewApi.OptGroupProps → ViewApi.ElementContent F` (`packages/lakeport-core/Lakeport/Core/Element.lean:686`)
- `label` : `{F : Type} → ViewApi.LabelProps → ViewApi.ElementContent F` (`packages/lakeport-core/Lakeport/Core/Element.lean:687`)
- `form` : `{F : Type} → ViewApi.FormProps → ViewApi.ElementContent F` (`packages/lakeport-core/Lakeport/Core/Element.lean:688`)
- `dialog` : `{F : Type} → ViewApi.DialogProps → ViewApi.ElementContent F` (`packages/lakeport-core/Lakeport/Core/Element.lean:689`)
- `hr` : `{F : Type} → ViewApi.ElementContent F` (`packages/lakeport-core/Lakeport/Core/Element.lean:690`)

### `ViewApi.MountKey` (inductive)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:797`

```lean
inductive ViewApi.MountKey : Type
```

Reconciliation host-control compatibility key; nodes with differing `MountKey` are remounted instead of patched in place.

**Constructors:**

- `container` : `ViewApi.ContainerTag → ViewApi.MountKey` (`packages/lakeport-core/Lakeport/Core/Element.lean:799`)
- `button` : `ViewApi.MountKey` (`packages/lakeport-core/Lakeport/Core/Element.lean:799`)
- `input` : `ViewApi.InputMode → ViewApi.MountKey` (`packages/lakeport-core/Lakeport/Core/Element.lean:799`)
- `image` : `ViewApi.MountKey` (`packages/lakeport-core/Lakeport/Core/Element.lean:800`)
- `svg` : `ViewApi.SvgKind → ViewApi.MountKey` (`packages/lakeport-core/Lakeport/Core/Element.lean:800`)
- `nativeView` : `String → ViewApi.MountKey` (`packages/lakeport-core/Lakeport/Core/Element.lean:800`)
- `text` : `ViewApi.TextTag → ViewApi.MountKey` (`packages/lakeport-core/Lakeport/Core/Element.lean:800`)
- `link` : `ViewApi.MountKey` (`packages/lakeport-core/Lakeport/Core/Element.lean:801`)
- `select` : `ViewApi.MountKey` (`packages/lakeport-core/Lakeport/Core/Element.lean:801`)
- `option` : `ViewApi.MountKey` (`packages/lakeport-core/Lakeport/Core/Element.lean:801`)
- `optgroup` : `ViewApi.MountKey` (`packages/lakeport-core/Lakeport/Core/Element.lean:801`)
- `label` : `ViewApi.MountKey` (`packages/lakeport-core/Lakeport/Core/Element.lean:801`)
- `form` : `ViewApi.MountKey` (`packages/lakeport-core/Lakeport/Core/Element.lean:801`)
- `dialog` : `ViewApi.MountKey` (`packages/lakeport-core/Lakeport/Core/Element.lean:801`)
- `hr` : `ViewApi.MountKey` (`packages/lakeport-core/Lakeport/Core/Element.lean:801`)

### `ViewApi.TagKind` (inductive)

- **Module:** `Lakeport.Core.Presentation`
- **Source:** `packages/lakeport-core/Lakeport/Core/Presentation.lean:29`

```lean
inductive ViewApi.TagKind : Type
```

Legacy flat wire tag kind (`0 .. 14`) used by `NodeStyle`.

**Constructors:**

- `div` : `ViewApi.TagKind` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:31`)
- `span` : `ViewApi.TagKind` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:31`)
- `header` : `ViewApi.TagKind` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:31`)
- `section` : `ViewApi.TagKind` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:31`)
- `main` : `ViewApi.TagKind` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:31`)
- `aside` : `ViewApi.TagKind` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:31`)
- `footer` : `ViewApi.TagKind` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:31`)
- `nav` : `ViewApi.TagKind` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:31`)
- `h1` : `ViewApi.TagKind` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:32`)
- `h2` : `ViewApi.TagKind` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:32`)
- `h3` : `ViewApi.TagKind` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:32`)
- `p` : `ViewApi.TagKind` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:32`)
- `button` : `ViewApi.TagKind` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:32`)
- `input` : `ViewApi.TagKind` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:32`)
- `textarea` : `ViewApi.TagKind` (`packages/lakeport-core/Lakeport/Core/Presentation.lean:32`)

### `ViewApi.focus` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:229`

```lean
def ViewApi.focus : String → ViewApi.FocusCommand
```

Construct a `FocusCommand.focus` targeting the element with `a11y.id = targetId`.

### `ViewApi.blur` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:231`

```lean
def ViewApi.blur : String → ViewApi.FocusCommand
```

Construct a `FocusCommand.blur` targeting the element with `a11y.id = targetId`.

### `ViewApi.useFocus` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:369`

```lean
def ViewApi.useFocus : ViewApi.FocusState → String → optParam Bool false → ViewApi.FocusHandle
```

Derive a `FocusHandle` (`isFocused`, `isFocusVisible`, `tabIndex`, `focusCmd`, `blurCmd`) for `id`.

### `ViewApi.ElementEventData` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:350`

```lean
def ViewApi.ElementEventData : ViewApi.ElementEventKind → Type
```

The payload type follows its subscription kind, rather than an untyped string dictionary.

<details>
<summary>Proofs / Theorems in `ViewApi` (1)</summary>

- **`ViewApi.useFocus_disabled_never_focused`** (proof, `packages/lakeport-core/Lakeport/Core/A11y.lean:379`)
  ```lean
  theorem ViewApi.useFocus_disabled_never_focused : ∀ (state : ViewApi.FocusState) (id : String), (ViewApi.useFocus state id true).isFocused = false ∧ (ViewApi.useFocus state id true).tabIndex = -1
  ```

</details>

## Namespace `ViewApi.A11yProps`

### `ViewApi.A11yProps.isEmpty` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:255`

```lean
def ViewApi.A11yProps.isEmpty : ViewApi.A11yProps → Bool
```

True iff no accessibility fields are set on `a`.

### `ViewApi.A11yProps.merge` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:259`

```lean
def ViewApi.A11yProps.merge : ViewApi.A11yProps → ViewApi.A11yProps → ViewApi.A11yProps
```

Merge two `A11yProps` records; fields explicitly set in `override` win.

## Namespace `ViewApi.AnimationEasing`

<details>
<summary>Proofs / Theorems in `ViewApi.AnimationEasing` (1)</summary>

- **`ViewApi.AnimationEasing.ofNat_ctorIdx`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:1`)
  ```lean
  theorem ViewApi.AnimationEasing.ofNat_ctorIdx : ∀ (x : ViewApi.AnimationEasing), ViewApi.AnimationEasing.ofNat x.ctorIdx = x
  ```

</details>

## Namespace `ViewApi.AriaCurrent`

### `ViewApi.AriaCurrent.toNat` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:160`

```lean
def ViewApi.AriaCurrent.toNat : ViewApi.AriaCurrent → Nat
```

Wire numeric code (`0 .. 6`) for `AriaCurrent`.

### `ViewApi.AriaCurrent.fromNat?` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:165`

```lean
def ViewApi.AriaCurrent.fromNat? : Nat → Option ViewApi.AriaCurrent
```

Decode a wire numeric code (`0 .. 6`) into `AriaCurrent`.

### `ViewApi.AriaCurrent.toString` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:174`

```lean
def ViewApi.AriaCurrent.toString : ViewApi.AriaCurrent → String
```

Format an `AriaCurrent` value as its ARIA attribute string.

### `ViewApi.AriaCurrent.fromString?` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:179`

```lean
def ViewApi.AriaCurrent.fromString? : String → Option ViewApi.AriaCurrent
```

Parse an `aria-current` attribute string into `AriaCurrent`.

<details>
<summary>Proofs / Theorems in `ViewApi.AriaCurrent` (3)</summary>

- **`ViewApi.AriaCurrent.ofNat_ctorIdx`** (proof, `packages/lakeport-core/Lakeport/Core/A11y.lean:1`)
  ```lean
  theorem ViewApi.AriaCurrent.ofNat_ctorIdx : ∀ (x : ViewApi.AriaCurrent), ViewApi.AriaCurrent.ofNat x.ctorIdx = x
  ```
- **`ViewApi.AriaCurrent.fromNat?_toNat`** (proof, `packages/lakeport-core/Lakeport/Core/A11y.lean:170`)
  ```lean
  theorem ViewApi.AriaCurrent.fromNat?_toNat : ∀ (v : ViewApi.AriaCurrent), ViewApi.AriaCurrent.fromNat? v.toNat = some v
  ```
- **`ViewApi.AriaCurrent.fromString?_toString`** (proof, `packages/lakeport-core/Lakeport/Core/A11y.lean:185`)
  ```lean
  theorem ViewApi.AriaCurrent.fromString?_toString : ∀ (v : ViewApi.AriaCurrent), ViewApi.AriaCurrent.fromString? v.toString = some v
  ```

</details>

## Namespace `ViewApi.AriaLive`

### `ViewApi.AriaLive.toNat` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:132`

```lean
def ViewApi.AriaLive.toNat : ViewApi.AriaLive → Nat
```

Wire numeric code (`0 = off`, `1 = polite`, `2 = assertive`) for `AriaLive`.

### `ViewApi.AriaLive.fromNat?` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:136`

```lean
def ViewApi.AriaLive.fromNat? : Nat → Option ViewApi.AriaLive
```

Decode a wire numeric code into `AriaLive`.

### `ViewApi.AriaLive.toString` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:143`

```lean
def ViewApi.AriaLive.toString : ViewApi.AriaLive → String
```

Format an `AriaLive` value as `"off"`, `"polite"`, or `"assertive"`.

### `ViewApi.AriaLive.fromString?` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:147`

```lean
def ViewApi.AriaLive.fromString? : String → Option ViewApi.AriaLive
```

Parse `"off"`, `"polite"`, or `"assertive"` into `AriaLive`.

<details>
<summary>Proofs / Theorems in `ViewApi.AriaLive` (3)</summary>

- **`ViewApi.AriaLive.ofNat_ctorIdx`** (proof, `packages/lakeport-core/Lakeport/Core/A11y.lean:1`)
  ```lean
  theorem ViewApi.AriaLive.ofNat_ctorIdx : ∀ (x : ViewApi.AriaLive), ViewApi.AriaLive.ofNat x.ctorIdx = x
  ```
- **`ViewApi.AriaLive.fromNat?_toNat`** (proof, `packages/lakeport-core/Lakeport/Core/A11y.lean:140`)
  ```lean
  theorem ViewApi.AriaLive.fromNat?_toNat : ∀ (v : ViewApi.AriaLive), ViewApi.AriaLive.fromNat? v.toNat = some v
  ```
- **`ViewApi.AriaLive.fromString?_toString`** (proof, `packages/lakeport-core/Lakeport/Core/A11y.lean:151`)
  ```lean
  theorem ViewApi.AriaLive.fromString?_toString : ∀ (v : ViewApi.AriaLive), ViewApi.AriaLive.fromString? v.toString = some v
  ```

</details>

## Namespace `ViewApi.AriaRole`

### `ViewApi.AriaRole.toNat` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:22`

```lean
def ViewApi.AriaRole.toNat : ViewApi.AriaRole → Nat
```

Wire numeric code (`0 .. 66`) for `AriaRole`.

### `ViewApi.AriaRole.fromNat?` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:42`

```lean
def ViewApi.AriaRole.fromNat? : Nat → Option ViewApi.AriaRole
```

Decode a wire numeric code (`0 .. 66`) into an `AriaRole`.

### `ViewApi.AriaRole.toString` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:71`

```lean
def ViewApi.AriaRole.toString : ViewApi.AriaRole → String
```

Format an `AriaRole` as its WAI-ARIA string name (e.g. `"button"`, `"dialog"`).

### `ViewApi.AriaRole.fromString?` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:95`

```lean
def ViewApi.AriaRole.fromString? : String → Option ViewApi.AriaRole
```

Parse a WAI-ARIA role string into an `AriaRole`.

<details>
<summary>Proofs / Theorems in `ViewApi.AriaRole` (4)</summary>

- **`ViewApi.AriaRole.ofNat_ctorIdx`** (proof, `packages/lakeport-core/Lakeport/Core/A11y.lean:1`)
  ```lean
  theorem ViewApi.AriaRole.ofNat_ctorIdx : ∀ (x : ViewApi.AriaRole), ViewApi.AriaRole.ofNat x.ctorIdx = x
  ```
- **`ViewApi.AriaRole.fromNat?_toNat`** (proof, `packages/lakeport-core/Lakeport/Core/A11y.lean:63`)
  ```lean
  theorem ViewApi.AriaRole.fromNat?_toNat : ∀ (r : ViewApi.AriaRole), ViewApi.AriaRole.fromNat? r.toNat = some r
  ```
- **`ViewApi.AriaRole.toNat_fromNat?`** (proof, `packages/lakeport-core/Lakeport/Core/A11y.lean:66`)
  ```lean
  theorem ViewApi.AriaRole.toNat_fromNat? : ∀ {n : Nat} {r : ViewApi.AriaRole}, ViewApi.AriaRole.fromNat? n = some r → r.toNat = n
  ```
- **`ViewApi.AriaRole.fromString?_toString`** (proof, `packages/lakeport-core/Lakeport/Core/A11y.lean:123`)
  ```lean
  theorem ViewApi.AriaRole.fromString?_toString : ∀ (r : ViewApi.AriaRole), ViewApi.AriaRole.fromString? r.toString = some r
  ```

</details>

## Namespace `ViewApi.AriaTriState`

### `ViewApi.AriaTriState.ofBool` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:194`

```lean
def ViewApi.AriaTriState.ofBool : Bool → ViewApi.AriaTriState
```

Convert a `Bool` into `AriaTriState.false` or `AriaTriState.true`.

### `ViewApi.AriaTriState.toNat` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:199`

```lean
def ViewApi.AriaTriState.toNat : ViewApi.AriaTriState → Nat
```

Wire numeric code (`0 = false`, `1 = true`, `2 = mixed`) for `AriaTriState`.

### `ViewApi.AriaTriState.fromNat?` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:203`

```lean
def ViewApi.AriaTriState.fromNat? : Nat → Option ViewApi.AriaTriState
```

Decode a wire numeric code (`0 .. 2`) into `AriaTriState`.

### `ViewApi.AriaTriState.toString` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:211`

```lean
def ViewApi.AriaTriState.toString : ViewApi.AriaTriState → String
```

Format an `AriaTriState` value as `"false"`, `"true"`, or `"mixed"`.

### `ViewApi.AriaTriState.fromString?` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:215`

```lean
def ViewApi.AriaTriState.fromString? : String → Option ViewApi.AriaTriState
```

Parse `"false"`, `"true"`, or `"mixed"` into `AriaTriState`.

<details>
<summary>Proofs / Theorems in `ViewApi.AriaTriState` (3)</summary>

- **`ViewApi.AriaTriState.ofNat_ctorIdx`** (proof, `packages/lakeport-core/Lakeport/Core/A11y.lean:1`)
  ```lean
  theorem ViewApi.AriaTriState.ofNat_ctorIdx : ∀ (x : ViewApi.AriaTriState), ViewApi.AriaTriState.ofNat x.ctorIdx = x
  ```
- **`ViewApi.AriaTriState.fromNat?_toNat`** (proof, `packages/lakeport-core/Lakeport/Core/A11y.lean:207`)
  ```lean
  theorem ViewApi.AriaTriState.fromNat?_toNat : ∀ (v : ViewApi.AriaTriState), ViewApi.AriaTriState.fromNat? v.toNat = some v
  ```
- **`ViewApi.AriaTriState.fromString?_toString`** (proof, `packages/lakeport-core/Lakeport/Core/A11y.lean:219`)
  ```lean
  theorem ViewApi.AriaTriState.fromString?_toString : ∀ (v : ViewApi.AriaTriState), ViewApi.AriaTriState.fromString? v.toString = some v
  ```

</details>

## Namespace `ViewApi.BeforeInputDelta`

### `ViewApi.BeforeInputDelta.applyText` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:183`

```lean
def ViewApi.BeforeInputDelta.applyText : String → ViewApi.BeforeInputDelta → String
```

Pure text application of a `BeforeInputDelta` onto `current` (codepoint-indexed).

## Namespace `ViewApi.BeforeInputKind`

<details>
<summary>Proofs / Theorems in `ViewApi.BeforeInputKind` (1)</summary>

- **`ViewApi.BeforeInputKind.ofNat_ctorIdx`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:1`)
  ```lean
  theorem ViewApi.BeforeInputKind.ofNat_ctorIdx : ∀ (x : ViewApi.BeforeInputKind), ViewApi.BeforeInputKind.ofNat x.ctorIdx = x
  ```

</details>

## Namespace `ViewApi.CheckedChildren.mk`

<details>
<summary>Proofs / Theorems in `ViewApi.CheckedChildren.mk` (1)</summary>

- **`ViewApi.CheckedChildren.mk.congr_simp`** (proof, `packages/lakeport-style/LakeportStyle/StyledView/KeyDedup.lean:1`)
  ```lean
  theorem ViewApi.CheckedChildren.mk.congr_simp : ∀ {E F : Type} (children children_1 : List (ViewApi.ChildAddress × ViewApi.CheckedView E F)) (e_children : children = children_1) (unique : (List.map Prod.fst children).Nodup), { children := children, unique := unique } = { children := children_1, unique := ⋯ }
  ```

</details>

## Namespace `ViewApi.ContainerTag`

<details>
<summary>Proofs / Theorems in `ViewApi.ContainerTag` (1)</summary>

- **`ViewApi.ContainerTag.ofNat_ctorIdx`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:1`)
  ```lean
  theorem ViewApi.ContainerTag.ofNat_ctorIdx : ∀ (x : ViewApi.ContainerTag), ViewApi.ContainerTag.ofNat x.ctorIdx = x
  ```

</details>

## Namespace `ViewApi.ElementBindings`

### `ViewApi.ElementBindings.ofList` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:416`

```lean
def ViewApi.ElementBindings.ofList : {E : Type} →
  (values : List (ViewApi.ElementBinding E)) →
    autoParam (List.map (fun x ↦ x.kind) values).Nodup ViewApi.ElementBindings.ofList._auto_1 →
      ViewApi.ElementBindings E
```

Construct an `ElementBindings` set from a list of bindings with statically checked distinct event kinds.

### `ViewApi.ElementBindings.check` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:420`

```lean
def ViewApi.ElementBindings.check : {E : Type} → List (ViewApi.ElementBinding E) → Option (ViewApi.ElementBindings E)
```

Dynamically validate that `values` has no duplicate `ElementEventKind` entries.

### `ViewApi.ElementBindings.map` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:428`

```lean
def ViewApi.ElementBindings.map : {E : Type} → {α : Type u_1} → (ViewApi.ElementBinding E → α) → ViewApi.ElementBindings E → List α
```

Map a function over each `ElementBinding` in `bindings`.

### `ViewApi.ElementBindings.find?` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:431`

```lean
def ViewApi.ElementBindings.find? : {E : Type} →
  ViewApi.ElementBindings E → (ViewApi.ElementBinding E → Bool) → Option (ViewApi.ElementBinding E)
```

Find the first `ElementBinding` satisfying `pred`.

### `ViewApi.ElementBindings.mapHandlers` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:435`

```lean
def ViewApi.ElementBindings.mapHandlers : {E E' : Type} → (E → E') → ViewApi.ElementBindings E → ViewApi.ElementBindings E'
```

Map event handler values via `f`, preserving event kind uniqueness.

## Namespace `ViewApi.ElementBindings.mk`

<details>
<summary>Proofs / Theorems in `ViewApi.ElementBindings.mk` (1)</summary>

- **`ViewApi.ElementBindings.mk.congr_simp`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:1`)
  ```lean
  theorem ViewApi.ElementBindings.mk.congr_simp : ∀ {E : Type} (values values_1 : List (ViewApi.ElementBinding E)) (e_values : values = values_1) (unique : (List.map (fun x ↦ x.kind) values).Nodup), { values := values, unique := unique } = { values := values_1, unique := ⋯ }
  ```

</details>

## Namespace `ViewApi.ElementContent`

### `ViewApi.ElementContent.allowsChildren` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:713`

```lean
def ViewApi.ElementContent.allowsChildren : {F : Type} → ViewApi.ElementContent F → Bool
```

Inputs, images, atomic text, and horizontal rules are leaves; every other element supports ordinary children.

### `ViewApi.ElementContent.map` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:718`

```lean
def ViewApi.ElementContent.map : {F F' : Type} → (F → F') → ViewApi.ElementContent F → ViewApi.ElementContent F'
```

Map input field identifiers inside an `ElementContent`.

### `ViewApi.ElementContent.mountKey` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:804`

```lean
def ViewApi.ElementContent.mountKey : {F : Type} → ViewApi.ElementContent F → ViewApi.MountKey
```

Derive the host reconciliation `MountKey` for an `ElementContent`.

<details>
<summary>Proofs / Theorems in `ViewApi.ElementContent` (4)</summary>

- **`ViewApi.ElementContent.map_allowsChildren`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:736`)
  ```lean
  theorem ViewApi.ElementContent.map_allowsChildren : ∀ {F F' : Type} (field : F → F') (p : ViewApi.ElementContent F), (ViewApi.ElementContent.map field p).allowsChildren = p.allowsChildren
  ```
- **`ViewApi.ElementContent.map_id`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:764`)
  ```lean
  theorem ViewApi.ElementContent.map_id : ∀ {F : Type} (p : ViewApi.ElementContent F), ViewApi.ElementContent.map id p = p
  ```
- **`ViewApi.ElementContent.map_comp`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:766`)
  ```lean
  theorem ViewApi.ElementContent.map_comp : ∀ {F F' F'' : Type} (p : ViewApi.ElementContent F) (f : F → F') (g : F' → F''), ViewApi.ElementContent.map g (ViewApi.ElementContent.map f p) = ViewApi.ElementContent.map (g ∘ f) p
  ```
- **`ViewApi.ElementContent.map_mountKey`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:826`)
  ```lean
  theorem ViewApi.ElementContent.map_mountKey : ∀ {F F' : Type} (p : ViewApi.ElementContent F) (f : F → F'), (ViewApi.ElementContent.map f p).mountKey = p.mountKey
  ```

</details>

## Namespace `ViewApi.ElementEvent`

### `ViewApi.ElementEvent.asSigma` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:385`

```lean
def ViewApi.ElementEvent.asSigma : ViewApi.ElementEvent → (kind : ViewApi.ElementEventKind) × ViewApi.ElementEventData kind
```

Project an `ElementEvent` to a dependent sigma pair `(kind : ElementEventKind) × ElementEventData kind`.

## Namespace `ViewApi.ElementEventKind`

<details>
<summary>Proofs / Theorems in `ViewApi.ElementEventKind` (1)</summary>

- **`ViewApi.ElementEventKind.ofNat_ctorIdx`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:1`)
  ```lean
  theorem ViewApi.ElementEventKind.ofNat_ctorIdx : ∀ (x : ViewApi.ElementEventKind), ViewApi.ElementEventKind.ofNat x.ctorIdx = x
  ```

</details>

## Namespace `ViewApi.ElementProps`

### `ViewApi.ElementProps.map` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:739`

```lean
def ViewApi.ElementProps.map : {E E' F F' : Type} → (E → E') → (F → F') → ViewApi.ElementProps E F → ViewApi.ElementProps E' F'
```

Map event handlers and input field identifiers across an `ElementProps`.

### `ViewApi.ElementProps.valid` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:746`

```lean
def ViewApi.ElementProps.valid : {E F : Type} → ViewApi.ElementProps E F → Bool
```

Structural validity predicate for `ElementProps` (always `true` for well-typed values).

### `ViewApi.ElementProps.input?` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:822`

```lean
def ViewApi.ElementProps.input? : {E F : Type} → ViewApi.ElementProps E F → Option (ViewApi.ElementInput F)
```

Extract `ElementInput F` when `p.content` is `.input`, otherwise `none`.

<details>
<summary>Proofs / Theorems in `ViewApi.ElementProps` (18)</summary>

- **`ViewApi.ElementProps.valid_eq_true`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:749`)
  ```lean
  theorem ViewApi.ElementProps.valid_eq_true : ∀ {E F : Type} (p : ViewApi.ElementProps E F), p.valid = true
  ```
- **`ViewApi.ElementProps.map_valid`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:751`)
  ```lean
  theorem ViewApi.ElementProps.map_valid : ∀ {E E' F F' : Type} (event : E → E') (field : F → F') (p : ViewApi.ElementProps E F), (ViewApi.ElementProps.map event field p).valid = p.valid
  ```
- **`ViewApi.ElementProps.map_enabled`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:755`)
  ```lean
  theorem ViewApi.ElementProps.map_enabled : ∀ {E E' F F' : Type} (event : E → E') (field : F → F') (p : ViewApi.ElementProps E F), (ViewApi.ElementProps.map event field p).enabled = p.enabled
  ```
- **`ViewApi.ElementProps.map_router`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:758`)
  ```lean
  theorem ViewApi.ElementProps.map_router : ∀ {E E' F F' : Type} (event : E → E') (field : F → F') (p : ViewApi.ElementProps E F), (ViewApi.ElementProps.map event field p).router = p.router
  ```
- **`ViewApi.ElementProps.map_flip`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:761`)
  ```lean
  theorem ViewApi.ElementProps.map_flip : ∀ {E E' F F' : Type} (event : E → E') (field : F → F') (p : ViewApi.ElementProps E F), (ViewApi.ElementProps.map event field p).flip = p.flip
  ```
- **`ViewApi.ElementProps.map_presentation`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:768`)
  ```lean
  theorem ViewApi.ElementProps.map_presentation : ∀ {E E' F F' : Type} (e : E → E') (f : F → F') (p : ViewApi.ElementProps E F), (ViewApi.ElementProps.map e f p).presentation = p.presentation
  ```
- **`ViewApi.ElementProps.map_draggable`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:770`)
  ```lean
  theorem ViewApi.ElementProps.map_draggable : ∀ {E E' F F' : Type} (e : E → E') (f : F → F') (p : ViewApi.ElementProps E F), (ViewApi.ElementProps.map e f p).draggable = p.draggable
  ```
- **`ViewApi.ElementProps.map_dropZone`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:772`)
  ```lean
  theorem ViewApi.ElementProps.map_dropZone : ∀ {E E' F F' : Type} (e : E → E') (f : F → F') (p : ViewApi.ElementProps E F), (ViewApi.ElementProps.map e f p).dropZone = p.dropZone
  ```
- **`ViewApi.ElementProps.map_label`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:774`)
  ```lean
  theorem ViewApi.ElementProps.map_label : ∀ {E E' F F' : Type} (e : E → E') (f : F → F') (p : ViewApi.ElementProps E F), (ViewApi.ElementProps.map e f p).label = p.label
  ```
- **`ViewApi.ElementProps.map_a11y`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:776`)
  ```lean
  theorem ViewApi.ElementProps.map_a11y : ∀ {E E' F F' : Type} (e : E → E') (f : F → F') (p : ViewApi.ElementProps E F), (ViewApi.ElementProps.map e f p).a11y = p.a11y
  ```
- **`ViewApi.ElementProps.map_eventPolicies`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:778`)
  ```lean
  theorem ViewApi.ElementProps.map_eventPolicies : ∀ {E E' F F' : Type} (e : E → E') (f : F → F') (p : ViewApi.ElementProps E F), (ViewApi.ElementProps.map e f p).eventPolicies = p.eventPolicies
  ```
- **`ViewApi.ElementProps.map_nodeRef`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:780`)
  ```lean
  theorem ViewApi.ElementProps.map_nodeRef : ∀ {E E' F F' : Type} (e : E → E') (f : F → F') (p : ViewApi.ElementProps E F), (ViewApi.ElementProps.map e f p).nodeRef = p.nodeRef
  ```
- **`ViewApi.ElementProps.map_lifecycle`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:782`)
  ```lean
  theorem ViewApi.ElementProps.map_lifecycle : ∀ {E E' F F' : Type} (e : E → E') (f : F → F') (p : ViewApi.ElementProps E F), (ViewApi.ElementProps.map e f p).lifecycle = p.lifecycle
  ```
- **`ViewApi.ElementProps.input?_input`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:828`)
  ```lean
  theorem ViewApi.ElementProps.input?_input : ∀ {E F : Type} (p : ViewApi.ElementProps E F) (i : ViewApi.ElementInput F), p.content = ViewApi.ElementContent.input i → p.input? = some i
  ```
- **`ViewApi.ElementProps.map_input`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:830`)
  ```lean
  theorem ViewApi.ElementProps.map_input : ∀ {E F E' F' : Type} (p : ViewApi.ElementProps E F) (i : ViewApi.ElementInput F), p.content = ViewApi.ElementContent.input i → ∀ (e : E → E') (f : F → F'), (ViewApi.ElementProps.map e f p).input? = some { value := i.value, field := f i.field, error := i.error, placeholder := i.placeholder, mode := i.mode, inputType := i.inputType, checked := i.checked, indeterminate := i.indeterminate, min := i.min, max := i.max, step := i.step, required := i.required, readOnly := i.readOnly, autoComplete := i.autoComplete, name := i.name, form := i.form, selectionStart := i.selectionStart, selectionEnd := i.selectionEnd, selectionDirection := i.selectionDirection, setSelectionRange := i.setSelectionRange, composition := i.composition, historyEnabled := i.historyEnabled }
  ```
- **`ViewApi.ElementProps.input?_eq_some_iff`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:835`)
  ```lean
  theorem ViewApi.ElementProps.input?_eq_some_iff : ∀ {E F : Type} (p : ViewApi.ElementProps E F) (i : ViewApi.ElementInput F), p.input? = some i ↔ p.content = ViewApi.ElementContent.input i
  ```
- **`ViewApi.ElementProps.presentation_mountKey`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:839`)
  ```lean
  theorem ViewApi.ElementProps.presentation_mountKey : ∀ {E F : Type} (p : ViewApi.ElementProps E F) (presentation : ViewApi.Presentation) (draggable : Option ViewApi.DragSourceId) (dropZone : Option ViewApi.DropZoneId), { content := p.content, label := p.label, enabled := p.enabled, bindings := p.bindings, router := p.router, flip := p.flip, presentation := presentation, draggable := draggable, dropZone := dropZone, a11y := p.a11y, eventPolicies := p.eventPolicies, nodeRef := p.nodeRef, lifecycle := p.lifecycle }.content.mountKey = p.content.mountKey
  ```
- **`ViewApi.ElementProps.a11y_mountKey`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:843`)
  ```lean
  theorem ViewApi.ElementProps.a11y_mountKey : ∀ {E F : Type} (p : ViewApi.ElementProps E F) (a11y : ViewApi.A11yProps), { content := p.content, label := p.label, enabled := p.enabled, bindings := p.bindings, router := p.router, flip := p.flip, presentation := p.presentation, draggable := p.draggable, dropZone := p.dropZone, a11y := a11y, eventPolicies := p.eventPolicies, nodeRef := p.nodeRef, lifecycle := p.lifecycle }.content.mountKey = p.content.mountKey
  ```

</details>

## Namespace `ViewApi.EventPhase`

<details>
<summary>Proofs / Theorems in `ViewApi.EventPhase` (1)</summary>

- **`ViewApi.EventPhase.ofNat_ctorIdx`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:1`)
  ```lean
  theorem ViewApi.EventPhase.ofNat_ctorIdx : ∀ (x : ViewApi.EventPhase), ViewApi.EventPhase.ofNat x.ctorIdx = x
  ```

</details>

## Namespace `ViewApi.EventPropagationPolicy`

### `ViewApi.EventPropagationPolicy.apply` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:316`

```lean
def ViewApi.EventPropagationPolicy.apply : ViewApi.EventPropagationPolicy → ViewApi.EventDispatchMeta → ViewApi.EventDispatchMeta
```

Apply a declarative propagation policy to dispatch metadata.

<details>
<summary>Proofs / Theorems in `ViewApi.EventPropagationPolicy` (3)</summary>

- **`ViewApi.EventPropagationPolicy.apply_idempotent`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:323`)
  ```lean
  theorem ViewApi.EventPropagationPolicy.apply_idempotent : ∀ (pol : ViewApi.EventPropagationPolicy) (m : ViewApi.EventDispatchMeta), pol.apply (pol.apply m) = pol.apply m
  ```
- **`ViewApi.EventPropagationPolicy.apply_stopPropagation`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:327`)
  ```lean
  theorem ViewApi.EventPropagationPolicy.apply_stopPropagation : ∀ (pol : ViewApi.EventPropagationPolicy) (m : ViewApi.EventDispatchMeta), pol.stopPropagation = true → (pol.apply m).propagationStopped = true
  ```
- **`ViewApi.EventPropagationPolicy.apply_preventDefault_active`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:332`)
  ```lean
  theorem ViewApi.EventPropagationPolicy.apply_preventDefault_active : ∀ (pol : ViewApi.EventPropagationPolicy) (m : ViewApi.EventDispatchMeta), pol.preventDefault = true → pol.passive = false → (pol.apply m).defaultPrevented = true
  ```

</details>

## Namespace `ViewApi.FocusModality`

<details>
<summary>Proofs / Theorems in `ViewApi.FocusModality` (1)</summary>

- **`ViewApi.FocusModality.ofNat_ctorIdx`** (proof, `packages/lakeport-core/Lakeport/Core/A11y.lean:1`)
  ```lean
  theorem ViewApi.FocusModality.ofNat_ctorIdx : ∀ (x : ViewApi.FocusModality), ViewApi.FocusModality.ofNat x.ctorIdx = x
  ```

</details>

## Namespace `ViewApi.FocusState`

### `ViewApi.FocusState.step` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:314`

```lean
def ViewApi.FocusState.step : ViewApi.FocusState → ViewApi.FocusEvent → ViewApi.FocusState
```

Transition function for keyboard focus-visible tracking and programmatic focus commands.

<details>
<summary>Proofs / Theorems in `ViewApi.FocusState` (3)</summary>

- **`ViewApi.FocusState.keyboard_focus_is_visible`** (proof, `packages/lakeport-core/Lakeport/Core/A11y.lean:344`)
  ```lean
  theorem ViewApi.FocusState.keyboard_focus_is_visible : ∀ (state : ViewApi.FocusState) (id : String), ((state.step ViewApi.FocusEvent.onKeyDown).step (ViewApi.FocusEvent.onFocus id)).focusVisible = true
  ```
- **`ViewApi.FocusState.pointer_focus_not_visible`** (proof, `packages/lakeport-core/Lakeport/Core/A11y.lean:348`)
  ```lean
  theorem ViewApi.FocusState.pointer_focus_not_visible : ∀ (state : ViewApi.FocusState) (id : String), ((state.step ViewApi.FocusEvent.onPointerDown).step (ViewApi.FocusEvent.onFocus id)).focusVisible = false
  ```
- **`ViewApi.FocusState.blur_other_preserves_focus`** (proof, `packages/lakeport-core/Lakeport/Core/A11y.lean:352`)
  ```lean
  theorem ViewApi.FocusState.blur_other_preserves_focus : ∀ (state : ViewApi.FocusState) (a b : String), state.focusedId = some a → a ≠ b → (state.step (ViewApi.FocusEvent.onBlur b)).focusedId = some a
  ```

</details>

## Namespace `ViewApi.FocusTrap`

### `ViewApi.FocusTrap.activate` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:397`

```lean
def ViewApi.FocusTrap.activate : List String → optParam (Option String) none → ViewApi.FocusTrap × Option ViewApi.FocusCommand
```

Activate a `FocusTrap` over `itemIds`, returning the trap and an initial `FocusCommand` for the first item.

### `ViewApi.FocusTrap.deactivate` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:405`

```lean
def ViewApi.FocusTrap.deactivate : ViewApi.FocusTrap → ViewApi.FocusTrap × Option ViewApi.FocusCommand
```

Deactivate `trap` and return a `FocusCommand` restoring focus to `restoreFocusId` if configured.

### `ViewApi.FocusTrap.stepIndex` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:413`

```lean
def ViewApi.FocusTrap.stepIndex : ViewApi.FocusTrap → Bool → Option Nat
```

Compute the next or previous wrapped index inside an active `FocusTrap`.

### `ViewApi.FocusTrap.handleTab` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:427`

```lean
def ViewApi.FocusTrap.handleTab : ViewApi.FocusTrap → Bool → ViewApi.FocusTrap × Option ViewApi.FocusCommand
```

Advance `trap` on Tab (`shift = false`) or Shift-Tab (`shift = true`), returning the next `FocusCommand`.

### `ViewApi.FocusTrap.next` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:436`

```lean
def ViewApi.FocusTrap.next : ViewApi.FocusTrap → ViewApi.FocusTrap × Option ViewApi.FocusCommand
```

Move focus forward to the next item in `trap` (wrapping at the end).

### `ViewApi.FocusTrap.prev` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:438`

```lean
def ViewApi.FocusTrap.prev : ViewApi.FocusTrap → ViewApi.FocusTrap × Option ViewApi.FocusCommand
```

Move focus backward to the previous item in `trap` (wrapping at the start).

<details>
<summary>Proofs / Theorems in `ViewApi.FocusTrap` (2)</summary>

- **`ViewApi.FocusTrap.deactivate_restores`** (proof, `packages/lakeport-core/Lakeport/Core/A11y.lean:441`)
  ```lean
  theorem ViewApi.FocusTrap.deactivate_restores : ∀ (trap : ViewApi.FocusTrap) (id : String), trap.restoreFocusId = some id → trap.deactivate.snd = some (ViewApi.FocusCommand.focus id)
  ```
- **`ViewApi.FocusTrap.stepIndex_lt`** (proof, `packages/lakeport-core/Lakeport/Core/A11y.lean:446`)
  ```lean
  theorem ViewApi.FocusTrap.stepIndex_lt : ∀ (trap : ViewApi.FocusTrap) (backward : Bool) (idx : Nat), trap.stepIndex backward = some idx → idx < trap.itemIds.length
  ```

</details>

## Namespace `ViewApi.ImageDecoding`

<details>
<summary>Proofs / Theorems in `ViewApi.ImageDecoding` (1)</summary>

- **`ViewApi.ImageDecoding.ofNat_ctorIdx`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:1`)
  ```lean
  theorem ViewApi.ImageDecoding.ofNat_ctorIdx : ∀ (x : ViewApi.ImageDecoding), ViewApi.ImageDecoding.ofNat x.ctorIdx = x
  ```

</details>

## Namespace `ViewApi.ImageFit`

<details>
<summary>Proofs / Theorems in `ViewApi.ImageFit` (1)</summary>

- **`ViewApi.ImageFit.ofNat_ctorIdx`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:1`)
  ```lean
  theorem ViewApi.ImageFit.ofNat_ctorIdx : ∀ (x : ViewApi.ImageFit), ViewApi.ImageFit.ofNat x.ctorIdx = x
  ```

</details>

## Namespace `ViewApi.ImageLoading`

<details>
<summary>Proofs / Theorems in `ViewApi.ImageLoading` (1)</summary>

- **`ViewApi.ImageLoading.ofNat_ctorIdx`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:1`)
  ```lean
  theorem ViewApi.ImageLoading.ofNat_ctorIdx : ∀ (x : ViewApi.ImageLoading), ViewApi.ImageLoading.ofNat x.ctorIdx = x
  ```

</details>

## Namespace `ViewApi.InputMode`

<details>
<summary>Proofs / Theorems in `ViewApi.InputMode` (1)</summary>

- **`ViewApi.InputMode.ofNat_ctorIdx`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:1`)
  ```lean
  theorem ViewApi.InputMode.ofNat_ctorIdx : ∀ (x : ViewApi.InputMode), ViewApi.InputMode.ofNat x.ctorIdx = x
  ```

</details>

## Namespace `ViewApi.InputType`

### `ViewApi.InputType.toHtmlString` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:555`

```lean
def ViewApi.InputType.toHtmlString : ViewApi.InputType → String
```

Format an `InputType` as its lowercase HTML `type` attribute string.

### `ViewApi.InputType.fromHtmlString?` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:561`

```lean
def ViewApi.InputType.fromHtmlString? : String → Option ViewApi.InputType
```

Parse an HTML `type` attribute string into an `InputType`.

<details>
<summary>Proofs / Theorems in `ViewApi.InputType` (2)</summary>

- **`ViewApi.InputType.ofNat_ctorIdx`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:1`)
  ```lean
  theorem ViewApi.InputType.ofNat_ctorIdx : ∀ (x : ViewApi.InputType), ViewApi.InputType.ofNat x.ctorIdx = x
  ```
- **`ViewApi.InputType.fromHtmlString?_toHtmlString`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:569`)
  ```lean
  theorem ViewApi.InputType.fromHtmlString?_toHtmlString : ∀ (t : ViewApi.InputType), ViewApi.InputType.fromHtmlString? t.toHtmlString = some t
  ```

</details>

## Namespace `ViewApi.LinkTarget`

### `ViewApi.LinkTarget.toHtmlString?` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:610`

```lean
def ViewApi.LinkTarget.toHtmlString? : ViewApi.LinkTarget → Option String
```

Format a `LinkTarget` as an HTML `target` attribute value (`none` for default `.self`).

### `ViewApi.LinkTarget.fromHtmlString?` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:617`

```lean
def ViewApi.LinkTarget.fromHtmlString? : String → Option ViewApi.LinkTarget
```

Parse an HTML `target` attribute string into a `LinkTarget`.

<details>
<summary>Proofs / Theorems in `ViewApi.LinkTarget` (1)</summary>

- **`ViewApi.LinkTarget.ofNat_ctorIdx`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:1`)
  ```lean
  theorem ViewApi.LinkTarget.ofNat_ctorIdx : ∀ (x : ViewApi.LinkTarget), ViewApi.LinkTarget.ofNat x.ctorIdx = x
  ```

</details>

## Namespace `ViewApi.RovingTabIndex`

### `ViewApi.RovingTabIndex.clampedIndex` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:505`

```lean
def ViewApi.RovingTabIndex.clampedIndex : ViewApi.RovingTabIndex → Nat
```

Active index clamped to `0 .. itemIds.length - 1` (or `0` when empty).

### `ViewApi.RovingTabIndex.tabIndexFor` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:510`

```lean
def ViewApi.RovingTabIndex.tabIndexFor : ViewApi.RovingTabIndex → Nat → Int
```

Return `0` for the active item index and `-1` for all other indices.

### `ViewApi.RovingTabIndex.tabIndexForId` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:514`

```lean
def ViewApi.RovingTabIndex.tabIndexForId : ViewApi.RovingTabIndex → String → Int
```

Return `0` for the active item's `a11y.id` and `-1` for all other IDs.

### `ViewApi.RovingTabIndex.activeId` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:520`

```lean
def ViewApi.RovingTabIndex.activeId : ViewApi.RovingTabIndex → Option String
```

Active item's `a11y.id`, or `none` if `itemIds` is empty.

### `ViewApi.RovingTabIndex.activeFocusCommand` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:524`

```lean
def ViewApi.RovingTabIndex.activeFocusCommand : ViewApi.RovingTabIndex → Option ViewApi.FocusCommand
```

Build a `FocusCommand.focus` for the currently active item, if any.

### `ViewApi.RovingTabIndex.moveNext` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:528`

```lean
def ViewApi.RovingTabIndex.moveNext : ViewApi.RovingTabIndex → ViewApi.RovingTabIndex × Option ViewApi.FocusCommand
```

Advance to the next item (wrapping if `loop = true`) and return its `FocusCommand`.

### `ViewApi.RovingTabIndex.movePrev` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:541`

```lean
def ViewApi.RovingTabIndex.movePrev : ViewApi.RovingTabIndex → ViewApi.RovingTabIndex × Option ViewApi.FocusCommand
```

Move to the previous item (wrapping if `loop = true`) and return its `FocusCommand`.

### `ViewApi.RovingTabIndex.moveFirst` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:554`

```lean
def ViewApi.RovingTabIndex.moveFirst : ViewApi.RovingTabIndex → ViewApi.RovingTabIndex × Option ViewApi.FocusCommand
```

Move to index `0` and return its `FocusCommand`.

### `ViewApi.RovingTabIndex.moveLast` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:561`

```lean
def ViewApi.RovingTabIndex.moveLast : ViewApi.RovingTabIndex → ViewApi.RovingTabIndex × Option ViewApi.FocusCommand
```

Move to the last item (`itemIds.length - 1`) and return its `FocusCommand`.

### `ViewApi.RovingTabIndex.selectIndex` (def)

- **Module:** `Lakeport.Core.A11y`
- **Source:** `packages/lakeport-core/Lakeport/Core/A11y.lean:568`

```lean
def ViewApi.RovingTabIndex.selectIndex : ViewApi.RovingTabIndex → Nat → ViewApi.RovingTabIndex × Option ViewApi.FocusCommand
```

Select a specific item index (clamped to bounds) and return its `FocusCommand`.

<details>
<summary>Proofs / Theorems in `ViewApi.RovingTabIndex` (1)</summary>

- **`ViewApi.RovingTabIndex.single_zero`** (proof, `packages/lakeport-core/Lakeport/Core/A11y.lean:575`)
  ```lean
  theorem ViewApi.RovingTabIndex.single_zero : ∀ (r : ViewApi.RovingTabIndex), r.itemIds ≠ [] → r.clampedIndex < r.itemIds.length ∧ r.tabIndexFor r.clampedIndex = 0 ∧ ∀ (i : Nat), i ≠ r.clampedIndex → r.tabIndexFor i = -1
  ```
  Roving tabindex invariant: for any non-empty group, `clampedIndex` is in bounds, gets `tabIndex = 0`, and every other index gets `tabIndex = -1`.

</details>

## Namespace `ViewApi.SelectionDirection`

### `ViewApi.SelectionDirection.toHtmlString` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:111`

```lean
def ViewApi.SelectionDirection.toHtmlString : ViewApi.SelectionDirection → String
```

Format a `SelectionDirection` as its HTML attribute string (`"forward"`, `"backward"`, `"none"`).

### `ViewApi.SelectionDirection.fromHtmlString?` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:117`

```lean
def ViewApi.SelectionDirection.fromHtmlString? : String → Option ViewApi.SelectionDirection
```

Parse an HTML selection direction string into a `SelectionDirection`.

<details>
<summary>Proofs / Theorems in `ViewApi.SelectionDirection` (2)</summary>

- **`ViewApi.SelectionDirection.ofNat_ctorIdx`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:1`)
  ```lean
  theorem ViewApi.SelectionDirection.ofNat_ctorIdx : ∀ (x : ViewApi.SelectionDirection), ViewApi.SelectionDirection.ofNat x.ctorIdx = x
  ```
- **`ViewApi.SelectionDirection.fromHtmlString?_toHtmlString`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:124`)
  ```lean
  theorem ViewApi.SelectionDirection.fromHtmlString?_toHtmlString : ∀ (d : ViewApi.SelectionDirection), ViewApi.SelectionDirection.fromHtmlString? d.toHtmlString = some d
  ```

</details>

## Namespace `ViewApi.SelectionRange`

### `ViewApi.SelectionRange.isCollapsed` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:135`

```lean
def ViewApi.SelectionRange.isCollapsed : ViewApi.SelectionRange → Bool
```

True iff the selection range is an empty caret (`start == end`).

### `ViewApi.SelectionRange.clamp` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:138`

```lean
def ViewApi.SelectionRange.clamp : ViewApi.SelectionRange → Nat → ViewApi.SelectionRange
```

Clamp and order a `SelectionRange` into `[0, maxLen]` so `start ≤ end ≤ maxLen`.

<details>
<summary>Proofs / Theorems in `ViewApi.SelectionRange` (1)</summary>

- **`ViewApi.SelectionRange.clamp_bounds`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:145`)
  ```lean
  theorem ViewApi.SelectionRange.clamp_bounds : ∀ (r : ViewApi.SelectionRange) (maxLen : Nat), (r.clamp maxLen).start ≤ (r.clamp maxLen).end ∧ (r.clamp maxLen).end ≤ maxLen
  ```

</details>

## Namespace `ViewApi.SvgAttribute`

<details>
<summary>Proofs / Theorems in `ViewApi.SvgAttribute` (1)</summary>

- **`ViewApi.SvgAttribute.ofNat_ctorIdx`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:1`)
  ```lean
  theorem ViewApi.SvgAttribute.ofNat_ctorIdx : ∀ (x : ViewApi.SvgAttribute), ViewApi.SvgAttribute.ofNat x.ctorIdx = x
  ```

</details>

## Namespace `ViewApi.SvgKind`

<details>
<summary>Proofs / Theorems in `ViewApi.SvgKind` (1)</summary>

- **`ViewApi.SvgKind.ofNat_ctorIdx`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:1`)
  ```lean
  theorem ViewApi.SvgKind.ofNat_ctorIdx : ∀ (x : ViewApi.SvgKind), ViewApi.SvgKind.ofNat x.ctorIdx = x
  ```

</details>

## Namespace `ViewApi.TagKind`

### `ViewApi.TagKind.code` (def)

- **Module:** `Lakeport.Core.Presentation`
- **Source:** `packages/lakeport-core/Lakeport/Core/Presentation.lean:37`

```lean
def ViewApi.TagKind.code : ViewApi.TagKind → UInt8
```

Wire byte: `0=div … 14=textarea`.

### `ViewApi.TagKind.ofCode?` (def)

- **Module:** `Lakeport.Core.Presentation`
- **Source:** `packages/lakeport-core/Lakeport/Core/Presentation.lean:43`

```lean
def ViewApi.TagKind.ofCode? : UInt8 → Option ViewApi.TagKind
```

Decode a wire tag byte (`0 .. 14`) into a `TagKind`.

### `ViewApi.TagKind.isTextTag` (def)

- **Module:** `Lakeport.Core.Presentation`
- **Source:** `packages/lakeport-core/Lakeport/Core/Presentation.lean:52`

```lean
def ViewApi.TagKind.isTextTag : ViewApi.TagKind → Bool
```

Tags whose all-text content collapses into one styled text node.

<details>
<summary>Proofs / Theorems in `ViewApi.TagKind` (4)</summary>

- **`ViewApi.TagKind.ofNat_ctorIdx`** (proof, `packages/lakeport-core/Lakeport/Core/Presentation.lean:1`)
  ```lean
  theorem ViewApi.TagKind.ofNat_ctorIdx : ∀ (x : ViewApi.TagKind), ViewApi.TagKind.ofNat x.ctorIdx = x
  ```
- **`ViewApi.TagKind.ofCode_code`** (proof, `packages/lakeport-core/Lakeport/Core/Presentation.lean:57`)
  ```lean
  theorem ViewApi.TagKind.ofCode_code : ∀ (t : ViewApi.TagKind), ViewApi.TagKind.ofCode? t.code = some t
  ```
- **`ViewApi.TagKind.code_le`** (proof, `packages/lakeport-core/Lakeport/Core/Presentation.lean:58`)
  ```lean
  theorem ViewApi.TagKind.code_le : ∀ (t : ViewApi.TagKind), t.code.toNat ≤ 14
  ```
- **`ViewApi.TagKind.code_injective`** (proof, `packages/lakeport-core/Lakeport/Core/Presentation.lean:59`)
  ```lean
  theorem ViewApi.TagKind.code_injective : ∀ (s t : ViewApi.TagKind), s.code = t.code → s = t
  ```

</details>

## Namespace `ViewApi.TextHistory`

### `ViewApi.TextHistory.init` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:224`

```lean
def ViewApi.TextHistory.init : String → optParam (Option ViewApi.SelectionRange) none → optParam Nat 128 → ViewApi.TextHistory
```

Create a `TextHistory` initialized at `value` with empty undo/redo stacks.

### `ViewApi.TextHistory.canUndo` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:228`

```lean
def ViewApi.TextHistory.canUndo : ViewApi.TextHistory → Bool
```

True iff at least one prior snapshot exists in `past`.

### `ViewApi.TextHistory.canRedo` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:230`

```lean
def ViewApi.TextHistory.canRedo : ViewApi.TextHistory → Bool
```

True iff at least one undone snapshot exists in `future`.

### `ViewApi.TextHistory.push` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:233`

```lean
def ViewApi.TextHistory.push : ViewApi.TextHistory → ViewApi.TextHistoryEntry → ViewApi.TextHistory
```

Record a new committed snapshot, clearing any redo branch and capping `past` to `maxDepth`.

### `ViewApi.TextHistory.undo` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:240`

```lean
def ViewApi.TextHistory.undo : ViewApi.TextHistory → ViewApi.TextHistory
```

Step back one snapshot in `past`, pushing the current `present` onto `future`. No-op if `past` is empty.

### `ViewApi.TextHistory.redo` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:246`

```lean
def ViewApi.TextHistory.redo : ViewApi.TextHistory → ViewApi.TextHistory
```

Step forward one snapshot in `future`, pushing the current `present` onto `past`. No-op if `future` is empty.

### `ViewApi.TextHistory.applyDelta` (def)

- **Module:** `Lakeport.Core.Element`
- **Source:** `packages/lakeport-core/Lakeport/Core/Element.lean:278`

```lean
def ViewApi.TextHistory.applyDelta : ViewApi.TextHistory →
  ViewApi.BeforeInputDelta → optParam (Option ViewApi.SelectionRange) none → ViewApi.TextHistory
```

Apply a `BeforeInputDelta` to a `TextHistory`, handling `.undo`, `.redo`, and edit deltas.

<details>
<summary>Proofs / Theorems in `ViewApi.TextHistory` (4)</summary>

- **`ViewApi.TextHistory.undo_empty`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:252`)
  ```lean
  theorem ViewApi.TextHistory.undo_empty : ∀ (h : ViewApi.TextHistory), h.past = [] → h.undo = h
  ```
- **`ViewApi.TextHistory.redo_empty`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:255`)
  ```lean
  theorem ViewApi.TextHistory.redo_empty : ∀ (h : ViewApi.TextHistory), h.future = [] → h.redo = h
  ```
- **`ViewApi.TextHistory.push_same_noop`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:258`)
  ```lean
  theorem ViewApi.TextHistory.push_same_noop : ∀ (h : ViewApi.TextHistory), h.push h.present = h
  ```
- **`ViewApi.TextHistory.undo_push_ne`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:261`)
  ```lean
  theorem ViewApi.TextHistory.undo_push_ne : ∀ (h : ViewApi.TextHistory) (entry : ViewApi.TextHistoryEntry), entry ≠ h.present → h.maxDepth > 0 → (h.push entry).undo.present = h.present
  ```

</details>

## Namespace `ViewApi.TextTag`

<details>
<summary>Proofs / Theorems in `ViewApi.TextTag` (1)</summary>

- **`ViewApi.TextTag.ofNat_ctorIdx`** (proof, `packages/lakeport-core/Lakeport/Core/Element.lean:1`)
  ```lean
  theorem ViewApi.TextTag.ofNat_ctorIdx : ∀ (x : ViewApi.TextTag), ViewApi.TextTag.ofNat x.ctorIdx = x
  ```

</details>

