import LakeportVirtual.Fenwick
import LakeportStyle.StyledView
/-!
# `LakeportVirtual.VirtualList` — High-Performance Windowed List & Grid Primitive

Supports:
* Fixed-height and variable/measured-height items (backed by `FenwickTree` for $O(\log N)$
  scroll-to-index and visible-range calculation)
* Configurable `overscan`
* Sticky section headers with smooth push-off offset (`StickyHeaderState`)
* `onEndReached` infinite scroll with deduplicated threshold firing
* Scroll-position anchoring on prepend (`prependItems`) for chat feeds
* Horizontal and vertical orientations
* `VirtualGrid` multi-column row-major grid virtualization
* `LakeportStyle.StyledView` rendering helpers that mount ONLY `[startIdx, endIdx)` nodes
  in the VDOM / ABI5 tree (never mounting offscreen nodes on 10,000+ item datasets)
-/
namespace LakeportVirtual

/-- Scroll axis for `VirtualList` and `VirtualGrid`. -/
inductive Orientation where
  | vertical
  | horizontal
  deriving Repr, DecidableEq, Inhabited

/-- Height/extent storage model: fast $O(1)$ fixed-size or $O(\log N)$ Fenwick variable-size. -/
inductive HeightModel where
  | fixed (itemExtentPx : Nat)
  | variable (defaultExtentPx : Nat) (tree : FenwickTree)
  deriving Repr, DecidableEq

instance : Inhabited HeightModel := ⟨.fixed 48⟩

/-- Computed visible window and exact spacer dimensions. -/
structure VirtualRange where
  startIdx        : Nat
  endIdx          : Nat
  leadingSpacerPx : Nat
  visibleExtentPx : Nat
  trailingSpacerPx : Nat
  totalExtentPx   : Nat
  deriving Repr, DecidableEq, Inhabited

namespace VirtualRange

/-- Number of mounted items in the active window. -/
def mountedCount (r : VirtualRange) : Nat :=
  r.endIdx - r.startIdx

end VirtualRange

/-- Active sticky section header state for the current scroll offset. -/
structure StickyHeaderState where
  /-- Index of the currently pinned section header (if any). -/
  activeHeaderIdx    : Option Nat := none
  /-- Scroll offset of the next section header below the viewport top (for push-off). -/
  nextHeaderOffsetPx : Option Nat := none
  /-- Vertical/horizontal push-off translation in pixels (0 when fully pinned). -/
  pushOffsetPx       : Nat := 0
  deriving Repr, DecidableEq, Inhabited

/-- Deduplicated infinite-scroll (`onEndReached`) state. -/
structure EndReachedState where
  thresholdPx        : Nat := 240
  lastTriggeredCount : Nat := 0
  deriving Repr, DecidableEq, Inhabited

/-- Complete pure state for a virtualized list. -/
structure VirtualListState where
  count                : Nat
  orientation          : Orientation := .vertical
  heightModel          : HeightModel := .fixed 48
  scrollOffsetPx       : Nat := 0
  viewportExtentPx     : Nat := 600
  overscan             : Nat := 4
  /-- Sorted list of item indices that act as sticky section headers. -/
  sectionHeaderIndices : Array Nat := #[]
  endReached           : EndReachedState := {}
  /-- Incremented on every prepend anchor adjustment so hosts can apply exact scroll delta. -/
  anchorEpoch          : Nat := 0
  lastAnchorDeltaPx    : Nat := 0
  deriving Repr, DecidableEq, Inhabited

namespace VirtualListState

/-- Construct a fixed-height virtualized list of `count` items. -/
def mkFixed (count itemExtentPx viewportExtentPx : Nat)
    (overscan : Nat := 4) (orientation : Orientation := .vertical)
    (sectionHeaderIndices : Array Nat := #[]) : VirtualListState :=
  { count, orientation, heightModel := .fixed itemExtentPx,
    scrollOffsetPx := 0, viewportExtentPx, overscan, sectionHeaderIndices }

/-- Construct a variable-height virtualized list from initial measured/estimated heights. -/
def mkVariable (heights : Array Nat) (defaultExtentPx viewportExtentPx : Nat)
    (overscan : Nat := 4) (orientation : Orientation := .vertical)
    (sectionHeaderIndices : Array Nat := #[]) : VirtualListState :=
  { count := heights.size, orientation,
    heightModel := .variable defaultExtentPx (FenwickTree.ofHeights heights),
    scrollOffsetPx := 0, viewportExtentPx, overscan, sectionHeaderIndices }

/-- Total scrollable extent in pixels. -/
def totalExtentPx (s : VirtualListState) : Nat :=
  match s.heightModel with
  | .fixed h => s.count * h
  | .variable _ ft => ft.totalHeight

/-- Offset of item `idx` from the start of the list in $O(1)$ (fixed) or $O(\log N)$ (variable). -/
def offsetOf (s : VirtualListState) (idx : Nat) : Nat :=
  let i := min idx s.count
  match s.heightModel with
  | .fixed h => i * h
  | .variable _ ft => ft.offsetOf i

/-- Extent of item `idx` in pixels. -/
def itemExtent (s : VirtualListState) (idx : Nat) : Nat :=
  if idx ≥ s.count then 0
  else match s.heightModel with
    | .fixed h => h
    | .variable defH ft =>
      let h := ft.itemHeight idx
      if h == 0 then defH else h

/-- Compute the visible window `[startIdx, endIdx)` and spacers for fixed-height items. -/
def computeFixedRange (count itemExtentPx scrollOffsetPx viewportExtentPx overscan : Nat) : VirtualRange :=
  if itemExtentPx == 0 then
    { startIdx := 0, endIdx := count,
      leadingSpacerPx := 0, visibleExtentPx := 0, trailingSpacerPx := 0, totalExtentPx := 0 }
  else
    let firstVis := scrollOffsetPx / itemExtentPx
    let lastVis := (scrollOffsetPx + viewportExtentPx + itemExtentPx - 1) / itemExtentPx
    let startIdx := min count (firstVis - overscan)
    let endIdx := min count (lastVis + overscan)
    let total := count * itemExtentPx
    let lead := startIdx * itemExtentPx
    let vis := (endIdx - startIdx) * itemExtentPx
    let trail := (count - endIdx) * itemExtentPx
    { startIdx, endIdx, leadingSpacerPx := lead, visibleExtentPx := vis,
      trailingSpacerPx := trail, totalExtentPx := total }

/-- Compute the visible window `[startIdx, endIdx)` and spacers in $O(\log N)$ for variable heights. -/
def computeVariableRange (ft : FenwickTree) (scrollOffsetPx viewportExtentPx overscan : Nat) : VirtualRange :=
  let n := ft.size
  if n == 0 then
    { startIdx := 0, endIdx := 0,
      leadingSpacerPx := 0, visibleExtentPx := 0, trailingSpacerPx := 0, totalExtentPx := 0 }
  else
    let total := ft.totalHeight
    let firstVis := ft.indexAtOffset scrollOffsetPx
    let viewportBottom := scrollOffsetPx + viewportExtentPx
    let lastVisRaw := ft.indexAtOffset viewportBottom
    let lastVis := min n (lastVisRaw + 1)
    let startIdx := min n (firstVis - overscan)
    let endIdx := max startIdx (min n (lastVis + overscan))
    let leadRaw := ft.prefixSum startIdx
    let endOffRaw := ft.prefixSum endIdx
    let lead := min leadRaw total
    let endOff := min (max lead endOffRaw) total
    let vis := endOff - lead
    let trail := total - endOff
    { startIdx, endIdx, leadingSpacerPx := lead, visibleExtentPx := vis,
      trailingSpacerPx := trail, totalExtentPx := total }

/-- Compute the active visible window for `s`. -/
def computeRange (s : VirtualListState) : VirtualRange :=
  match s.heightModel with
  | .fixed h => computeFixedRange s.count h s.scrollOffsetPx s.viewportExtentPx s.overscan
  | .variable _ ft => computeVariableRange ft s.scrollOffsetPx s.viewportExtentPx s.overscan

/-- Update scroll offset (clamped to `[0, totalExtentPx]`). -/
def setScrollOffset (s : VirtualListState) (offsetPx : Nat) : VirtualListState :=
  { s with scrollOffsetPx := min offsetPx s.totalExtentPx }

/-- Scroll directly to item `idx` in $O(1)$ / $O(\log N)$ time. -/
def scrollToIndex (s : VirtualListState) (idx : Nat) : VirtualListState :=
  { s with scrollOffsetPx := s.offsetOf idx }

/-- Update measured height of item `idx` in $O(\log N)$.
    If the item lies strictly above the viewport (`offsetOf idx < scrollOffsetPx`) and
    `anchorAboveViewport = true`, adjusts `scrollOffsetPx` to avoid visual jumps. -/
def measureItem (s : VirtualListState) (idx newHeightPx : Nat)
    (anchorAboveViewport : Bool := true) : VirtualListState :=
  if idx ≥ s.count then s
  else match s.heightModel with
    | .fixed h =>
      if newHeightPx == h then s
      else
        let ft0 := FenwickTree.ofUniform s.count h
        let itemTop := ft0.offsetOf idx
        let ft1 := ft0.update idx newHeightPx
        let nextScroll :=
          if anchorAboveViewport && itemTop < s.scrollOffsetPx then
            if newHeightPx ≥ h then s.scrollOffsetPx + (newHeightPx - h)
            else s.scrollOffsetPx - (h - newHeightPx)
          else s.scrollOffsetPx
        { s with heightModel := .variable h ft1, scrollOffsetPx := nextScroll }
    | .variable defH ft =>
      let oldH := ft.itemHeight idx
      if oldH == newHeightPx then s
      else
        let itemTop := ft.offsetOf idx
        let ft1 := ft.update idx newHeightPx
        let nextScroll :=
          if anchorAboveViewport && itemTop < s.scrollOffsetPx then
            if newHeightPx ≥ oldH then s.scrollOffsetPx + (newHeightPx - oldH)
            else s.scrollOffsetPx - (oldH - newHeightPx)
          else s.scrollOffsetPx
        { s with heightModel := .variable defH ft1, scrollOffsetPx := nextScroll }

/-- Prepend `prependedHeights` to the front of the list (chat feeds!) and anchor `scrollOffsetPx`
    by the exact prepended extent so the user's visible viewport does not jump! -/
def prependItems (s : VirtualListState) (prependedHeights : Array Nat) : VirtualListState :=
  let k := prependedHeights.size
  if k == 0 then s
  else
    let shiftedHeaders := s.sectionHeaderIndices.map (· + k)
    match s.heightModel with
    | .fixed h =>
      let delta := k * h
      { s with
        count := s.count + k,
        scrollOffsetPx := s.scrollOffsetPx + delta,
        sectionHeaderIndices := shiftedHeaders,
        anchorEpoch := s.anchorEpoch + 1,
        lastAnchorDeltaPx := delta }
    | .variable defH ft =>
      let (ft', delta) := ft.prepend prependedHeights
      { s with
        count := s.count + k,
        heightModel := .variable defH ft',
        scrollOffsetPx := s.scrollOffsetPx + delta,
        sectionHeaderIndices := shiftedHeaders,
        anchorEpoch := s.anchorEpoch + 1,
        lastAnchorDeltaPx := delta }

/-- Append `appendedHeights` to the end of the list (infinite scroll pagination). -/
def appendItems (s : VirtualListState) (appendedHeights : Array Nat) : VirtualListState :=
  let k := appendedHeights.size
  if k == 0 then s
  else match s.heightModel with
    | .fixed _ => { s with count := s.count + k }
    | .variable defH ft =>
      { s with count := s.count + k, heightModel := .variable defH (ft.append appendedHeights) }

private def stickySearchGo (s : VirtualListState) (hs : Array Nat) (lo hi : Nat) : Nat → Nat
  | 0 => lo
  | fuel + 1 =>
    if lo ≥ hi then lo
    else
      let mid := (lo + hi) / 2
      let hIdx := hs.getD mid 0
      if s.offsetOf hIdx ≤ s.scrollOffsetPx then
        stickySearchGo s hs (mid + 1) hi fuel
      else
        stickySearchGo s hs lo mid fuel

/-- Binary-search the sticky section header active at `scrollOffsetPx` plus push-off offset. -/
def computeStickyHeader (s : VirtualListState) (headerExtentPx : Nat := 36) : StickyHeaderState :=
  let hs := s.sectionHeaderIndices
  if hs.isEmpty then {}
  else
    let lo := stickySearchGo s hs 0 hs.size 64
    if lo == 0 then
      let nextOff := s.offsetOf (hs.getD 0 0)
      { activeHeaderIdx := none, nextHeaderOffsetPx := some nextOff, pushOffsetPx := 0 }
    else
      let activePos := lo - 1
      let activeIdx := hs.getD activePos 0
      if lo < hs.size then
        let nextOff := s.offsetOf (hs.getD lo 0)
        let dist := nextOff - s.scrollOffsetPx
        let push := if dist < headerExtentPx then headerExtentPx - dist else 0
        { activeHeaderIdx := some activeIdx, nextHeaderOffsetPx := some nextOff, pushOffsetPx := push }
      else
        { activeHeaderIdx := some activeIdx, nextHeaderOffsetPx := none, pushOffsetPx := 0 }

/-- Check if the scroll position is within `endReached.thresholdPx` of the list end and
    has not already fired for the current `count`. Returns `(shouldFire, updatedState)`. -/
def checkEndReached (s : VirtualListState) : Bool × VirtualListState :=
  let total := s.totalExtentPx
  let remaining := total - min total (s.scrollOffsetPx + s.viewportExtentPx)
  let nearEnd := s.count > 0 && remaining ≤ s.endReached.thresholdPx
  if nearEnd && s.endReached.lastTriggeredCount < s.count then
    (true, { s with endReached := { s.endReached with lastTriggeredCount := s.count } })
  else
    (false, s)

end VirtualListState

/-! ## VirtualGrid (Multi-Column Windowed Grid) -/

/-- Configuration for a multi-column row-major virtualized grid. -/
structure VirtualGridConfig where
  itemCount        : Nat
  columns          : Nat := 3
  rowExtentPx      : Nat := 140
  rowGapPx         : Nat := 12
  scrollOffsetPx   : Nat := 0
  viewportExtentPx : Nat := 600
  overscanRows     : Nat := 2
  orientation      : Orientation := .vertical
  deriving Repr, DecidableEq, Inhabited

/-- Computed visible item slice & row spacers for `VirtualGrid`. -/
structure VirtualGridRange where
  startRow         : Nat
  endRow           : Nat
  totalRows        : Nat
  startItem        : Nat
  endItem          : Nat
  leadingSpacerPx  : Nat
  visibleExtentPx  : Nat
  trailingSpacerPx : Nat
  totalExtentPx    : Nat
  deriving Repr, DecidableEq, Inhabited

/-- Compute visible row and item range for a multi-column `VirtualGrid`. -/
def computeVirtualGridRange (cfg : VirtualGridConfig) : VirtualGridRange :=
  let cols := max 1 cfg.columns
  let totalRows := (cfg.itemCount + cols - 1) / cols
  let stride := cfg.rowExtentPx + cfg.rowGapPx
  let r := VirtualListState.computeFixedRange totalRows stride cfg.scrollOffsetPx cfg.viewportExtentPx cfg.overscanRows
  let startItem := min cfg.itemCount (r.startIdx * cols)
  let endItem := min cfg.itemCount (r.endIdx * cols)
  { startRow := r.startIdx, endRow := r.endIdx, totalRows,
    startItem, endItem,
    leadingSpacerPx := r.leadingSpacerPx,
    visibleExtentPx := r.visibleExtentPx,
    trailingSpacerPx := r.trailingSpacerPx,
    totalExtentPx := r.totalExtentPx }

/-! ## Formal Kernel-Checked Theorems -/

theorem computeFixedRange_bounds (count itemExtentPx scrollOffsetPx viewportExtentPx overscan : Nat) :
    let r := VirtualListState.computeFixedRange count itemExtentPx scrollOffsetPx viewportExtentPx overscan
    r.startIdx ≤ r.endIdx ∧ r.endIdx ≤ count := by
  dsimp only [VirtualListState.computeFixedRange]
  by_cases h : (itemExtentPx == 0) = true
  · simp [h]
  · simp only [h, Bool.false_eq_true, ↓reduceIte]
    have hpos : 0 < itemExtentPx := by
      cases itemExtentPx with
      | zero => simp at h
      | succ _ => omega
    have hle : scrollOffsetPx / itemExtentPx ≤
        (scrollOffsetPx + viewportExtentPx + itemExtentPx - 1) / itemExtentPx :=
      Nat.div_le_div_right (by omega)
    generalize scrollOffsetPx / itemExtentPx = a at hle ⊢
    generalize (scrollOffsetPx + viewportExtentPx + itemExtentPx - 1) / itemExtentPx = b at hle ⊢
    omega

theorem computeFixedRange_conservation (count itemExtentPx scrollOffsetPx viewportExtentPx overscan : Nat) :
    let r := VirtualListState.computeFixedRange count itemExtentPx scrollOffsetPx viewportExtentPx overscan
    r.leadingSpacerPx + r.visibleExtentPx + r.trailingSpacerPx = r.totalExtentPx := by
  have hb := computeFixedRange_bounds count itemExtentPx scrollOffsetPx viewportExtentPx overscan
  dsimp only [VirtualListState.computeFixedRange] at hb ⊢
  by_cases h : (itemExtentPx == 0) = true
  · simp [h]
  · simp only [h, Bool.false_eq_true, ↓reduceIte] at hb ⊢
    generalize min count (scrollOffsetPx / itemExtentPx - overscan) = s at hb ⊢
    generalize min count ((scrollOffsetPx + viewportExtentPx + itemExtentPx - 1) / itemExtentPx + overscan) = e at hb ⊢
    rw [← Nat.add_mul, ← Nat.add_mul]
    congr 1
    omega

theorem computeFixedRange_mounted_bounded (count itemExtentPx scrollOffsetPx viewportExtentPx overscan : Nat)
    (h : 0 < itemExtentPx) :
    (VirtualListState.computeFixedRange count itemExtentPx scrollOffsetPx viewportExtentPx overscan).mountedCount ≤
      (viewportExtentPx + itemExtentPx - 1) / itemExtentPx + 2 * overscan + 1 := by
  have hne : (itemExtentPx == 0) = false := by
    cases itemExtentPx with
    | zero => omega
    | succ _ => rfl
  simp only [VirtualRange.mountedCount, VirtualListState.computeFixedRange, hne, Bool.false_eq_true, ↓reduceIte]
  have hdiv : (scrollOffsetPx + viewportExtentPx + itemExtentPx - 1) / itemExtentPx ≤
      scrollOffsetPx / itemExtentPx + (viewportExtentPx + itemExtentPx - 1) / itemExtentPx + 1 := by
    have ha := Nat.div_add_mod scrollOffsetPx itemExtentPx
    have hb := Nat.div_add_mod (viewportExtentPx + itemExtentPx - 1) itemExtentPx
    have hma := Nat.mod_lt scrollOffsetPx h
    have hmb := Nat.mod_lt (viewportExtentPx + itemExtentPx - 1) h
    have hsum : scrollOffsetPx + viewportExtentPx + itemExtentPx - 1 <
        itemExtentPx * (scrollOffsetPx / itemExtentPx + (viewportExtentPx + itemExtentPx - 1) / itemExtentPx + 2) := by
      have : itemExtentPx * (scrollOffsetPx / itemExtentPx + (viewportExtentPx + itemExtentPx - 1) / itemExtentPx + 2) =
          itemExtentPx * (scrollOffsetPx / itemExtentPx) +
          itemExtentPx * ((viewportExtentPx + itemExtentPx - 1) / itemExtentPx) + 2 * itemExtentPx := by
        rw [Nat.mul_add, Nat.mul_add]; omega
      omega
    have hlt : (scrollOffsetPx + viewportExtentPx + itemExtentPx - 1) / itemExtentPx <
        scrollOffsetPx / itemExtentPx + (viewportExtentPx + itemExtentPx - 1) / itemExtentPx + 2 :=
      Nat.div_lt_of_lt_mul hsum
    omega
  generalize scrollOffsetPx / itemExtentPx = q1 at hdiv ⊢
  generalize (viewportExtentPx + itemExtentPx - 1) / itemExtentPx = q2 at hdiv ⊢
  generalize (scrollOffsetPx + viewportExtentPx + itemExtentPx - 1) / itemExtentPx = q3 at hdiv ⊢
  omega

theorem computeVariableRange_bounds (ft : FenwickTree) (scrollOffsetPx viewportExtentPx overscan : Nat) :
    let r := VirtualListState.computeVariableRange ft scrollOffsetPx viewportExtentPx overscan
    r.startIdx ≤ r.endIdx ∧ r.endIdx ≤ ft.size := by
  dsimp only [VirtualListState.computeVariableRange]
  split
  · simp
  · dsimp only
    omega

theorem computeVariableRange_conservation (ft : FenwickTree) (scrollOffsetPx viewportExtentPx overscan : Nat) :
    let r := VirtualListState.computeVariableRange ft scrollOffsetPx viewportExtentPx overscan
    r.leadingSpacerPx + r.visibleExtentPx + r.trailingSpacerPx = r.totalExtentPx := by
  dsimp only [VirtualListState.computeVariableRange]
  split
  · simp
  · dsimp only
    omega

/-- Prepending `k` fixed-height items preserves the exact viewport-relative offset of every
    previously existing item `i` (which moves to index `i + k`). -/
theorem prependItems_fixed_preserves_anchor (s : VirtualListState) (h : Nat)
    (hmodel : s.heightModel = .fixed h) (pre : Array Nat) (i : Nat) (hi : i ≤ s.count) :
    let s' := s.prependItems pre
    s'.offsetOf (i + pre.size) - s'.scrollOffsetPx = s.offsetOf i - s.scrollOffsetPx ∧
    s'.scrollOffsetPx - s'.offsetOf (i + pre.size) = s.scrollOffsetPx - s.offsetOf i := by
  dsimp only [VirtualListState.prependItems]
  by_cases hk : (pre.size == 0) = true
  · have hz : pre.size = 0 := by simpa using hk
    simp [hz]
  · simp only [hk, Bool.false_eq_true, ↓reduceIte, hmodel, VirtualListState.offsetOf]
    have hmin1 : min (i + pre.size) (s.count + pre.size) = i + pre.size := by omega
    have hmin2 : min i s.count = i := by omega
    rw [hmin1, hmin2, Nat.add_mul]
    omega

theorem computeVirtualGridRange_bounds (cfg : VirtualGridConfig) :
    let r := computeVirtualGridRange cfg
    r.startRow ≤ r.endRow ∧ r.endRow ≤ r.totalRows ∧
    r.startItem ≤ r.endItem ∧ r.endItem ≤ cfg.itemCount := by
  dsimp only [computeVirtualGridRange]
  have hb := computeFixedRange_bounds
    ((cfg.itemCount + max 1 cfg.columns - 1) / max 1 cfg.columns)
    (cfg.rowExtentPx + cfg.rowGapPx) cfg.scrollOffsetPx cfg.viewportExtentPx cfg.overscanRows
  have hm := Nat.mul_le_mul_right (max 1 cfg.columns) hb.1
  refine ⟨hb.1, hb.2, ?_, Nat.min_le_left _ _⟩
  omega

theorem computeVirtualGridRange_conservation (cfg : VirtualGridConfig) :
    let r := computeVirtualGridRange cfg
    r.leadingSpacerPx + r.visibleExtentPx + r.trailingSpacerPx = r.totalExtentPx :=
  computeFixedRange_conservation _ _ _ _ _

/-! ## `LakeportStyle.StyledView` Rendering Helpers (Only Mounts `[startIdx, endIdx)`) -/

/-- Build `[startIdx, endIdx)` integer indices cleanly without mounting offscreen items. -/
def visibleIndices (r : VirtualRange) : List Nat :=
  (List.range (r.endIdx - r.startIdx)).map (r.startIdx + ·)

section StyledViews
open LakeportStyle

/-- Render a windowed virtualized list into `LakeportStyle.StyledView`.
    ONLY items in `[r.startIdx, r.endIdx)` are constructed and mounted in the VDOM/ABI5 tree! -/
def renderVirtualList {E F : Type}
    (state : VirtualListState)
    (viewportClass trackClass spacerClass : LakeportStyle.ClassList)
    (onScroll : E)
    (renderItem : Nat → LakeportStyle.KeyedView E F)
    (renderStickyHeader : Option (Nat → Nat → LakeportStyle.StyledView E F) := none)
    (stickyHeaderExtentPx : Nat := 36) : LakeportStyle.StyledView E F :=
  let r := state.computeRange
  let sticky := state.computeStickyHeader stickyHeaderExtentPx
  let isHoriz := state.orientation == .horizontal
  let leadVar := if isHoriz then ("--lp-lead-w", s!"{r.leadingSpacerPx}px") else ("--lp-lead-h", s!"{r.leadingSpacerPx}px")
  let trailVar := if isHoriz then ("--lp-trail-w", s!"{r.trailingSpacerPx}px") else ("--lp-trail-h", s!"{r.trailingSpacerPx}px")
  let leadSpacer : LakeportStyle.StyledView E F :=
    LakeportStyle.el .div {
      className := spacerClass,
      styleVars := [leadVar, ("--lp-spacer-px", s!"{r.leadingSpacerPx}px")],
      dataAttrs := [("lp-spacer", "leading")]
    } []
  let trailSpacer : LakeportStyle.StyledView E F :=
    LakeportStyle.el .div {
      className := spacerClass,
      styleVars := [trailVar, ("--lp-spacer-px", s!"{r.trailingSpacerPx}px")],
      dataAttrs := [("lp-spacer", "trailing")]
    } []
  let mountedItems : List (LakeportStyle.KeyedView E F) :=
    (visibleIndices r).map renderItem
  let stickySlot : Option (LakeportStyle.StyledView E F) :=
    match renderStickyHeader, sticky.activeHeaderIdx with
    | some fn, some hIdx => some (fn hIdx sticky.pushOffsetPx)
    | _, _ => none
  let track : LakeportStyle.StyledView E F :=
    LakeportStyle.el .div {
      className := trackClass,
      styleVars := [
        ("--lp-total-extent", s!"{r.totalExtentPx}px"),
        ("--lp-scroll-offset", s!"{state.scrollOffsetPx}px")
      ],
      dataAttrs := [
        ("lp-virtual-orientation", if isHoriz then "horizontal" else "vertical"),
        ("lp-virtual-start", toString r.startIdx),
        ("lp-virtual-end", toString r.endIdx),
        ("lp-virtual-mounted", toString r.mountedCount),
        ("lp-virtual-total", toString state.count),
        ("lp-anchor-epoch", toString state.anchorEpoch),
        ("lp-anchor-delta", toString state.lastAnchorDeltaPx)
      ]
    } [
      LakeportStyle.child leadSpacer,
      LakeportStyle.ToChildren.toChildren mountedItems,
      LakeportStyle.child trailSpacer
    ]
  let scrollProps : ViewApi.ElementProps E F := {
    content := .container .div,
    bindings := .ofList [⟨.scroll, onScroll⟩]
  }
  LakeportStyle.element {
    className := viewportClass,
    dataAttrs := [
      ("lp-virtual-viewport", "true"),
      ("lp-anchor-epoch", toString state.anchorEpoch),
      ("lp-anchor-delta", toString state.lastAnchorDeltaPx)
    ]
  } scrollProps [
    LakeportStyle.ToChildren.toChildren stickySlot,
    LakeportStyle.child track
  ]

/-- Render a windowed multi-column `VirtualGrid` into `LakeportStyle.StyledView`. -/
def renderVirtualGrid {E F : Type}
    (cfg : VirtualGridConfig)
    (viewportClass gridClass spacerClass : LakeportStyle.ClassList)
    (onScroll : E)
    (renderItem : Nat → LakeportStyle.KeyedView E F) : LakeportStyle.StyledView E F :=
  let r := computeVirtualGridRange cfg
  let leadSpacer : LakeportStyle.StyledView E F :=
    LakeportStyle.el .div {
      className := spacerClass,
      styleVars := [("--lp-spacer-px", s!"{r.leadingSpacerPx}px")],
      dataAttrs := [("lp-spacer", "leading")]
    } []
  let trailSpacer : LakeportStyle.StyledView E F :=
    LakeportStyle.el .div {
      className := spacerClass,
      styleVars := [("--lp-spacer-px", s!"{r.trailingSpacerPx}px")],
      dataAttrs := [("lp-spacer", "trailing")]
    } []
  let mountedItems : List (LakeportStyle.KeyedView E F) :=
    ((List.range (r.endItem - r.startItem)).map (r.startItem + ·)).map renderItem
  let gridBody : LakeportStyle.StyledView E F :=
    LakeportStyle.el .div {
      className := gridClass,
      styleVars := [
        ("--lp-grid-cols", toString (max 1 cfg.columns)),
        ("--lp-grid-gap", s!"{cfg.rowGapPx}px")
      ]
    } [LakeportStyle.ToChildren.toChildren mountedItems]
  let scrollProps : ViewApi.ElementProps E F := {
    content := .container .div,
    bindings := .ofList [⟨.scroll, onScroll⟩]
  }
  LakeportStyle.element {
    className := viewportClass,
    dataAttrs := [
      ("lp-virtual-grid", "true"),
      ("lp-virtual-mounted", toString (r.endItem - r.startItem)),
      ("lp-virtual-total", toString cfg.itemCount)
    ]
  } scrollProps [
    LakeportStyle.child leadSpacer,
    LakeportStyle.child gridBody,
    LakeportStyle.child trailSpacer
  ]

end StyledViews

end LakeportVirtual
