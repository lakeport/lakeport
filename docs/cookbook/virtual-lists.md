# Virtualized lists (`virtual-lists`)

Mount only the visible window `[startIdx, endIdx)` of large lists using either the built-in fixed-row helper `LakeportStyle.VirtualWindow.virtualSlice` or the full `LakeportVirtual` package (variable heights via Fenwick tree, prepend scroll anchoring, sticky headers, `onEndReached`, and `VirtualGrid`).

## API

- Built-in (`LakeportStyle`):
  - `LakeportStyle.VirtualWindow.virtualSlice` `(total rowHeightPx scrollTopPx viewportHeightPx overscan : Nat) : Nat × Nat × Nat × Nat` → `(startIdx, endIdx, topSpacerPx, bottomSpacerPx)`
- Optional package (`[[require]] name = "lakeport-virtual"`):
  - `LakeportVirtual.VirtualListState` (`mkFixed`, `mkVariable`, `computeRange`, `setScrollOffset`, `scrollToIndex`, `measureItem`, `prependItems`, `appendItems`, `computeStickyHeader`, `checkEndReached`)
  - `LakeportVirtual.VirtualRange` (`startIdx`, `endIdx`, `leadingSpacerPx`, `visibleExtentPx`, `trailingSpacerPx`, `totalExtentPx`, `mountedCount`)
  - `LakeportVirtual.renderVirtualList`, `LakeportVirtual.renderVirtualGrid`, `LakeportVirtual.visibleIndices`

## Minimal example

Checked by: `docs/cookbook/fixtures/src/VirtualLists.lp`

```lean
import LakeportStyle.App
import LakeportVirtual
/-! Cookbook fixture for `docs/cookbook/virtual-lists.md`. -/
namespace Cookbook.VirtualLists
open LakeportStyle LakeportVirtual

inductive Event where
  | scrolled
  | selectRow (idx : Nat)
  deriving DecidableEq

-- Option A: Lightweight fixed-row slicing via `LakeportStyle.VirtualWindow.virtualSlice`
def simpleVirtualView (items : Array String) (scrollTopPx : Nat) : StyledView Event Unit :=
  let (startIdx, endIdx, topPx, bottomPx) :=
    VirtualWindow.virtualSlice items.size 40 scrollTopPx 320 4
  let visibleIndices := (List.range (endIdx - startIdx)).map (startIdx + ·)
  <div class="cb-scroll" onScroll={.scrolled}>
    <div class="cb-spacer" --lp-spacer-px={s!"{topPx}px"} />
    {visibleIndices.map fun idx =>
      <button key={idx} class="cb-item" onClick={.selectRow idx}>
        {items.getD idx ""}
      </button>}
    <div class="cb-spacer" --lp-spacer-px={s!"{bottomPx}px"} />
  </div>

-- Option B: Full `LakeportVirtual.VirtualListState` + `renderVirtualList` (supports variable heights, prepend anchoring, sticky headers)
structure ListScreenState where
  items : Array String := #[]
  vlist : VirtualListState := VirtualListState.mkFixed 0 40 320 (overscan := 4)
  deriving DecidableEq, Repr, Inhabited

def onListScroll (s : ListScreenState) (scroll : ViewApi.ScrollData) : ListScreenState :=
  let scrollPx : Nat := if scroll.y <= 0 then 0 else (scroll.y / 1000).toNat
  { s with vlist := s.vlist.setScrollOffset scrollPx }

def fullVirtualView (s : ListScreenState) : StyledView Event Unit :=
  renderVirtualList
    s.vlist
    (ClassList.ofName (ClassName.ofCss "cb-scroll"))
    (ClassList.ofName (ClassName.ofCss "cb-track"))
    (ClassList.ofName (ClassName.ofCss "cb-spacer"))
    .scrolled
    (fun idx =>
      <button key={idx} class="cb-item" onClick={.selectRow idx}>
        {s.items.getD idx ""}
      </button>)

#guard VirtualWindow.virtualSlice 1000 40 400 320 2 == (8, 20, 320, 39200)

end Cookbook.VirtualLists
```

## Units, limits, and edge cases

- Both `VirtualWindow.virtualSlice` and `VirtualListState.setScrollOffset` take **logical pixels (`Nat`)**, whereas `ViewApi.ScrollData.y` arrives in **signed milli-pixels (`Int`, 1 px = `1000`)**. Always convert `if scroll.y <= 0 then 0 else (scroll.y / 1000).toNat`.
- Your spacer CSS class must read `--lp-spacer-px` (for example `.cb-spacer { height: var(--lp-spacer-px, 0px); }`) or `--lp-lead-h` / `--lp-trail-h` (vertical) / `--lp-lead-w` / `--lp-trail-w` (horizontal) emitted by `renderVirtualList`.
- Degenerate `rowHeightPx = 0` returns `(0, total, 0, 0)` (no division-by-zero panic).
- `StyledApp.nodeCapacity` defaults to `65536` total mounted nodes; virtualization keeps mounted nodes bounded to `⌈viewport / rowHeight⌉ + 2 * overscan + 1` (`LakeportVirtual.computeFixedRange_mounted_bounded`).

## See also

- `lakeport docs events-and-units` (`ViewApi.ScrollData` milli-pixel conversion)
- `lakeport docs elements` (`KeyedView`)
- `lakeport docs lpcss` (CSS custom properties `--lp-spacer-px`)
