/-!
# `Domain.Interactions` — Pure Drag-and-Drop Lanes & Kernel-Checked Row Virtualization

Pure `Init` only: zero `Float`, zero `sorry`, zero `Std.*` / `Lean.*` / `Lake.*` imports
(Wasm32-clean). Everything here is `Nat` arithmetic and `List` structure, consumed by
`Views.InteractionsLab` and the `Views.ReftestCanaries` virtual-row-slot canary.

* **Virtualization.** A `VirtualSpec` (`total` rows of `rowH` px, `visible` rows mounted) maps a
  requested start row to a clamped window. `spacer_sum` proves, for every requested start,
  `topPx + visibleRows * rowH + bottomPx = total * rowH`; `window_in_bounds` proves the window
  never overruns the last row. Specialized to the 1,000-row × 44px metric table
  (`metricTable_total_44000`, `metricTable_visible_12`, `metricTable_jump_contains`).
* **Drag & drop.** Items live in typed `Lane`s; inbound `(dragPayloadId, dropZoneId)` pairs
  (`Named.dragDropId = 2`) resolve through `Lane.ofZoneId` (`ofZoneId_zoneId`) to `moveItem`, which
  preserves the item id list (`moveItem_ids`) and never decreases the move counter.
-/
namespace Domain

/-! ## Row Virtualization -/

structure VirtualSpec where
  total : Nat
  visible : Nat
  rowH : Nat
  deriving Inhabited

namespace VirtualSpec

/-- The last legal window start (0-based). -/
def maxStart (v : VirtualSpec) : Nat := v.total - v.visible

/-- Clamp a requested 0-based start row so the window never overruns the table. -/
def clampStart (v : VirtualSpec) (requested : Nat) : Nat := min requested v.maxStart

/-- Height of the top spacer above the mounted window. -/
def topPx (v : VirtualSpec) (requested : Nat) : Nat := v.clampStart requested * v.rowH

/-- 0-based indices of the mounted rows. -/
def visibleRows (v : VirtualSpec) (requested : Nat) : List Nat :=
  (List.range v.visible).map (v.clampStart requested + ·)

/-- Height of the mounted rows. -/
def windowPx (v : VirtualSpec) (requested : Nat) : Nat := (v.visibleRows requested).length * v.rowH

/-- Height of the bottom spacer below the mounted window. -/
def bottomPx (v : VirtualSpec) (requested : Nat) : Nat :=
  (v.total - v.clampStart requested - v.visible) * v.rowH

/-- Total virtual canvas height. -/
def canvasPx (v : VirtualSpec) : Nat := v.total * v.rowH

theorem visibleRows_length (v : VirtualSpec) (r : Nat) : (v.visibleRows r).length = v.visible := by
  simp [visibleRows]

theorem clampStart_le (v : VirtualSpec) (r : Nat) : v.clampStart r ≤ v.maxStart := by
  exact Nat.min_le_right _ _

theorem window_in_bounds (v : VirtualSpec) (h : v.visible ≤ v.total) (r : Nat) :
    v.clampStart r + v.visible ≤ v.total := by
  simp only [clampStart, maxStart]
  omega

theorem visibleRows_lt (v : VirtualSpec) (h : v.visible ≤ v.total) (r i : Nat)
    (hi : i ∈ v.visibleRows r) : i < v.total := by
  simp only [visibleRows, List.mem_map, List.mem_range] at hi
  obtain ⟨k, hk, rfl⟩ := hi
  have := v.window_in_bounds h r
  omega

/-- Top spacer + mounted rows + bottom spacer is the full virtual canvas, for every start. -/
theorem spacer_sum (v : VirtualSpec) (h : v.visible ≤ v.total) (r : Nat) :
    v.topPx r + v.windowPx r + v.bottomPx r = v.canvasPx := by
  have hb := v.window_in_bounds h r
  have hsum : v.clampStart r + v.visible + (v.total - v.clampStart r - v.visible) = v.total := by
    omega
  simp only [topPx, windowPx, bottomPx, canvasPx, visibleRows_length]
  rw [← Nat.add_mul, ← Nat.add_mul, hsum]

end VirtualSpec

/-- The 1,000-row × 44px CSS metric table with a 12-row mounted window. -/
def metricTable : VirtualSpec := { total := 1000, visible := 12, rowH := 44 }

theorem metricTable_visible_le : metricTable.visible ≤ metricTable.total := by decide

theorem metricTable_canvas_44000 : metricTable.canvasPx = 44000 := by decide

/-- For every requested start: top spacer + 12 × 44px rows + bottom spacer = 1,000 × 44 = 44,000px. -/
theorem metricTable_total_44000 (r : Nat) :
    metricTable.topPx r + metricTable.windowPx r + metricTable.bottomPx r = 44000 := by
  rw [metricTable.spacer_sum metricTable_visible_le r]
  decide

theorem metricTable_visible_12 (r : Nat) : (metricTable.visibleRows r).length = 12 :=
  metricTable.visibleRows_length r

theorem metricTable_window_px (r : Nat) : metricTable.windowPx r = 528 := by
  simp [VirtualSpec.windowPx, VirtualSpec.visibleRows_length, metricTable]

theorem metricTable_in_bounds (r : Nat) : metricTable.clampStart r + 12 ≤ 1000 :=
  metricTable.window_in_bounds metricTable_visible_le r

/-- Jumping to 1-based row `n` (start `n - 1`) always mounts row `n`, including `Row #990`. -/
theorem metricTable_jump_contains (n : Nat) (h1 : 1 ≤ n) (h2 : n ≤ 1000) :
    metricTable.clampStart (n - 1) ≤ n - 1 ∧ n - 1 < metricTable.clampStart (n - 1) + 12 := by
  simp only [VirtualSpec.clampStart, VirtualSpec.maxStart, metricTable]
  omega

/-- `Row #990` clamps to start index 988 (rows #989 – #1000), never overrunning. -/
theorem metricTable_jump990 : metricTable.clampStart 989 = 988 := by decide

/-- 1-based jump targets exposed by the Interactions Lab. -/
def jumpTargets : List Nat := [1, 250, 500, 990]

/-- 0-based start for a 1-based jump target. -/
def jumpStart (row : Nat) : Nat := metricTable.clampStart (row - 1)

/-- Page by one window (12 rows) up or down, clamped. -/
def pageStart (cur : Nat) (forward : Bool) : Nat :=
  if forward then metricTable.clampStart (cur + metricTable.visible)
  else metricTable.clampStart (cur - metricTable.visible)

/-- A deterministic metric row (1-based `n`). -/
structure MetricRow where
  n : Nat
  caseId : String
  latencyMs : Nat
  nodes : Nat
  deltaMilliPx : Nat
  barPct : Nat
  warn : Bool

def padLeft3 (n : Nat) : String :=
  if n < 10 then s!"000{n}" else if n < 100 then s!"00{n}" else if n < 1000 then s!"0{n}" else s!"{n}"

def metricRow (idx : Nat) : MetricRow :=
  let n := idx + 1
  { n := n
    caseId := s!"vt-{padLeft3 n}"
    latencyMs := (n * 37) % 97 + 3
    nodes := (n * 13) % 29 + 2
    deltaMilliPx := (n * 7919) % 1000
    barPct := (n * 53) % 91 + 9
    warn := n % 7 == 0 }

/-- Group a `Nat` with thousands separators (e.g. `44000` → `"44,000"`). -/
def groupThousands (n : Nat) : String :=
  if n < 1000 then toString n
  else
    let r := n % 1000
    let rs := if r < 10 then s!"00{r}" else if r < 100 then s!"0{r}" else toString r
    groupThousands (n / 1000) ++ "," ++ rs
termination_by n
decreasing_by omega

/-! ## Virtual Row Slot Canary (`Views.ReftestCanaries` #16)

Ten 32px rows, two mounted, requested start 3: top spacer 96px, window 64px, bottom spacer 160px.
The 64px window lands exactly on the 160×64 red reference. -/

def canarySlot : VirtualSpec := { total := 10, visible := 2, rowH := 32 }

def canarySlotStart : Nat := 3

theorem canarySlot_total : canarySlot.topPx canarySlotStart + canarySlot.windowPx canarySlotStart +
    canarySlot.bottomPx canarySlotStart = 320 := by decide

theorem canarySlot_top_96 : canarySlot.topPx canarySlotStart = 96 := by decide
theorem canarySlot_window_64 : canarySlot.windowPx canarySlotStart = 64 := by decide

/-! ## Drag-and-Drop Lanes -/

inductive Lane where
  | queue | verify | shipped
  deriving DecidableEq, Inhabited

namespace Lane

def all : List Lane := [.queue, .verify, .shipped]

def code : Lane → Nat | .queue => 0 | .verify => 1 | .shipped => 2

def ofCode : Nat → Option Lane
  | 0 => some .queue | 1 => some .verify | 2 => some .shipped | _ => none

theorem ofCode_code (l : Lane) : ofCode l.code = some l := by cases l <;> rfl

/-- Drop-zone ids are offset so they never collide with drag payload (item) ids. -/
def zoneBase : Nat := 700

def zoneId (l : Lane) : Nat := zoneBase + l.code

def ofZoneId (z : Nat) : Option Lane :=
  if zoneBase ≤ z then ofCode (z - zoneBase) else none

theorem ofZoneId_zoneId (l : Lane) : ofZoneId l.zoneId = some l := by
  cases l <;> rfl

def slug : Lane → String | .queue => "queue" | .verify => "verify" | .shipped => "shipped"
def label : Lane → String | .queue => "Queued" | .verify => "Verifying" | .shipped => "Shipped"
def next : Lane → Lane | .queue => .verify | .verify => .shipped | .shipped => .queue

end Lane

structure DndItem where
  id : Nat
  title : String
  spec : String
  lane : Lane
  stamp : Nat

structure DndState where
  items : List DndItem
  moves : Nat
  nextStamp : Nat
  lastEvent : String

def initialDndItems : List DndItem := [
  { id := 1, title := "Flex wrap + gap", spec := "05-flexbox", lane := .queue, stamp := 1 },
  { id := 2, title := "Grid dense flow", spec := "06-grid", lane := .queue, stamp := 2 },
  { id := 3, title := "@layer inversion", spec := "01-cascade", lane := .queue, stamp := 3 },
  { id := 4, title := "Ahem half-leading", spec := "09-typography", lane := .verify, stamp := 4 },
  { id := 5, title := "aspect-ratio 16/9", spec := "07-box-aspect", lane := .verify, stamp := 5 },
  { id := 6, title := "Red occlusion", spec := "12-reftests", lane := .shipped, stamp := 6 }
]

def DndState.initial : DndState :=
  { items := initialDndItems, moves := 0, nextStamp := 7,
    lastEvent := "Drag a card onto another lane (or press →) to move it" }

def relane (itemId : Nat) (lane : Lane) (stamp : Nat) (x : DndItem) : DndItem :=
  if x.id == itemId then { x with lane := lane, stamp := stamp } else x

theorem relane_id (itemId : Nat) (lane : Lane) (stamp : Nat) (x : DndItem) :
    (relane itemId lane stamp x).id = x.id := by
  unfold relane; split <;> rfl

def moveItem (s : DndState) (itemId : Nat) (lane : Lane) : DndState :=
  match s.items.find? (fun x => x.id == itemId) with
  | none => { s with lastEvent := s!"Ignored drop: unknown item #{itemId}" }
  | some it =>
    if it.lane == lane then
      { s with lastEvent := s!"#{itemId} {it.title} is already in {lane.label}" }
    else
      { items := s.items.map (relane itemId lane s.nextStamp)
        moves := s.moves + 1
        nextStamp := s.nextStamp + 1
        lastEvent := s!"Moved #{itemId} {it.title}: {it.lane.label} → {lane.label}" }

/-- Apply an inbound drag-and-drop `(dragPayloadId, dropZoneId)` pair. -/
def dropOnZone (s : DndState) (itemId zone : Nat) : DndState :=
  match Lane.ofZoneId zone with
  | some l => moveItem s itemId l
  | none => { s with lastEvent := s!"Ignored drop: unknown zone {zone}" }

/-- Keyboard / tap fallback: advance an item to the next lane. -/
def advanceItem (s : DndState) (itemId : Nat) : DndState :=
  match s.items.find? (fun x => x.id == itemId) with
  | some it => moveItem s itemId it.lane.next
  | none => s

theorem moveItem_ids (s : DndState) (itemId : Nat) (lane : Lane) :
    (moveItem s itemId lane).items.map DndItem.id = s.items.map DndItem.id := by
  unfold moveItem
  split
  · rfl
  · split
    · rfl
    · simp [List.map_map, Function.comp_def, relane_id]

theorem moveItem_length (s : DndState) (itemId : Nat) (lane : Lane) :
    (moveItem s itemId lane).items.length = s.items.length := by
  have := congrArg List.length (moveItem_ids s itemId lane)
  simpa using this

theorem moveItem_moves_mono (s : DndState) (itemId : Nat) (lane : Lane) :
    s.moves ≤ (moveItem s itemId lane).moves := by
  unfold moveItem
  split
  · exact Nat.le_refl _
  · split
    · exact Nat.le_refl _
    · exact Nat.le_succ _

theorem dropOnZone_ids (s : DndState) (itemId zone : Nat) :
    (dropOnZone s itemId zone).items.map DndItem.id = s.items.map DndItem.id := by
  unfold dropOnZone
  split
  · exact moveItem_ids _ _ _
  · rfl

def insertByStamp (x : DndItem) : List DndItem → List DndItem
  | [] => [x]
  | y :: ys => if x.stamp ≤ y.stamp then x :: y :: ys else y :: insertByStamp x ys

def sortByStamp : List DndItem → List DndItem
  | [] => []
  | x :: xs => insertByStamp x (sortByStamp xs)

/-- Items of a lane, oldest arrival first (a freshly dropped card lands at the bottom). -/
def laneItems (s : DndState) (l : Lane) : List DndItem :=
  sortByStamp (s.items.filter (fun x => x.lane == l))

end Domain
