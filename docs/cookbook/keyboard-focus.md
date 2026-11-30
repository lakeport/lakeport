# Keyboard input and focus management (`keyboard-focus`)

Handle key presses with `ViewApi.KeyData` / `ViewApi.Modifiers` and move focus declaratively via `ViewApi.FocusCommand` (`focusCommand` attribute), `ViewApi.FocusState`, `ViewApi.RovingTabIndex`, and `LakeportPrimitives.FocusScope`.

## API

- `ViewApi.KeyData` (`key : String`, `code : String`, `«repeat» : Bool`, `modifiers : ViewApi.Modifiers`)
- `ViewApi.Modifiers` (`shift : Bool`, `control : Bool`, `alt : Bool`, `«meta» : Bool`)
- `ViewApi.FocusCommand` (`.focus (targetId : String)`, `.blur (targetId : String)`)
- `ViewApi.FocusState` (`focusedId`, `focusVisible`, `lastModality`, `pendingCommand`, `FocusState.step`)
- `ViewApi.FocusEvent` (`.onKeyDown`, `.onPointerDown`, `.onFocus`, `.onBlur`, `.requestFocus`, `.requestBlur`, `.commandHandled`)
- `ViewApi.FocusTrap` (`activate`, `deactivate`, `handleTab`, `next`, `prev`)
- `ViewApi.RovingTabIndex` (`clampedIndex`, `tabIndexFor`, `tabIndexForId`, `moveNext`, `movePrev`, `moveFirst`, `moveLast`, `selectIndex`)
- `LakeportPrimitives.FocusScope` (`mount`, `unmount`, `unmountWithCommand`, `handleKey`, `requestFocus`, `requestBlur`, `clearCommand`, `scopeContainer`, `itemAttrs`)
- `LakeportPrimitives.RovingFocus` (`RovingItem`, `RovingFocusState`, `handleKey`)

## Minimal example

Checked by: `docs/cookbook/fixtures/src/KeyboardFocus.lp`

```lean
import LakeportStyle.App
import LakeportPrimitives
/-! Cookbook fixture for `docs/cookbook/keyboard-focus.md`. -/
namespace Cookbook.KeyboardFocus
open LakeportStyle ViewApi

inductive Event where
  | keyInput
  | focusItem (id : String)
  | blurItem (id : String)
  | jumpToSearch
  deriving DecidableEq

inductive Field where
  | search
  deriving DecidableEq

structure State where
  query : String := ""
  focus : FocusState := {}
  roving : RovingTabIndex := { itemIds := ["item-0", "item-1", "item-2"], activeIndex := 0 }
  deriving DecidableEq, Repr, Inhabited

def handleKeyDown (s : State) (kd : KeyData) : State :=
  if kd.key == "/" && !kd.modifiers.control && !kd.modifiers.«meta» then
    { s with focus := s.focus.step (.requestFocus "search-box") }
  else if kd.key == "ArrowDown" || kd.key == "j" then
    let (roving', cmd?) := s.roving.moveNext
    let focus' := match cmd? with
      | some (.focus tid) => s.focus.step (.requestFocus tid)
      | _ => s.focus
    { s with roving := roving', focus := focus' }
  else if kd.key == "ArrowUp" || kd.key == "k" then
    let (roving', cmd?) := s.roving.movePrev
    let focus' := match cmd? with
      | some (.focus tid) => s.focus.step (.requestFocus tid)
      | _ => s.focus
    { s with roving := roving', focus := focus' }
  else if kd.key == "Escape" then
    { s with focus := s.focus.step (.requestBlur "search-box") }
  else
    s

def focusView (s : State) : StyledView Event Field :=
  <section class="cb-card" tabIndex={0} onKeyDown={.keyInput} focusCommand={s.focus.pendingCommand}>
    <input
      id="search-box"
      class="cb-input"
      label="Search items"
      placeholder="Press / to focus"
      value={s.query}
      field={.search}
      onFocus={.focusItem "search-box"}
      onBlur={.blurItem "search-box"}
    />
    <div role="listbox" aria-label="Items">
      <button
        id="item-0"
        role="option"
        tabIndex={s.roving.tabIndexFor 0}
        aria-selected={s.roving.clampedIndex == 0}
        onFocus={.focusItem "item-0"}
      >First item</button>
      <button
        id="item-1"
        role="option"
        tabIndex={s.roving.tabIndexFor 1}
        aria-selected={s.roving.clampedIndex == 1}
        onFocus={.focusItem "item-1"}
      >Second item</button>
      <button
        id="item-2"
        role="option"
        tabIndex={s.roving.tabIndexFor 2}
        aria-selected={s.roving.clampedIndex == 2}
        onFocus={.focusItem "item-2"}
      >Third item</button>
    </div>
  </section>

-- Modal focus trap with `LakeportPrimitives.FocusScope`
def openModalScope (previousId : String) : LakeportPrimitives.FocusScopeState :=
  LakeportPrimitives.FocusScope.mount
    (trapped := true)
    (loop := true)
    (focusableIds := ["modal-confirm", "modal-cancel"])
    (previousActiveId := some previousId)

end Cookbook.KeyboardFocus
```

## Units, limits, and edge cases

- `focusCommand` targets elements by their `id` attribute (`A11yProps.id`). The DOM renderer (`packages/lakeport-cli/web-runtime/dom-renderer.mjs`) resolves `targetId` through `byDomId` and executes `.focus()` or `.blur()` after committing the frame.
- Clear `pendingCommand` on `.onFocus` / `.onBlur` (handled automatically by `FocusState.step`) so subsequent re-renders do not steal focus back.
- On web, any non-native element subscribing to `keyDown`, `keyUp`, `focus`, or `blur` automatically receives `tabindex="0"` when enabled (`-1` when disabled) unless an explicit `tabIndex` is set (`dom-renderer.mjs:2203`).
- `ViewApi.Modifiers` uses guillemets for `«meta»` and `ViewApi.KeyData` uses `«repeat»` because `meta` and `repeat` are Lean keywords.
- Non-native clickable elements (`<div onClick={...}>`) also synthesize `click` on `Enter` and Space (`' '`) when not IME-composing (`dom-renderer.mjs:1695`).

## Global shortcuts (nothing focused)

App-wide shortcuts such as `/`, `j`, `k`, `Enter` and `Escape` work without focusing anything. Put `onKeyDown`
(or `onKeyUp`) on your root element.

- **Web:** when a key event's target is outside every mounted Lakeport root (e.g. `document.body`), the runtime
  delivers it to the root-most node that subscribes to that event. The payload is the usual `ViewApi.KeyData`.
  - Keys typed into `<input>`, `<textarea>`, `<select>` or `contenteditable` elements outside the app are never
    redirected.
  - `isComposing` and `defaultPrevented` are respected.
  - `preventDefault()` is called only when your handler accepts the event (returns `some`).
- **Native:** when no control has keyboard focus, Linux, Windows, macOS and Android hardware keys route the same way.
  iOS hardware keyboards are not routed yet.

## See also

- `lakeport docs events-and-units` (`ViewApi.ElementEvent`, `ViewApi.KeyData`)
- `lakeport docs test-ids-a11y` (`id`, `role`, `tabIndex`, `aria-*`)
- `lakeport docs elements`
