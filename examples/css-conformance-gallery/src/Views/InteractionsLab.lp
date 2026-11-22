import GalleryData
import Domain.Interactions
import_css LabCss from "./InteractionsLab.css"
/-!
# `Views.InteractionsLab` — Pointer Drag & Drop, Proved Row Virtualization, Vector Icons, `@keyframes`

* **Drag & drop lanes.** Cards carry `draggable={some item.id}`; lanes carry
  `dropZone={some lane.zoneId}`. The host reports drops as `Named.dragDropId = 2` with payload
  `(dragPayloadId, dropZoneId)`, decoded in `Main.decodeNamed` into `Msg.dropped` and applied by the
  pure `Domain.dropOnZone`. The runtime marks `[data-dragging]` / `[data-drag-over]` while dragging.
  Each card's `→` button is the keyboard / tap fallback (`Domain.advanceItem`).
* **Virtualized 1,000-row metric table.** Only 12 rows × 44px are mounted; the top / bottom spacers
  (`--spacer-h` / `--spacer-b`) come from `Domain.metricTable`, whose sum is kernel-proved to be
  44,000px for every start (`Domain.metricTable_total_44000`), clamped at row 990.
* **Vector icons** use the typed SVG element model.
* **`@keyframes`** pulse, shimmer, and spin loops follow the shared `@keyframes` toggle.
-/
namespace Views
open LakeportStyle GalleryData Domain

abbrev LabView := StyledView GalleryEvent GalleryField

/-! ## Icon Paths (24×24 viewBox, stroked) -/

def iconCheck : String := "M5 12l5 5L20 7"
def iconArrowRight : String := "M5 12h14M13 6l6 6-6 6"
def iconGrip : String := "M8 6h8M8 12h8M8 18h8"
def iconLayers : String := "M12 3l9 5-9 5-9-5 9-5zM3 13l9 5 9-5"
def iconActivity : String := "M3 12h4l3-8 4 16 3-8h4"
def iconTarget : String := "M12 3v5M12 16v5M3 12h5M16 12h5"
def iconRows : String := "M4 6h16M4 12h16M4 18h16"
def iconReset : String := "M4 12a8 8 0 1 0 2.3-5.6M4 4v4h4"

def iconCatalog : List (Nat × String × String) := [
  (0, "check", iconCheck), (1, "arrow", iconArrowRight), (2, "grip", iconGrip),
  (3, "layers", iconLayers), (4, "activity", iconActivity), (5, "target", iconTarget),
  (6, "rows", iconRows), (7, "reset", iconReset)
]

def iconSizes : List Nat := [16, 24, 32, 48]

def laneIcon : Lane → String
  | .queue => iconLayers
  | .verify => iconActivity
  | .shipped => iconCheck

/-- A crisp stroked vector icon (typed SVG element model). -/
def LpIcon (d : String) (size : Nat) (tone : String) : LabView :=
  <svg viewBox="0 0 24 24" class={LabCss.icon} data-size={s!"{size}"} data-tone={tone}>
    <path d={d} fill="none" stroke="currentColor" strokeWidth="2.5" />
  </svg>

/-! ## Drag & Drop Lanes -/

def DndCard (item : DndItem) : LabView :=
  <div class={LabCss.dndCard} draggable={some item.id}
       flipId={s!"dnd-item-{item.id}"} data-lane={item.lane.slug}>
    <LpIcon d={iconGrip} size={16} tone="muted" />
    <div class={LabCss.dndCardText}>
      <span class={LabCss.dndCardTitle}>#{item.id} · {item.title}</span>
      <span class={LabCss.dndCardSpec}>{item.spec}</span>
    </div>
    <button class={LabCss.dndAdvance} onClick={.dndAdvance item.id}>→ {item.lane.next.label}</button>
  </div>

def DndLane (s : GalleryState) (lane : Lane) : LabView :=
  let items := laneItems s.dnd lane
  <section class={LabCss.lane} data-lane={lane.slug} dropZone={some lane.zoneId}>
    <header class={LabCss.laneHead}>
      <LpIcon d={laneIcon lane} size={16} tone={lane.slug} />
      <h3 class={LabCss.laneTitle}>{lane.label}</h3>
      <span class={LabCss.laneCount}>{items.length}</span>
    </header>
    <div class={LabCss.laneBody}>
      {items.map fun it =>
        (<DndCard key={it.id} item={it} /> : KeyedView GalleryEvent GalleryField)}
      {showIf items.isEmpty <p class={LabCss.laneEmpty}>Drop a card here</p>}
    </div>
  </section>

/-! ## Virtualized Metric Table -/

def MetricRowView (idx : Nat) : LabView :=
  let r := metricRow idx
  <div class={LabCss.vtRow} data-row={s!"{r.n}"} data-warn={r.warn} --bar-w={s!"{r.barPct}%"}>
    <span class={LabCss.vtNum}>#{r.n}</span>
    <span class={LabCss.vtCase}>{r.caseId}</span>
    <span class={LabCss.vtCell}>{r.latencyMs} ms</span>
    <span class={LabCss.vtCell}>{r.nodes} nodes</span>
    <span class={cx [LabCss.vtCell, LabCss.vtWide]}>Δ {r.deltaMilliPx} mpx</span>
    <span class={LabCss.vtBar}><span class={LabCss.vtBarFill} /></span>
  </div>

def VirtualTable (s : GalleryState) : LabView :=
  let start := metricTable.clampStart s.vtStart
  let top := metricTable.topPx s.vtStart
  let win := metricTable.windowPx s.vtStart
  let bottom := metricTable.bottomPx s.vtStart
  let thumbTop := start * 504 / metricTable.maxStart
  <div class={LabCss.vtCard}>
    <div class={LabCss.vtToolbar}>
      <div class="flex flex-wrap items-center gap-2">
        {jumpTargets.map fun row =>
          (<button key={row} class="btn-action"
                   data-active={jumpStart row == start}
                   onClick={.vtJump row}>
            Row #{row}
          </button> : KeyedView GalleryEvent GalleryField)}
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <button class="btn-action" disabled={start == 0} onClick={.vtPagePrev}>↑ 12 rows</button>
        <button class="btn-action" disabled={start == metricTable.maxStart} onClick={.vtPageNext}>↓ 12 rows</button>
      </div>
    </div>

    <div class={LabCss.vtReadout}>
      <span class="pill-badge" data-tone="primary">Rows #{start + 1} – #{start + metricTable.visible} of {groupThousands metricTable.total}</span>
      <span class={LabCss.vtEquation}>
        top {groupThousands top}px + {metricTable.visible} × {metricTable.rowH}px = {win}px + bottom {groupThousands bottom}px = {groupThousands (top + win + bottom)}px
      </span>
    </div>

    <div class={LabCss.vtFrame}>
      <div class={LabCss.vtHeadRow}>
        <span>Row</span><span>Case</span><span>Latency</span><span>Nodes</span><span class={LabCss.vtWide}>Δ</span><span>Load</span>
      </div>
      <div class={LabCss.vtBody}>
        <div class={LabCss.vtViewport} data-virtual-start={s!"{start}"}>
          <div class={LabCss.vtCanvas}
               --offset-y={s!"-{top}px"}
               --spacer-h={s!"{top}px"}
               --spacer-b={s!"{bottom}px"}>
            <div class={LabCss.vtSpacerTop} />
            {(metricTable.visibleRows s.vtStart).map fun i =>
              (<MetricRowView key={i} idx={i} /> : KeyedView GalleryEvent GalleryField)}
            <div class={LabCss.vtSpacerBottom} />
          </div>
        </div>
        <div class={LabCss.vtRail}>
          <span class={LabCss.vtThumb} --thumb-top={s!"{thumbTop}px"} />
        </div>
      </div>
    </div>
    <p class={LabCss.vtProof}>
      Kernel-checked in Domain.Interactions: metricTable_total_44000 (top + 12 × 44 + bottom = 44,000px for
      every start), metricTable_visible_12, metricTable_in_bounds, and metricTable_jump990 (Row #990 clamps
      to start 988, rows #989 – #1,000). Nat only, zero Float.
    </p>
  </div>

/-! ## Route View -/

def InteractionsLab (s : GalleryState) : LabView :=
  let live := s.keyframesLive
  let liveStr := if live then "true" else "false"
  <div class="flex flex-col gap-4">
    <section class="section-card">
      <div class="section-head">
        <div>
          <p class="section-kicker">Pointer Interactions · Named Message dragDropId = 2</p>
          <h2 class={cx ["section-title", "ahem-toggle-target"]}>Drag &amp; Drop Mini-Lanes</h2>
          <p class="section-sub">
            Drag a card onto another lane. The host reports (dragPayloadId, dropZoneId); the pure Lean
            Domain.dropOnZone moves the card (ids preserved: moveItem_ids). → moves without a pointer.
          </p>
        </div>
        <div class="flex flex-wrap items-center gap-2">
          <span class="pill-badge" data-tone="primary">Moves: {s.dnd.moves}</span>
          <LpIcon d={iconReset} size={16} tone="primary" />
          <button class="btn-action" onClick={.dndReset}>Reset Lanes</button>
        </div>
      </div>
      <p class={LabCss.dndStatus}>{s.dnd.lastEvent}</p>
      <div class={LabCss.laneGrid}>
        {Lane.all.map fun l =>
          (<DndLane key={l.code} s={s} lane={l} /> : KeyedView GalleryEvent GalleryField)}
      </div>
    </section>

    <section class="section-card">
      <div class="section-head">
        <div>
          <p class="section-kicker">Row Virtualization · 1,000 × 44px · 12 Mounted</p>
          <h2 class={cx ["section-title", "ahem-toggle-target"]}>Virtualized CSS Metric Table</h2>
          <p class="section-sub">
            Only 12 deterministic demonstration rows are mounted; latency and delta values are synthetic examples, not measurements. CSS custom-property spacers keep the full 44,000px
            virtual canvas, and the window clamps so it never overruns the last row.
          </p>
        </div>
      </div>
      <VirtualTable s={s} />
    </section>

    <section class="section-card">
      <div class="section-head">
        <div>
          <p class="section-kicker">Vector Icons · Typed SVG · @keyframes</p>
          <h2 class={cx ["section-title", "ahem-toggle-target"]}>Crisp Icons &amp; Live Motion</h2>
          <p class="section-sub">
            Stroked 24×24 viewBox icons stay sharp at 16, 24, 32, and 48px. Pulse, shimmer, and spin
            loops are pure CSS @keyframes.
          </p>
        </div>
        <button class="btn-action" data-active={live} onClick={.toggleKeyframes}>
          {if live then "@keyframes: Running" else "@keyframes: Paused"}
        </button>
      </div>

      <div class={LabCss.iconGrid}>
        {iconCatalog.map fun (k, name, d) =>
          (<div key={k} class={LabCss.iconCell}>
            <div class={LabCss.iconSizes}>
              {iconSizes.map fun px =>
                (<LpIcon key={px} d={d} size={px} tone="primary" /> : KeyedView GalleryEvent GalleryField)}
            </div>
            <span class={LabCss.iconName}>{name}</span>
          </div> : KeyedView GalleryEvent GalleryField)}
      </div>

      <div class={LabCss.motionGrid}>
        <div class={LabCss.motionCard}>
          <span class="section-kicker">Pulse ring</span>
          <div class={LabCss.pulseStage}>
            <span class={LabCss.pulseRing} data-live={liveStr} />
            <span class={LabCss.pulseCore}>
              <LpIcon d={iconActivity} size={24} tone="ink" />
            </span>
          </div>
        </div>
        <div class={LabCss.motionCard}>
          <span class="section-kicker">Skeleton shimmer</span>
          <div class={LabCss.shimmerStack}>
            <span class={LabCss.shimmerBar} data-live={liveStr} data-w="long" />
            <span class={LabCss.shimmerBar} data-live={liveStr} data-w="mid" />
            <span class={LabCss.shimmerBar} data-live={liveStr} data-w="short" />
          </div>
        </div>
        <div class={LabCss.motionCard}>
          <span class="section-kicker">Spin + float</span>
          <div class={LabCss.spinStage}>
            <span class={LabCss.spinner} data-live={liveStr}>
              <LpIcon d={iconTarget} size={32} tone="primary" />
            </span>
            <span class={LabCss.floatChip} data-live={liveStr}>
              <LpIcon d={iconCheck} size={16} tone="pass" />
              float
            </span>
          </div>
        </div>
      </div>
    </section>
  </div>

end Views
