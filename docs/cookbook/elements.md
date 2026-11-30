# Elements, attributes, and `.lp` views (`elements`)

Author typed UI trees in `.lp` JSX syntax (or pure Lean via `LakeportStyle`) over `LakeportStyle.StyledView E F`. Container, form, link, dialog, image, and SVG elements compile to `ViewApi.CheckedView E F` with compile-time attribute validation.

## API

- `LakeportStyle.StyledView E F` (alias for `ViewApi.CheckedView E F`)
- `LakeportStyle.KeyedView E F`, `LakeportStyle.keyed`, `LakeportStyle.showIf`
- `LakeportStyle.Attrs` (`className`, `styleVars`, `dataAttrs`, `draggable`, `dropZone`, `a11y`, `eventPolicies`, `nodeRef`, `lifecycle`)
- `LakeportStyle.ClassName`, `LakeportStyle.ClassList`, `LakeportStyle.cx`
- `LakeportStyle.el`, `button`, `buttonWithChildren`, `input`, `inputWithBindings`, `richInput`, `link`, `select`, `option`, `optgroup`, `labelEl`, `form`, `dialog`, `hr`, `img`, `svg`, `svgPath`, `svgCircle`, `svgRect`, `nativeView`, `fragment`
- `ViewApi.ContainerTag` (`div`, `span`, `header`, `«section»`, `main`, `aside`, `footer`, `nav`, `h1`..`h6`, `p`, `article`, `ul`, `ol`, `li`, `table`, `thead`, `tbody`, `tfoot`, `tr`, `th`, `td`, `code`, `pre`, `fieldset`, `legend`)
- `ViewApi.ElementInput`, `ViewApi.InputType`, `ViewApi.LinkProps`, `ViewApi.SelectProps`, `ViewApi.DialogProps`
- `LakeportPrimitives.Slot` (`SlotProps`, `Slot.mergeOnto`, `Slot.render`) for headless `asChild` composition

## Minimal example

Checked by: `docs/cookbook/fixtures/src/Elements.lp`

```lean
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
```

## Units, limits, and edge cases

- Leaf elements (`<input>`, `<textarea>`, `<img>`, `<hr>`) do not accept children (`ViewApi.ElementContent.allowsChildren = false`).
- `<input>` and `<textarea>` require an accessible name (`label="..."`, `aria-label="..."`, `aria-labelledby="..."`, or `id="..."`); otherwise the `.lp` compiler rejects the file with `tsx-attr`.
- `<input>` and `<textarea>` require either `field={...}` (dispatches `StyledApp.edit`) or `onChange={...}` (dispatches `StyledApp.handleEvent`).
- List children spliced into JSX (`{rows.map renderRow}`) must return `KeyedView E F` (set `key={natExpr}` on each item).
- `data-*` and `--*` CSS custom property attributes are accepted on any element; `Bool` values on `data-*` emit `"true"` when `true` and omit the attribute when `false` (`LakeportStyle.ToAttr`).
- To use `LakeportPrimitives` or `LakeportVirtual`, add a `[[require]]` entry in `lakefile.toml`; `LakeportStyle`, `LakeportEffects`, `LakeportJson`, and `LakeportRouter` are built-in SDK packages.

## See also

- `lakeport docs events-and-units`
- `lakeport docs test-ids-a11y`
- `lakeport docs lpcss`
- `lakeport docs lp-elaboration-errors`
