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
