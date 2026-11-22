import Domain.Board
import UiKit.Badge
import_css TaskCardCss from "./TaskCard.css"
/-!
# `Components.TaskCard` — one draggable task card

Title, priority badge (the external `UiKit.Badge` package component), a notes preview, quick move
buttons and a Details button. The card is draggable with payload `task.id`; columns are drop
zones with payload `Column.code` (see `App.lp`), and the renderer reports `(task.id, column.code)`
as named message `2`. While a drag is live the renderer sets `data-dragging` on this card and
`data-drag-over` on the hovered column; `TaskCard.css` and `app.css` style that state.

Icons use the typed SVG element model (a `viewBox` root and shape children);
they are decorative: the grip sits beside the title, the notes glyph beside the notes text.
-/
namespace Components
open LakeportStyle Domain.Board UiKit

abbrev V := StyledView BoardEvent BoardField

/-- Quick move buttons for a card in its current column: (key, label, event). -/
def moves (t : Task) : List (Nat × String × BoardEvent) :=
  match t.column with
  | .todo => [(0, "Start →", .move t.id .doing), (1, "✓ Done", .move t.id .done)]
  | .doing => [(2, "← To Do", .move t.id .todo), (1, "✓ Done", .move t.id .done)]
  | .done => [(3, "↺ Reopen", .move t.id .todo)]

/-- Drag handle: two columns of three dots. -/
def gripIcon : V :=
  <svg class={TaskCardCss.grip} viewBox="0 0 24 24">
    <circle cx="9" cy="6" r="1.6" fill="currentColor" />
    <circle cx="15" cy="6" r="1.6" fill="currentColor" />
    <circle cx="9" cy="12" r="1.6" fill="currentColor" />
    <circle cx="15" cy="12" r="1.6" fill="currentColor" />
    <circle cx="9" cy="18" r="1.6" fill="currentColor" />
    <circle cx="15" cy="18" r="1.6" fill="currentColor" />
  </svg>

/-- Notes: three text lines. -/
def notesIcon : V :=
  <svg class={TaskCardCss.notesIcon} viewBox="0 0 24 24">
    <path d="M5 7h14M5 12h14M5 17h9"
          fill="none" stroke="currentColor" strokeWidth="2" />
  </svg>

def TaskCard (task : Task) (selected : Bool) : V :=
  <div class={cx [TaskCardCss.card, ClassList.when selected TaskCardCss.selected]}
       draggable={some task.id} flipId={s!"task-{task.id}"}
       data-priority={task.priority.slug} data-column={task.column.slug}
       data-selected={selected}>
    <div class={TaskCardCss.top}>
      {gripIcon}
      <h3 class={TaskCardCss.title}>{displayTitle task}</h3>
      <Badge label={task.priority.name} tone={task.priority.tone} dot={true} />
    </div>
    {showIf (!isBlank task.notes)
      <div class={TaskCardCss.notesRow}>
        {notesIcon}
        <p class={TaskCardCss.notes}>{preview task.notes}</p>
      </div>}
    <div class={TaskCardCss.footer}>
      {showIf selected <span class={TaskCardCss.editing}>Editing</span>}
      <div class={cx [TaskCardCss.actions, "flex flex-wrap items-center gap-1"]}>
        {(moves task).map fun (k, label, ev) =>
          <button key={k} class={TaskCardCss.move} onClick={ev}>{label}</button>}
        <button class={cx [TaskCardCss.move, TaskCardCss.details]} onClick={.openDetails task.id}>Details</button>
      </div>
    </div>
  </div>

end Components
