import LakeportStyle.StyledView.Attrs

namespace LakeportStyle

/-! ## Virtualized list window

`VirtualWindow.virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan` returns
`(startIdx, endIdx, topSpacerPx, bottomSpacerPx)` for fixed-height rows: render rows
`[startIdx, endIdx)` between a top spacer of `startIdx * rowHeightPx` and a bottom spacer of
`(total - endIdx) * rowHeightPx`.

* `startIdx = min total (scrollTopPx / rowHeightPx - overscan)` (`Nat` subtraction clamps at 0);
* `endIdx = min total (⌈(scrollTopPx + viewportHeightPx) / rowHeightPx⌉ + overscan)`;
* `rowHeightPx = 0` (degenerate, rows take no space) renders every row: `(0, total, 0, 0)`.

Proved: `startIdx ≤ endIdx ≤ total` (`virtualSlice_bounds`), spacer conservation
(`virtualSlice_conservation`, for every `rowHeightPx`, hence in particular for `rowHeightPx > 0`),
and viewport coverage (`virtualSlice_covers`). Pure `Nat` arithmetic; no division by zero is
reached and none could panic (`Nat` division is total). -/

namespace VirtualWindow

/-- Compute the visible row slice `(startIdx, endIdx, topSpacerPx, bottomSpacerPx)` for a
    fixed-height virtualized list. All pixel arguments (`rowHeightPx`, `scrollTopPx`,
    `viewportHeightPx`) and returned spacer heights are in **logical pixels** (`Nat`), NOT
    milli-pixels: when reading from `ViewApi.ScrollData`, convert `scroll.y` via
    `(max 0 scroll.y).toNat / 1000`. Returns `(0, total, 0, 0)` when `rowHeightPx = 0`. -/
def virtualSlice (total rowHeightPx scrollTopPx viewportHeightPx overscan : Nat) : Nat × Nat × Nat × Nat :=
  if rowHeightPx = 0 then (0, total, 0, 0)
  else
    let start := min total (scrollTopPx / rowHeightPx - overscan)
    let stop := min total ((scrollTopPx + viewportHeightPx + rowHeightPx - 1) / rowHeightPx + overscan)
    (start, stop, start * rowHeightPx, (total - stop) * rowHeightPx)

theorem virtualSlice_bounds (total rowHeightPx scrollTopPx viewportHeightPx overscan : Nat) :
    (virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).1 ≤
      (virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).2.1 ∧
    (virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).2.1 ≤ total := by
  by_cases h : rowHeightPx = 0
  · simp [virtualSlice, h]
  · simp only [virtualSlice, h, ite_false]
    have hle : scrollTopPx / rowHeightPx ≤ (scrollTopPx + viewportHeightPx + rowHeightPx - 1) / rowHeightPx :=
      Nat.div_le_div_right (by omega)
    generalize scrollTopPx / rowHeightPx = a at hle ⊢
    generalize (scrollTopPx + viewportHeightPx + rowHeightPx - 1) / rowHeightPx = q at hle ⊢
    omega

/-- Spacers plus rendered rows always account for the full list height. -/
theorem virtualSlice_conservation (total rowHeightPx scrollTopPx viewportHeightPx overscan : Nat) :
    (virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).2.2.1 +
      ((virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).2.1 -
        (virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).1) * rowHeightPx +
      (virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).2.2.2 =
    total * rowHeightPx := by
  have hb := virtualSlice_bounds total rowHeightPx scrollTopPx viewportHeightPx overscan
  by_cases h : rowHeightPx = 0
  · simp [virtualSlice, h]
  · simp only [virtualSlice, h, ite_false] at hb ⊢
    generalize min total (scrollTopPx / rowHeightPx - overscan) = s at hb ⊢
    generalize min total ((scrollTopPx + viewportHeightPx + rowHeightPx - 1) / rowHeightPx + overscan) = e at hb ⊢
    rw [← Nat.add_mul, ← Nat.add_mul]
    congr 1
    omega

/-- The task statement's form: for `rowHeightPx > 0`, bounds plus conservation. -/
theorem virtualSlice_spec (total rowHeightPx scrollTopPx viewportHeightPx overscan : Nat)
    (_h : rowHeightPx > 0) :
    (virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).2.2.1 +
      ((virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).2.1 -
        (virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).1) * rowHeightPx +
      (virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).2.2.2 = total * rowHeightPx ∧
    (virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).1 ≤
      (virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).2.1 ∧
    (virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).2.1 ≤ total :=
  ⟨virtualSlice_conservation .., virtualSlice_bounds ..⟩

/-- The first rendered row starts at or above the viewport top, and the rendered rows reach the
    viewport bottom unless the list ends first. -/
theorem virtualSlice_covers (total rowHeightPx scrollTopPx viewportHeightPx overscan : Nat)
    (h : 0 < rowHeightPx) :
    (virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).1 * rowHeightPx ≤ scrollTopPx ∧
    ((virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).2.1 = total ∨
      scrollTopPx + viewportHeightPx ≤
        (virtualSlice total rowHeightPx scrollTopPx viewportHeightPx overscan).2.1 * rowHeightPx) := by
  have h0 : rowHeightPx ≠ 0 := by omega
  simp only [virtualSlice, h0, ite_false]
  refine ⟨?_, ?_⟩
  · have h2 := Nat.div_mul_le_self scrollTopPx rowHeightPx
    generalize scrollTopPx / rowHeightPx = a at h2 ⊢
    have h1 : min total (a - overscan) ≤ a := by omega
    exact Nat.le_trans (Nat.mul_le_mul_right _ h1) h2
  · have hdm := Nat.div_add_mod (scrollTopPx + viewportHeightPx + rowHeightPx - 1) rowHeightPx
    have hml := Nat.mod_lt (scrollTopPx + viewportHeightPx + rowHeightPx - 1) h
    generalize (scrollTopPx + viewportHeightPx + rowHeightPx - 1) % rowHeightPx = m at hdm hml ⊢
    generalize (scrollTopPx + viewportHeightPx + rowHeightPx - 1) / rowHeightPx = q at hdm ⊢
    by_cases hc : total ≤ q + overscan
    · left; omega
    · right
      have : min total (q + overscan) = q + overscan := by omega
      rw [this, Nat.add_mul, Nat.mul_comm q]
      have := Nat.zero_le (overscan * rowHeightPx)
      generalize rowHeightPx * q = rq at hdm ⊢
      omega

end VirtualWindow


end LakeportStyle
