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
