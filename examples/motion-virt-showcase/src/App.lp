import LakeportStyle
import LakeportRouter
import LakeportVirtual

import_css Css from "./app.css"

namespace App
open LakeportStyle Lakeport.Signals LakeportVirtual LakeportRouter

inductive ShowcaseTab where
  | virtualList
  | motionLab
  | nativeNav
  deriving Repr, DecidableEq, Inhabited

inductive ListMode where
  | fixed10k
  | variableFenwick
  | grid10k
  | horizontalStrip
  deriving Repr, DecidableEq, Inhabited

inductive SpringPreset where
  | bouncy
  | snappy
  | gentle
  deriving Repr, DecidableEq, Inhabited

def SpringPreset.config : SpringPreset → SpringConfig
  | .bouncy => .bouncy
  | .snappy => .snappy
  | .gentle => .gentle

def SpringPreset.label : SpringPreset → String
  | .bouncy => "Bouncy (k=260, d=14)"
  | .snappy => "Snappy (k=380, d=30)"
  | .gentle => "Gentle (k=120, d=18)"

/-- Pre-built 100 section header indices (every 100 rows across 10,000 items). -/
def initialSectionHeaders : Array Nat :=
  Array.ofFn (n := 100) fun i => i.val * 100

/-- Deterministic variable heights for 2,000-row Fenwick benchmark/demo (52px..116px). -/
def initialVarHeights : Array Nat :=
  Array.ofFn (n := 2000) fun i =>
    if i.val % 50 == 0 then 40 else 52 + ((i.val * 19) % 4) * 20

def varSectionHeaders : Array Nat :=
  Array.ofFn (n := 40) fun i => i.val * 50

structure AppState where
  tab              : ShowcaseTab := .virtualList
  listMode         : ListMode := .fixed10k
  fixedList        : VirtualListState := VirtualListState.mkFixed 10000 56 440 4 .vertical initialSectionHeaders
  varList          : VirtualListState := VirtualListState.mkVariable initialVarHeights 64 440 4 .vertical varSectionHeaders
  horizList        : VirtualListState := VirtualListState.mkFixed 10000 170 900 3 .horizontal
  gridCfg          : VirtualGridConfig := { itemCount := 10000, columns := 3, rowExtentPx := 128, rowGapPx := 12, viewportExtentPx := 440, overscanRows := 2 }
  prependedBatches : Nat := 0
  endReachedFires  : Nat := 0
  springPreset     : SpringPreset := .bouncy
  gestureKind      : GestureKind := .pan
  swipeDeckIdx     : Nat := 0
  navStack         : InteractiveStackState String := InteractiveStackState.ofRoot "Inbox" .iosEdgeSwipe
  sheet            : BottomSheetState := {}
  splitView        : SplitViewState := { viewportWidthPx := 1024, breakpointPx := 768 }
  chrome           : SystemPreferences := {
    colorScheme := .dark,
    reducedMotion := false,
    displayRefreshHz := 120,
    safeArea := .zero,
    statusBar := { style := .lightContent, hidden := false },
    titlebar := { title := "Lakeport Motion & Virtualization", subtitle := some "10k Rows · 120Hz Springs" }
  }
  commitCount      : Nat := 0
  lastEventNote    : String := "Ready — 0 Lean round-trips during 120Hz gestures"
  deriving DecidableEq

inductive Event where
  | selectTab (t : ShowcaseTab)
  | setListMode (m : ListMode)
  | onVirtualScroll
  | jumpToIndex (idx : Nat)
  | scrollDelta (deltaPx : Int)
  | prependChat50
  | measureGrowVisible
  | setSpringPreset (p : SpringPreset)
  | setGestureKind (k : GestureKind)
  | nextDeckCard
  | pushScreen (name : String)
  | setBackMode (m : BackGestureMode)
  | simulateBackProgress (permille : Nat) (commit : Bool)
  | popBack
  | openSheet (detentIdx : Nat)
  | snapSheet (detentIdx : Nat)
  | dismissSheet
  | toggleSplitWidth
  | toggleSplitSidebar
  | toggleTheme
  | toggleReducedMotion
  | cycleSafeArea
  | cycleStatusBar
  deriving Repr, DecidableEq

def desktopMenuBar : NativeMenuBar :=
  { menus := [
      { title := "File", items := [
          { id := "prepend", label := "Prepend 50 Chat Rows", accelerator := some "Cmd+P" },
          { id := "reset", label := "Jump to Top", accelerator := some "Cmd+0" }
        ] },
      { title := "View", items := [
          { id := "split", label := "Toggle Split Sidebar", accelerator := some "Cmd+\\" },
          { id := "theme", label := "Switch Theme", accelerator := some "Cmd+T" }
        ] },
      { title := "Motion", items := [
          { id := "reduced", label := "Toggle Reduced Motion", accelerator := some "Cmd+R" }
        ] }
    ] }

def activeList (s : AppState) : VirtualListState :=
  match s.listMode with
  | .fixed10k => s.fixedList
  | .variableFenwick => s.varList
  | .horizontalStrip => s.horizList
  | .grid10k => s.fixedList

def updateActiveList (s : AppState) (f : VirtualListState → VirtualListState) : AppState :=
  match s.listMode with
  | .fixed10k =>
    let next := f s.fixedList
    let (fired, checked) := next.checkEndReached
    { s with fixedList := checked, endReachedFires := s.endReachedFires + (if fired then 1 else 0) }
  | .variableFenwick =>
    let next := f s.varList
    let (fired, checked) := next.checkEndReached
    { s with varList := checked, endReachedFires := s.endReachedFires + (if fired then 1 else 0) }
  | .horizontalStrip =>
    let next := f s.horizList
    let (fired, checked) := next.checkEndReached
    { s with horizList := checked, endReachedFires := s.endReachedFires + (if fired then 1 else 0) }
  | .grid10k => s

def step (s : AppState) (ev : Event) (payload : ViewApi.ElementEvent) : AppState :=
  let s0 := { s with commitCount := s.commitCount + 1 }
  match ev with
  | .selectTab t => { s0 with tab := t, lastEventNote := s!"Switched tab" }
  | .setListMode m => { s0 with listMode := m, lastEventNote := "Changed virtualization mode" }
  | .onVirtualScroll =>
    match payload.kind, payload.data with
    | .scroll, sd =>
      let rawPx : Nat :=
        if s0.listMode == .horizontalStrip then Int.toNat (sd.x / 1000)
        else Int.toNat (sd.y / 1000)
      if s0.listMode == .grid10k then
        { s0 with gridCfg := { s0.gridCfg with scrollOffsetPx := rawPx } }
      else
        updateActiveList s0 (·.setScrollOffset rawPx)
    | _, _ => s0
  | .jumpToIndex idx =>
    if s0.listMode == .grid10k then
      let row := idx / max 1 s0.gridCfg.columns
      let off := row * (s0.gridCfg.rowExtentPx + s0.gridCfg.rowGapPx)
      { s0 with gridCfg := { s0.gridCfg with scrollOffsetPx := off }, lastEventNote := s!"O(1)/O(log N) jump to item #{idx}" }
    else
      let s1 := updateActiveList s0 (·.scrollToIndex idx)
      { s1 with lastEventNote := s!"O(log N) scrollToIndex #{idx}" }
  | .scrollDelta d =>
    if s0.listMode == .grid10k then
      let nextOff : Nat :=
        if d ≥ 0 then s0.gridCfg.scrollOffsetPx + d.toNat
        else s0.gridCfg.scrollOffsetPx - (-d).toNat
      { s0 with gridCfg := { s0.gridCfg with scrollOffsetPx := nextOff } }
    else
      updateActiveList s0 fun l =>
        let nextOff : Nat :=
          if d ≥ 0 then l.scrollOffsetPx + d.toNat
          else l.scrollOffsetPx - (-d).toNat
        l.setScrollOffset nextOff
  | .prependChat50 =>
    let heights := Array.replicate 50 56
    let s1 := updateActiveList s0 (·.prependItems heights)
    { s1 with
      prependedBatches := s1.prependedBatches + 1,
      lastEventNote := "Prepended 50 chat items — scrollOffset anchored (+2800px) with zero jump!" }
  | .measureGrowVisible =>
    let r := s0.varList.computeRange
    let targetIdx := r.startIdx + 1
    let curH := s0.varList.itemExtent targetIdx
    let nextH := if curH > 140 then 64 else curH + 48
    { s0 with
      listMode := .variableFenwick,
      varList := s0.varList.measureItem targetIdx nextH true,
      lastEventNote := s!"Fenwick O(log N) update: item #{targetIdx} resized {curH}px -> {nextH}px" }
  | .setSpringPreset p =>
    { s0 with springPreset := p, lastEventNote := s!"Spring preset: {p.label}" }
  | .setGestureKind k =>
    { s0 with gestureKind := k, lastEventNote := s!"UI-thread gesture mode: {k.asString}" }
  | .nextDeckCard =>
    { s0 with swipeDeckIdx := s0.swipeDeckIdx + 1, lastEventNote := s!"Swiped card #{s0.swipeDeckIdx + 1}" }
  | .pushScreen name =>
    { s0 with navStack := s0.navStack.push name, lastEventNote := s!"Pushed screen: {name}" }
  | .setBackMode m =>
    { s0 with navStack := { s0.navStack with mode := m }, lastEventNote := "Switched platform back gesture mode" }
  | .simulateBackProgress permille commit =>
    let st1 := (s0.navStack.beginEdgeSwipe).updateBackProgress permille
    let st2 := if commit then st1.finishEdgeSwipe 0 else st1.cancelSwipeBack
    { s0 with
      navStack := st2,
      lastEventNote := if commit then s!"Back gesture finished at {permille}/1000" else "Back gesture cancelled (stack preserved)" }
  | .popBack =>
    { s0 with navStack := s0.navStack.commitSwipeBack, lastEventNote := "Popped stack screen" }
  | .openSheet idx =>
    { s0 with sheet := s0.sheet.openAt idx, lastEventNote := s!"Opened bottom sheet at detent #{idx}" }
  | .snapSheet idx =>
    { s0 with sheet := s0.sheet.snapTo idx, lastEventNote := s!"Snapped bottom sheet to detent #{idx}" }
  | .dismissSheet =>
    { s0 with sheet := s0.sheet.dismiss, lastEventNote := "Dismissed bottom sheet" }
  | .toggleSplitWidth =>
    let nextW := if s0.splitView.viewportWidthPx ≥ 768 then 390 else 1024
    { s0 with splitView := s0.splitView.setViewportWidth nextW, lastEventNote := s!"Viewport width: {nextW}px" }
  | .toggleSplitSidebar =>
    { s0 with splitView := s0.splitView.toggleSidebar, lastEventNote := "Toggled split-view sidebar" }
  | .toggleTheme =>
    let nextScheme : ColorScheme := match s0.chrome.colorScheme with | .dark => .light | .light => .dark
    { s0 with chrome := { s0.chrome with colorScheme := nextScheme }, lastEventNote := s!"Theme: {nextScheme.asString}" }
  | .toggleReducedMotion =>
    let rm := !s0.chrome.reducedMotion
    { s0 with chrome := { s0.chrome with reducedMotion := rm }, lastEventNote := s!"Reduced motion: {rm}" }
  | .cycleSafeArea =>
    let nextSa : SafeAreaInsets :=
      if s0.chrome.safeArea == .zero then .iosPortrait
      else if s0.chrome.safeArea == .iosPortrait then .androidEdgeToEdge
      else .zero
    { s0 with chrome := { s0.chrome with safeArea := nextSa }, lastEventNote := s!"Safe area top={nextSa.top}px bottom={nextSa.bottom}px" }
  | .cycleStatusBar =>
    let nextStyle : StatusBarStyle := match s0.chrome.statusBar.style with
      | .default => .lightContent
      | .lightContent => .darkContent
      | .darkContent => .default
    { s0 with
      chrome := { s0.chrome with statusBar := { s0.chrome.statusBar with style := nextStyle } },
      lastEventNote := s!"Status bar style: {nextStyle.asString}" }

def statPill (label val : String) : StyledView Event Unit :=
  <div class={Css.statPill}>
    <span class={Css.statLabel}>{label}</span>
    <span class={Css.statVal}>{val}</span>
  </div>

def viewVirtualBody (s : AppState) : StyledView Event Unit :=
  match s.listMode with
  | .grid10k =>
    renderVirtualGrid s.gridCfg Css.viewport Css.gridBody Css.spacer Event.onVirtualScroll fun idx =>
      LakeportStyle.keyed idx (
        <div class={Css.gridCard} data-lp-virtual-index={toString idx}>
          <span class={Css.rowTitle}>{s!"Grid Card #{idx}"}</span>
          <span class={Css.rowMeta}>{s!"Row {idx / 3} · Col {idx % 3}"}</span>
        </div>
      )
  | .horizontalStrip =>
    renderVirtualList s.horizList Css.viewportHoriz Css.trackHoriz Css.spacerHoriz Event.onVirtualScroll fun idx =>
      LakeportStyle.keyed idx (
        <div class={Css.horizCard} data-lp-virtual-index={toString idx}>
          <span class={Css.rowTitle}>{s!"Card #{idx}"}</span>
          <span class={Css.rowMeta}>{s!"x={s.horizList.offsetOf idx}px"}</span>
        </div>
      )
  | .fixed10k | .variableFenwick =>
    let curList := activeList s
    let stickyFn : Nat → Nat → StyledView Event Unit := fun hIdx pushPx =>
      <div class={Css.stickyHeader}>
        {s!"Pinned Section Header #{hIdx} (push-off: {pushPx}px · Fenwick O(log N))"}
      </div>
    renderVirtualList curList Css.viewport Css.track Css.spacer Event.onVirtualScroll (fun idx =>
      let hPx := curList.itemExtent idx
      let isHeader := (if s.listMode == .variableFenwick then idx % 50 == 0 else idx % 100 == 0)
      LakeportStyle.keyed idx (
        <div class={if isHeader then Css.rowSection else Css.row}
             data-lp-virtual-index={toString idx}>
          <span class={Css.rowTitle}>
            {if isHeader then s!"Section #{idx}" else s!"Item #{idx} — Lakeport Windowed Feed"}
          </span>
          <span class={Css.rowMeta}>{s!"height={hPx}px · y={curList.offsetOf idx}px"}</span>
        </div>
      )) (some stickyFn) 36

def viewVirtualTab (s : AppState) : StyledView Event Unit :=
  let list := activeList s
  let r := list.computeRange
  let sticky := list.computeStickyHeader 36
  let gridR := computeVirtualGridRange s.gridCfg
  let mountedCount := if s.listMode == .grid10k then gridR.endItem - gridR.startItem else r.mountedCount
  let totalCount := if s.listMode == .grid10k then s.gridCfg.itemCount else list.count
  let scrollPx := if s.listMode == .grid10k then s.gridCfg.scrollOffsetPx else list.scrollOffsetPx
  let body := viewVirtualBody s
  <section class={Css.content}>
    <div class={Css.hudRow}>
      {statPill "Total Dataset" (toString totalCount)}
      {statPill "Mounted Nodes" (toString mountedCount)}
      {statPill "Visible Window" (if s.listMode == .grid10k then s!"[{gridR.startItem}, {gridR.endItem})" else s!"[{r.startIdx}, {r.endIdx})")}
      {statPill "Scroll Offset" s!"{scrollPx}px"}
      {statPill "Anchor Epoch" s!"#{list.anchorEpoch} (+{list.lastAnchorDeltaPx}px)"}
      {statPill "Sticky Section" (match sticky.activeHeaderIdx with | some h => s!"Section #{h}" | none => "None")}
    </div>
    <div class={Css.controlsRow}>
      <button class={if s.listMode == .fixed10k then Css.btnPrimary else Css.btn} onClick={Event.setListMode .fixed10k}>Fixed 10,000 Rows</button>
      <button class={if s.listMode == .variableFenwick then Css.btnPrimary else Css.btn} onClick={Event.setListMode .variableFenwick}>Fenwick Variable Heights</button>
      <button class={if s.listMode == .grid10k then Css.btnPrimary else Css.btn} onClick={Event.setListMode .grid10k}>10,000-Item 3-Col Grid</button>
      <button class={if s.listMode == .horizontalStrip then Css.btnPrimary else Css.btn} onClick={Event.setListMode .horizontalStrip}>Horizontal Strip</button>
    </div>
    <div class={Css.controlsRow}>
      <button class={Css.btn} onClick={Event.jumpToIndex 0}>Jump #0</button>
      <button class={Css.btn} onClick={Event.jumpToIndex 1000}>Jump #1,000</button>
      <button class={Css.btn} onClick={Event.jumpToIndex 5000}>Jump #5,000</button>
      <button class={Css.btn} onClick={Event.jumpToIndex 9985}>Jump #9,985</button>
      <button class={Css.btn} onClick={Event.scrollDelta (-320)}>Scroll Up</button>
      <button class={Css.btn} onClick={Event.scrollDelta 320}>Scroll Down</button>
      <button class={Css.btnPrimary} onClick={Event.prependChat50}>Prepend 50 Chat Items (Anchor)</button>
      <button class={Css.btn} onClick={Event.measureGrowVisible}>Resize Variable Item (+48px)</button>
    </div>
    {body}
  </section>

def viewMotionTab (s : AppState) : StyledView Event Unit :=
  let resolved := resolveForReducedMotion (useReducedMotion s.chrome) (.withSpring 120000 s.springPreset.config)
  let resolvedLabel := match resolved with | .immediate _ => "Immediate (Reduced Motion)" | _ => s.springPreset.label
  let surfSpec : MotionSurfaceSpec := {
    surfaceId := 1,
    gestureKind := s.gestureKind,
    spring := s.springPreset.config,
    reducedMotion := useReducedMotion s.chrome,
    detentsPx := [48, 240, 380],
    dismissible := true,
    maxDragPx := 220,
    snapThresholdPx := 110
  }
  <section class={Css.content}>
    <div class={Css.hudRow}>
      {statPill "Target Refresh" s!"{s.chrome.displayRefreshHz}Hz"}
      {statPill "Lean Commits" (toString s.commitCount)}
      {statPill "Active Physics" resolvedLabel}
      {statPill "Gesture Mode" s.gestureKind.asString}
      {statPill "Deck Card" s!"#{s.swipeDeckIdx + 1}"}
    </div>
    <div class={Css.controlsRow}>
      <button class={if s.springPreset == .bouncy then Css.btnPrimary else Css.btn} onClick={Event.setSpringPreset .bouncy}>Bouncy Spring</button>
      <button class={if s.springPreset == .snappy then Css.btnPrimary else Css.btn} onClick={Event.setSpringPreset .snappy}>Snappy Spring</button>
      <button class={if s.springPreset == .gentle then Css.btnPrimary else Css.btn} onClick={Event.setSpringPreset .gentle}>Gentle Spring</button>
      <button class={if s.gestureKind == .pan then Css.btnPrimary else Css.btn} onClick={Event.setGestureKind .pan}>Pan + Spring Back</button>
      <button class={if s.gestureKind == .swipe then Css.btnPrimary else Css.btn} onClick={Event.setGestureKind .swipe}>Swipe-to-Dismiss</button>
      <button class={if s.gestureKind == .edgeSwipeBack then Css.btnPrimary else Css.btn} onClick={Event.setGestureKind .edgeSwipeBack}>Edge Swipe Back</button>
      <button class={if s.chrome.reducedMotion then Css.btnPrimary else Css.btn} onClick={Event.toggleReducedMotion}>
        {if s.chrome.reducedMotion then "Reduced Motion: ON" else "Reduced Motion: OFF"}
      </button>
    </div>
    <div class={Css.panel}>
      <h2 class={Css.panelTitle}>120Hz UI-Thread Draggable Spring Surface</h2>
      <p class={Css.brandSub}>
        Drag and fling the card below. Pointer tracking and RK4 spring integration run directly on the UI thread (rAF / GdkFrameClock / CADisplayLink / Choreographer) with 0 Lean round-trips per frame.
      </p>
      <div class={Css.motionStage}>
        {motionSurface surfSpec { className := Css.springCard } [
          LakeportStyle.child (<span class={Css.rowTitle}>{s!"Draggable Spring Card #{s.swipeDeckIdx + 1}"}</span>),
          LakeportStyle.child (<span class={Css.rowMeta}>{s!"Mode: {s.gestureKind.asString} · {resolvedLabel}"}</span>),
          LakeportStyle.child (<span class={Css.rowMeta}>Drag or fling — springs back at 120Hz</span>)
        ]}
      </div>
      <div class={Css.controlsRow}>
        <button class={Css.btn} onClick={Event.nextDeckCard}>Advance Deck Card</button>
      </div>
    </div>
  </section>

def viewBottomSheetCard (sheet : BottomSheetState) : StyledView Event Unit :=
  <div class={Css.sheetBackdrop}>
    <div class={Css.sheetGrabber} />
    <h3 class={Css.panelTitle}>{s!"Bottom Sheet — Detent: {sheet.activeDetentLabel} ({sheet.activeOffsetPx}px)"}</h3>
    <p class={Css.rowMeta}>{s!"Backdrop opacity: {sheet.backdropOpacityPermille}/1000 · Dismissible: {sheet.dismissible}"}</p>
    <div class={Css.controlsRow}>
      <button class={Css.btn} onClick={Event.snapSheet 0}>Snap Full</button>
      <button class={Css.btn} onClick={Event.snapSheet 1}>Snap Half</button>
      <button class={Css.btn} onClick={Event.snapSheet 2}>Snap Peek</button>
      <button class={Css.btnPrimary} onClick={Event.dismissSheet}>Dismiss Sheet</button>
    </div>
  </div>

def viewNavSidebar (s : AppState) : StyledView Event Unit :=
  <div class={Css.panel}>
    <h3 class={Css.panelTitle}>Master Sidebar</h3>
    <p class={Css.rowMeta}>{s!"Stack depth: {s.navStack.router.stackDepth}"}</p>
    <button class={Css.btn} onClick={Event.pushScreen "Thread #42"}>Push Thread #42</button>
    <button class={Css.btn} onClick={Event.pushScreen "Profile Settings"}>Push Settings</button>
    <button class={Css.btnPrimary} onClick={Event.openSheet 1}>Open Bottom Sheet</button>
  </div>

def viewNavDetail (s : AppState) : StyledView Event Unit :=
  let backModeStr := match s.navStack.mode with
    | .iosEdgeSwipe => "iOS Edge Swipe-Back"
    | .androidPredictiveBack => "Android Predictive Back"
  let sheetView := showIf s.sheet.isOpen (viewBottomSheetCard s.sheet)
  <div class={Css.panel}>
    <h2 class={Css.panelTitle}>{s!"Active Route: {s.navStack.router.activeRoute}"}</h2>
    <p class={Css.rowMeta}>{s!"Stack depth={s.navStack.router.stackDepth} · Back mode: {backModeStr} · Can swipe back: {s.navStack.canSwipeBack}"}</p>
    <div class={Css.controlsRow}>
      <button class={Css.btnPrimary} onClick={Event.pushScreen s!"Detail #{s.navStack.router.stackDepth}"}>Push Detail Screen</button>
      <button class={Css.btn} onClick={Event.popBack}>Pop Stack</button>
      <button class={Css.btn} onClick={Event.setBackMode .iosEdgeSwipe}>iOS Edge Swipe</button>
      <button class={Css.btn} onClick={Event.setBackMode .androidPredictiveBack}>Android Predictive Back</button>
      <button class={Css.btn} onClick={Event.simulateBackProgress 220 false}>Edge Drag 22% (Cancel)</button>
      <button class={Css.btnPrimary} onClick={Event.simulateBackProgress 480 true}>Edge Drag 48% (Commit Pop)</button>
    </div>
    <div class={Css.controlsRow}>
      <button class={Css.btnPrimary} onClick={Event.openSheet 0}>Sheet: Full (48px)</button>
      <button class={Css.btnPrimary} onClick={Event.openSheet 1}>Sheet: Half (240px)</button>
      <button class={Css.btnPrimary} onClick={Event.openSheet 2}>Sheet: Peek (380px)</button>
      <button class={Css.btn} onClick={Event.toggleSplitWidth}>{s!"Viewport: {s.splitView.viewportWidthPx}px"}</button>
      <button class={Css.btn} onClick={Event.toggleSplitSidebar}>Toggle Sidebar</button>
    </div>
    {sheetView}
  </div>

def viewNavChromeTab (s : AppState) : StyledView Event Unit :=
  let sa := useSafeAreaInsets s.chrome
  let splitViewNode := renderSplitView s.splitView Css.splitShell Css.splitSidebar Css.splitDetail (viewNavSidebar s) (viewNavDetail s)
  <section class={Css.content}>
    <div class={Css.panel}>
      <h2 class={Css.panelTitle}>System Chrome, Safe-Area Insets & Desktop Menu Bar</h2>
      <div class={Css.hudRow}>
        {statPill "Color Scheme" (useSystemTheme s.chrome).asString}
        {statPill "Reduced Motion" (toString (useReducedMotion s.chrome))}
        {statPill "Safe Area" s!"T:{sa.top} B:{sa.bottom} L:{sa.left} R:{sa.right}"}
        {statPill "Status Bar" s.chrome.statusBar.style.asString}
      </div>
      <div class={Css.controlsRow}>
        <button class={Css.btn} onClick={Event.toggleTheme}>Switch Light/Dark Theme</button>
        <button class={Css.btn} onClick={Event.toggleReducedMotion}>Toggle Reduced Motion</button>
        <button class={Css.btn} onClick={Event.cycleSafeArea}>Cycle Safe-Area Insets (Desktop/iOS/Android)</button>
        <button class={Css.btn} onClick={Event.cycleStatusBar}>Cycle Status Bar Style</button>
      </div>
      <p class={Css.rowMeta}>{s!"Desktop Native Menu Spec (NSMenu/GMenu/HMENU): {desktopMenuBar.encodeCompact}"}</p>
    </div>
    {splitViewNode}
  </section>

def view (s : AppState) : StyledView Event Unit :=
  let rootCls := match useSystemTheme s.chrome with | .dark => Css.root | .light => Css.rootLight
  let tabs : List (TabSpec ShowcaseTab) := [
    { id := .virtualList, key := 1, label := "10k VirtualList & Grid", badge := some "10k" },
    { id := .motionLab,   key := 2, label := "120Hz Motion & Gestures", badge := some "120Hz" },
    { id := .nativeNav,   key := 3, label := "Native Nav & Chrome", badge := some (toString s.navStack.router.stackDepth) }
  ]
  withSystemChrome s.chrome rootCls [
    LakeportStyle.child (
      <div class={Css.menuBar}>
        <span class={Css.menuTitle}>File</span>
        <span class={Css.menuTitle}>View</span>
        <span class={Css.menuTitle}>Motion</span>
        <span class={Css.rowMeta}>{s!"· {s.lastEventNote}"}</span>
      </div>
    ),
    LakeportStyle.child (
      <header class={Css.topBar}>
        <div>
          <h1 class={Css.brandTitle}>Lakeport — Virtualization, 120Hz Motion & Native Chrome</h1>
          <p class={Css.brandSub}>Compiled Lean Wasm + UI-Thread C11/rAF Springs + O(log N) Fenwick VirtualList</p>
        </div>
        <span class={Css.rowMeta}>{s!"Commits: {s.commitCount}"}</span>
      </header>
    ),
    LakeportStyle.child (
      renderNativeTabBar tabs s.tab Css.tabBar
        (if s.tab == .virtualList then Css.tabBtn else Css.tabBtn) Event.selectTab
    ),
    LakeportStyle.child (
      match s.tab with
      | .virtualList => viewVirtualTab s
      | .motionLab   => viewMotionTab s
      | .nativeNav   => viewNavChromeTab s
    )
  ]

def app : StyledApp AppState Unit Event Unit Term where
  initial := fun _ => {}
  view := view
  handleEvent := fun s ev payload => some (step s ev payload, [])
  edit := fun _ _ _ => none
  message := fun s _ => (s, [])
  decodeNamed := fun _ _ => .error (.codec .badTag)
  commandImage := fun _ => Named.natCommandImage
  appCommit := fun s => s.commitCount
  descriptor := "motion-virt-showcase/1"

end App
