import LakeportRouter
import Routes
import Domain.Board
import Domain.Motion
import Components.TaskCard
import Components.MotionLab
import Components.Hint
import UiKit.Badge
/-!
# `App` — Workspace Board + Router Architecture + Motion Lab

A responsive multi-surface workspace showcasing:
1. the pure `Domain.Board` Kanban board (quick add, live search, filters, drag-and-drop, and
   `FLIP identity` card motion across columns),
2. `LakeportRouter` (verified `LawfulUrlCodec`, tabs, navigation stacks, responsive sheets,
   slide-over drawers, and Web History / Android Back integration),
3. the interactive `Components.MotionLab` (`FLIP identity` FLIP layout grid, cubic-bezier
   `transform` presets, and live `@keyframes` loops).

Named messages:
* `1` = the host acknowledged a released save command (`Nat` revision),
* `2` = drag and drop (`(taskId, columnCode)`, Doc 136 §1.2),
* `3` = router `navigate` (`url : String`),
* `4` = router `back`.
-/
namespace App
open Lakeport.Signals LakeportStyle LakeportRouter Routes Domain.Board Domain.Motion Components UiKit
open Lakeport.DataCodec (Bytes)

/-! ## Application state and events -/

structure AppState where
  board : BoardState
  router : RouterState AppRoute
  motion : MotionState

inductive AppEvent where
  | board (e : BoardEvent)
  | motion (e : MotionEvent)
  | goTo (r : AppRoute)
  | pushStack
  | popStack
  | toggleDrawer
  | closeDrawer
  | stepBack

abbrev BV := StyledView BoardEvent BoardField
abbrev AV := StyledView AppEvent BoardField

def liftBoard (v : BV) : AV := v.map AppEvent.board id

/-! ## Pure state synchronization (Board <-> Router <-> Motion) -/

def initialState : AppState where
  board := Domain.Board.initial
  router := RouterState.ofRoot .board
  motion := Domain.Motion.initial

def firstTaskId (b : BoardState) : Nat :=
  if b.tasks.any (fun t => t.id == 1) then 1
  else match b.tasks with
    | t :: _ => t.id
    | [] => 1

def syncRouterAfterBoard (r : RouterState AppRoute) (b : BoardState) (e : BoardEvent) : RouterState AppRoute :=
  match e with
  | .openDetails id =>
    if b.selectedId == some id then (r.setDrawer false).openSheet (.taskDetail id) else r
  | .closeDetails => r.closeSheet
  | .deleteTask => r.closeSheet
  | _ => if b.selectedId.isNone then r.closeSheet else r

def applyNavigateRoute (s : AppState) (r : AppRoute) : AppState :=
  match r with
  | .taskDetail id =>
    let sel := if s.board.tasks.any (fun t => t.id == id) then some id else none
    { s with
      board := { s.board with selectedId := sel }
      router := (s.router.setDrawer false).openSheet (.taskDetail id) }
  | _ =>
    { s with
      board := { s.board with selectedId := none }
      router := navigateAppRoute s.router r }

def applyNavigateUrl (s : AppState) (url : String) : AppState :=
  match parseLocation url with
  | some l =>
    let next := applyNavigateRoute s l.route
    { next with router := next.router.withLocation l }
  | none => s

def applyBackStep (s : AppState) : AppState :=
  let r' := s.router.applyBack
  let b' := if r'.sheet.isNone then { s.board with selectedId := none } else s.board
  { s with board := b', router := r' }

def saves (s : AppState) (revs : List Nat) : AppState × List Term :=
  (s, revs.map Term.nat)

def applyAppEvent (s : AppState) : AppEvent → AppState × List Term
  | .board e =>
    let (b', revs) := Domain.Board.applyEvent s.board e
    let r' := syncRouterAfterBoard s.router b' e
    saves { s with board := b', router := r' } revs
  | .motion e =>
    ({ s with motion := Domain.Motion.applyEvent s.motion e }, [])
  | .goTo r =>
    (applyNavigateRoute s r, [])
  | .pushStack =>
    (applyNavigateRoute s (.routerStep (nextStackDepth s.router)), [])
  | .popStack =>
    ({ s with router := s.router.popStack }, [])
  | .toggleDrawer =>
    ({ s with router := s.router.toggleDrawer }, [])
  | .closeDrawer =>
    ({ s with router := s.router.setDrawer false }, [])
  | .stepBack =>
    (applyBackStep s, [])

def applyAppEdit (s : AppState) (f : BoardField) (text : String) : Option (AppState × List Term) :=
  (Domain.Board.applyEdit s.board f text).map fun (b', revs) =>
    saves { s with board := b' } revs

/-! ## Kanban Board pieces -/

def filterChip (s : BoardState) (f : FilterMode) (label : String) (n : Nat) : BV :=
  <button class="chip" data-active={s.filter == f} onClick={.setFilter f}>{label} · {n}</button>

def priorityPicker (current : Priority) (press : Priority → BoardEvent) : BV :=
  <div class="segmented">
    {Priority.all.map fun p =>
      <button key={p.code} class="seg" data-active={current == p} data-priority={p.slug} onClick={press p}>{p.name}</button>}
  </div>

def statusPicker (current : Column) : BV :=
  <div class="segmented">
    {Column.all.map fun c =>
      <button key={c.code} class="seg" data-active={current == c} onClick={.setTaskColumn c}>{c.name}</button>}
  </div>

def composerView (s : BoardState) : BV :=
  <section class="composer">
    <div class="composer-row">
      <input class="field composer-input" label="New task title" placeholder="Add a new task…"
             value={s.draftTitle} field={.newTitle} error={s.draftError}
             data-invalid={s.draftError.isSome} onKeyDown={.addTask} />
      {priorityPicker s.draftPriority .setDraftPriority}
      <button class="btn btn-primary" data-action="add-task" onClick={.addTask}>Add task</button>
    </div>
    {match s.draftError with
     | some e => some <p class="field-error">{e}</p>
     | none => none}
  </section>

def toolbarView (s : BoardState) : BV :=
  <section class="toolbar">
    <input class="field search" label="Search tasks" placeholder="Search tasks or notes…"
           value={s.searchQuery} field={.search} />
    <div class="chips">
      {filterChip s .all "All" s.tasks.length}
      {filterChip s .active "Active" (activeCount s)}
      {filterChip s .highOnly "High priority" (highCount s)}
      <button class="btn btn-ghost" disabled={countIn .done s.tasks == 0} onClick={.clearDone}>Clear done</button>
    </div>
  </section>

def BoardColumn (board : BoardState) (column : Column) : BV :=
  let cards := visible board column
  <section class="column" data-column={column.slug} dropZone={some column.code}>
    <header class="column-head">
      <span class="column-dot" data-column={column.slug} />
      <h2 class="column-title">{column.name}</h2>
      <span class="count">{cards.length}</span>
    </header>
    <div class="column-body">
      {cards.map fun t => <TaskCard key={t.id} task={t} selected={board.selectedId == some t.id} />}
      {showIf cards.isEmpty
        <p class="empty">{if filtering board then "No matching tasks" else "Nothing here yet"}</p>}
    </div>
  </section>

def BoardColumnApp (board : BoardState) (column : Column) : AV :=
  liftBoard (BoardColumn board column)

def boardTabView (s : BoardState) : AV :=
  <main class="board-main">
    {liftBoard (composerView s)}
    {liftBoard (toolbarView s)}
    <div class="board">
      {Column.all.map fun c => <BoardColumnApp key={c.code} board={s} column={c} />}
    </div>
  </main>

/-! ## Header, Navigation Tabs, Responsive Sheet, Drawer & Router Lab -/

def isRouterTabActive (r : RouterState AppRoute) : Bool :=
  r.root.route == .router || (match r.stackTop with | .routerStep _ => true | _ => false)

def mainTabs (s : AppState) : List (TabItem AppEvent) := [
  { key := 0
    label := "Board"
    badge := some s!"{s.board.tasks.length}"
    active := s.router.root.route == .board
    onPress := .goTo .board },
  { key := 1
    label := "Motion Lab"
    badge := none
    active := s.router.root.route == .motion
    onPress := .goTo .motion },
  { key := 2
    label := "Router"
    badge := if s.router.stackDepth > 1 then some s!"{s.router.stackDepth}" else none
    active := isRouterTabActive s.router
    onPress := .goTo .router }
]

def drawerItems (s : AppState) : List (TabItem AppEvent) :=
  let tid := firstTaskId s.board
  [
    { key := 0
      label := "Workspace Board"
      badge := some "/board"
      active := s.router.root.route == .board && s.router.sheet.isNone
      onPress := .goTo .board },
    { key := 1
      label := "Motion Lab"
      badge := some "/motion"
      active := s.router.root.route == .motion && s.router.sheet.isNone
      onPress := .goTo .motion },
    { key := 2
      label := "Router Architecture"
      badge := if s.router.stackDepth > 1 then some s!"Depth {s.router.stackDepth}" else some "/router"
      active := isRouterTabActive s.router && s.router.sheet.isNone
      onPress := .goTo .router },
    { key := 3
      label := "Push Stack Screen #1"
      badge := some "/router/stack/1"
      active := s.router.stackTop == .routerStep 1
      onPress := .goTo (.routerStep 1) },
    { key := 4
      label := s!"Task #{tid} Sheet"
      badge := some s!"/board/task/{tid}"
      active := s.router.sheet.map (·.route) == some (.taskDetail tid)
      onPress := .goTo (.taskDetail tid) }
  ]

/-! ## Vector icons (typed SVG element model: typed roots and shape properties)

Icons are presentation only: every one sits next to text that carries the same meaning, and none is
inside a `<button>` (a `StyledView` button carries a `String` label, not children). -/

/-- Kanban board mark (three columns of decreasing height). -/
def brandIcon : AV :=
  <svg class="icon icon-brand" viewBox="0 0 24 24">
    <path d="M4 4h4v16H4zM10 4h4v11h-4zM16 4h4v7h-4z"
          fill="none" stroke="currentColor" strokeWidth="2" />
  </svg>

/-- Saved: a check mark. -/
def savedIcon : AV :=
  <svg class="icon icon-status" viewBox="0 0 24 24">
    <path d="M5 12.5l4.5 4.5L19 7.5"
          fill="none" stroke="currentColor" strokeWidth="2.5" />
  </svg>

/-- Saving: an open sync arc with an arrow head. -/
def savingIcon : AV :=
  <svg class="icon icon-status" viewBox="0 0 24 24">
    <path d="M20 12a8 8 0 1 1-2.34-5.66M20 4v5h-5"
          fill="none" stroke="currentColor" strokeWidth="2.25" />
  </svg>

/-- Route: a link glyph for the canonical URL pill. -/
def routeIcon : AV :=
  <svg class="icon icon-route" viewBox="0 0 24 24">
    <path d="M10 14a4 4 0 0 0 5.66 0l3-3a4 4 0 0 0-5.66-5.66l-1 1M14 10a4 4 0 0 0-5.66 0l-3 3a4 4 0 0 0 5.66 5.66l1-1"
          fill="none" stroke="currentColor" strokeWidth="2" />
  </svg>

def headerView (s : AppState) : AV :=
  <header class="app-header">
    <div class="header-inner">
      <div class="header-left">
        <button class="menu-btn" onClick={.toggleDrawer}>☰ Menu</button>
        <div class="brand">
          <div class="brand-mark">{brandIcon}</div>
          <div class="brand-text">
            <h1 class="brand-title">Workspace Board</h1>
            <p class="brand-sub">{summary s.board}</p>
          </div>
        </div>
      </div>
      <span class="save-pill" data-state={if saving s.board then "saving" else "saved"}>
        {if saving s.board then savingIcon else savedIcon}
        <span>{if saving s.board then "Saving changes…" else "All changes saved"}</span>
      </span>
    </div>
    <div class="header-nav">
      <NavTabs tabs={mainTabs s} />
      <span class="route-pill">{routeIcon}<span>{s.router.currentUrl routeCodec}</span></span>
    </div>
  </header>

def stepsUpTo : Nat → List Nat
  | 0 => []
  | n + 1 => stepsUpTo n ++ [n + 1]

def stackTrail (r : RouterState AppRoute) : List (Nat × String × Bool) :=
  let topDepth := match r.stackTop with | .routerStep d => d | _ => 0
  (0, "/router", r.stackTop == .router) ::
    (stepsUpTo topDepth).map fun d => (d, s!"/router/stack/{d}", r.stackTop == .routerStep d)

def routerLabView (s : AppState) : AV :=
  let cur := s.router.stackTop
  let active := s.router.activeRoute
  let nextD := nextStackDepth s.router
  let tid := firstTaskId s.board
  <main class="board-main">
    <section class="router-lab">
      <StackHeader title={routeTitle cur}
                   subtitle={routeSubtitle cur}
                   canPop={s.router.canPopStack}
                   backLabel="← Back"
                   onBack={.popStack} />

      <div class="router-metrics">
        <div class="metric-card">
          <p class="metric-kicker">Live Canonical URL</p>
          <p class="metric-value">{s.router.currentUrl routeCodec}</p>
          <p class="metric-sub">Mode: {presentationName (classifyRoute active)} · Stack depth {s.router.stackDepth}</p>
        </div>
        <div class="metric-card">
          <p class="metric-kicker">LawfulUrlCodec Proof</p>
          <p class="metric-value">{if roundTripVerified active then "Verified ✓ (ofSegments ∘ toSegments)" else "Unverified"}</p>
          <p class="metric-sub">formatPath: {routeCodec.formatPath active} · Kernel-checked</p>
        </div>
        <div class="metric-card">
          <p class="metric-kicker">Back Termination Measure</p>
          <p class="metric-value">navMeasure = {s.router.navMeasure}</p>
          <p class="metric-sub">canGoBack: {if s.router.canGoBack then "true" else "false"} · Drawer → Sheet → Stack</p>
        </div>
      </div>

      <div class="router-grid">
        <div class="router-card">
          <div>
            <h2 class="router-card-title">Interactive Stack, Sheet &amp; Drawer</h2>
            <p class="router-card-sub">Push stack frames, present a responsive task sheet, or slide open the drawer.</p>
          </div>
          <div class="stack-trail">
            {(stackTrail s.router).map fun (k, label, isCur) =>
              (<span key={k} class="stack-crumb" data-active={isCur}>{label}</span> : KeyedView AppEvent BoardField)}
          </div>
          <div class="router-actions">
            <button class="btn btn-primary" onClick={.pushStack}>Push Stack Screen (/router/stack/{nextD})</button>
            {showIf s.router.canPopStack
              <button class="btn btn-ghost" onClick={.popStack}>← Back</button>}
            <button class="btn btn-ghost" onClick={.goTo (.taskDetail tid)}>Open Task #{tid} Sheet</button>
            <button class="btn btn-ghost" onClick={.toggleDrawer}>Open Navigation Drawer</button>
            {showIf s.router.canGoBack
              <button class="btn btn-ghost" onClick={.stepBack}>Step Back</button>}
          </div>
        </div>

        <div class="router-card">
          <div>
            <h2 class="router-card-title">Deep-Link URI Preview</h2>
            <p class="router-card-sub">Identical route resolution across Web History API and Android Intent deep links.</p>
          </div>
          <div class="deeplink-list">
            <div class="deeplink-row">
              <div>
                <p class="deeplink-uri">lakeport://motion</p>
                <p class="deeplink-meta">Switches root tab to /motion</p>
              </div>
              <button class="btn btn-ghost" onClick={.goTo .motion}>Open /motion</button>
            </div>
            <div class="deeplink-row">
              <div>
                <p class="deeplink-uri">lakeport://board/task/{tid}</p>
                <p class="deeplink-meta">Selects task #{tid} and presents responsive sheet</p>
              </div>
              <button class="btn btn-ghost" onClick={.goTo (.taskDetail tid)}>Open /board/task/{tid}</button>
            </div>
            <div class="deeplink-row">
              <div>
                <p class="deeplink-uri">lakeport://router/stack/2</p>
                <p class="deeplink-meta">Pushes stack screen #2 on /router</p>
              </div>
              <button class="btn btn-ghost" onClick={.goTo (.routerStep 2)}>Open /router/stack/2</button>
            </div>
          </div>
        </div>
      </div>
    </section>
  </main>

def motionTabView (s : AppState) : AV :=
  <main class="board-main">
    <MotionLab state={s.motion} lift={AppEvent.motion} />
  </main>

def activeTabView (s : AppState) : AV :=
  match s.router.stackTop with
  | .motion => motionTabView s
  | .router => routerLabView s
  | .routerStep _ => routerLabView s
  | _ => boardTabView s.board

def sheetTask (s : AppState) : Option Task :=
  match (s.router.sheet.map (·.route) : Option AppRoute) with
  | some (.taskDetail id) => s.board.tasks.find? (fun t => t.id == id)
  | _ => selected s.board

def detailsFooter : AV :=
  <div class="sheet-foot-row">
    <button class="btn btn-danger" onClick={.board .deleteTask}>Delete task</button>
    <button class="btn btn-primary" onClick={.board .closeDetails}>Done</button>
  </div>

def detailsBody (t : Task) : AV :=
  <div class="sheet-fields">
    <p class="field-label">Title</p>
    <input class="field" label="Task title" value={t.title} field={.taskTitle}
           error={if isBlank t.title then some "A task needs a title" else none}
           data-invalid={isBlank t.title} />
    {showIf (isBlank t.title) <p class="field-error">A task needs a title</p>}
    <p class="field-label">Notes</p>
    <textarea class="field textarea" label="Task notes" placeholder="Add notes…"
              value={t.notes} field={.taskNotes} />
    <p class="field-label">Priority</p>
    {liftBoard (priorityPicker t.priority .setTaskPriority)}
    <p class="field-label">Status</p>
    {liftBoard (statusPicker t.column)}
  </div>

def missingTaskBody (id : Nat) : AV :=
  <p class="empty">Task #{id} is not on the board.</p>

def detailsView (s : AppState) : Option AV :=
  match sheetTask s with
  | some t =>
    some
      <ResponsiveSheet title={displayTitle t} kicker={s!"Task details · /board/task/{t.id}"}
                       tone={t.priority.tone} onClose={.board .closeDetails}
                       footer={some detailsFooter}>
        {detailsBody t}
      </ResponsiveSheet>
  | none =>
    match (s.router.sheet.map (·.route) : Option AppRoute) with
    | some (.taskDetail id) =>
      some
        <ResponsiveSheet title={s!"Task #{id}"} kicker={s!"/board/task/{id}"}
                         tone="neutral" onClose={.board .closeDetails}
                         footer={(none : Option AV)}>
          {missingTaskBody id}
        </ResponsiveSheet>
    | _ => none

def drawerView (s : AppState) : AV :=
  <DrawerShell title="Workspace Navigation"
               subtitle={s!"Current route: {s.router.currentUrl routeCodec}"}
               onClose={.closeDrawer}
               items={drawerItems s}
               footerNote="LakeportRouter · Verified LawfulUrlCodec · Web & Android" />

def appView (s : AppState) : AV :=
  <RouterShell url={s.router.currentUrl routeCodec} canBack={s.router.canGoBack}>
    <div class="app-shell" onKeyDown={.stepBack}>
      {headerView s}
      {activeTabView s}
      <footer class="app-footer"><Hint /></footer>
      {detailsView s}
      {showIf s.router.drawerOpen (drawerView s)}
    </div>
  </RouterShell>

/-! ## External named messages -/

inductive Msg where
  | saved (rev : Nat)
  | dropped (taskId zone : Nat)
  | router (msg : RouterMsg)

def decodeNamed (id : Nat) (bytes : Bytes) : Except InboundError Msg :=
  if id == 1 then (Named.decodeNat bytes).map Msg.saved
  else if id == Named.dragDropId then (Named.decodeDragDrop bytes).map fun p => Msg.dropped p.1 p.2
  else match decodeRouterNamed? id bytes with
    | some r => r.map Msg.router
    | none => .error (.codec .badTag)

/-! ## The app -/

def app : StyledApp AppState Msg AppEvent BoardField Term where
  initial := fun _ => initialState
  view := appView
  handleEvent := fun s handler event => match event with
    | ⟨.click, _⟩ => some (applyAppEvent s handler)
    | ⟨.keyDown, key⟩ =>
      if key.«repeat» then none
      else if key.key == "Escape" && (s.router.sheet.isSome || s.router.drawerOpen)
      then some (applyAppEvent s .stepBack)
      else match handler with
        | .stepBack | .closeDrawer | .board .closeDetails => none
        | _ => if key.key == "Enter" then some (applyAppEvent s handler) else none
    | _ => none
  edit := applyAppEdit
  message := fun s m =>
    match m with
    | .saved rev => ({ s with board := ack s.board rev }, [])
    | .dropped taskId zone =>
      let (b', revs) := drop s.board taskId zone
      saves { s with board := b' } revs
    | .router (.navigate url) => (applyNavigateUrl s url, [])
    | .router .back => (applyBackStep s, [])
  decodeNamed := decodeNamed
  commandImage := fun _ => Named.natCommandImage
  appCommit := fun s => s.board.commitRev
  descriptor := "workspace-board/2"


end App
