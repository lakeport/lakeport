# Events and coordinate units (`events-and-units`)

Subscribe to typed element events in `.lp` views (`onClick`, `onScroll`, `onPointerDown`, `onKeyDown`, `onChange`, etc.) and handle their dependent `ViewApi.ElementEvent` payloads in `StyledApp.handleEvent`. All pixel coordinates and scroll offsets cross the host boundary as signed **milli-pixels** (`Int`, 1 logical px = `1000`).

## API

- `ViewApi.ElementEvent` (`kind : ElementEventKind`, `data : ElementEventData kind`)
- `ViewApi.ElementEventKind`:
  - `Unit` payload: `.click`, `.focus`, `.blur`, `.submit`, `.close`
  - `ViewApi.PointerData`: `.pointerDown`, `.pointerMove`, `.pointerUp`, `.pointerCancel`, `.pointerEnter`, `.pointerLeave`, `.doubleClick`, `.contextMenu`, `.longPress`
  - `ViewApi.WheelData`: `.wheel`
  - `ViewApi.KeyData`: `.keyDown`, `.keyUp`
  - `ViewApi.ScrollData`: `.scroll`
  - `List ViewApi.PointerData`: `.touchStart`, `.touchMove`, `.touchEnd`, `.touchCancel`
  - `ViewApi.GestureData`: `.pan`, `.pinch`, `.swipe`
  - `ViewApi.BeforeInputDelta`: `.beforeInput`
  - `String`: `.change`
- `ViewApi.ScrollData` (`x y deltaX deltaY : Int`)
- `ViewApi.PointerData` (`pointerId : Nat`, `x y : Int`, `buttons pressure : Nat`, `modifiers : Modifiers`)
- `ViewApi.KeyData` (`key code : String`, `«repeat» : Bool`, `modifiers : Modifiers`)
- `ViewApi.GestureData` (`x y deltaX deltaY : Int`, `scale : Nat := 1000`)
- `LakeportStyle.StyledApp.handleEvent : D → E → ViewApi.ElementEvent → Option (D × List C)`

## Minimal example

Checked by: `docs/cookbook/fixtures/src/EventsAndUnits.lp`

```lean
import LakeportStyle.App
/-! Cookbook fixture for `docs/cookbook/events-and-units.md`. -/
namespace Cookbook.EventsAndUnits
open LakeportStyle ViewApi

inductive Event where
  | listScroll
  | canvasPointer
  | shortcutKey
  | selectStatus
  | pressAction
  deriving DecidableEq

structure State where
  scrollTopPx : Nat := 0
  pointerX : Int := 0
  pointerY : Int := 0
  lastKey : String := ""
  status : String := "open"
  clicks : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- Convert signed milli-pixels (`1 px = 1000`) to non-negative logical pixels. -/
def milliPxToNatPx (milliPx : Int) : Nat :=
  if milliPx <= 0 then 0 else (milliPx / 1000).toNat

/-- Pattern-match dependent `ViewApi.ElementEvent` payloads in `StyledApp.handleEvent`. -/
def handleEvent (s : State) (ev : Event) (event : ViewApi.ElementEvent) : Option (State × List Empty) :=
  match ev, event with
  | .listScroll, ⟨.scroll, scrollData⟩ =>
    some ({ s with scrollTopPx := milliPxToNatPx scrollData.y }, [])
  | .canvasPointer, ⟨.pointerDown, ptr⟩ =>
    some ({ s with pointerX := ptr.x / 1000, pointerY := ptr.y / 1000 }, [])
  | .shortcutKey, ⟨.keyDown, kd⟩ =>
    some ({ s with lastKey := kd.key }, [])
  | .selectStatus, ⟨.change, value⟩ =>
    some ({ s with status := value }, [])
  | .pressAction, ⟨.click, _⟩ =>
    some ({ s with clicks := s.clicks + 1 }, [])
  | _, _ => none

def eventsView (s : State) : StyledView Event Unit :=
  <section class="cb-card" onKeyDown={.shortcutKey}>
    <div class="cb-scroll" onScroll={.listScroll} onPointerDown={.canvasPointer}>
      <p>{s!"scrollTopPx={s.scrollTopPx}, ptr=({s.pointerX},{s.pointerY}), key={s.lastKey}"}</p>
    </div>
    <select value={s.status} onChange={.selectStatus}>
      <option value="open">Open</option>
      <option value="closed">Closed</option>
    </select>
    <button class="cb-btn" onClick={.pressAction}>{s!"Clicks: {s.clicks}"}</button>
  </section>

#guard milliPxToNatPx 250000 == 250
#guard milliPxToNatPx (-5000) == 0

end Cookbook.EventsAndUnits
```

## Units, limits, and edge cases

Verified in `packages/lakeport-host/native/event_value.h` (`lp_event_milli`) and `packages/lakeport-cli/web-runtime/dom-renderer.mjs` (`fixed`):

- **Milli-pixels (`× 1000`)**: `ScrollData.x`, `y`, `deltaX`, `deltaY`, `PointerData.x`, `y`, `WheelData.x`, `y`, `deltaX`, `deltaY`, `deltaZ`, and `GestureData.x`, `y`, `deltaX`, `deltaY` are **signed thousandths of a logical pixel** (`floor(value * 1000 + 0.5)` on native, `Math.round(Number(value) * 1000)` on web). Divide by `1000` before passing `scroll.y` to `VirtualWindow.virtualSlice` or `VirtualListState.setScrollOffset`.
- **Milli-units (`× 1000`)**: `PointerData.pressure` (`0..1000` for `0.0..1.0`) and `GestureData.scale` (`1000` = `1.0x`) also use fixed-point thousandths; no `Float`, `NaN`, or `Inf` crosses the boundary.
- `scroll.y` can be negative during rubber-band overscroll on touch/macOS; clamp `≤ 0` to `0` when converting to `Nat`.
- Returning `none` from `StyledApp.handleEvent` consumes the event without committing a new frame.
- Each element allows at most one binding per `ElementEventKind` (`ViewApi.ElementBindings` enforces `Nodup`).

## See also

- `lakeport docs virtual-lists` (feeding `scroll.y / 1000` into `VirtualWindow` / `VirtualListState`)
- `lakeport docs keyboard-focus` (`ViewApi.KeyData` and `Modifiers`)
- `lakeport docs elements`
