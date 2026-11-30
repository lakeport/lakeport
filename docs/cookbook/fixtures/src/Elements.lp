import LakeportStyle.App
import LakeportPrimitives
/-! Cookbook fixture for `docs/cookbook/elements.md`. -/
namespace Cookbook.Elements
open LakeportStyle ViewApi

inductive Event where
  | save
  | selectItem (id : Nat)
  | changeFilter (value : String)
  | submitForm
  | closeDialog
  deriving DecidableEq

inductive Field where
  | title
  deriving DecidableEq

abbrev V := StyledView Event Field

structure Row where
  id : Nat
  label : String
  deriving DecidableEq

def renderRow (r : Row) : KeyedView Event Field :=
  <li key={r.id} class="cb-row">
    <button class="cb-btn" onClick={.selectItem r.id}>{r.label}</button>
  </li>

def elementsView (draft filter : String) (rows : List Row) (dialogOpen : Bool) : V :=
  <main class="cb-page">
    <header class="cb-row">
      <h1>Elements Example</h1>
      <a href="/about" target="_self">About</a>
    </header>
    <form class="cb-card" onSubmit={.submitForm}>
      <label htmlFor="title-input">Title</label>
      <input
        id="title-input"
        class="cb-input"
        label="Item title"
        placeholder="Enter a title"
        value={draft}
        field={.title}
      />
      <select value={filter} onChange={.changeFilter "all"}>
        <option value="all">All</option>
        <option value="open">Open</option>
      </select>
      <button class="cb-btn" onClick={.save}>Save</button>
    </form>
    <ul>
      {rows.map renderRow}
      {showIf rows.isEmpty <p>No items yet.</p>}
    </ul>
    <dialog open={dialogOpen} modal={true} onClose={.closeDialog}>
      <p>Confirm action</p>
      <button class="cb-btn" onClick={.closeDialog}>Close</button>
    </dialog>
  </main>

-- Pure Lean view construction without `.lp` JSX syntax (`LakeportStyle` + `LakeportPrimitives.Slot`)
def iconBadge : StyledView Event Field :=
  LakeportStyle.svg {} [
    LakeportStyle.child (LakeportStyle.svgCircle {} "12" "12" "10" (fill := some "#0f766e"))
  ] (viewBox := "0 0 24 24")

end Cookbook.Elements
